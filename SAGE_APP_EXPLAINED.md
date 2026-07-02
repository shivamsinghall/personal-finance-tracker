# Sage Flutter App - Deep Dive

> **File location:** `sage/` — iOS-first mobile client for viewing financial data

This document explains the Flutter app architecture, design patterns, and data flow in depth.

---

## Overview: App Purpose

```
User logs in ──▶ App fetches user's data from Supabase ──▶ Dashboard with charts
                    (RLS scopes to auth.uid())                 & transactions
```

The app is **read-mostly** — it displays data imported by the Python CLI. All writes (importing statements) happen server-side.

**Tech stack:**
- Flutter 3.12.2 (Dart)
- Supabase Flutter SDK (auth + database)
- google_fonts (Hanken Grotesk, Space Grotesk)
- Responsive design (iOS primary, but adapts to screen size)

---

## Navigation Architecture

### Flow Diagram

```
SplashScreen
    ↓
[Check supabase.auth.currentSession]
    ├─ Session exists ──▶ AppShell (authenticated)
    │                      ├─ HomeScreen
    │                      ├─ AccountsScreen
    │                      ├─ TransactionsScreen
    │                      └─ InsightsScreen
    │
    └─ No session ──▶ IntroScreen (onboarding)
                        ├─ 3 swipeable slides
                        ├─ AuthScreen
                        │   ├─ Login
                        │   └─ Sign up
                        └─ SetupScreen (post-signup)
                           ├─ Import method picker
                           └─ Redirect to AppShell
```

### Route Implementation

All transitions use `PageRouteBuilder` with `FadeTransition`:

```dart
Navigator.of(context).pushReplacement(
  PageRouteBuilder(
    pageBuilder: (context, animation, secondaryAnimation) => NextScreen(),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(opacity: animation, child: child);
    },
  ),
);
```

**Why fade?** Smooth visual transition without jarring slides. Consistent across app.

---

## Single Scaffold Rule (Hard Rule #1)

### The Rule

`AppShell` in `main.dart` owns the **only** `Scaffold` widget. Every tab screen returns a plain widget, wrapped in `SafeArea(bottom: false)`.

### Why This Matters

```dart
// ❌ WRONG: Screen has its own Scaffold
class HomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(  // Second Scaffold!
      appBar: AppBar(...),
      body: Column(...),
    );
  }
}

// ✅ CORRECT: Screen is plain widget
class HomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(...),
    );
  }
}
```

**Impact of breaking this rule:**
- Double app bars (one per Scaffold)
- Broken navigation (each Scaffold manages routes separately)
- Layout chaos (nested SafeArea, padding, etc.)

### AppShell Structure

```dart
class AppShell extends StatefulWidget {
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;

  final List<Widget> _pages = [
    HomeScreen(),
    AccountsScreen(),
    TransactionsScreen(),
    InsightsScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(sizing: StackFit.expand, children: _pages),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) => setState(() => _selectedIndex = index),
        items: [...],
      ),
    );
  }
}
```

---

## IndexedStack Rule (Hard Rule #2)

### The Rule

```dart
IndexedStack(sizing: StackFit.expand, children: _pages)
```

Must use `IndexedStack(sizing: StackFit.expand)`. **Do not remove this.**

### Why It Exists

Without `sizing: StackFit.expand`:
```dart
// ❌ Bad: children get unbounded height
IndexedStack(children: _pages)
// Each child receives infinite height
// ListView, Column scrolling break
// All scroll-based widgets malfunction
```

With `sizing: StackFit.expand`:
```dart
// ✅ Good: children get exactly the available space
IndexedStack(sizing: StackFit.expand, children: _pages)
// Each child gets height = screen height - appBar - navBar
// Scrolling works
```

**Debug hint:** If scrolling breaks app-wide, first check IndexedStack.

---

## Theming System

### Design System Files

**`lib/theme.dart`** contains four design token classes:

