# Flutter Learnings — Sage App

A running log of Flutter concepts encountered while building Sage.
Useful for deeper reading and weekly review.

---

## Core Concepts

### Widgets — everything is a widget
In Flutter, every visual element is a widget. A button, a padding, a colour, a font —
all widgets. Widgets describe what the UI should look like given the current state;
Flutter handles actually drawing it.

Two types:
- **StatelessWidget** — takes input, draws output, never changes on its own. Like a const.
- **StatefulWidget** — has internal state that can change. When state changes, Flutter
  redraws only that widget (not the whole screen).

### `setState()`
The signal that something changed and the widget needs to redraw. Inside a
`StatefulWidget`, any variable that affects the UI must be changed *inside* `setState()`.
```dart
setState(() => _isLoading = false);  // tells Flutter: redraw this widget
```
If you change a variable outside `setState()`, the screen won't update.

### `initState()` and `dispose()`
Lifecycle methods on `State`:
- `initState()` — called once when the widget is first inserted into the tree. Good
  place to start data fetches, set up controllers.
- `dispose()` — called when the widget is permanently removed. Always dispose
  controllers (like `PageController`, `AnimationController`) here to free memory.

### `mounted` check
When doing async work (awaiting a future) inside a State, always check `if (mounted)`
before calling `setState()`. The widget might have been removed from the tree while
you were waiting — calling `setState()` on a dead widget crashes the app.
```dart
await Future.delayed(const Duration(seconds: 1));
if (mounted) setState(() => _isLoading = false);
```

---

## Layout

### The three layout widgets you use most
- **`Column`** — children stacked top to bottom
- **`Row`** — children placed left to right
- **`Stack`** — children layered on top of each other (like CSS `position: absolute`)

### `Expanded` vs `Flexible` vs `SizedBox`
- `Expanded` — child fills all remaining space along the main axis. Used inside
  `Row`/`Column`.
- `SizedBox` — gives a fixed width or height. Also used as a gap:
  `SizedBox(height: 16)` is how we add vertical space.
- `Flexible` — like `Expanded` but can be smaller than the available space.

### `Spacer()`
A shorthand for `Expanded(child: SizedBox())`. Pushes sibling widgets to opposite ends.
```dart
Row(children: [Text('Left'), Spacer(), Text('Right')])
```

### `Padding` vs `margin`
Flutter has no CSS-style margin. `Padding` adds space *inside* a widget. To add space
*outside*, wrap the widget in a `Padding`, or use `Container(margin: ...)`.

---

## Scrolling

### Why `SingleChildScrollView` can fail
`SingleChildScrollView` needs a bounded height to know when to scroll. If its parent
passes infinite height (like a `Column` with no constraints), the scroll view becomes
infinitely tall — and there's nothing to scroll against.

**Lesson learned the hard way:** `IndexedStack` defaults to `StackFit.loose`, which
passes unbounded height to children. Fixed by `sizing: StackFit.expand`, which gives
every child a bounded box equal to the parent size.

