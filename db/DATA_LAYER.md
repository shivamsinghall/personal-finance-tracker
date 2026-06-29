# Data Layer

The storage and read layer for Sage. Everything in `db/` plus the two dataclasses
in `models/`. This is the boundary between *parsed statement data* (Python objects)
and *persistent storage* (SQLite locally, Supabase in the cloud).

> Read this before changing anything here. The same data is written two ways
> (SQLite + Supabase) and described by three SQL definitions that can drift.

---

## Purpose & role in the system

Parsers turn a bank statement file into two Python objects — a `StatementSummary`
and a list of `Transaction`. The data layer's only job is to **persist those
objects** and **read them back**. It contains no parsing and no business logic.

```
PDF/Excel ──parsers──▶ StatementSummary + [Transaction]  ──data layer──▶ SQLite / Supabase
                          (models/)                                            ▲
                                                                               │
query.py ──db/queries.py (reads SQLite)──────────────────────────────────────┘
Flutter app ──reads Supabase directly (not through this layer)
```

Two backends, chosen by `cli.py --backend`:

- **SQLite** (`finance.db`, default) — local, single-user, for development and
  the `query.py` CLI. No `accounts` table, no `user_id`, no RLS.
- **Supabase** (Postgres) — the real backend the Flutter app reads. Has `user_id`
  on every row, RLS policies, and an `accounts` table.

The two are deliberately **not** identical — see *Schema drift* below.

---

## Files

| File | Responsibility |
|------|----------------|
| `models/transaction.py` | `Transaction` dataclass + value validation |
| `models/statement_summary.py` | `StatementSummary` dataclass + value validation |
| `db/_common.py` | Shared SQLite helpers: `DEFAULT_DB`, `get_connection`, `to_iso` |
| `db/store.py` | **SQLite writes**: `init_db`, `insert_statement`, `insert_transactions`, `already_imported` |
| `db/queries.py` | **SQLite reads**: `monthly_spend`, `spend_by_channel`, `spend_by_bank`, `recent_transactions`, `imported_statements` |
| `db/supabase_store.py` | **Supabase writes**: same interface as `store.py` + `accounts` upsert |
| `schema.sql` | Supabase base schema (run once in the dashboard) |
| `migrations/001_*.sql` | Adds `accounts` table + transaction enrichment columns |
| `migrations/002_*.sql` | Adds the UNIQUE constraints the import pipeline relies on |

`store.py` and `supabase_store.py` expose the **same three function names**
(`already_imported`, `insert_statement`, `insert_transactions`) so `cli.py` can
swap backends with one `if`.

---

## How to use it

**Write (via `cli.py`, the normal path):**
```bash
python cli.py --file hdfc_creditcard_20260531.pdf --save                    # → SQLite
python cli.py --file hdfc_creditcard_20260531.pdf --save --backend supabase # → Supabase
```

**Write (directly, e.g. from a test):**
```python
from db import store
store.init_db(db_path)                              # idempotent
sid = store.insert_statement(summary, source_file, db_path=db_path)  # None if dup
store.insert_transactions(txns, sid, db_path=db_path)
```

**Read:**
```python
from db import queries
queries.recent_transactions(limit=20, bank="hdfc")  # list[dict]
```

### Inputs / outputs
- **Input:** validated `StatementSummary` / `Transaction` objects from `models/`.
- **Output (writes):** the new row id (`int` for SQLite, `str` UUID for Supabase),
  or `None` when the `source_file` was already imported.
- **Output (reads):** always `list[dict]` — easy to print or serialise.

### Dependencies
- SQLite path: standard library only (`sqlite3`).
- Supabase path: `supabase` client + env vars (`python-dotenv` loads them in `cli.py`).
- Every function takes an optional `db_path` so tests point at a temp DB.

---

## Data flow, end to end

1. `cli.py` derives `(bank, account_type)` from the filename and runs the parser.
2. Parser returns `StatementSummary` + `[Transaction]`. **Validation runs here** —
   `__post_init__` rejects bad `type` / `account_type` / negative `amount`.