#### `SageColors`
```dart
class SageColors {
  // Light mode
  static const Color backgroundLight = Color(0xFFFAFAFA);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color textLight = Color(0xFF1A1A1A);
  static const Color accentLight = Color(0xFF2563EB);
  
  // Dark mode
  static const Color backgroundDark = Color(0xFF0F0F0F);
  static const Color surfaceDark = Color(0xFF1A1A1A);
  static const Color textDark = Color(0xFFF5F5F5);
  static const Color accentDark = Color(0xFF60A5FA);
}
```

**Design decision:** All colors are tokens, never hardcoded as `Color(0xFF...)` in screens. This enables:
- Consistent theming (change one place, updates everywhere)
- Dark/light mode support (define both variants)
- Brand consistency (designers maintain token library)

#### `SageDimens`
```dart
class SageDimens {
  static const double xs = 8;     // smallest spacing
  static const double sm = 12;
  static const double md = 16;    // common spacing
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 28;
  static const double section = 32;  // between major sections
  
  static const double radiusXL = 24;  // card corners
}
```

**Why named constants?** Avoids magic numbers:
```dart
// ❌ Bad: magic number
Padding(padding: EdgeInsets.all(16), ...)

// ✅ Good: semantic name
Padding(padding: EdgeInsets.all(SageDimens.md), ...)
```

#### `SageLayout`
```dart
class SageLayout {
  static double cardHeight(BuildContext context) {
    return MediaQuery.of(context).size.height * 0.15;
  }
  
  static double heroFontSize(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return width > 600 ? 42 : 28;  // tablet vs phone
  }
}
```

**Why computed?** Some values depend on screen size:
- Card heights change if screen is taller
- Font sizes scale for tablets
- Responsive without media queries scattered everywhere

#### `SageTextStyles`
```dart
static const TextStyle headingLarge = TextStyle(
  fontFamily: 'Hanken Grotesk',
  fontSize: 28,
  fontWeight: FontWeight.bold,
);

static const TextStyle bodyRegular = TextStyle(
  fontFamily: 'Hanken Grotesk',
  fontSize: 14,
  fontWeight: FontWeight.w400,
);
```

**Fonts:**
- **Hanken Grotesk** — all UI text (clean, modern)
- **Space Grotesk** — money figures only (monospace, tabular)

### Color Resolution Pattern

Every screen resolves theme at top of `build()`:

```dart
@override
Widget build(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  
  final bgColor = isDark ? SageColors.backgroundDark : SageColors.backgroundLight;
  final textColor = isDark ? SageColors.textDark : SageColors.textLight;
  
  return Container(
    color: bgColor,
    child: Text('Hello', style: TextStyle(color: textColor)),
  );
}
```

**Future optimization:** Bundle colors into `_PageColors` class and pass down once (see `home_screen.dart` for pattern).

### Animation Controllers

```dart
// One animation
class MyScreen extends StatefulWidget {
  @override
  State<MyScreen> createState() => _MyScreenState();
}

class _MyScreenState extends State<MyScreen> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  
  @override
  void initState() {
    super.initState();
    _controller = AnimationController(duration: Duration(ms: 300), vsync: this);
  }
  
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}

// Two or more animations
class _MyScreenState extends State<MyScreen> with TickerProviderStateMixin {
  late AnimationController _fadeController;
  late AnimationController _slideController;
  
  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(duration: Duration(ms: 300), vsync: this);
    _slideController = AnimationController(duration: Duration(ms: 500), vsync: this);
  }
}
```

**Rule:**
- 1 controller → `SingleTickerProviderStateMixin`
- 2+ controllers → `TickerProviderStateMixin`

---

## Home Screen — The Only Data-Heavy Screen

### Data Flow

`_loadData()` runs **five parallel Supabase queries**:

