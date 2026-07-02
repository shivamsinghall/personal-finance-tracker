# Database Layer - Deep Dive

> **File location:** `db/` — Persistence layer for storing and reading financial data

This document expands on `DATA_LAYER.md` with full code walkthroughs, explaining every function and design decision.

---

## Layer Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│ Parsers (build validated objects)                               │
│  Transaction + StatementSummary                                 │
└────────────────────────┬────────────────────────────────────────┘
                         │
        ┌────────────────┴────────────────┐
        ▼                                 ▼
   ┌─────────────┐               ┌──────────────────┐
   │ SQLite      │               │ Supabase         │
   │ (db/store.  │               │ (db/supabase_    │
   │  py)        │               │  store.py)       │
   └─────────────┘               └──────────────────┘
        │                                 │
   ┌────▼──────────┐          ┌──────────▼──────┐
   │ finance.db    │          │ Postgres (RLS)  │
   │ (local)       │          │ (multi-user)    │
   └───────────────┘          └─────────────────┘
        │                                 │
   ┌────▼──────────────┐          ┌──────▼──────────────┐
   │ db/queries.py     │          │ Flutter app         │
   │ (CLI reads)       │          │ (direct RLS reads)  │
   └───────────────────┘          └─────────────────────┘
```

### Two Backends, Same Interface

Both `store.py` (SQLite) and `supabase_store.py` export three functions:
```python
already_imported(source_file) → bool
insert_statement(summary, source_file) → Optional[int | str]  # int for SQLite, str UUID for Supabase
insert_transactions(txns, statement_id) → int  # count of rows inserted
```

`cli.py` uses an `if` to choose:
```python
if args.backend == 'supabase':
    from db import supabase_store as backend
else:
    from db import store as backend

if backend.already_imported(source_file):
    print("Already imported, skipping")
else:
    sid = backend.insert_statement(summary, source_file)
    backend.insert_transactions(txns, sid)
```

This means **adding a third backend** (e.g., PostgreSQL direct) requires only:
1. Create `db/postgres_store.py` with the same three functions
2. Update `cli.py` to recognize `--backend postgres`

---

## `db/_common.py` — Shared Helpers

This file centralizes **decisions that affect both backends**.

### Full Code

```python
"""
db/_common.py — shared helpers for the persistence layer

Single source of truth for things that both the SQLite write layer
(store.py), the SQLite read layer (queries.py), and the Supabase write
layer (supabase_store.py) would otherwise each redefine:

    DEFAULT_DB       where the local SQLite file lives
    get_connection() a configured sqlite3 connection
    to_iso()         date/time/None → ISO string for storage

Keeping these here means a change to the DB location or the date format
happens in exactly one place.
"""

import sqlite3
from pathlib import Path
from typing import Optional

# The local SQLite database lives in the project root (one level above db/).
DEFAULT_DB = Path(__file__).parent.parent / "finance.db"


def get_connection(db_path: Path = DEFAULT_DB, *, foreign_keys: bool = True) -> sqlite3.Connection:
    """
    Open a SQLite connection with row access by column name.

    foreign_keys defaults to True so writes enforce the
    transactions → statement_summaries reference. Read-only callers can
    pass foreign_keys=False; it makes no functional difference for SELECTs.
    """
    conn = sqlite3.connect(db_path)
    conn.row_factory = sqlite3.Row
    if foreign_keys:
        conn.execute("PRAGMA foreign_keys = ON")
    return conn


def to_iso(value) -> Optional[str]:
    """Convert a date/time (or None) to an ISO string for storage; None passes through."""
    return str(value) if value is not None else None
```

### Line-by-Line Breakdown

#### `DEFAULT_DB`
```python
DEFAULT_DB = Path(__file__).parent.parent / "finance.db"
```

**What:** Resolves to `project_root/finance.db`.

**Why?**
- `__file__` = `/path/to/db/_common.py`
- `.parent` = `/path/to/db/`
- `.parent.parent` = `/path/to/` (project root)
- `.parent.parent / "finance.db"` = `/path/to/finance.db`

**Benefit:** Anywhere in the codebase can import and use `DEFAULT_DB`:
```python
from db._common import DEFAULT_DB
conn = sqlite3.connect(DEFAULT_DB)  # Works from any package
```

No hardcoded paths, no `../../../finance.db` strewn across the code.

#### `get_connection()`
```python
def get_connection(db_path: Path = DEFAULT_DB, *, foreign_keys: bool = True) -> sqlite3.Connection:
    conn = sqlite3.connect(db_path)
    conn.row_factory = sqlite3.Row
    if foreign_keys:
        conn.execute("PRAGMA foreign_keys = ON")
    return conn
