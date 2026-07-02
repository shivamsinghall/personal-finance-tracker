import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../theme.dart';
import '../../main.dart';
import 'setup_screen.dart';

// AuthScreen — combined login / sign up with toggle.
//
// Validation strategy ("dirty field" pattern):
//   - A field is "dirty" once the user has typed at least one character in it.
//   - Blur validation only fires on dirty fields. Pristine fields stay neutral.
//   - Submitting marks all fields dirty and validates everything.
//   - This prevents fields the user hasn't touched yet from going red.
//
// Password requirements (sign up):
//   - Shown as a live checklist below the field (not as errors).
//   - Each rule ticks green as the user types.
//
// Domain suggestions:
//   - Appear after '@' is typed.
//   - Filter in real time as the user types the domain prefix.
//   - Hidden when no suggestions match.
//
// Email login + sign up are wired to Supabase in _submit().
// Social auth (Google / Apple / Phone) is still stubbed — the buttons render
// but their onTap is a no-op. To wire them up later:
//   Google:  supabase.auth.signInWithOAuth(OAuthProvider.google)
//   Apple:   supabase.auth.signInWithOAuth(OAuthProvider.apple)
//   Phone:   supabase.auth.signInWithOtp(phone:) then verifyOTP(phone:, token:)

// ─── Password rule model ──────────────────────────────────────────────────────

class _PwRule {
  const _PwRule(this.label, this.check);
  final String label;
  final bool Function(String) check;
}

const _pwRules = [
  _PwRule('8+ characters',       _hasLength),
  _PwRule('Uppercase letter',    _hasUpper),
  _PwRule('Lowercase letter',    _hasLower),
  _PwRule('Number',              _hasDigit),
  _PwRule('Special character',   _hasSpecial),
];

bool _hasLength(String s)  => s.length >= 8;
bool _hasUpper(String s)   => s.contains(RegExp(r'[A-Z]'));
bool _hasLower(String s)   => s.contains(RegExp(r'[a-z]'));
bool _hasDigit(String s)   => s.contains(RegExp(r'[0-9]'));
bool _hasSpecial(String s) => s.contains(RegExp(r'[!@#\$%^&*(),.?":{}|<>_\-]'));

bool _passwordStrong(String s) => _pwRules.every((r) => r.check(s));