```dart
Future<void> _loadData() async {
  try {
    final userId = supabase.auth.currentUser!.id;
    final selectedMonth = _selectedMonth;
    
    final results = await Future.wait([
      // 1. All transactions for selected month
      supabase
          .from('transactions')
          .select()
          .eq('user_id', userId)
          .gte('date', '${selectedMonth.year}-${selectedMonth.month.toString().padLeft(2, '0')}-01')
          .lt('date', nextMonthStart)
          .order('date', ascending: false),
      
      // 2. Previous month debits (for % delta calculation)
      supabase
          .from('transactions')
          .select()
          .eq('user_id', userId)
          .eq('type', 'debit')
          .gte('date', prevMonthStart)
          .lt('date', prevMonthEnd),
      
      // 3. Latest CC statement per bank
      supabase
          .from('statement_summaries')
          .select()
          .eq('user_id', userId)
          .eq('account_type', 'credit_card')
          .order('statement_date', ascending: false),
      
      // 4. Latest savings statement per bank
      supabase
          .from('statement_summaries')
          .select()
          .eq('user_id', userId)
          .eq('account_type', 'savings')
          .order('statement_date', ascending: false),
      
      // 5. Five most recent transactions
      supabase
          .from('transactions')
          .select()
          .eq('user_id', userId)
          .order('date', ascending: false)
          .limit(5),
    ]);
    
    // Aggregate client-side
    final txns = results[0] as List;
    final prevMonthDebits = results[1] as List;
    // ... parse and calculate spend totals, deltas, etc.
    
    setState(() {
      _state = _ContentView(...);
    });
  } catch (e) {
    setState(() {
      _state = _ErrorView(error: e, onRetry: _loadData);
    });
  }
}
```

### View States

```dart
// Loading
_LoadingView()
  // Shimmer skeletons (placeholder boxes)
  
// Error
_ErrorView()
  // Error message + Retry button
  // debugPrint(error) for debugging
  
// Empty
_EmptyView()
  // "No transactions yet. Import your first statement."
  
// Content
_ContentView()
  // Actual dashboard with:
  // - Monthly spend chart
  // - Spend by bank breakdown
  // - Nearest due bills (from statements)
  // - 5 recent transactions
```

### State Management

```dart
enum ViewState { loading, error, empty, content }

class _HomeScreenState extends State<HomeScreen> {
  ViewState _state = ViewState.loading;
  String? _error;
  List<Transaction> _transactions = [];
  // ... other data fields
  
  @override
  void initState() {
    super.initState();
    _loadData();  // Fetch on screen load
  }
  
  @override
  Widget build(BuildContext context) {
    switch (_state) {
      case ViewState.loading:
        return _LoadingView();
      case ViewState.error:
        return _ErrorView(error: _error, onRetry: _loadData);
      case ViewState.empty:
        return _EmptyView();
      case ViewState.content:
        return _ContentView(...);
    }
  }
}
```

**Why explicit states?** Prevents ambiguity:
- Loaded but no data ≠ Error
- Error ≠ Loading (can retry)
- Each state has distinct UI

### Data Aggregation (Client-Side)

```dart
// Group transactions by bank
Map<String, double> spendByBank = {};
for (final txn in _transactions.where((t) => t.type == 'debit')) {
  spendByBank[txn.bank] = (spendByBank[txn.bank] ?? 0) + txn.amount;
}

// Calculate spend delta vs previous month
final thisMonthTotal = spendByBank.values.fold<double>(0, (a, b) => a + b);
final prevMonthTotal = prevMonthDebits
    .fold<double>(0, (sum, txn) => sum + txn.amount);
final deltaPercent = ((thisMonthTotal - prevMonthTotal) / prevMonthTotal * 100);
```

**Why client-side?** 
- Supabase doesn't guarantee aggregation order
- App has all data already; cheaper to aggregate than hit the DB again
- Enables offline display (once loaded)

---

## Auth Screen — Login & Sign-Up

### Combined Form

Single screen for both login and signup (toggle with button):

