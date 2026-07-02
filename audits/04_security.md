# Audit 04 — Supabase + Security

**Date:** 2026-06-30
**Scope:** `schema.sql`, `migrations/`, key/secret handling across Python + Flutter,
gitignore coverage, RLS policies, server-side validation.
**Reference doc:** [`SECURITY.md`](../SECURITY.md)

---

## Verdict

**Clean bill of health.** The one critical access-control bug (the missing
`accounts` unique constraint) was found and fixed in Module 1 (migration 002). No
secrets are committed, RLS is correctly enabled on every user-data table, and the
service/publishable key split is respected. Remaining items are hardening and
pre-launch hygiene, not holes.

---

## What was verified

### Secrets & key handling ✅
- `.env`, `passwords.py`, `sage/lib/supabase_config.dart`, `finance.db` are all
  **gitignored and untracked** (checked via `git check-ignore` + `git ls-files`).
- No `service_role` key, `sb_secret_…`, or JWT literal appears in any tracked file.
  The only matches are `.env.example` (placeholder template) and a descriptive
  comment in `schema.sql`.
- service_role key is read in exactly one place — `db/supabase_store._client()` —
  and never reaches the Flutter app. The app ships only the publishable key, which
  is safe in a client.

### Row-Level Security ✅
- RLS `ENABLE`d on `transactions`, `statement_summaries` (`schema.sql`) and
  `accounts` (`migrations/001`).
- Each has a `FOR ALL` policy `auth.uid() = user_id` with both `USING` and
  `WITH CHECK` — covers read, insert, update, delete.
- Policies are `TO public`, so `anon` is also gated (`auth.uid()` is NULL → no rows).
- `user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE` on all three
  tables — no unowned rows; user deletion cascades (right-to-erasure).

### Privacy ✅
- Only `last_four` stored, never full card numbers.
- No sensitive data logged (parsers, app, data layer). CLI stdout is by-design/local.

---

## Findings (hardening, not holes)

| # | Severity | Finding | Action |
|---|----------|---------|--------|
| 1 | Low | `account_type` (and `subtype`/`channel`) had no server-side CHECK — the DB trusted the writer. | **Addressed** — `migrations/003_check_constraints.sql` adds `account_type` CHECKs (NOT VALID, safe) to all three tables. Optional, ready to run. |
| 2 | Low (pre-launch) | Email confirmation is disabled in Supabase (dev convenience). | Re-enable before launch (needs `app_links` deep links). Tracked in SECURITY.md checklist. |
| 3 | Low (scaling) | The CLI writes under a single `SUPABASE_USER_ID` from `.env`. Fine for one user; a wrong value would mis-attribute data. | Revisit ownership model before multi-user import. |
| 4 | Info | `schema.sql` is not idempotent (`CREATE POLICY` without guards) — re-running errors. Migrations 001–003 ARE idempotent. | Acceptable: `schema.sql` is a one-time base. Noted. |
| 5 | Info | `subtype`/`channel` intentionally left unconstrained (values vary by bank and evolve). | Left as free-text by design; documented. |

---

## What changed

- Added **`migrations/003_check_constraints.sql`** (optional, additive,
  `NOT VALID` so it can't break existing rows) — server-side `account_type`
  validation as defense in depth, mirroring the Python model validation.
- Added **`SECURITY.md`** — the cross-cutting security reference (trust model, key
  table, RLS table, privacy, validation layers, pre-launch checklist).
- No application code changed — there was nothing to fix.

---

## Verification performed

- `git check-ignore` / `git ls-files` for all four secret files.
- `git grep` over the tracked tree for service-role / secret / JWT patterns.
- `grep` over `schema.sql` + migrations for `ENABLE ROW LEVEL SECURITY`,
  `CREATE POLICY`, `auth.uid()`, `NOT NULL` user_id, and `CHECK`.

---

## Open actions for you

1. Run migrations **001 → 002** (required for imports) and **003** (optional hardening).
2. Re-enable email confirmation before launch.
3. (Earlier modules) Verify the SBI summary `amounts[8]` indices on a non-fully-paid statement.
