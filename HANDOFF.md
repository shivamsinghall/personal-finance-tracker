# Audit Handoff — resume here

Paste this file (or just its path) into a new session to continue the code audit.

---

## What this is

A multi-module audit + refactor of the **Sage** project (Python CLI + Flutter +
Supabase). Read `CLAUDE.md` first, then the per-module reference docs and the
audit records in `audits/`. The workflow per module is: **Audit → Explain →
Refactor (safe fixes, flag risky ones) → Docs (module reference doc + audit
record + CLAUDE.md pointer) → Verify.**

Module order: 1) data layer ✅ 2) parsers ✅ 3) Flutter 🟡 (in progress) 4) Supabase + security ⬜.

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

### Module 3 — Flutter 🟡 (PARTIAL — refactor done, docs NOT yet written)
Audited all of `sage/lib/`. Code quality is high; `home_screen.dart` is already
fully wired to Supabase (CLAUDE.md was stale calling it "mock").

**Refactors applied (compile-clean):**
- `theme.dart`: added semantic color tokens — `warning`, `warningSurface/Border/Text`
  (+ dark variants), `darkPrimaryContainer`, `introAccent1/2/3` — to kill hardcoded
  `Color(0xFF…)` literals (project rule: never hardcode colors).
- `intro_screen.dart`: slide accents now use `SageColors.introAccent1/2/3`.
- `home_screen.dart`: `_progressColor` and `_BillAlertBanner` now use the new
  tokens; added a real **error state** (`_hasError` + `_ErrorView` with Retry +
  `debugPrint`) so a failed query no longer masquerades as "no data"; tightened a
  couple of brace-less `if`s.
- `theme.dart` dark `primaryContainer` + chip bg now reference `darkPrimaryContainer`.

**Module 3 — STILL TODO:**
1. **Docs not written yet:** create `sage/lib/APP.md` (reference doc) and
   `audits/03_flutter.md` (audit record), and update CLAUDE.md (mark home screen
   real; add APP.md pointer; note the items below).
2. **`withOpacity` → `withValues(alpha:)`** — 29 occurrences across `sage/lib`,
   deprecated on this SDK (Dart 3.12). All args are flat, so a safe sweep is:
   `find sage/lib -name '*.dart' -exec sed -i '' -E 's/\.withOpacity\(([^)]*)\)/.withValues(alpha: \1)/g' {} +`
   (the new `_ErrorView` already uses `withValues`.)
3. **Stale comment:** `auth_screen.dart` top comment says `_submit()` is a stub
   "TODO: replace with Supabase calls" — it already calls Supabase. Remove/fix it.
4. **Brace-less `if`s** in `auth_screen.dart` (lines ~463, ~484) — add braces
   (curly_braces lint).
5. **Flag (decide, don't necessarily fix):**
   - Google Fonts are **not bundled** (runtime fetch from fonts.google.com → needs
     network on first launch, possible FOUT). For a finance app, bundle Hanken
     Grotesk + Space Grotesk as assets in `pubspec.yaml`.
   - `fmtAmount()` in `home_screen.dart` mishandles the sign for negative values
     (groups the `-` as a digit). Net spend can be negative. Low priority.
   - Color-resolution boilerplate (`isDark ? darkX : X`) is repeated per screen;
     `home_screen` has a nice `_PageColors.of(isDark)` bundle that could be shared.
- Verify: `flutter analyze` could NOT be run (flutter not in the sandbox). Run it
  locally after the sweep.

---

## Not started

### Module 4 — Supabase + security ⬜
Schema (`schema.sql`, `migrations/`), RLS policies, and key handling across Python
+ Flutter. Confirm: RLS on every table, `auth.uid() = user_id` policies, service
key only server-side, publishable key safe in client (it is, in
`sage/lib/supabase_config.dart` which is gitignored). Cross-check the schema-drift
table in `db/DATA_LAYER.md`.

---

## Open actions for YOU (the user)
1. Run `migrations/001_accounts_and_txn_enrichment.sql` then
   `migrations/002_unique_constraints.sql` in the Supabase SQL Editor.
   **Supabase imports fail until 002 is applied.**
2. Verify the SBI summary `amounts[8]` indices against an SBI statement that has a
   non-zero previous balance / finance charge, then fix the two indices.

---

## Resume prompt (paste into a new session)

> Continue the Sage code audit from HANDOFF.md. Read CLAUDE.md, the per-module
> docs (db/DATA_LAYER.md, parsers/PARSERS.md), and audits/. Finish **Module 3
> (Flutter)**: do the withOpacity→withValues sweep, fix the stale auth comment +
> brace-less ifs, then write sage/lib/APP.md + audits/03_flutter.md and update
> CLAUDE.md. Then do **Module 4 (Supabase + security)**. Apply safe fixes directly;
> flag anything risky and ask. Keep using a task list and verify changes.