// ─── AuthScreen ───────────────────────────────────────────────────────────────

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen>
    with TickerProviderStateMixin {

  // ── Mode ──────────────────────────────────────────────────────────────────
  bool _isLogin = true;

  // ── Controllers ───────────────────────────────────────────────────────────
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl  = TextEditingController();
  final _emailCtrl     = TextEditingController();
  final _passwordCtrl  = TextEditingController();

  // ── Focus nodes ───────────────────────────────────────────────────────────
  final _firstNameFocus = FocusNode();
  final _lastNameFocus  = FocusNode();
  final _emailFocus     = FocusNode();
  final _passwordFocus  = FocusNode();

  // ── Dirty tracking — a field is dirty once the user has typed in it ───────
  final _dirty = <String>{};   // values: 'firstName', 'lastName', 'email', 'password'

  // ── Field errors ──────────────────────────────────────────────────────────
  String? _firstNameError;
  String? _lastNameError;
  String? _emailError;
  String? _passwordError;

  // ── Password visibility / checklist visibility ────────────────────────────
  bool _obscurePassword   = true;
  bool _showPwChecklist   = false; // shown when password field is focused or has content

  // ── Domain suggestions ────────────────────────────────────────────────────
  static const _allDomains = ['gmail.com', 'yahoo.com', 'outlook.com', 'icloud.com'];
  List<String> _filteredDomains = [];

  // ── Submit state ──────────────────────────────────────────────────────────
  bool _isLoading  = false;
  String? _submitError;
  // Whether submit was attempted — used to show all errors after first tap
  bool _submitAttempted = false;

  // ── Animations ────────────────────────────────────────────────────────────
  late final AnimationController _shakeCtrl;
  late final Animation<double>   _shakeAnim;
  late final AnimationController _slideCtrl;
  late final Animation<Offset>   _slideAnim;

  @override
  void initState() {
    super.initState();

    // Shake animation (disabled button tap)
    _shakeCtrl = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 400));
    _shakeAnim = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0,  end: -7.0), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -7.0, end:  7.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin:  7.0, end: -5.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin: -5.0, end:  5.0), weight: 2),
      TweenSequenceItem(tween: Tween(begin:  5.0, end:  0.0), weight: 1),
    ]).animate(CurvedAnimation(parent: _shakeCtrl, curve: Curves.easeInOut));

    // Headline slide on mode toggle
    _slideCtrl = AnimationController(vsync: this,
        duration: const Duration(milliseconds: 280));
    _slideAnim = Tween<Offset>(
        begin: const Offset(0, 0.04), end: Offset.zero)
        .animate(CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOut));
    _slideCtrl.forward();

    // Blur listeners — only validate if dirty
    _firstNameFocus.addListener(() {
      if (!_firstNameFocus.hasFocus && _dirty.contains('firstName')) _validateFirstName();
    });
    _lastNameFocus.addListener(() {
      if (!_lastNameFocus.hasFocus && _dirty.contains('lastName')) _validateLastName();
    });
    _emailFocus.addListener(() {
      if (!_emailFocus.hasFocus) {
        if (_dirty.contains('email')) _validateEmail();
        setState(() => _filteredDomains = []);
      }
    });
    _passwordFocus.addListener(() {
      if (!_passwordFocus.hasFocus) {
        if (_dirty.contains('password')) _validatePassword();
        setState(() => _showPwChecklist = false);
      } else {
        setState(() => _showPwChecklist = true);
      }
    });

    _emailCtrl.addListener(_onEmailChanged);
    _passwordCtrl.addListener(_onPasswordChanged);
  }

  @override
  void dispose() {
    _shakeCtrl.dispose();
    _slideCtrl.dispose();
    _firstNameFocus.dispose();
    _lastNameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  // ── Validation ────────────────────────────────────────────────────────────

  void _validateFirstName() {
    setState(() {
      _firstNameError = _firstNameCtrl.text.trim().isEmpty
          ? 'Enter your first name' : null;
    });
  }

  void _validateLastName() {
    setState(() {
      _lastNameError = _lastNameCtrl.text.trim().isEmpty
          ? 'Enter your last name' : null;
    });
  }

  void _validateEmail() {
    final v = _emailCtrl.text.trim();
    String? err;
    if (v.isEmpty) {
      err = 'Enter your email address';
    } else if (v.contains(' ')) {
      err = 'Email address can\'t contain spaces';
    } else if (!v.contains('@')) {
      err = 'Missing @ — did you mean ${v}@gmail.com?';
    } else {
      final parts  = v.split('@');
      final domain = parts.length > 1 ? parts[1] : '';
      if (domain.isEmpty) {
        err = 'Add a domain — e.g. gmail.com';
      } else if (!domain.contains('.')) {
        err = 'Domain looks incomplete — e.g. $domain.com';
      } else if (domain.endsWith('.')) {
        err = 'Domain can\'t end with a dot';
      }
    }
    setState(() => _emailError = err);
  }

  void _validatePassword() {
    final v = _passwordCtrl.text;
    String? err;
    if (v.isEmpty) {
      err = 'Enter your password';
    } else if (!_isLogin && !_passwordStrong(v)) {
      err = 'Password doesn\'t meet all requirements yet';
    }
    setState(() => _passwordError = err);
  }

  // ── Live listeners ────────────────────────────────────────────────────────

  void _onEmailChanged() {
    _dirty.add('email');
    // Clear error on first keystroke after a blur-error was shown
    if (_emailError != null) setState(() => _emailError = null);

    // Domain suggestions: filter after '@'
    final text   = _emailCtrl.text;
    final atIdx  = text.lastIndexOf('@');
    if (atIdx < 0 || !_emailFocus.hasFocus) {
      if (_filteredDomains.isNotEmpty) setState(() => _filteredDomains = []);
      return;
    }
    final afterAt = text.substring(atIdx + 1).toLowerCase();
    // Show suggestions if the user hasn't finished typing a valid domain yet
    // Show all domains immediately after '@'; filter as user types; hide once domain has a '.'
    final filtered = afterAt.contains('.')
        ? <String>[]
        : afterAt.isEmpty
            ? _allDomains.toList()
            : _allDomains
                .where((d) => d.startsWith(afterAt) && d != afterAt)
                .toList();
    if (filtered.toString() != _filteredDomains.toString()) {
      setState(() => _filteredDomains = filtered);
    }
  }

  void _onPasswordChanged() {
    _dirty.add('password');
    if (_passwordError != null) setState(() => _passwordError = null);
    setState(() {}); // recompute _canSubmit + checklist
  }

  // ── Domain tap ────────────────────────────────────────────────────────────

  void _applySuggestion(String domain) {
    final base = _emailCtrl.text.split('@').first;
    _emailCtrl.text = '$base@$domain';
    _emailCtrl.selection = TextSelection.fromPosition(
        TextPosition(offset: _emailCtrl.text.length));
    setState(() { _filteredDomains = []; _emailError = null; });
  }

  // ── Can submit ────────────────────────────────────────────────────────────

  bool get _canSubmit {
    if (_isLoading) return false;
    if (!_isLogin) {
      if (_firstNameCtrl.text.trim().isEmpty) return false;
      if (_lastNameCtrl.text.trim().isEmpty)  return false;
      if (!_passwordStrong(_passwordCtrl.text)) return false;
    }
    final email = _emailCtrl.text.trim();
    if (email.isEmpty) return false;
    if (!email.contains('@')) return false;
    final domain = email.split('@').last;
    if (!domain.contains('.') || domain.endsWith('.')) return false;
    if (_passwordCtrl.text.isEmpty) return false;
    return true;
  }

  // ── Toggle ────────────────────────────────────────────────────────────────

  void _toggle() {
    _passwordCtrl.clear();
    _dirty.remove('password');
    setState(() {
      _isLogin          = !_isLogin;
      _firstNameError   = null;
      _lastNameError    = null;
      _emailError       = null;
      _passwordError    = null;
      _submitError      = null;
      _submitAttempted  = false;
    });
    _slideCtrl.reset();
    _slideCtrl.forward();
  }

  // ── Submit ────────────────────────────────────────────────────────────────

  Future<void> _submit() async {
    if (!_canSubmit) {
      _shakeCtrl
        ..reset()
        ..forward();
      // Mark all fields dirty and validate so the user sees all errors at once
      setState(() {
        _submitAttempted = true;
        if (!_isLogin) {
          _dirty.addAll(['firstName', 'lastName']);
        }
        _dirty.addAll(['email', 'password']);
      });
      _validateFirstName();
      _validateLastName();
      _validateEmail();
      _validatePassword();
      return;
    }

    setState(() { _isLoading = true; _submitError = null; });
    try {
      if (_isLogin) {
        // ── Login ──────────────────────────────────────────────────────────
        await supabase.auth.signInWithPassword(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
        );
        if (!mounted) return;
        // Returning user → go straight to the app
        Navigator.of(context).pushReplacement(PageRouteBuilder(
          pageBuilder: (_, __, ___) => const AppShell(),
          transitionsBuilder: (_, anim, __, child) =>
              FadeTransition(opacity: anim, child: child),
          transitionDuration: const Duration(milliseconds: 400),
        ));
      } else {
        // ── Sign up ────────────────────────────────────────────────────────
        await supabase.auth.signUp(
          email: _emailCtrl.text.trim(),
          password: _passwordCtrl.text,
          data: {
            'first_name': _firstNameCtrl.text.trim(),
            'last_name':  _lastNameCtrl.text.trim(),
          },
        );
        if (!mounted) return;
        // New user → setup screen to pick import method
        Navigator.of(context).pushReplacement(PageRouteBuilder(
          pageBuilder: (_, __, ___) => const SetupScreen(),
          transitionsBuilder: (_, anim, __, child) =>
              FadeTransition(opacity: anim, child: child),
          transitionDuration: const Duration(milliseconds: 400),
        ));
      }
    } on AuthException catch (e) {
      if (!mounted) return;
      // Supabase gives readable messages — show them directly
      setState(() => _submitError = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitError = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isDark      = Theme.of(context).brightness == Brightness.dark;
    final bg          = isDark ? SageColors.darkBackground : SageColors.background;
    final primary     = isDark ? SageColors.darkPrimary : SageColors.primary;
    final textPrimary = isDark ? SageColors.darkTextPrimary : SageColors.textPrimary;
    final textMuted   = isDark ? SageColors.darkTextMuted : SageColors.textMuted;
    final inputBg     = isDark ? SageColors.darkSurfaceLow : SageColors.surfaceLow;
    final border      = isDark ? SageColors.darkBorder : SageColors.border;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [

              const SizedBox(height: SageDimens.xl),

              // Wordmark
              Text('sage',
                  style: GoogleFonts.hankenGrotesk(
                    fontSize: 22, fontWeight: FontWeight.w800,
                    letterSpacing: -0.5, color: primary,
                  )),

              const SizedBox(height: SageDimens.xxl),

              // Headline
              SlideTransition(
                position: _slideAnim,
                child: FadeTransition(
                  opacity: _slideCtrl,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isLogin ? 'Welcome\nback.' : 'Create your\naccount.',
                        style: GoogleFonts.hankenGrotesk(
                          fontSize: 32, fontWeight: FontWeight.w700,
                          letterSpacing: -0.5, height: 1.15,
                          color: textPrimary,
                        ),
                      ),
                      const SizedBox(height: SageDimens.xs),
                      Text(
                        _isLogin
                            ? 'Sign in to continue to Sage.'
                            : 'Takes less than a minute.',
                        style: TextStyle(fontSize: 15, color: textMuted),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: SageDimens.xxl),

              // Toggle
              _ModeToggle(isLogin: _isLogin, primary: primary,
                  inputBg: inputBg, onToggle: _toggle),

              const SizedBox(height: SageDimens.xl),

              // ── Fields ────────────────────────────────────────────────────

              // First + Last name side by side — sign up only
              if (!_isLogin) ...[
                Row(children: [
                  Expanded(
                    child: _AuthField(
                      controller: _firstNameCtrl,
                      focusNode: _firstNameFocus,
                      label: 'First name',
                      hint: 'Alex',
                      icon: Icons.person_outline_rounded,
                      error: _firstNameError,
                      inputBg: inputBg, border: border, primary: primary,
                      textPrimary: textPrimary, textMuted: textMuted,
                      isDark: isDark,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) {
                        _dirty.add('firstName');
                        if (_firstNameError != null) {
                          setState(() => _firstNameError = null);
                        }
                        setState(() {}); // recompute _canSubmit
                      },
                    ),
                  ),
                  const SizedBox(width: SageDimens.sm),
                  Expanded(
                    child: _AuthField(
                      controller: _lastNameCtrl,
                      focusNode: _lastNameFocus,
                      label: 'Last name',
                      hint: 'Johnson',
                      icon: null,
                      error: _lastNameError,
                      inputBg: inputBg, border: border, primary: primary,
                      textPrimary: textPrimary, textMuted: textMuted,
                      isDark: isDark,
                      textInputAction: TextInputAction.next,
                      onChanged: (_) {
                        _dirty.add('lastName');
                        if (_lastNameError != null) {
                          setState(() => _lastNameError = null);
                        }
                        setState(() {});
                      },
                    ),
                  ),
                ]),
                const SizedBox(height: SageDimens.md),
              ],

              // Email
              _AuthField(
                controller: _emailCtrl,
                focusNode: _emailFocus,
                label: 'Email',
                hint: 'you@example.com',
                icon: Icons.email_outlined,
                error: _emailError,
                inputBg: inputBg, border: border, primary: primary,
                textPrimary: textPrimary, textMuted: textMuted,
                isDark: isDark,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
              ),

              // Domain suggestions — filtered as user types
              if (_filteredDomains.isNotEmpty) ...[
                const SizedBox(height: SageDimens.xs),
                _DomainSuggestions(
                  domains: _filteredDomains,
                  onSelect: _applySuggestion,
                  primary: primary, inputBg: inputBg, border: border,
                ),
              ],

              const SizedBox(height: SageDimens.md),

              // Password
              _AuthField(
                controller: _passwordCtrl,
                focusNode: _passwordFocus,
                label: 'Password',
                hint: _isLogin ? '••••••••' : 'Create a strong password',
                icon: Icons.lock_outline_rounded,
                error: _passwordError,
                obscureText: _obscurePassword,
                inputBg: inputBg, border: border, primary: primary,
                textPrimary: textPrimary, textMuted: textMuted,
                isDark: isDark,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                suffix: GestureDetector(
                  onTap: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  child: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    size: 18, color: textMuted,
                  ),
                ),
              ),

              // Password checklist — sign up only, shown while focused or has content
              if (!_isLogin &&
                  (_showPwChecklist || _passwordCtrl.text.isNotEmpty)) ...[
                const SizedBox(height: SageDimens.sm),
                _PasswordChecklist(
                  password: _passwordCtrl.text,
                  primary: primary,
                  textMuted: textMuted,
                  attempted: _submitAttempted,
                ),
              ],

              // Forgot password — login only
              if (_isLogin) ...[
                const SizedBox(height: SageDimens.sm),
                Align(
                  alignment: Alignment.centerRight,
                  child: GestureDetector(
                    onTap: () {}, // TODO: forgot password flow
                    child: Text('Forgot password?',
                        style: TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w500,
                            color: primary)),
                  ),
                ),
              ],

              // Server error
              if (_submitError != null) ...[
                const SizedBox(height: SageDimens.md),
                _ErrorBanner(message: _submitError!, isDark: isDark),
              ],

              const SizedBox(height: SageDimens.xl),

              // Submit button
              AnimatedBuilder(
                animation: _shakeAnim,
                builder: (_, child) => Transform.translate(
                  offset: Offset(_shakeAnim.value, 0), child: child),
                child: _SubmitButton(
                  label: _isLogin ? 'Log in' : 'Create account',
                  enabled: _canSubmit,
                  isLoading: _isLoading,
                  primary: primary,
                  onTap: _submit,
                ),
              ),

              const SizedBox(height: SageDimens.xl),

              // Divider
              Row(children: [
                Expanded(child: Divider(color: border)),
                Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: SageDimens.md),
                  child: Text('or continue with',
                      style: TextStyle(fontSize: 12, color: textMuted)),
                ),
                Expanded(child: Divider(color: border)),
              ]),

              const SizedBox(height: SageDimens.lg),

              // Social stubs
              Row(children: [
                _SocialButton(icon: Icons.g_mobiledata_rounded, label: 'Google',
                    inputBg: inputBg, border: border,
                    textPrimary: textPrimary, onTap: () {}),
                const SizedBox(width: SageDimens.sm),
                _SocialButton(icon: Icons.apple_rounded, label: 'Apple',
                    inputBg: inputBg, border: border,
                    textPrimary: textPrimary, onTap: () {}),
                const SizedBox(width: SageDimens.sm),
                _SocialButton(icon: Icons.phone_outlined, label: 'Phone',
                    inputBg: inputBg, border: border,
                    textPrimary: textPrimary, onTap: () {}),
              ]),

              if (!_isLogin) ...[
                const SizedBox(height: SageDimens.xl),
                Center(
                  child: Text(
                    'By creating an account you agree to our\nTerms of Service and Privacy Policy.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: textMuted, height: 1.5),
                  ),
                ),
              ],

              const SizedBox(height: SageDimens.xl),

            ],
          ),
        ),
      ),
    );
  }
}

