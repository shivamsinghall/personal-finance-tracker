# Audit 01 — Data Layer

**Date:** 2026-06-29
**Scope:** `db/` (`store.py`, `queries.py`, `supabase_store.py`, `_common.py`), `models/`, `schema.sql`, `migrations/`
**Module reference doc:** [`db/DATA_LAYER.md`](../db/DATA_LAYER.md)

---

## What the module is and why it exists

The boundary between *parsed statement data* (Python objects from `models/`) and
*storage*. It does no parsing and no business logic — only persistence and reads.
Parsers produce a `StatementSummary` + `[Transaction]`; `cli.py` hands those to one
of two backends:

- **SQLite** (`finance.db`) — local/dev, feeds the `query.py` CLI.
- **Supabase** (Postgres) — what the Flutter app actually reads.

Both backends expose the same three function names (`already_imported`,
`insert_statement`, `insert_transactions`) so `cli.py` swaps between them with one `if`.

---

## Issues found and why they matter

| # | Severity | Issue | Why it matters |
|---|----------|-------|----------------|
| 1 | **Critical** | `_upsert_account` uses `on_conflict="user_id,bank,account_type"` but no UNIQUE constraint on those columns existed in any SQL file | Postgres rejects an `ON CONFLICT` target with no matching constraint → **every Supabase import threw** on the first account upsert |
| 2 | High | `source_file UNIQUE` was global, not per-user | One user's import could block another user's identically-pathed file |
| 3 | Medium | No input validation on models | A parser emitting a bad `type`/`account_type` wrote junk straight to the DB |
| 4 | Medium | DB path, connection factory, and `_d()` date helper duplicated across 3 files | Drift risk; cryptic naming (`_d`) |
| 5 | Low | Supabase client rebuilt on every call; `already_imported` not user-scoped | Inefficiency; service key spanned all users' rows |

---

## What changed

- **`migrations/002_unique_constraints.sql` (new)** — adds the missing `accounts`
  UNIQUE constraint (fixes #1) and replaces global `source_file` uniqueness with
  `UNIQUE(user_id, source_file)` (fixes #2).
- **`db/_common.py` (new)** — centralizes `DEFAULT_DB`, `get_connection`, `to_iso`;
  removes the triplicated helpers and the cryptic `_d` (fixes #4).
- **Model validation** — `Transaction` and `StatementSummary` now validate `type`,
  `account_type`, and non-negative `amount` in `__post_init__` (fixes #3).
- **`supabase_store`** — `already_imported` scoped to `user_id`; `_client()` cached
  via `lru_cache` (fixes #5).
- Comments added throughout explaining *why*, not *what*.

---

## Before / after

| | Before | After |
|--|--------|-------|
| Supabase import | Always throws (no conflict target) | Works once migration 002 is run |
| Connection / date helpers | 3 copies | 1 (`db/_common.py`) |
| Invalid model input | Written to DB | Rejected at construction |
| Supabase client | Rebuilt per call | Cached |
| Dedup scope (Supabase) | Global | Per user |

---

## Security verified

- No secrets in code — env vars only (`SUPABASE_URL`, `SUPABASE_SERVICE_KEY`, `SUPABASE_USER_ID`).
- Service-role key isolated to `supabase_store._client()`; never reachable by the app.
- RLS policies present (`auth.uid() = user_id`) on `transactions`, `statement_summaries`, `accounts`.
- Per-user ownership enforced on reads and dedup.
- Parameterized SQL — no injection surface.
- No sensitive logging; only `last_four` ever stored, never full card numbers.

---

## Verification performed

- `py_compile` on all changed files — clean.
- Full SQLite round-trip: insert statement + transactions, dedup returns `None`,
  reads return expected rows, validation rejects bad `type`/`account_type`/negative `amount`.

---

## Technical debt remaining (deliberate)

- SQLite lacks `available_credit` and the `accounts` concept — acceptable for a local
  dev DB; documented in the drift table in `db/DATA_LAYER.md`.
- Cashback column name split: `cashback_pct` (Supabase) vs `cashback_percentage`
  (SQLite/model). Renaming touches both sides — not worth the risk this pass.
- `schema.sql` has savings summary fields (`opening_balance`, etc.) the
  `StatementSummary` model doesn't populate yet.

---

## Action required from you

Migrations are SQL files — run them in the Supabase SQL Editor, in order:
`migrations/001_accounts_and_txn_enrichment.sql` then `migrations/002_unique_constraints.sql`.
The Supabase import path stays broken until 002 is applied.