3. `cli.py` resolves `source_file = absolute path` (the dedup key).
4. `already_imported(source_file)` → if `True`, stop (no-op).
5. `insert_statement(summary, source_file)`:
   - SQLite: `INSERT OR IGNORE`, returns new id or `None`.
   - Supabase: `_upsert_account()` first (creates/refreshes the `accounts` row and
     returns its UUID), then inserts the statement with `account_id` linked.
6. `insert_transactions(txns, statement_id)` bulk-inserts (Supabase chunks at 500).

---

## Security & privacy

- **No secrets in code.** Supabase URL and keys come from env vars
  (`SUPABASE_URL`, `SUPABASE_SERVICE_KEY`, `SUPABASE_USER_ID`), loaded from a
  gitignored `.env`. The client raises a clear `EnvironmentError` if they're missing.
- **Service-role key is server-side only.** The CLI uses it to write without auth;
  it bypasses RLS. It must **never** appear in the Flutter app — the app uses the
  publishable key and goes through RLS. `_client()` is the only place it's read.
- **RLS** is enabled on `transactions`, `statement_summaries`, and `accounts`;
  policy is `auth.uid() = user_id` for all operations (`schema.sql`, migration 001).
- **Per-user ownership.** Every Supabase row carries `user_id`. `already_imported`
  is scoped to the current user so the service key can't leak another user's data.
- **Input validation** happens at the model boundary (`__post_init__`), so junk
  can't reach either backend. Supabase additionally has a DB-level
  `CHECK (type IN ('debit','credit'))`.
- **No sensitive logging.** Statement contents print to stdout by design (it's a
  local CLI); nothing is written to log files. Card numbers are never stored —
  only `last_four` exists in the `accounts` schema.
- **SQL injection:** read queries build `WHERE` from fixed internal fragments only;
  all user-supplied values are passed as bound `?` parameters. No interpolation of
  user input into SQL.

---

## Schema: three definitions, and where they drift

There is no single schema. Keep these in sync deliberately:

1. **SQLite** — inline in `store.py:init_db()`.
2. **Supabase base** — `schema.sql`.
3. **Supabase migrations** — `migrations/001`, `migrations/002`.

Known, intentional divergences (don't "fix" these blindly):

| Field / object | SQLite | Supabase | Note |
|----------------|--------|----------|------|
| `user_id`, RLS | absent | present | SQLite is single-user local |
| `accounts` table | absent | present | SQLite has no account concept |
| `available_credit` | **not stored** | stored | model has it; SQLite column missing |
| cashback column | `cashback_percentage` | `cashback_pct` | **name differs** — easy to trip on |
| savings summary fields | absent | `opening/closing_balance`, `total_debits/credits` in `schema.sql` | not in the `StatementSummary` model yet → never populated |
| txn enrichment (`merchant`, `tags`, …) | absent | added in migration 001 | written by the app, not by Python |

---

## Common mistakes when modifying

- **Adding a field to a `StatementSummary`/`Transaction`?** You must update *four*
  places or it silently won't persist: the dataclass, `store.py` (SQLite SQL +
  the value tuple), `supabase_store.py` (the dict), and the SQL schema/migration.
- **`cashback_pct` vs `cashback_percentage`** — the model and SQLite use
  `cashback_percentage`; Supabase uses `cashback_pct`. The mapping lives in
  `supabase_store.insert_transactions`. Don't rename one side only.
- **Changing the `accounts` conflict key** — `_upsert_account` uses
  `on_conflict="user_id,bank,account_type"`. That string must match a real UNIQUE
  constraint in Postgres (added in migration 002). Change one, change both, or the
  upsert throws *"no unique or exclusion constraint matching the ON CONFLICT
  specification."*
- **`source_file` must be the absolute path** (`Path(...).resolve()`). It's the
  dedup key. Passing a relative path breaks de-duplication.
- **Don't call the service key from anything the app can reach.** Keep all
  service-role usage inside `db/supabase_store.py`.
- **`init_db` only creates tables that don't exist.** It will not ALTER an existing
  `finance.db` to add a new column — delete the local DB or migrate by hand.

---

## Related modules

- `parsers/` — produces the objects this layer stores (audited next).
- `cli.py` — the write entry point; chooses the backend.
- `query.py` — the read entry point; wraps `db/queries.py`.
- `sage/` (Flutter) — reads Supabase directly via RLS; does **not** use this layer.