// ─── Mode toggle ──────────────────────────────────────────────────────────────

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.isLogin, required this.primary,
    required this.inputBg, required this.onToggle,
  });
  final bool isLogin;
  final Color primary, inputBg;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: inputBg,
        borderRadius: BorderRadius.circular(SageDimens.radiusSM + 4),
      ),
      child: Row(children: [
        _Chip(label: 'Log in',  selected: isLogin,  primary: primary,
            onTap: () { if (!isLogin)  onToggle(); }),
        _Chip(label: 'Sign up', selected: !isLogin, primary: primary,
            onTap: () { if (isLogin)   onToggle(); }),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label, required this.selected,
    required this.primary, required this.onTap,
  });
  final String label;
  final bool selected;
  final Color primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? primary : Colors.transparent,
            borderRadius: BorderRadius.circular(SageDimens.radiusSM),
          ),
          child: Center(
            child: Text(label,
                style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600,
                  color: selected ? Colors.white : primary.withValues(alpha: 0.6),
                )),
          ),
        ),
      ),
    );
  }
}

// ─── Auth input field ─────────────────────────────────────────────────────────

class _AuthField extends StatefulWidget {
  const _AuthField({
    required this.controller, required this.focusNode,
    required this.label, required this.hint,
    required this.inputBg, required this.border, required this.primary,
    required this.textPrimary, required this.textMuted, required this.isDark,
    this.icon, this.error, this.keyboardType, this.obscureText = false,
    this.suffix, this.textInputAction, this.onChanged, this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String label, hint;
  final IconData? icon;                    // nullable — last-name field has no icon
  final Color inputBg, border, primary, textPrimary, textMuted;
  final bool isDark;
  final String? error;
  final TextInputType? keyboardType;
  final bool obscureText;
  final Widget? suffix;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<_AuthField> createState() => _AuthFieldState();
}

class _AuthFieldState extends State<_AuthField> {
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(() {
      if (mounted) setState(() => _focused = widget.focusNode.hasFocus);
    });
  }

  @override
  Widget build(BuildContext context) {
    final hasError   = widget.error != null;
    final borderColor = hasError
        ? SageColors.error
        : _focused ? widget.primary : widget.border;
    final bgColor = hasError
        ? SageColors.error.withValues(alpha: widget.isDark ? 0.08 : 0.04)
        : widget.inputBg;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.label,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600,
                color: hasError ? SageColors.error : widget.textMuted)),
        const SizedBox(height: 6),
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(SageDimens.radiusSM + 4),
            border: Border.all(
                color: borderColor,
                width: (_focused || hasError) ? 1.5 : 1),
          ),
          child: Row(children: [
            if (widget.icon != null)
              Padding(
                padding: const EdgeInsets.only(left: SageDimens.md),
                child: Icon(widget.icon, size: 18,
                    color: hasError ? SageColors.error : widget.textMuted),
              ),
            Expanded(
              child: TextFormField(
                controller: widget.controller,
                focusNode: widget.focusNode,
                obscureText: widget.obscureText,
                keyboardType: widget.keyboardType,
                textInputAction: widget.textInputAction,
                onChanged: widget.onChanged,
                onFieldSubmitted: widget.onSubmitted,
                style: TextStyle(fontSize: 15, color: widget.textPrimary),
                decoration: InputDecoration(
                  hintText: widget.hint,
                  hintStyle: TextStyle(
                      fontSize: 15,
                      color: widget.textMuted.withValues(alpha: 0.45)),
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.only(
                    left: widget.icon != null
                        ? SageDimens.sm
                        : SageDimens.md,
                    right: SageDimens.sm,
                    top: SageDimens.md,
                    bottom: SageDimens.md,
                  ),
                ),
              ),
            ),
            if (widget.suffix != null)
              Padding(
                padding: const EdgeInsets.only(right: SageDimens.md),
                child: widget.suffix!,
              ),
          ]),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(top: 5, left: 4),
            child: Text(widget.error!,
                style: const TextStyle(
                    fontSize: 11, color: SageColors.error, height: 1.3)),
          ),
      ],
    );
  }
}

