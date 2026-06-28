"""
db/store.py — SQLite persistence layer

Schema:
    statement_summaries  one row per imported PDF statement
    transactions         one row per transaction, linked to a statement

Duplicate handling:
    Keyed on source_file (PDF filename). Importing the same PDF twice
    is a no-op — the existing records are left untouched.
"""

import sqlite3
from pathlib import Path
from datetime import date, time
from typing import Optional

from models.transaction import Transaction
from models.statement_summary import StatementSummary

# Default DB lives in the project root
_DEFAULT_DB = Path(__file__).parent.parent / "finance.db"


def get_connection(db_path: Path = _DEFAULT_DB) -> sqlite3.Connection:
    conn = sqlite3.connect(db_path)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def init_db(db_path: Path = _DEFAULT_DB) -> None:
    """Create tables and indexes if they do not already exist."""
    conn = get_connection(db_path)
    conn.executescript("""
        CREATE TABLE IF NOT EXISTS statement_summaries (
            id                        INTEGER PRIMARY KEY AUTOINCREMENT,
            source_file               TEXT    NOT NULL UNIQUE,
            bank                      TEXT    NOT NULL,
            account_type              TEXT    NOT NULL,
            billing_period_start      TEXT,
            billing_period_end        TEXT,
            statement_date            TEXT,
            payment_due_date          TEXT,
            total_amount_due          REAL,
            minimum_amount_due        REAL,
            credit_limit              REAL,
            previous_statement_dues   REAL,
            payments_credits_received REAL,
            finance_charges           REAL,
            total_cashback            REAL,
            reward_points             INTEGER,
            imported_at               TEXT    NOT NULL DEFAULT (datetime('now', 'localtime'))
        );

        CREATE TABLE IF NOT EXISTS transactions (
            id                  INTEGER PRIMARY KEY AUTOINCREMENT,
            statement_id        INTEGER REFERENCES statement_summaries(id),
            date                TEXT    NOT NULL,
            time                TEXT,
            description         TEXT,
            amount              REAL    NOT NULL,
            type                TEXT    NOT NULL,
            bank                TEXT    NOT NULL,
            account_type        TEXT    NOT NULL,
            subtype             TEXT,
            channel             TEXT,
            emi_eligible        INTEGER NOT NULL DEFAULT 0,
            cashback_percentage REAL,
            category            TEXT
        );

        CREATE INDEX IF NOT EXISTS idx_txn_date    ON transactions(date);
        CREATE INDEX IF NOT EXISTS idx_txn_bank    ON transactions(bank, account_type);
        CREATE INDEX IF NOT EXISTS idx_txn_channel ON transactions(channel);
        CREATE INDEX IF NOT EXISTS idx_txn_type    ON transactions(type, subtype);
    """)
    conn.commit()
    conn.close()


def insert_statement(
    summary: StatementSummary,
    source_file: str,
    db_path: Path = _DEFAULT_DB,
) -> Optional[int]:
    """
    Insert a statement summary row.

    Returns:
        The new row ID if inserted, None if source_file already exists (skip).
    """
    conn = get_connection(db_path)
    try:
        cur = conn.execute("""
            INSERT OR IGNORE INTO statement_summaries (
                source_file, bank, account_type,
                billing_period_start, billing_period_end,
                statement_date, payment_due_date,
                total_amount_due, minimum_amount_due, credit_limit,
                previous_statement_dues, payments_credits_received,
                finance_charges, total_cashback, reward_points
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, (
            source_file,
            summary.bank, summary.account_type,
            _d(summary.billing_period_start), _d(summary.billing_period_end),
            _d(summary.statement_date),        _d(summary.payment_due_date),
            summary.total_amount_due,          summary.minimum_amount_due,
            summary.credit_limit,              summary.previous_statement_dues,
            summary.payments_credits_received, summary.finance_charges,
            summary.total_cashback,            summary.reward_points,
        ))
        conn.commit()
        return cur.lastrowid if cur.rowcount else None
    finally:
        conn.close()


def insert_transactions(
    transactions: list[Transaction],
    statement_id: Optional[int],
    db_path: Path = _DEFAULT_DB,
) -> int:
    """
    Bulk-insert transactions.

    Returns:
        Number of rows inserted.
    """
    rows = [
        (
            statement_id,
            str(t.date), str(t.time),
            t.description, t.amount,
            t.type, t.bank, t.account_type,
            t.subtype, t.channel,
            int(t.emi_eligible), t.cashback_percentage,
            t.category,
        )
        for t in transactions
    ]
    conn = get_connection(db_path)
    try:
        conn.executemany("""
            INSERT INTO transactions (
                statement_id, date, time, description, amount,
                type, bank, account_type, subtype, channel,
                emi_eligible, cashback_percentage, category
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """, rows)
        conn.commit()
        return len(rows)
    finally:
        conn.close()


def already_imported(source_file: str, db_path: Path = _DEFAULT_DB) -> bool:
    """Return True if this source_file is already in the DB."""
    conn = get_connection(db_path)
    try:
        row = conn.execute(
            "SELECT 1 FROM statement_summaries WHERE source_file = ?", (source_file,)
        ).fetchone()
        return row is not None
    finally:
        conn.close()


# -- Internal helpers --------------------------------------------------------

def _d(v) -> Optional[str]:
    """Convert date/None to ISO string for storage."""
    return str(v) if v is not None else None
