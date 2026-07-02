# Sage Flutter App (`sage/`)

The mobile client (iOS-first). Onboarding, auth, and a home dashboard that reads
the user's finance data from Supabase. Backend writes come from the Python CLI
(see `../db/DATA_LAYER.md`); the app is **read-mostly** today.

> Architectural rules here are load-bearing — breaking the single-Scaffold or
> IndexedStack rules silently breaks scrolling app-wide. Read "Hard rules" first.

---

## Purpose & role

```
Python CLI ──writes──▶ Supabase (Postgres + RLS) ──reads──▶ Sage app
```

The app never talks to the parsers or SQLite. It authenticates a user, then reads
their rows from Supabase (RLS scopes every query to `auth.uid()`). All money-in
data arrives via the CLI import pipeline.

---

## File map

```
lib/
  main.dart                     app entry, Supabase init, AppShell (the ONE Scaffold)
  theme.dart                    SageColors / SageTextStyles / SageTheme / SageDimens / SageLayout
  supabase_config.dart          URL + publishable key (gitignored; safe in client)
  screens/
    home_screen.dart            dashboard — real Supabase queries (spend, accounts, recent)
    accounts_screen.dart        placeholder ("Coming soon")
    transactions_screen.dart    placeholder
    insights_screen.dart        placeholder
    onboarding/
      splash_screen.dart        wordmark + real session check → AppShell or IntroScreen
      intro_screen.dart         3 swipeable slides
      auth_screen.dart          login + sign up (Supabase wired); social auth stubbed
      setup_screen.dart         import-method picker (stub actions)
```

---

## Navigation flow

```
SplashScreen ──(session?)──▶ AppShell           (returning user)
      │
      └─(no session)──▶ IntroScreen ─▶ AuthScreen ─┬─(login)──▶ AppShell
                                                    └─(signup)─▶ SetupScreen ─▶ AppShell
```

All transitions use `PageRouteBuilder` + `FadeTransition`. `SplashScreen` checks
`supabase.auth.currentSession`.

---

## Hard rules (do not break)

1. **One Scaffold.** `AppShell` in `main.dart` owns the only `Scaffold`. Every
   screen returns a plain widget and wraps content in `SafeArea(bottom: false)`.
   No nested Scaffolds. (Auth/Intro/Setup/Splash are pre-shell full pages and have
   their own Scaffold — that's fine; they're not inside AppShell.)
2. **`IndexedStack(sizing: StackFit.expand)`** in `AppShell` is required. Removing
   it makes children receive unbounded height and **all scrolling breaks**.
3. **Never hardcode `Color(0xFF…)`** in a screen. Add a token to `SageColors` and
   reference it. (Enforced by audit; screens currently have zero raw hex.)
4. **Spacing/radii come from `SageDimens`**, responsive sizes from `SageLayout`.
   Rule of thumb: a design decision → `SageDimens`; a value that changes because
   the screen is physically bigger → `SageLayout`.
5. **Fonts:** Hanken Grotesk for UI, Space Grotesk for money figures
   (`numStyle()` in `home_screen.dart`). `fmtAmount()` renders Indian grouping (₹1,24,800).

---

## Theming pattern

Each screen resolves dark/light at the top of `build`:

```dart
final isDark = Theme.of(context).brightness == Brightness.dark;
```

`home_screen.dart` bundles the resolved colors into `_PageColors.of(isDark)` and
passes that down to sub-widgets — the cleanest pattern, worth reusing on the other
screens (they still resolve colors inline).

Animation controllers: 1 → `SingleTickerProviderStateMixin`; 2+ →
`TickerProviderStateMixin`.

---

## Home screen data flow (the only data-heavy screen)

`_loadData()` runs five Supabase queries in parallel (`Future.wait`), all scoped
to `supabase.auth.currentUser.id`:

1. all transactions for the selected month,
2. previous-month debits (for the % delta),
3. latest CC statement per bank (limit, due date),
4. latest savings statement per bank,
5. five most recent transactions.

It then aggregates client-side (spend per bank, totals, nearest due bill) and sets
one of four view states: **loading → error → empty → content**.

- `_LoadingView` — shimmer skeletons.
- `_ErrorView` — shown when a query throws; has a **Retry** button and the error is
  `debugPrint`ed (no transaction data logged). Distinct from empty.
- `_EmptyView` — no rows yet ("import your first statement").
- `_ContentView` — the dashboard.

`current_balance` for savings is a placeholder `0.0` until the CLI populates the
`accounts` table (migrations 001/002).

---

## Auth (`auth_screen.dart`)

Combined login/sign-up with a "dirty field" validation pattern (a field validates
on blur only after the user has typed in it; submit validates everything). Email +
password are wired to `supabase.auth.signInWithPassword` / `signUp`. **Social auth
(Google/Apple/Phone) and "Forgot password" are stubs** (no-op `onTap`).
`AuthException.message` is shown directly to the user.

---

## Security & privacy

- `supabase_config.dart` holds the **publishable** key + URL only — safe to ship in
  a client. The file is gitignored. The service-role key never appears in the app.
- Real data protection is **RLS** (every query is implicitly scoped to the signed-in
  user server-side; see Module 4 / `schema.sql`). The app also explicitly filters
  `.eq('user_id', uid)` as defense-in-depth.
- No sensitive data is logged. The only log is a generic `debugPrint` of an error
  object on query failure.
- Savings balance is masked by default in the UI (tap-to-reveal).

---

## Dependencies (`pubspec.yaml`)

`supabase_flutter`, `google_fonts`, `cupertino_icons`; `flutter_lints` for analysis.
SDK `^3.12.2`.

---

## Common mistakes when modifying

- Adding a `Scaffold` to a tab screen → double app bars / broken layout. Don't.
- Removing `sizing: StackFit.expand` from the `IndexedStack` → scrolling dies.
- Hardcoding a color or spacing value instead of using `SageColors` / `SageDimens`.
- Forgetting `if (!mounted) return;` after an `await` before using `context` (the
  async-gap lint; existing navigation already guards this).
- Treating a failed query as "empty" — use the error state, don't silently blank.

---

## Known debt / follow-ups (flagged in audits/03_flutter.md)

- **Google Fonts are not bundled** — `google_fonts` fetches Hanken/Space Grotesk
  from the network at runtime (first-launch network dependency + possible flash of
  fallback font). For a finance app, bundle the .ttf files as assets in `pubspec.yaml`.
- **`fmtAmount()` sign handling** — groups a leading `-` as a digit, so negative
  values (net spend can be negative) render slightly off. Format the absolute value
  and prefix the sign.
- **Color-resolution boilerplate** — the `isDark ? darkX : X` block is repeated per
  screen; promote `_PageColors.of()` (from `home_screen.dart`) into `theme.dart`
  and reuse everywhere.
- **Three tab screens are placeholders** — Accounts, Transactions, Insights.

---

## Related

- `../db/DATA_LAYER.md` — how the data the app reads gets written.
- `../CLAUDE.md` — project-wide status + the Flutter architecture quick reference.
- `../FLUTTER_LEARNINGS.md` — Dart/Flutter patterns used here.
- `audits/03_flutter.md` — the audit record for this module.