```

**What:** Opens a SQLite connection with two custom settings.

**Setting 1: `row_factory = sqlite3.Row`**
```python
conn.row_factory = sqlite3.Row
```

By default, `sqlite3.fetchone()` returns a **tuple**: `(1, 'hdfc', 'credit_card', ...)`  
With `Row`, it returns a dict-like object: `{'id': 1, 'bank': 'hdfc', ...}`

**Impact:**
```python
# Without row_factory:
row = cursor.fetchone()
bank = row[1]  # ❌ Magic indices

# With sqlite3.Row:
row = cursor.fetchone()
bank = row['bank']  # ✅ Named access
```

This is **crucial for queries** — readable SQL results.

**Setting 2: `PRAGMA foreign_keys = ON`**
```python
if foreign_keys:
    conn.execute("PRAGMA foreign_keys = ON")
```

SQLite **disables foreign key constraints by default** (weird but true, for backward compatibility).  
Without this, you can insert a transaction with a non-existent `statement_id`:
```python
INSERT INTO transactions (statement_id, ...) VALUES (999, ...)  # ID 999 doesn't exist — OK without pragma
```

With `PRAGMA foreign_keys = ON`, that insert fails:
```
IntegrityError: FOREIGN KEY constraint failed
```

**Why pass `foreign_keys=False` for reads?**
```python
conn = get_connection(db_path, foreign_keys=False)  # from queries.py
```

Reading doesn't modify data, so enforcement is unnecessary. It's a micro-optimization (no-op in practice, but cleaner intent).

#### `to_iso()`
```python
def to_iso(value) -> Optional[str]:
    return str(value) if value is not None else None
```

**What:** Converts Python date/time objects to ISO string format.

**Why?** SQLite doesn't have native date/time types. You must store them as:
- `TEXT` (ISO string, recommended)
- `INTEGER` (Unix timestamp)
- `REAL` (Julian day number)

The app uses TEXT/ISO for readability:
```python
from datetime import date
d = date(2026, 5, 15)
to_iso(d)  # '2026-05-15' (stored in DB)
```

**Why check for `None`?**
```python
to_iso(None)  # None (don't convert; use NULL in DB)
```

If a statement doesn't have a `billing_period_start`, we store `NULL`, not an empty string.

---

## `db/store.py` — SQLite Persistence

### Purpose

Write-only layer for SQLite. Defines schema and insert operations.

### Full Code Walkthrough

#### `init_db()` — Create Tables

```python
def init_db(db_path: Path = DEFAULT_DB) -> None:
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
```

**What:** Creates tables if they don't exist. Idempotent (safe to run repeatedly).

**Schema Decisions:**

| Feature | Design | Why |
|---------|--------|-----|
| `source_file UNIQUE` | Dedup key | Importing the same PDF twice is a no-op |
| `statement_id` foreign key | References `statement_summaries(id)` | Cascades if a statement is deleted |
| `date TEXT` (not actual DATE type) | Stored as ISO string | Compatible with time comparisons in queries |
| `emi_eligible INTEGER` (not BOOLEAN) | SQLite has no boolean; use 0/1 | Easier to sum in queries |
| Indexes on `date`, `bank`, `type` | Speeds up common queries | `monthly_spend()` uses date filters; most queries filter by bank/type |
| `imported_at DEFAULT (datetime(...))` | Auto-timestamped | Tracks when the row was imported |

**Why `CREATE TABLE IF NOT EXISTS`?**
- First run: creates tables (✅)
- Second run: skips table creation; won't error (✅)
- **But:** Won't ALTER an existing table to add new columns — manual migration needed if schema changes

#### `insert_statement()` — Save Statement Summary

```python
def insert_statement(
    summary: StatementSummary,
    source_file: str,
    db_path: Path = DEFAULT_DB,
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
            to_iso(summary.billing_period_start), to_iso(summary.billing_period_end),
            to_iso(summary.statement_date),       to_iso(summary.payment_due_date),
            summary.total_amount_due,          summary.minimum_amount_due,
            summary.credit_limit,              summary.previous_statement_dues,
            summary.payments_credits_received, summary.finance_charges,
            summary.total_cashback,            summary.reward_points,
        ))
        conn.commit()
        return cur.lastrowid if cur.rowcount else None
    finally:
        conn.close()
