import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../theme.dart';
import '../../main.dart';

// SetupScreen:
// Shown once after account creation. User picks how they want to bring
// their data in — manual statement upload or email forwarding.
//
// Both options are stubs for now. Wire up when the import pipeline is ready:
//   - Upload: open file picker → parse CSV/PDF → POST to Supabase
//   - Email:  connect Gmail/Outlook OAuth → auto-pull forwarded statements

enum _ImportMethod { upload, email }

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  _ImportMethod? _selected;

  void _goToApp() {
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      pageBuilder: (_, __, ___) => const AppShell(),
      transitionsBuilder: (_, anim, __, child) =>
          FadeTransition(opacity: anim, child: child),
      transitionDuration: const Duration(milliseconds: 400),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isDark      = Theme.of(context).brightness == Brightness.dark;
    final bg          = isDark ? SageColors.darkBackground : SageColors.background;
    final primary     = isDark ? SageColors.darkPrimary : SageColors.primary;
    final textPrimary = isDark ? SageColors.darkTextPrimary : SageColors.textPrimary;
    final textMuted   = isDark ? SageColors.darkTextMuted : SageColors.textMuted;
    final surface     = isDark ? SageColors.darkSurface : SageColors.surface;
    final border      = isDark ? SageColors.darkBorder : SageColors.border;

    final canContinue = _selected != null;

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
              Text(
                'How would you\nlike to add data?',
                style: GoogleFonts.hankenGrotesk(
                  fontSize: 32, fontWeight: FontWeight.w700,
                  letterSpacing: -0.5, height: 1.15,
                  color: textPrimary,
                ),
              ),

              const SizedBox(height: SageDimens.xs),

              Text(
                'Sage reads your bank statements to track spending. Pick how you\'d like to bring them in.',
                style: TextStyle(fontSize: 15, height: 1.6, color: textMuted),
              ),

              const SizedBox(height: SageDimens.xxl),

              // ── Option 1: Upload manually ────────────────────────────────
              _OptionCard(
                selected: _selected == _ImportMethod.upload,
                primary: primary,
                surface: surface,
                border: border,
                textPrimary: textPrimary,
                textMuted: textMuted,
                isDark: isDark,
                icon: Icons.upload_file_rounded,
                title: 'Upload statements',
                subtitle: 'Download your statement from your bank\'s website and upload it here each month. Supports PDF and CSV.',
                badge: 'Works with any bank',
                onTap: () => setState(() => _selected = _ImportMethod.upload),
              ),

              const SizedBox(height: SageDimens.md),

              // ── Option 2: Email forwarding ───────────────────────────────
              _OptionCard(
                selected: _selected == _ImportMethod.email,
                primary: primary,
                surface: surface,
                border: border,
                textPrimary: textPrimary,
                textMuted: textMuted,
                isDark: isDark,
                icon: Icons.mark_email_unread_outlined,
                title: 'Connect your email',
                subtitle: 'Forward your monthly e-statements to a Sage address. We\'ll pick them up automatically — nothing else to do.',
                badge: 'Hands-free',
                onTap: () => setState(() => _selected = _ImportMethod.email),
              ),

              const SizedBox(height: SageDimens.xxl),

              // Continue button — enabled only once a method is chosen
              SizedBox(
                width: double.infinity,
                child: GestureDetector(
                  onTap: canContinue ? _goToApp : null,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                        vertical: SageDimens.md),
                    decoration: BoxDecoration(
                      color: canContinue
                          ? primary
                          : primary.withValues(alpha: 0.35),
                      borderRadius:
                          BorderRadius.circular(SageDimens.radiusSM + 4),
                    ),
                    child: Center(
                      child: Text(
                        'Continue',
                        style: GoogleFonts.hankenGrotesk(
                          fontSize: 15, fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: SageDimens.sm),

              // Skip
              Center(
                child: GestureDetector(
                  onTap: _goToApp,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        vertical: SageDimens.sm),
                    child: Text(
                      'I\'ll set this up later',
                      style: TextStyle(
                          fontSize: 13, color: textMuted,
                          decoration: TextDecoration.underline,
                          decorationColor: textMuted),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: SageDimens.xl),

            ],
          ),
        ),
      ),
    );
  }
}

// ─── Option card ──────────────────────────────────────────────────────────────

class _OptionCard extends StatelessWidget {
  const _OptionCard({
    required this.selected,
    required this.primary, required this.surface,
    required this.border, required this.textPrimary, required this.textMuted,
    required this.isDark, required this.icon,
    required this.title, required this.subtitle, required this.badge,
    required this.onTap,
  });

  final bool selected, isDark;
  final Color primary, surface, border, textPrimary, textMuted;
  final IconData icon;
  final String title, subtitle, badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(SageDimens.lg),
        decoration: BoxDecoration(
          color: selected
              ? primary.withValues(alpha: isDark ? 0.12 : 0.07)
              : surface,
          borderRadius: BorderRadius.circular(SageDimens.radiusXL),
          border: Border.all(
            color: selected ? primary : border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [

            // Icon box
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: SageDimens.iconBoxSize,
              height: SageDimens.iconBoxSize,
              decoration: BoxDecoration(
                color: selected
                    ? primary.withValues(alpha: 0.15)
                    : primary.withValues(alpha: 0.08),
                borderRadius:
                    BorderRadius.circular(SageDimens.iconBoxRadius),
              ),
              child: Icon(icon,
                  size: 20,
                  color: selected ? primary : primary.withValues(alpha: 0.6)),
            ),

            const SizedBox(width: SageDimens.md),

            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [

                  // Title row
                  Row(
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600,
                              color: textPrimary)),
                      const Spacer(),
                      // Selection indicator
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: 20, height: 20,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: selected ? primary : Colors.transparent,
                          border: Border.all(
                              color: selected ? primary : border,
                              width: 1.5),
                        ),
                        child: selected
                            ? const Icon(Icons.check_rounded,
                                size: 12, color: Colors.white)
                            : null,
                      ),
                    ],
                  ),

                  const SizedBox(height: 6),

                  Text(subtitle,
                      style: TextStyle(
                          fontSize: 13, height: 1.5, color: textMuted)),

                  const SizedBox(height: SageDimens.sm),

                  // Badge
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: isDark ? 0.15 : 0.08),
                      borderRadius:
                          BorderRadius.circular(SageDimens.radiusSM),
                    ),
                    child: Text(badge,
                        style: TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w500,
                            color: primary)),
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