// ─── Password strength checklist ──────────────────────────────────────────────

class _PasswordChecklist extends StatelessWidget {
  const _PasswordChecklist({
    required this.password, required this.primary,
    required this.textMuted, required this.attempted,
  });
  final String password;
  final Color primary, textMuted;
  final bool attempted;   // if true, unmet rules show in amber, not neutral

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: SageDimens.sm,
      runSpacing: 6,
      children: _pwRules.map((rule) {
        final met = rule.check(password);
        final Color color;
        if (met) {
          color = primary;
        } else if (attempted) {
          color = SageColors.error;
        } else {
          color = textMuted.withValues(alpha: 0.5);
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              met ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 13, color: color,
            ),
            const SizedBox(width: 4),
            Text(rule.label,
                style: TextStyle(fontSize: 11, color: color)),
          ],
        );
      }).toList(),
    );
  }
}

// ─── Domain suggestions ───────────────────────────────────────────────────────

class _DomainSuggestions extends StatelessWidget {
  const _DomainSuggestions({
    required this.domains, required this.onSelect,
    required this.primary, required this.inputBg, required this.border,
  });
  final List<String> domains;
  final ValueChanged<String> onSelect;
  final Color primary, inputBg, border;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: domains.map((d) => GestureDetector(
          onTap: () => onSelect(d),
          child: Container(
            margin: const EdgeInsets.only(right: SageDimens.xs),
            padding: const EdgeInsets.symmetric(
                horizontal: SageDimens.sm, vertical: 6),
            decoration: BoxDecoration(
              color: inputBg,
              border: Border.all(color: border),
              borderRadius: BorderRadius.circular(SageDimens.radiusSM),
            ),
            child: Text('@$d',
                style: TextStyle(
                    fontSize: 12, color: primary,
                    fontWeight: FontWeight.w500)),
          ),
        )).toList(),
      ),
    );
  }
}