```

**Flow:**
1. Get a connection
2. `INSERT OR IGNORE` — if `source_file` already exists, the INSERT is ignored (no error)
3. Check `cur.rowcount` — was 1 row inserted? If yes, return the new ID. If no (because of duplicate), return `None`
4. Always close the connection (try/finally)

**Key: `INSERT OR IGNORE`**
```sql
INSERT OR IGNORE INTO statement_summaries (...) VALUES (...)
```

Normally, a duplicate `source_file` would throw `UNIQUE constraint failed`. This clause silently skips it instead. Combined with `rowcount`, the caller knows whether the row was new.

**Why optional return type?**
```python
def insert_statement(...) -> Optional[int]:
    ...
    return cur.lastrowid if cur.rowcount else None
```

- New statement: returns `id` (e.g., `42`) → use as foreign key in `insert_transactions`
- Duplicate: returns `None` → skip inserting transactions (they're already there)

#### `insert_transactions()` — Bulk Insert

```python
def insert_transactions(
    transactions: list[Transaction],
    statement_id: Optional[int],
    db_path: Path = DEFAULT_DB,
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
```

**Flow:**
1. Build a list of tuples (one per transaction)
2. Use `executemany()` for bulk insert (much faster than N individual inserts)
3. Return the count inserted

**Type Conversions:**
```python
str(t.date)              # date → '2026-05-15'
str(t.time)              # time → '14:32:00'
int(t.emi_eligible)      # bool → 0 or 1
```

**Edge Case: `statement_id` can be `None`**
```python
insert_transactions(txns, statement_id=None)
```

If importing the same statement twice, `insert_statement` returns `None` for the duplicate. You still call `insert_transactions`, but with `statement_id=None`. The `transactions.statement_id` column is nullable, so this is OK — transactions exist but aren't linked to a statement (not recommended, but handled gracefully).

#### `already_imported()` — Dedup Check

```python
def already_imported(source_file: str, db_path: Path = DEFAULT_DB) -> bool:
    """Return True if this source_file is already in the DB."""
    conn = get_connection(db_path)
    try:
        row = conn.execute(
            "SELECT 1 FROM statement_summaries WHERE source_file = ?", (source_file,)
        ).fetchone()
        return row is not None
    finally:
        conn.close()
```

**What:** Check if a file has been imported before.

**Why?** Prevents duplicate imports. Called before `insert_statement`:
```python
# In cli.py:
if backend.already_imported(source_file):
    print(f"{source_file} already imported, skipping")
else:
    # Insert the statement and transactions
```

**Parameterized query:**
```python
"SELECT 1 FROM ... WHERE source_file = ?", (source_file,)
```

The `?` is a placeholder; `source_file` is passed separately. This prevents SQL injection:
```python
# ❌ Vulnerable:
query = f"SELECT 1 FROM ... WHERE source_file = '{source_file}'"  # user can inject SQL

# ✅ Safe:
query = "SELECT 1 FROM ... WHERE source_file = ?"
cursor.execute(query, (source_file,))  # parameterized
```

---

## `db/supabase_store.py` — Supabase Persistence

This mirrors `store.py` but uses the Supabase REST API instead of SQLite. More complex because it handles RLS and multi-user scenarios.

### Full Code Walkthrough

#### `_client()` — Cached Supabase Client

```python
@lru_cache(maxsize=1)
def _client() -> Client:
    """
    Build (and cache) a Supabase client using the service role key.

    Cached so a single import run reuses one client instead of rebuilding
    it on every call. The service_role key bypasses RLS — it must only ever
    be used here, server-side, never shipped to the Flutter app.
    """
    url = os.environ.get("SUPABASE_URL")
    key = os.environ.get("SUPABASE_SERVICE_KEY")
    if not url or not key:
        raise EnvironmentError(
            "SUPABASE_URL and SUPABASE_SERVICE_KEY must be set in your .env file."
        )
    return create_client(url, key)
```

**Why cache?**
```python
@lru_cache(maxsize=1)
```

Importing 500 transactions calls this 500+ times. Without caching, we'd rebuild the client each time (wasting resources). With caching:
- First call: creates client, stores it
- Subsequent calls: return cached client
- At end of session: old client is discarded

**Service role key security:**
```python
key = os.environ.get("SUPABASE_SERVICE_KEY")
```

This key **bypasses RLS** (Row Level Security). It's stored in `.env` (gitignored) and never appears in:
- Source code
- Frontend app (`supabase_config.dart` uses the publishable key instead)
- Logs

#### `_user_id()` — Get Current User

```python
def _user_id() -> str:
    uid = os.environ.get("SUPABASE_USER_ID")
    if not uid:
        raise EnvironmentError(
            "SUPABASE_USER_ID must be set in your .env file. "
            "Find it in Supabase Dashboard → Authentication → Users."
        )
    return uid
```

**What:** Gets the user UUID from env vars.

**Why separate?** Every Supabase row has `user_id` (for RLS). On the CLI, we import on behalf of a specific user. That user is configured in `.env`:
```env
SUPABASE_USER_ID=550e8400-e29b-41d4-a716-446655440000
```

#### `already_imported()` — Scoped to User

```python
def already_imported(source_file: str) -> bool:
    """
    Return True if this source_file is already imported for THIS user.

    Scoped to user_id to match the per-user uniqueness in migration 002
    (UNIQUE(user_id, source_file)). The service_role key bypasses RLS, so
    without this filter the check would span every user's rows.
    """
    result = (
        _client()
        .table("statement_summaries")
        .select("id")
        .eq("user_id", _user_id())
        .eq("source_file", source_file)
        .execute()
    )
    return len(result.data) > 0
```

**Flow:**
1. Connect to `statement_summaries` table
2. Select only `id` (lightweight)
3. Filter where `user_id` = current user
4. Filter where `source_file` = filename
5. Execute
6. Check if any rows returned

**Why scoped to user_id?** The `source_file` path is unique only **per user**. If two users both import `/Users/alice/Downloads/hdfc_statement.pdf`, the filenames are the same but refer to different statements. The constraint is `UNIQUE(user_id, source_file)`, so we must check both.

#### `_upsert_account()` — Create or Update Account

```python
def _upsert_account(client: Client, summary: StatementSummary, user_id: str) -> Optional[str]:
    """
    Upsert a row in the accounts table for this bank/account_type.

    On first import: creates the account record.
    On subsequent imports: updates credit_limit and last_statement_date in place.
    Conflict key: (user_id, bank, account_type) — unique index in Supabase.

    Returns:
        The account UUID (new or existing).
    """
    data: dict = {
        "user_id":             user_id,
        "bank":                summary.bank,
        "account_type":        summary.account_type,
        "last_statement_date": to_iso(summary.billing_period_end),
    }

    if summary.account_type == "credit_card":
        if summary.credit_limit is not None:
            data["credit_limit"] = summary.credit_limit
        if summary.payment_due_date is not None:
            data["due_date_day"] = summary.payment_due_date.day

    result = (
        client.table("accounts")
        .upsert(data, on_conflict="user_id,bank,account_type")
        .execute()
    )
    return result.data[0]["id"] if result.data else None
```

**What:** Create (or refresh) an account record when a statement is imported.

**Upsert logic:**
- **First import of HDFC credit card** → Creates `accounts` row with (user_id, 'hdfc', 'credit_card')
- **Second import of same card** → Updates `credit_limit` and `last_statement_date` in place

**Why?** The app displays accounts on the "Accounts" tab. It needs to know:
- Which accounts the user has (bank, type, nickname)
- Latest credit limit, due date, balance
- When the last statement was imported

**CC-specific fields:**
```python
if summary.account_type == "credit_card":
    if summary.credit_limit is not None:
        data["credit_limit"] = summary.credit_limit
    if summary.payment_due_date is not None:
        data["due_date_day"] = summary.payment_due_date.day
```

Credit cards have `credit_limit` and `due_date_day` (e.g., 15 = 15th of month). Savings accounts don't.

#### `insert_statement()` — Save with Account Link

```python
def insert_statement(
    summary: StatementSummary,
    source_file: str,
) -> Optional[str]:
    """
    Upsert the account record, then insert a statement summary row.

    Returns:
        The new statement UUID if inserted, None if source_file already exists.
    """
    user_id = _user_id()
    client  = _client()

    # 1. Ensure the account exists (creates or refreshes it)
    account_id = _upsert_account(client, summary, user_id)

    data = {
        "user_id":                   user_id,
        "bank":                      summary.bank,
        "account_type":              summary.account_type,
        "billing_period_start":      to_iso(summary.billing_period_start),
        "billing_period_end":        to_iso(summary.billing_period_end),
        "statement_date":            to_iso(summary.statement_date),
        "payment_due_date":          to_iso(summary.payment_due_date),
        "total_amount_due":          summary.total_amount_due,
        "minimum_amount_due":        summary.minimum_amount_due,
        "credit_limit":              summary.credit_limit,
        "available_credit":          summary.available_credit,
        "previous_statement_dues":   summary.previous_statement_dues,
        "payments_credits_received": summary.payments_credits_received,
        "finance_charges":           summary.finance_charges,
        "total_cashback":            summary.total_cashback,
        "reward_points":             summary.reward_points,
        "closing_balance":           summary.closing_balance,
        "source_file":               source_file,
        "account_id":                account_id,  # 2. Link statement → account
    }

    try:
        result = client.table("statement_summaries").insert(data).execute()
        return result.data[0]["id"] if result.data else None
    except Exception as e:
        # Backstop for a race: already_imported() is checked first in cli.py,
        # but if a duplicate slips through, the UNIQUE(user_id, source_file)
        # constraint (migration 002) rejects it. Treat that as "already
        # imported" (return None); re-raise anything else.
        if "duplicate" in str(e).lower() or "unique" in str(e).lower():
            return None
        raise
```

**Flow:**
1. Upsert the account (create if new, update if exists)
2. Build the statement data dict
3. Insert into `statement_summaries`
4. Handle duplicate gracefully

**Difference from SQLite:**
- SQLite uses `INSERT OR IGNORE` (built in)
- Supabase catches the exception and checks the error message

---

## `db/queries.py` — SQLite Read Layer

Read-only queries for the CLI (`query.py`). **Not used by the Flutter app** — the app queries Supabase directly (with RLS).

### Key Queries

#### `monthly_spend(year, month, bank=None)`

```python
def monthly_spend(
    year: int,
    month: int,
    bank: Optional[str] = None,
    db_path: Path = DEFAULT_DB,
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
```

**What:** Spending summary for a month.

**Example output:**
```python
[
    {'bank': 'hdfc', 'account_type': 'credit_card', 'type': 'credit', 'txn_count': 5, 'total': 500.0},
    {'bank': 'hdfc', 'account_type': 'credit_card', 'type': 'debit', 'txn_count': 23, 'total': 12450.50},
    {'bank': 'sbi', 'account_type': 'savings', 'type': 'credit', 'txn_count': 1, 'total': 150000.0},
]
```

#### `spend_by_channel(start_date=None, end_date=None)`

```python
def spend_by_channel(
    start_date: Optional[str] = None,
    end_date:   Optional[str] = None,
    db_path: Path = DEFAULT_DB,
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
```

**Example output:**
```python
[
    {'channel': 'card', 'txn_count': 145, 'total': 87654.50},
    {'channel': 'upi', 'txn_count': 23, 'total': 5420.00},
    {'channel': 'net_banking', 'txn_count': 3, 'total': 2000.00},
]
```

#### `recent_transactions(limit=20, bank=None)`

```python
def recent_transactions(
    limit: int = 20,
    bank:  Optional[str] = None,
    db_path: Path = DEFAULT_DB,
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
```

---

## Design Patterns

### 1. **Parameterized Queries**
Always use `?` placeholders and pass values separately:
```python
# ❌ Vulnerable:
cursor.execute(f"SELECT * FROM transactions WHERE bank = '{bank}'")

# ✅ Safe:
cursor.execute("SELECT * FROM transactions WHERE bank = ?", (bank,))
```

### 2. **Try/Finally for Cleanup**
Every connection is closed, even if an exception occurs:
```python
try:
    # Use connection
finally:
    conn.close()
```

### 3. **Return Dicts, Not Objects**
All read queries return `list[dict]`:
```python
return [dict(r) for r in rows]  # sqlite3.Row → dict
```

Makes data serializable (JSON export) and loosely coupled.

### 4. **Idempotent Writes**
- `init_db()` creates tables only if missing (safe to run repeatedly)
- `already_imported()` checks before insert (no duplicates)
- Supabase `upsert()` replaces on conflict (idempotent)

### 5. **Optional Foreign Keys**
`statement_id` is nullable:
```python
statement_id INTEGER REFERENCES statement_summaries(id)
```

If a duplicate import is caught early, transactions can still be inserted with `statement_id=None`. Not ideal, but safe.

---

## Migration & Schema Changes

### How to Add a Field

1. **Add to the model** (`models/transaction.py` or `models/statement_summary.py`)
2. **Update SQLite** (`db/store.py:init_db()`):
   ```sql
   ALTER TABLE transactions ADD COLUMN merchant TEXT;
   ```
   (Or delete `finance.db` and re-init if in dev)
3. **Update parser** (set the new field)
4. **Update Supabase** (migration SQL + `schema.sql`)
5. **Update both store files** (map the field in insert code)

**Key:** Changes must be made in **at least 4 places** or data silently won't persist.

---

## Summary

| File | Role | Backend |
|------|------|---------|
| `_common.py` | Shared: constants, helpers | Both |
| `store.py` | SQLite writes + schema | SQLite |
| `queries.py` | SQLite reads | SQLite |
| `supabase_store.py` | Supabase writes + account upsert | Supabase |

**One interface:** All backends implement `already_imported`, `insert_statement`, `insert_transactions`.  
**One data flow:** Parsers → models → (this layer) → DB.  
**Zero business logic:** This layer is pure I/O — parsing and aggregation happen elsewhere.
