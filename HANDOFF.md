# Audit Handoff — resume here

Paste this file (or just its path) into a new session to continue the code audit.

---

## What this is

A multi-module audit + refactor of the **Sage** project (Python CLI + Flutter +
Supabase). Read `CLAUDE.md` first, then the per-module reference docs and the
audit records in `audits/`. The workflow per module is: **Audit → Explain →
Refactor (safe fixes, flag risky ones) → Docs (module reference doc + audit
record + CLAUDE.md pointer) → Verify.**

Module order: 1) data layer ✅ 2) parsers ✅ 3) Flutter ✅ 4) Supabase + security ✅.

**ALL FOUR MODULES COMPLETE (2026-06-30).** What remains is your action items (run
migrations; verify SBI indices) and optional Flutter polish — see the bottom.

---

## Done

### Module 1 — data layer ✅ (complete)
- Fixed a **critical** Supabase bug: `_upsert_account` used
  `on_conflict="user_id,bank,account_type"` with no matching UNIQUE constraint →
  every Supabase import would throw. Added **`migrations/002_unique_constraints.sql`**
  (also makes `source_file` dedup per-user).
- Added **`db/_common.py`** (shared `DEFAULT_DB`, `get_connection`, `to_iso`) and
  refactored `store.py` / `queries.py` / `supabase_store.py` to use it (removed
  duplication + cryptic `_d`).
- Added model validation (`__post_init__`) in `models/` for `type`,
  `account_type`, non-negative `amount`.
- `already_imported` (Supabase) scoped to `user_id`; client cached.
- Docs: **`db/DATA_LAYER.md`**, **`audits/01_data_layer.md`**. CLAUDE.md updated.
- Verified: compile + full SQLite round-trip + validation tests pass.

### Module 2 — parsers ✅ (complete)
- Fixed IDFC savings off-by-one in the statement-period scan.
- Standardized IDFC "not shown" fields to `None` (were `0.0`).
- Wired HDFC `available_credit` through (was extracted then discarded).
- **Flagged, not fixed (needs a real statement):** `sbi/summary.py` maps both
  `previous_statement_dues` and `finance_charges` to `amounts[8]` — only correct
  for fully-paid statements. In-code comment + `audits/02_parsers.md`.
- Docs: **`parsers/PARSERS.md`**, **`audits/02_parsers.md`**. CLAUDE.md updated.
- Verified: compile + registry resolution + util classifier spot-checks pass.

### Module 3 — Flutter ✅ (complete)
- Refactor: color tokens (`SageColors.warning*`, `darkPrimaryContainer`,
  `introAccent1/2/3`); real error state on the home screen (`_ErrorView` + Retry +
  `debugPrint`); swept all 29 `withOpacity` → `withValues(alpha:)`; fixed brace-less
  ifs + the stale auth comment.
- Docs: **`sage/lib/APP.md`**, **`audits/03_flutter.md`**. CLAUDE.md updated (home
  screen marked Live, not mock).
- Verified by grep (0 hardcoded hex outside theme, 0 withOpacity). `flutter analyze`
  NOT run (not in sandbox) — run locally.
- Flagged (not fixed): bundle Google Fonts; `fmtAmount()` negative sign; share
  `_PageColors.of()`; build out placeholder tab screens.

### Module 4 — Supabase + security ✅ (complete)
- Clean bill of health: RLS enabled with `auth.uid() = user_id` on all 3 tables,
  no committed secrets (all gitignored + untracked), service/publishable split OK,
  `user_id NOT NULL` + `ON DELETE CASCADE`, only `last_four` stored.
- Added **`migrations/003_check_constraints.sql`** (optional, `NOT VALID`) —
  server-side `account_type` CHECKs as defense in depth.
- Docs: **`SECURITY.md`**, **`audits/04_security.md`**. CLAUDE.md updated.
- Pre-launch: re-enable email confirmation; revisit CLI `SUPABASE_USER_ID` for multi-user.

---

## Open actions for YOU (the user)
1. Run `migrations/001_accounts_and_txn_enrichment.sql` then
   `migrations/002_unique_constraints.sql` → `migrations/003_check_constraints.sql`
   (003 optional) in the Supabase SQL Editor. **Supabase imports fail until 002 is applied.**
2. Verify the SBI summary `amounts[8]` indices against an SBI statement that has a
   non-zero previous balance / finance charge, then fix the two indices.
3. Run `flutter analyze` locally (couldn't run in the audit sandbox).
4. Re-enable Supabase email confirmation before launch (see `SECURITY.md` checklist).

---

## Optional polish remaining (all four audits complete)
- Bundle Google Fonts as assets; fix `fmtAmount()` negative-sign grouping; share
  `_PageColors.of()` across screens (see `audits/03_flutter.md`).
- Build out the placeholder tab screens (Accounts, Transactions, Insights) and wire
  social auth / forgot-password.

All audited modules have a reference doc + an `audits/NN_*.md` record. To extend the
audit to a new area, follow the same workflow (Audit → Explain → Refactor → Docs → Verify).