// ─── Submit button ────────────────────────────────────────────────────────────

class _SubmitButton extends StatelessWidget {
  const _SubmitButton({
    required this.label, required this.enabled, required this.isLoading,
    required this.primary, required this.onTap,
  });
  final String label;
  final bool enabled, isLoading;
  final Color primary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: SageDimens.md),
          decoration: BoxDecoration(
            color: enabled ? primary : primary.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(SageDimens.radiusSM + 4),
          ),
          child: Center(
            child: isLoading
                ? const SizedBox(
                    width: 20, height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : Text(label,
                    style: GoogleFonts.hankenGrotesk(
                        fontSize: 15, fontWeight: FontWeight.w600,
                        color: Colors.white)),
          ),
        ),
      ),
    );
  }
}

// ─── Server error banner ──────────────────────────────────────────────────────

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.isDark});
  final String message;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: SageDimens.md, vertical: SageDimens.sm),
      decoration: BoxDecoration(
        color: SageColors.errorLight.withValues(alpha: isDark ? 0.15 : 1),
        borderRadius: BorderRadius.circular(SageDimens.radiusSM),
      ),
      child: Row(children: [
        const Icon(Icons.error_outline_rounded,
            size: 16, color: SageColors.error),
        const SizedBox(width: 8),
        Expanded(
          child: Text(message,
              style: const TextStyle(fontSize: 13, color: SageColors.error)),
        ),
      ]),
    );
  }
}

// ─── Social auth stub button ──────────────────────────────────────────────────

class _SocialButton extends StatelessWidget {
  const _SocialButton({
    required this.icon, required this.label,
    required this.inputBg, required this.border,
    required this.textPrimary, required this.onTap,
  });
  final IconData icon;
  final String label;
  final Color inputBg, border, textPrimary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: SageDimens.sm),
          decoration: BoxDecoration(
            color: inputBg,
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(SageDimens.radiusSM + 4),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: textPrimary),
              const SizedBox(height: 4),
              Text(label,
                  style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w500,
                      color: textPrimary)),
            ],
          ),
        ),
      ),
    );
  }
}