```dart
bool _isLogin = true;  // Toggle state

TextField(
  controller: _emailController,
  label: 'Email',
),
TextField(
  controller: _passwordController,
  label: 'Password',
  obscureText: true,
),
if (!_isLogin)  // Only show on signup
  TextField(
    controller: _nameController,
    label: 'Full Name',
  ),
ElevatedButton(
  onPressed: _isLogin ? _login : _signup,
  child: Text(_isLogin ? 'Log In' : 'Sign Up'),
)
```

### Dirty Field Validation

```dart
final Set<String> _dirtyFields = {};  // Which fields user has touched

void _onFieldBlur(String fieldName) {
  setState(() => _dirtyFields.add(fieldName));
  _validateField(fieldName);
}

bool _isFieldValid(String fieldName) {
  if (!_dirtyFields.contains(fieldName)) {
    return true;  // Not yet touched, assume valid
  }
  
  if (fieldName == 'email') {
    return _isValidEmail(_emailController.text);
  }
  // ... other field validations
}
```

**Why?** Users hate red error messages on fields they haven't edited yet. This pattern:
- Shows errors only **after** the user touches the field (blur)
- Or on submit (validate all)

### Supabase Integration

```dart
Future<void> _login() async {
  try {
    final response = await supabase.auth.signInWithPassword(
      email: _emailController.text,
      password: _passwordController.text,
    );
    
    if (mounted) {  // Guard against async gap
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(pageBuilder: (_, __, ___) => AppShell()),
      );
    }
  } on AuthException catch (e) {
    setState(() => _error = e.message);  // Show error to user
  }
}

Future<void> _signup() async {
  try {
    final response = await supabase.auth.signUp(
      email: _emailController.text,
      password: _passwordController.text,
    );
    
    if (mounted) {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(pageBuilder: (_, __, ___) => SetupScreen()),
      );
    }
  } on AuthException catch (e) {
    setState(() => _error = e.message);
  }
}
```

### Stubbed Social Auth

```dart
ElevatedButton(
  onPressed: () {
    // TODO: Implement Google Sign-In
    // Requires Firebase integration + app_links deep linking
  },
  child: Row(
    children: [GoogleLogo(), Text('Sign in with Google')],
  ),
)
```

Social auth is not yet implemented (pre-launch).

---

## Screen Placeholder Pattern

Three screens (Accounts, Transactions, Insights) are stubs:

```dart
class AccountsScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.account_balance, size: 48),
            SizedBox(height: SageDimens.md),
            Text('Coming Soon', style: SageTextStyles.headingLarge),
            SizedBox(height: SageDimens.sm),
            Text('Manage your accounts and view details.'),
          ],
        ),
      ),
    );
  }
}
```

