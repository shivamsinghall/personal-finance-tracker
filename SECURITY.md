# Security & Privacy — Sage

How secrets, access control, and personal financial data are handled across the
three subsystems (Python CLI, Supabase, Flutter app). Read this before changing
anything touching auth, keys, RLS, or stored personal data.

---

## Trust model in one picture

```
                      ┌─────────────────────────────┐
   service_role key   │          SUPABASE           │   publishable key
   (bypasses RLS)     │   Postgres + Row-Level Sec.  │   (RLS-gated)
        │             └─────────────────────────────┘             │
        ▼                          ▲                              ▼
  Python CLI  ──writes (any user, ─┘        reads (own rows only)──  Flutter app
  (.env, server-side)               via auth.uid() = user_id        (ships to device)
```

- The **CLI** is trusted, server-side, and uses the **service_role** key — it
  bypasses RLS and writes data for the user in `SUPABASE_USER_ID`.
- The **app** is untrusted (runs on a device) and uses the **publishable** key —
  every query is gated by RLS to the signed-in user. It additionally filters
  `.eq('user_id', uid)` as defense in depth.

---

## Keys & secrets

| Secret | Where it lives | Committed? | Notes |
|--------|----------------|------------|-------|
| `SUPABASE_SERVICE_KEY` (service_role) | `.env` (CLI only) | **No** — gitignored | Bypasses RLS. Only read in `db/supabase_store._client()`. Never in Flutter. |
| `SUPABASE_URL`, `SUPABASE_USER_ID` | `.env` | No — gitignored | Loaded via `python-dotenv` in `cli.py`. |
| Publishable key + URL | `sage/lib/supabase_config.dart` | **No** — gitignored | Safe to ship in a client; protection comes from RLS. |
| Bank statement passwords | `passwords.py` | No — gitignored | `(bank, account_type) → password`. Never logged. |
| Local SQLite DB | `finance.db` | No — gitignored | Local dev data. |

Verified (2026-06-30): all of the above are gitignored **and** untracked, and no
service-role key / JWT literal exists anywhere in tracked files. `.env.example`
ships as a safe template (placeholder values only).

**Rule:** the service_role key must only ever be used server-side, in
`db/supabase_store.py`. If you ever need a privileged operation in the app, do it
through an Edge Function, never by shipping the service key.

---

## Row-Level Security (the real access control)

RLS is **enabled** on every user-data table, each with a single `FOR ALL` policy:

| Table | RLS | Policy |
|-------|-----|--------|
| `transactions` | ✅ `schema.sql` | `auth.uid() = user_id` (USING + WITH CHECK) |
| `statement_summaries` | ✅ `schema.sql` | `auth.uid() = user_id` (USING + WITH CHECK) |
| `accounts` | ✅ `migrations/001` | `auth.uid() = user_id` (USING + WITH CHECK) |

- `USING` controls which rows can be read/updated/deleted; `WITH CHECK` controls
  what can be inserted/updated — both pinned to the caller's own `user_id`.
- Policies default to `TO public`, so they also cover the `anon` role: an
  unauthenticated request has `auth.uid() = NULL`, which matches no rows → no access.
- Every table has `user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE
  CASCADE` — no orphan/unowned rows, and deleting a user erases their data
  (supports right-to-erasure).

---

## Data minimization / privacy

- **No full card numbers** are ever stored — `accounts.last_four` holds only the
  last 4 digits.
- **No sensitive logging.** Parsers never log statement contents or passwords; the
  app logs only a generic error object on query failure (`debugPrint`). The CLI
  prints parsed data to stdout by design (local, interactive).
- Statement files (`*.pdf`, `*.xlsx`, …) are gitignored.
- The app masks savings balances by default (tap to reveal).

---

## Input validation (defense in depth, layered)

1. **Python models** (`models/__post_init__`) reject bad `type` / `account_type` /
   negative `amount` before anything reaches the DB.
2. **Database** — `transactions.type` has `CHECK (type IN ('debit','credit'))`.
   `migrations/003_check_constraints.sql` (optional) adds `account_type` CHECKs to
   all three tables so the DB doesn't depend on the writer being correct.
3. **SQL** — all reads are parameterized (`?` / Supabase query builder); no string
   interpolation of user input.

---

## Pre-launch checklist (currently dev settings)

- [ ] **Re-enable email confirmation** in the Supabase dashboard (disabled for dev;
      requires `app_links` deep-link setup).
- [ ] Run `migrations/001` → `002` (required) → `003` (optional hardening).
- [ ] Rotate any keys that were used during development if the project goes public.
- [ ] Consider enforcing the migration-003 CHECKs with `VALIDATE CONSTRAINT`.
- [ ] Revisit the CLI's `SUPABASE_USER_ID` model before supporting multiple users
      (a single env var is fine for one user; multi-user import needs per-file ownership).

---

## Related

- `db/DATA_LAYER.md` — schema, the service vs publishable split, schema-drift table.
- `sage/lib/APP.md` — how the app authenticates and reads under RLS.
- `audits/04_security.md` — the audit record behind this document.
