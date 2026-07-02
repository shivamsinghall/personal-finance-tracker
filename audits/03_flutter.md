# Audit 03 — Flutter app (`sage/`)

**Date:** 2026-06-30
**Scope:** all of `sage/lib/` — `main.dart`, `theme.dart`, `supabase_config.dart`,
the four tab screens, and the four onboarding screens; plus `pubspec.yaml` /
`analysis_options.yaml`.
**Module reference doc:** [`sage/lib/APP.md`](../sage/lib/APP.md)

---

## What the module is and why it exists

The iOS-first mobile client. It authenticates a user and renders their finance data
(read from Supabase, written by the Python CLI). Clean architecture: a single
`Scaffold` in `AppShell`, a centralized design system (`SageColors` / `SageDimens` /
`SageLayout`), consistent navigation via `PageRouteBuilder`, and a well-built auth
screen with a thoughtful "dirty field" validation pattern.

Notably, `home_screen.dart` is **already fully wired to Supabase** (five parallel
queries, client-side aggregation, loading/empty states) — CLAUDE.md was stale in
calling it "mock". The other three tab screens are intentional placeholders.

---

## Issues found

| # | Severity | Location | Issue | Status |
|---|----------|----------|-------|--------|
| 1 | Medium | `home_screen._loadData` | A failed query was caught and rendered as `_EmptyView` ("no data yet") — a connection/permission error looked identical to an empty account, and nothing was logged. | **Fixed** — added `_hasError` + `_ErrorView` (with Retry) + `debugPrint`. |
| 2 | Medium (rule) | `home_screen`, `intro_screen` | Hardcoded `Color(0xFF…)` literals despite the project rule "never hardcode colors" (progress amber, bill-alert palette ×6, 3 intro accents). | **Fixed** — extracted to `SageColors` tokens (`warning*`, `darkPrimaryContainer`, `introAccent1/2/3`). |
| 3 | Low (deprecation) | all of `lib` | 29 `Color.withOpacity()` calls — deprecated on this SDK (Dart 3.12). | **Fixed** — swept to `.withValues(alpha:)`. |
| 4 | Low (lint) | `auth_screen` | Two brace-less `if` statements (curly_braces lint). | **Fixed.** |
| 5 | Low (stale) | `auth_screen` header comment | Said `_submit()` was a stub "TODO: replace with Supabase" — it already calls Supabase. | **Fixed** — comment now reflects email wired / social stubbed. |
| 6 | Low (prod) | `pubspec.yaml` | Google Fonts not bundled — fetched at runtime from the network on first launch. | Flagged. |
| 7 | Low | `home_screen.fmtAmount` | Negative values group the leading `-` as a digit; net spend can be negative. | Flagged. |
| 8 | Info (DRY) | all screens | `isDark ? darkX : X` boilerplate repeated; `_PageColors.of()` could be shared. | Flagged. |

---

## What changed (refactors applied)

- **`theme.dart`** — added semantic tokens: `warning`, `warningSurface/Border/Text`
  (+ dark variants), `darkPrimaryContainer`, `introAccent1/2/3`. Dark theme
  `primaryContainer` + chip background now reference `darkPrimaryContainer`.
- **`home_screen.dart`** — `_progressColor` and `_BillAlertBanner` use the new
  tokens; added the error state (`_hasError` + `_ErrorView` + `debugPrint`); reset
  `_hasError` at the start of each load; tightened brace-less `if`s; added braces in
  the uid-null and catch branches.
- **`intro_screen.dart`** — slide accents now use `SageColors.introAccent1/2/3`.
- **All of `lib`** — `withOpacity(x)` → `withValues(alpha: x)` (29 call sites).
- **`auth_screen.dart`** — added braces to two `if`s; corrected the stale header comment.

---

## Before / after

| | Before | After |
|--|--------|-------|
| Query failure UX | Looks like "no data yet", no log | Dedicated error view + Retry + logged |
| Hardcoded hex in screens | 10 literals | 0 (all via `SageColors`) |
| `withOpacity` (deprecated) | 29 | 0 |
| Stale "stub" comment | Present | Corrected |
| Module docs | CLAUDE.md only (and stale) | + `sage/lib/APP.md` + this audit |

---

## Security verified

- `supabase_config.dart` holds only the **publishable** key + URL (safe in a client),
  and is gitignored. Service-role key never appears in the app.
- Every Supabase read is scoped to `currentUser.id` in-app, with RLS as the real
  server-side guard (full RLS verification is Module 4).
- No sensitive data logged — the one new log is a generic error object via `debugPrint`.
- Savings balance masked by default in the UI.

---

## Verification performed

- `grep` confirms: 0 hardcoded `Color(0xFF…)` outside `theme.dart`; 0 remaining
  `withOpacity`; 30 `withValues`; the 3 remaining brace-less `if`s in `auth_screen`
  are **collection-ifs** (valid Dart list elements, not subject to the lint).
- `flutter analyze` / `dart` could **not** be run (not installed in the audit
  sandbox). Run `flutter analyze` locally to confirm a clean pass after these changes.

---

## Technical debt remaining (deliberate)

- Bundle Google Fonts as assets (offline-safe first launch). (#6)
- Fix `fmtAmount()` negative-sign grouping. (#7)
- Promote `_PageColors.of()` to a shared helper in `theme.dart`. (#8)
- Build out the three placeholder tab screens (Accounts, Transactions, Insights).
- Wire social auth + forgot-password (currently stubs).