### `ListView` vs `SingleChildScrollView`
`ListView` is almost always the better choice. It:
- Handles bounded/unbounded height correctly
- Lazily builds children (only renders what's visible — better for long lists)
- Has built-in `padding` parameter

`SingleChildScrollView` is only needed when the content isn't a list — e.g., a form
with a fixed set of fields.

### `CustomScrollView` + Slivers
For advanced scrolling: collapsing app bars, mixed list/grid content. More complex;
only use when `ListView` isn't enough.

### `RefreshIndicator`
Wraps any scrollable widget and adds pull-to-refresh. The `onRefresh` callback must
return a `Future` — Flutter shows the spinner until the future completes.
```dart
RefreshIndicator(
  onRefresh: _fetchData,  // async function
  child: ListView(...),
)
```

---

## Navigation and Shell Architecture

### The single-Scaffold rule (how Sage is structured)
Sage has **one Scaffold** in `AppShell` (main.dart). Every screen file returns a plain
widget — not a Scaffold. This avoids "nested Scaffold" bugs where the inner Scaffold
doesn't know about the outer one's nav bar height, keyboard insets, etc.

The rule: **AppShell owns the Scaffold. Screens own their content.**

### `IndexedStack`
Keeps all child widgets alive (mounted) even when not visible, so switching tabs is
instant and doesn't reset scroll position or state. The alternative, `PageView`, also
works but creates/destroys children.

`sizing: StackFit.expand` is required so children get bounded height.

### `BottomNavigationBar`
The 4-tab nav at the bottom. `type: BottomNavigationBarType.fixed` keeps all labels
visible (vs `shifting` which hides labels on inactive tabs).

### `SafeArea`
Adds padding to avoid the status bar (top) and home indicator (bottom). In Sage, we
use `SafeArea(bottom: false)` on every screen because the Scaffold's `bottomNavigationBar`
already handles the bottom safe area. Using `bottom: true` would add double padding.

---

## State Management

### `setState` — what we use now
Fine for local UI state (loading spinner, revealed balance, selected tab). When state
needs to be *shared* across screens (e.g., "user just logged in", "transactions just
loaded"), `setState` breaks down — you'd need to pass callbacks up and down the tree.

### What comes next: Riverpod (planned)
When we connect Supabase, we'll introduce Riverpod — a state management library. It
lets us:
- Fetch data once and share it across screens
- Automatically rebuild only the widgets that depend on changed data
- Handle loading/error/data states cleanly with `AsyncValue`

---

## Animations

### `AnimatedSwitcher`
Smoothly transitions between two widgets when a key changes. In Sage, used for:
- Hiding/showing the savings balance (crossfade between `••,•••` and the real number)
- Month change animation on the total spend amount

The `key` parameter is what triggers the animation — Flutter sees a new key and runs
the transition.

### `AnimatedContainer`
Like `Container` but animates changes to its properties (color, size, padding, border
radius) over a `duration`. Used for the dot indicators on the account card slider.

---

## Theming

### `SageTheme` (lib/theme.dart)
Creates `ThemeData` for light and dark modes. Set once in `MaterialApp`. Any widget
can read from the theme via `Theme.of(context).colorScheme`, etc.

### `SageColors`
All color constants in one place. `static const` means they're compile-time constants —
no runtime cost. Separated into light and dark palettes. Never hardcode `Color(0xFF...)` 
directly in a widget — always reference `SageColors`.

### `SageDimens`
All spacing, radius, and component size constants. Prevents magic numbers scattered
across files. If the design changes a border radius, you change it in one place.

### `_PageColors` pattern (Sage-specific)
Instead of passing 6 separate color params to every widget, we bundle them into a
`_PageColors` object resolved once at the top of `build()`. This keeps widget
constructors clean and the dark/light resolution in one spot.

---

## Packages Used

### `google_fonts`
Downloads fonts from Google Fonts at runtime (or uses cached versions). In Sage:
- `GoogleFonts.hankenGrotesk(...)` — UI text (Sage Daylight design system)
- `GoogleFonts.spaceGrotesk(...)` — financial numbers (tabular, cleaner for amounts)

### `supabase_flutter`
Flutter SDK for Supabase. Initialised once in `main()` before `runApp`:
```dart
await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
final supabase = Supabase.instance.client; // global accessor
```
Key surfaces used so far:
- `supabase.auth.signUp(email:, password:, data:)` — creates account, stores metadata
- `supabase.auth.signInWithPassword(email:, password:)` — logs in
- `supabase.auth.currentSession` — non-null if a session exists (used in SplashScreen)
- `supabase.auth.currentUser?.userMetadata` — map of custom fields set at sign-up
- `AuthException` — thrown by Supabase on auth errors; `.message` is user-readable

**Key credential note:** use the **publishable key** (`sb_publish_...`) in the Flutter
app, never the service role key. Publishable key respects Row Level Security and is
safe to ship in client code.

---

## Dart Language

### `const` constructors
If a widget and all its properties are known at compile time, mark it `const`. Flutter
can reuse the same instance rather than creating a new one on every rebuild. Big
performance win for static widgets.
```dart
const SizedBox(height: 16)  // ✓ reused
SizedBox(height: someVariable)  // can't be const
```

### The `_` prefix — private
Any class, method, or variable starting with `_` is private to its file. `_HomeScreenState`,
`_PageColors`, `_SummaryCard` — these can't be imported or used outside `home_screen.dart`.
Keeps the file's internals hidden.

### `late final`
Declares a variable that will be assigned exactly once, after construction. Used for
controllers that need `BuildContext` or must be initialized in `initState()`:
```dart
late final PageController _ctrl;
@override
void initState() {
  _ctrl = PageController(viewportFraction: SageDimens.cardViewportFraction);
}
```

### Named parameters vs positional
Flutter widgets use named parameters (`child:`, `padding:`, `color:`). This makes
widget constructors self-documenting — you always know what each value means.

---

## Responsive Layout

### `MediaQuery` — only for real estate decisions
`MediaQuery.sizeOf(context)` returns the screen size in logical pixels.
Use it only when a value genuinely changes because the screen is physically bigger,
not for things that are design decisions.

**Fixed in `SageDimens` (design decisions):**
- Spacing, padding, border radii, font sizes — these look the same on every phone.

**Dynamic via `SageLayout` (screen real estate):**
- Card heights — a 164px card takes up more of an SE screen than a Pro Max screen.
- Hero font size — scale down on narrow phones to prevent clipping.

```dart
// ✓ Correct — card height scales with screen
SizedBox(height: SageLayout.accountCardHeight(context), ...)

// ✗ Wrong for this — padding is a design decision, not a screen decision
EdgeInsets.all(MediaQuery.sizeOf(context).width * 0.05)
```

### `MediaQuery.sizeOf(context)` vs `MediaQuery.of(context).size`
Prefer `MediaQuery.sizeOf(context)` — it only rebuilds the widget when the size
changes, not when any other MediaQuery property (like keyboard visibility) changes.
More efficient.

---

## Common Gotchas

| Problem | Cause | Fix |
|---|---|---|
| Scroll doesn't work | Parent has unbounded height | `IndexedStack(sizing: StackFit.expand)` |
| `setState` crash | Widget disposed before async completes | Check `if (mounted)` |
| `const` error | Variable used in const context | Remove `const` or make variable a constant |
| Overflow error | Fixed-height container, content too tall | Increase height in `SageDimens` or reduce padding |
| Dark mode looks wrong | Color hardcoded instead of themed | Use `SageColors` + `_PageColors` pattern |
| "Multiple tickers were created" | `SingleTickerProviderStateMixin` used with 2+ `AnimationController`s | Switch to `TickerProviderStateMixin` (drop "Single") |

### `SingleTickerProviderStateMixin` vs `TickerProviderStateMixin`
Each `AnimationController` needs a **ticker** — a signal that fires every frame so the
animation knows when to advance. The `vsync: this` argument is how a controller asks the
State for a ticker.

- `SingleTickerProviderStateMixin` — can issue exactly **one** ticker. Use when the
  class has exactly one `AnimationController`.
- `TickerProviderStateMixin` — can issue **any number** of tickers. Use when the class
  has two or more `AnimationController`s.

```dart
// ✓ One controller → Single is fine
class _MyState extends State<My> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
}

// ✓ Two controllers → must use the non-Single version
class _MyState extends State<My> with TickerProviderStateMixin {
  late final AnimationController _shakeCtrl;
  late final AnimationController _slideCtrl;
}
```

---

## Form UX Patterns

### Dirty field validation
A field is "dirty" once the user has typed at least one character in it. Only dirty
fields validate on blur. Pristine fields stay neutral. Submitting marks everything
dirty and validates all at once. Prevents fields the user hasn't touched yet from
going red prematurely.

```dart
final _dirty = <String>{};  // track which fields have been touched

// In onChanged:
_dirty.add('email');
if (_emailError != null) setState(() => _emailError = null); // clear on keystroke

// In blur listener:
if (!_emailFocus.hasFocus && _dirty.contains('email')) _validateEmail();

// On submit:
_dirty.addAll(['email', 'password']); // force-validate everything
```

### `FocusNode` — detecting blur
Attach a `FocusNode` to a field to know when it gains or loses focus:
```dart
final _emailFocus = FocusNode();

// In initState:
_emailFocus.addListener(() {
  if (!_emailFocus.hasFocus) _validateEmail(); // fires on blur
});

// In dispose — always dispose FocusNodes:
_emailFocus.dispose();
```
Pass `focusNode: _emailFocus` to the `TextFormField`.

### `TweenSequence` — shake animation
Chains multiple tweens back-to-back to create a multi-step animation (e.g. shake):
```dart
_shakeAnim = TweenSequence<double>([
  TweenSequenceItem(tween: Tween(begin: 0.0,  end: -7.0), weight: 1),
  TweenSequenceItem(tween: Tween(begin: -7.0, end:  7.0), weight: 2),
  TweenSequenceItem(tween: Tween(begin:  7.0, end:  0.0), weight: 1),
]).animate(_shakeCtrl);

// Apply with Transform.translate:
AnimatedBuilder(
  animation: _shakeAnim,
  builder: (_, child) =>
      Transform.translate(offset: Offset(_shakeAnim.value, 0), child: child),
  child: _SubmitButton(...),
)
```

### `TextInputAction` — keyboard flow
Controls the action button on the software keyboard:
- `TextInputAction.next` — shows "Next" button, moves focus to next field
- `TextInputAction.done` — shows "Done" / "Go", dismisses keyboard or submits

---

## Topics to Read More About

| Topic | Why it matters |
|---|---|
| Flutter widget lifecycle | Understanding when `initState`, `build`, `dispose` run |
| `BuildContext` | What it is and why you can't use it after `await` without `mounted` check |
| Riverpod basics | State management when we connect Supabase |
| `FutureBuilder` / `StreamBuilder` | Handling async data in widgets |
| Flutter DevTools | Inspecting the widget tree, finding performance issues |
| `Navigator` 2.0 | Proper routing/navigation as the app grows |
| Dart `async`/`await` | How futures work, error handling with `try/catch` |
| `MediaQuery` | Getting screen size for responsive layouts |
