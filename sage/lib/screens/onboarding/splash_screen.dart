import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../theme.dart';
import '../../main.dart';
import 'intro_screen.dart';

// SplashScreen:
// - Shows the Sage wordmark with a fade-in animation.
// - After the animation, checks for a real Supabase session:
//     Active session → AppShell  (returning user, skip onboarding)
//     No session     → IntroScreen

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _scaleAnim;

  @override
  void initState() {
    super.initState();

    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _fadeAnim  = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _scaleAnim = Tween<double>(begin: 0.88, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic),
    );

    _ctrl.forward().whenComplete(_navigate);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _navigate() async {
    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;

    // Real Supabase session check — no mock needed anymore
    final session = supabase.auth.currentSession;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) =>
            session != null ? const AppShell() : const IntroScreen(),
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 500),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark  = Theme.of(context).brightness == Brightness.dark;
    final bg      = isDark ? SageColors.darkBackground : SageColors.background;
    final primary = isDark ? SageColors.darkPrimary : SageColors.primary;

    return Scaffold(
      backgroundColor: bg,
      body: Center(
        child: FadeTransition(
          opacity: _fadeAnim,
          child: ScaleTransition(
            scale: _scaleAnim,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72, height: 72,
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(SageDimens.radiusXL),
                  ),
                  child: Icon(Icons.eco_rounded, size: 36, color: primary),
                ),
                const SizedBox(height: 20),
                Text('sage',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 36, fontWeight: FontWeight.w800,
                      letterSpacing: -1.0, color: primary,
                    )),
                const SizedBox(height: 8),
                Text('your money, clearly.',
                    style: GoogleFonts.hankenGrotesk(
                      fontSize: 14, fontWeight: FontWeight.w400,
                      color: isDark
                          ? SageColors.darkTextMuted
                          : SageColors.textMuted,
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
