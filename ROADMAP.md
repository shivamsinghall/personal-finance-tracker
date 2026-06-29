# Sage — Roadmap & Aspirational Features

A living doc of ideas, big bets, and future directions.
Add to this freely. Nothing here is committed — it's a thinking space.

---

## 🌱 App Personality / Mascot
**The idea:** Give Sage a character — like Duolingo's owl, but for personal finance.
A personality that shows up in nudges, insights, and empty states.
Finance has a high emotional barrier (people avoid looking at their money).
A warm, encouraging character could reframe the experience from "anxiety check"
to something people actually want to open.

**Possible expressions:**
- Celebratory animations when the user hits a savings goal or spends less than last month
- Gentle nudges when a bill is coming up ("Your Swiggy Instamart spend is up 40% this month 👀")
- Encouraging empty states ("Nothing here yet — let's change that")
- Personality-driven onboarding copy (currently generic, could have a voice)
- Streak mechanic: log in / review spending X days in a row

**Open questions:**
- Does the mascot have a name / visual form, or is it just a voice/tone?
- How much personality is too much for a finance app? (Duolingo gets away with a lot)
- Does it conflict with the "clean, serious" Sage Daylight design aesthetic, or complement it?

**When to revisit:** When building insights screen content and nudge/notification system.

---

## 📊 Insights Screen
- Spending by category with month-over-month comparison
- "Your top spend this month was Food & Dining — ₹8,400"
- Biggest single transaction callout
- Net worth trend line (savings balance minus CC outstanding)
- Unusual spend detection ("You spent 3x more on entertainment than usual")

---

## 🔔 Notifications & Nudges
- Bill due in X days alert
- Approaching CC limit warning (>80% utilised)
- Monthly spending recap (push notification, not just in-app)
- Streak / habit mechanics (tied to mascot if we build one)

---

## 🏦 Account & Import Improvements
- Connect email for automatic statement pull (Gmail / Outlook OAuth)
- PDF statement parsing (not just CSV)
- Support for more Indian banks (currently testing with generic CSV format)
- Multi-currency support (for NRIs or travel spend)

---

## 🚪 Onboarding

### ✅ Done
- Splash screen (fade + scale animation, real session check)
- Intro slides (3 slides, swipeable, skip option)
- Auth screen (login + signup toggle, dirty field validation, domain suggestions, password checklist, social stubs)
- Setup screen (upload vs email import choice)
- Full navigation flow: Splash → Intro → Auth → Setup → AppShell
- Real Supabase auth wired (signUp, signInWithPassword, AuthException handling)
- Home screen shows real user name from auth session

### ⏸ Deferred to pre-launch
- **Email deep links** — confirmation email currently redirects to localhost. Needs Flutter deep link setup (`app_links` package + Supabase redirect URL config) before going live.
- **Forgot password flow** — stub exists in auth screen, needs Supabase `resetPasswordForEmail` + deep link.
- **Google OAuth** — stub button exists, needs Supabase OAuth + `google_sign_in` package.
- **Apple Sign In** — stub button exists, required for App Store. Needs Supabase OAuth + `sign_in_with_apple` package.
- **Phone OTP** — stub button exists. High priority for India. Needs Supabase phone auth + Twilio + a separate OTP entry screen.
- **Email confirmation UX** — "Check your inbox" screen after sign up (currently skipped by turning off confirmation in dev).

### 🔐 Auth & Profile (post-onboarding)
- Profile screen: avatar, income, savings goal
- Profile name edit (currently set only at sign-up)

---

## 📁 Transactions
- Category editing (tap a transaction, change category)
- Split transactions (e.g. a shared dinner)
- Notes / tags on transactions
- Search and filter
- Recurring transaction detection ("You pay ₹799 to Netflix every month")

---

## 💡 Goals & Planning
- Savings goal tracker ("Save ₹1L for a trip by December")
- Monthly budget by category
- "What if" calculator ("If I cut dining by ₹3,000/month, I save ₹36,000/year")

---

## 🎨 Design & UX Debt
- Replace `Icons.eco_rounded` placeholder with real Sage logo
- Shimmer loading (replace custom skeleton with `shimmer` package)
- Haptic feedback on more interactions (not just tab tap)
- Onboarding: wire Google / Apple / Phone auth stubs
- `FLUTTER_LEARNINGS.md` — keep updating as we encounter new concepts

---

## 🚀 Longer Horizon
- Web dashboard (Flutter Web or Next.js)
- Family / shared view (couples, families tracking together)
- Tax summary export (useful for freelancers and founders)
- Advisor mode (share a read-only view with a CA or financial advisor)

---

---

## 🔒 Security — Pre-launch & At Scale

### What's solid right now (holds at any scale)
- **RLS on all tables** — `user_id = auth.uid()` is enforced at the database level by Postgres. A million users, same guarantee. No application code change needed.
- **Publishable key in client** — safe by design. Even if extracted from the app, RLS ensures it can only read the logged-in user's data.
- **Service role key** — stays server-side only (currently CLI, eventually a backend API). Never ships in the Flutter app.

### Before public launch
- **Statement import pipeline** — the CLI uses the service role key on your laptop. At scale, users upload PDFs from the app. This needs a backend service (Supabase Edge Function or API server) that accepts uploads, parses PDFs, and writes to Supabase server-side. The service role key never leaves the server.
- **Rate limiting on auth** — Supabase has defaults but tune them. Prevent brute-force login attempts.
- **PDF storage** — when users upload statements, store in Supabase Storage with private bucket policies (not public URLs). Signed URLs for access, auto-expiring.
- **Data retention policy** — decide how long you keep statement PDFs after parsing. Financial data PDFs should not be stored indefinitely.
- **Right to deletion** — GDPR and India's DPDP Act (2023) require users to be able to delete all their data. Build a "delete my account" flow that cascades deletes across all tables.

### India-specific compliance (DPDP Act 2023)
- User consent for data collection must be explicit and recorded.
- Users must be able to download all their data (data portability).
- Data breach notification within 72 hours is required.
- Financial data likely qualifies as "sensitive personal data" — stricter handling required.

### At scale (millions of users)
- **Penetration testing** — get a professional security audit before any marketing push.
- **Database connection pooling** — Supabase uses PgBouncer but review limits at high concurrency.
- **Encryption at rest** — included in Supabase paid plans. Verify before launch.
- **Audit logging** — track sensitive operations (who exported data, who changed categories).
- **Backup and point-in-time recovery** — financial data. Non-negotiable.

*Last updated: June 2026*