**Why stubs?** Allows:
- Navigation to work (don't crash on tap)
- Future implementation without breaking navigation
- Clear indication of incomplete work

---

## Security & Privacy

### Keys & Auth

```dart
// supabase_config.dart (gitignored)
const String supabaseUrl = 'https://uyehbd...';
const String supabasePublishableKey = 'eyJhbGc...';  // Safe in client

// Python CLI only (.env file):
SUPABASE_SERVICE_KEY = 'eyJhbGc...'  # Bypasses RLS; never in app
```

**Keys:**
- **Publishable key** (in app) — can only read/write data scoped to current user via RLS
- **Service key** (CLI only) — bypasses RLS; used server-side only

### RLS (Row Level Security)

Every Supabase query is implicitly scoped by Postgres policy:

```sql
-- Example: transactions table policy
CREATE POLICY "users can see own transactions"
  ON transactions
  FOR SELECT
  USING (auth.uid() = user_id);
```

**Effect:** Even if a user hacks the app to query without filtering:
```dart
// User tries to read all transactions (no where clause)
supabase
    .from('transactions')
    .select()  // No .eq('user_id', uid)
    .execute()
```

Supabase RLS blocks this — Postgres returns only rows where `user_id = auth.uid()`.

### No Sensitive Logging

```dart
try {
  // ... query ...
} catch (e) {
  debugPrint('Query failed: $e');  // Generic message
  // NOT: debugPrint('Failed to load transactions: ${txn.description}');
}
```

No transaction data, card numbers, or amounts in logs.

---

## Common Mistakes & Gotchas

### 1. **Adding Scaffold to a Tab Screen**
```dart
// ❌ WRONG: Double Scaffold, breaks nav
class HomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Scaffold(...);
  }
}

// ✅ CORRECT
class HomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SafeArea(bottom: false, child: ...);
  }
}
```

### 2. **Forgetting `if (!mounted) return;`**
```dart
// ❌ Risk: context might be invalid after await
await Future.delayed(Duration(seconds: 1));
Navigator.of(context).push(...);  // Context might be stale

// ✅ Safe
await Future.delayed(Duration(seconds: 1));
if (!mounted) return;
Navigator.of(context).push(...);
```

### 3. **Treating Failed Query as "Empty"**
```dart
// ❌ Bad: Can't distinguish error from empty
try {
  final data = await supabase.from('transactions').select().execute();
  setState(() => _transactions = data);
} catch (e) {
  setState(() => _transactions = []);  // Silently blank; user doesn't know error happened
}

// ✅ Good: Explicit error state
try {
  final data = await supabase.from('transactions').select().execute();
  setState(() {
    _state = ViewState.content;
    _transactions = data;
  });
} catch (e) {
  setState(() {
    _state = ViewState.error;
    _error = e.toString();
  });
}
```

### 4. **Hardcoding Colors**
```dart
// ❌ Bad
Container(color: Color(0xFF2563EB), ...)

// ✅ Good
Container(color: SageColors.accentLight, ...)
```

### 5. **Magic Spacing Numbers**
```dart
// ❌ Bad
Padding(padding: EdgeInsets.all(16), ...)

// ✅ Good
Padding(padding: EdgeInsets.all(SageDimens.md), ...)
```

---

## Known Debt (Flagged Not Fixed)

From `audits/03_flutter.md`:

1. **Google Fonts not bundled** — `google_fonts` package fetches fonts from network at runtime. First launch is slow; possible font flash. **Fix:** Bundle `.ttf` files as assets in `pubspec.yaml`.

2. **`fmtAmount()` negative sign handling** — Groups leading `-` as digit, so negative amounts render slightly off. **Fix:** Format absolute value, prefix sign separately.

3. **Color resolution boilerplate** — `isDark ? darkX : X` repeated per screen. **Fix:** Promote `_PageColors.of()` to `theme.dart`, reuse everywhere.

4. **Three tab screens are placeholders** — Accounts, Transactions, Insights not implemented.

---

## Future Enhancements

1. **Accounts screen** — Manage card nicknames, view statements, set budgets
2. **Transactions screen** — Search, filter by date/category/channel
3. **Insights screen** — Trends, spending heatmaps, predictive budgets
4. **Offline support** — Cache queries locally (SQLite)
5. **Social auth** — Google Sign-In, Apple Sign-In
6. **Notifications** — Due date reminders, spending alerts
7. **Categories** — User-defined spending categories
8. **Savings goals** — Track progress toward savings targets

---

## Summary

**Sage is a read-mostly dashboard:**
- 5 parallel queries aggregate user's financial data
- Responsive design (phone primary, adapts to tablet)
- Four distinct view states (loading, error, empty, content)
- Theming via design tokens (SageColors, SageDimens, SageLayout)
- Auth via Supabase (RLS scope, no sensitive logging)
- Single Scaffold + IndexedStack (non-negotiable architecture rules)

**Not yet implemented:**
- Detailed transaction/account screens (placeholders)
- Offline support
- Social auth
- Notifications
- Advanced filters

All data comes from the Python CLI import pipeline. The app is a viewer, not a data entry tool.
