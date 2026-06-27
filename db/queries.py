"""
db/queries.py — common read queries

All functions return plain dicts or lists of dicts for easy printing / export.
Every function accepts an optional db_path so tests can point to a temp DB.
"""

import sqlite3
from pathlib import Path
from typing import Optional

_DEFAULT_DB = Path(__file__).parent.parent / "finance.db"


def _conn(db_path: Path) -> sqlite3.Connection:
    conn = sqlite3.connect(db_path)
    conn.row_factory = sqlite3.Row
    return conn


# -- Spending summaries ------------------------------------------------------

def monthly_spend(
    year: int,
    month: int,
    bank: Optional[str] = None,
    db_path: Path = _DEFAULT_DB,
) -> list[dict]:
    """Total debit and credit grouped by bank/account_type for a given month."""
    filters = ["strftime('%Y', date) = ?", "strftime('%m', date) = ?"]
    params:  list = [str(year), f"{month:02d}"]
    if bank:
        filters.append("bank = ?")
        params.append(bank.lower())

    where = " AND ".join(filters)
    conn  = _conn(db_path)
    rows  = conn.execute(f"""
        SELECT
            bank,
            account_type,
            type,
            COUNT(*)        AS txn_count,
            SUM(amount)     AS total
        FROM transactions
        WHERE {where}
        GROUP BY bank, account_type, type
        ORDER BY bank, account_type, type
    """, params).fetchall()
    conn.close()
    return [dict(r) for r in rows]


def spend_by_channel(
    start_date: Optional[str] = None,
    end_date:   Optional[str] = None,
    db_path: Path = _DEFAULT_DB,
) -> list[dict]:
    """Debit totals grouped by channel, optionally filtered by date range."""
    filters = ["type = 'debit'"]
    params:  list = []
    if start_date:
        filters.append("date >= ?")
        params.append(start_date)
    if end_date:
        filters.append("date <= ?")
        params.append(end_date)

    where = " AND ".join(filters)
    conn  = _conn(db_path)
    rows  = conn.execute(f"""
        SELECT
            channel,
            COUNT(*)    AS txn_count,
            SUM(amount) AS total
        FROM transactions
        WHERE {where}
        GROUP BY channel
        ORDER BY total DESC
    """, params).fetchall()
    conn.close()
    return [dict(r) for r in rows]


def spend_by_bank(
    start_date: Optional[str] = None,
    end_date:   Optional[str] = None,
    db_path: Path = _DEFAULT_DB,
) -> list[dict]:
    """Debit totals grouped by bank, optionally filtered by date range."""
    filters = ["type = 'debit'"]
    params:  list = []
    if start_date:
        filters.append("date >= ?")
        params.append(start_date)
    if end_date:
        filters.append("date <= ?")
        params.append(end_date)

    where = " AND ".join(filters)
    conn  = _conn(db_path)
    rows  = conn.execute(f"""
        SELECT
            bank,
            account_type,
            COUNT(*)    AS txn_count,
            SUM(amount) AS total
        FROM transactions
        WHERE {where}
        GROUP BY bank, account_type
        ORDER BY total DESC
    """, params).fetchall()
    conn.close()
    return [dict(r) for r in rows]


def recent_transactions(
    limit: int = 20,
    bank:  Optional[str] = None,
    db_path: Path = _DEFAULT_DB,
) -> list[dict]:
    """Most recent transactions across all banks."""
    filters = []
    params:  list = []
    if bank:
        filters.append("bank = ?")
        params.append(bank.lower())

    where  = ("WHERE " + " AND ".join(filters)) if filters else ""
    params += [limit]
    conn   = _conn(db_path)
    rows   = conn.execute(f"""
        SELECT date, time, bank, account_type, type, subtype, channel, amount, description
        FROM transactions
        {where}
        ORDER BY date DESC, time DESC
        LIMIT ?
    """, params).fetchall()
    conn.close()
    return [dict(r) for r in rows]


def imported_statements(db_path: Path = _DEFAULT_DB) -> list[dict]:
    """List all imported statements with their key summary fields."""
    conn = _conn(db_path)
    rows = conn.execute("""
        SELECT
            bank, account_type,
            billing_period_start, billing_period_end,
            total_amount_due, total_cashback, reward_points,
            source_file, imported_at
        FROM statement_summaries
        ORDER BY billing_period_start DESC
    """).fetchall()
    conn.close()
    return [dict(r) for r in rows]
