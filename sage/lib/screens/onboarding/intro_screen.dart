import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../theme.dart';
import 'auth_screen.dart';

// IntroScreen:
// 3 swipeable slides explaining what Sage does.
// Each slide has an illustration area, headline, and body copy.
// Bottom bar has: skip (goes to auth), dot indicators, next / get started.

class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key});

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> {
  final _ctrl = PageController();
  int _page = 0;

  static const _slides = [
    _Slide(
      icon: Icons.account_balance_wallet_outlined,
      accent: SageColors.introAccent1,
      headline: 'All your accounts,\none place.',
      body:
          'Connect your credit cards and savings accounts. Sage pulls everything together so you always know where you stand.',
    ),
    _Slide(
      icon: Icons.receipt_long_outlined,
      accent: SageColors.introAccent2,
      headline: 'Know exactly\nwhere it goes.',
      body:
          'Every transaction is automatically categorised. Food, travel, shopping — see the breakdown at a glance, any month.',
    ),
    _Slide(
      icon: Icons.bar_chart_rounded,
      accent: SageColors.introAccent3,
      headline: 'Spend smarter,\nnot less.',
      body:
          'Insights that actually matter. Spot patterns, track bills before they\'re due, and understand your net position month over month.',
    ),
  ];

  bool get _isLastPage => _page == _slides.length - 1;

  void _next() {
    if (_isLastPage) {
      _goToAuth();
    } else {
      _ctrl.nextPage(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOut,
      );
    }
  }

  void _goToAuth() {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const AuthScreen(),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark  = Theme.of(context).brightness == Brightness.dark;
    final bg      = isDark ? SageColors.darkBackground : SageColors.background;
    final surface = isDark ? SageColors.darkSurface : SageColors.surface;
    final primary = isDark ? SageColors.darkPrimary : SageColors.primary;
    final textPrimary = isDark ? SageColors.darkTextPrimary : SageColors.textPrimary;
    final textMuted   = isDark ? SageColors.darkTextMuted : SageColors.textMuted;
    final border      = isDark ? SageColors.darkBorder : SageColors.border;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [

            // ── Skip button ───────────────────────────────────────────────
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, SageDimens.lg, 0),
                child: GestureDetector(
                  onTap: _goToAuth,
                  child: Text('Skip',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: textMuted,
                      )),
                ),
              ),
            ),

            // ── Slides ────────────────────────────────────────────────────
            Expanded(
              child: PageView.builder(
                controller: _ctrl,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => _SlideView(
                  slide: _slides[i],
                  isDark: isDark,
                  textPrimary: textPrimary,
                  textMuted: textMuted,
                ),
              ),
            ),

            // ── Bottom bar ────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  SageDimens.lg, 0, SageDimens.lg, SageDimens.xl),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [

                  // Dot indicators
                  Row(
                    children: List.generate(_slides.length, (i) {
                      final active = i == _page;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.only(right: 6),
                        width: active ? 20 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: active ? primary : border,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      );
                    }),
                  ),

                  // Next / Get Started button
                  GestureDetector(
                    onTap: _next,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      padding: EdgeInsets.symmetric(
                        horizontal: _isLastPage ? SageDimens.xl : SageDimens.md,
                        vertical: SageDimens.sm,
                      ),
                      decoration: BoxDecoration(
                        color: primary,
                        borderRadius: BorderRadius.circular(SageDimens.radiusSM + 4),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _isLastPage ? 'Get started' : 'Next',
                            style: GoogleFonts.hankenGrotesk(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          if (!_isLastPage) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.arrow_forward_rounded,
                                size: 16, color: Colors.white),
                          ],
                        ],
                      ),
                    ),
                  ),

                ],
              ),
            ),

          ],
        ),
      ),
    );
  }
}

// ─── Slide data ───────────────────────────────────────────────────────────────

class _Slide {
  const _Slide({
    required this.icon,
    required this.accent,
    required this.headline,
    required this.body,
  });
  final IconData icon;
  final Color accent;
  final String headline, body;
}

// ─── Slide widget ─────────────────────────────────────────────────────────────

class _SlideView extends StatelessWidget {
  const _SlideView({
    required this.slide,
    required this.isDark,
    required this.textPrimary,
    required this.textMuted,
  });

  final _Slide slide;
  final bool isDark;
  final Color textPrimary, textMuted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: SageDimens.lg),
      child: Column(
        children: [

          const Spacer(flex: 2),

          // Illustration circle
          Container(
            width: 160, height: 160,
            decoration: BoxDecoration(
              color: slide.accent.withValues(alpha: isDark ? 0.15 : 0.08),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Container(
                width: 96, height: 96,
                decoration: BoxDecoration(
                  color: slide.accent.withValues(alpha: isDark ? 0.25 : 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(slide.icon, size: 44, color: slide.accent),
              ),
            ),
          ),

          const Spacer(flex: 2),

          // Headline
          Text(
            slide.headline,
            textAlign: TextAlign.center,
            style: GoogleFonts.hankenGrotesk(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
              height: 1.2,
              color: textPrimary,
            ),
          ),

          const SizedBox(height: SageDimens.md),

          // Body
          Text(
            slide.body,
            textAlign: TextAlign.center,
            style: GoogleFonts.hankenGrotesk(
              fontSize: 15,
              fontWeight: FontWeight.w400,
              height: 1.6,
              color: textMuted,
            ),
          ),

          const Spacer(flex: 3),

        ],
      ),
    );
  }
}
