import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

// ─── Sage Daylight color tokens ──────────────────────────────────────────────
// Sourced from sage_daylight/DESIGN.md
class SageColors {
  SageColors._();

  // ── Light palette ────────────────────────────────────────────────────────
  static const background = Color(0xFFF7FAF5);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceLow = Color(0xFFF1F4F0);
  static const surfaceContainer = Color(0xFFECEFEA);
  static const border = Color(0xFFC5C8BC);
  static const borderStrong = Color(0xFF75786E);

  static const primary = Color(0xFF526442);
  static const primaryMid = Color(0xFF9CAF88);
  static const primaryLight = Color(0xFFD5E9BF);
  static const onPrimary = Color(0xFFFFFFFF);
  static const onPrimaryContainer = Color(0xFF324224);

  static const textPrimary = Color(0xFF191C1A);
  static const textSecondary = Color(0xFF44483F);
  static const textMuted = Color(0xFF75786E);

  static const error = Color(0xFFBA1A1A);
  static const errorLight = Color(0xFFFFDAD6);

  // ── Dark palette (warm dark) ─────────────────────────────────────────────
  static const darkBackground = Color(0xFF191C18);
  static const darkSurface = Color(0xFF1F221E);
  static const darkSurfaceLow = Color(0xFF252824);
  static const darkBorder = Color(0xFF3A3D37);
  static const darkBorderStrong = Color(0xFF55584F);

  static const darkPrimary = Color(0xFFB9CDA4);
  static const darkPrimaryMid = Color(0xFF9CAF88);
  static const darkOnPrimary = Color(0xFF233516);

  static const darkTextPrimary = Color(0xFFE4E8DF);
  static const darkTextSecondary = Color(0xFFC5C8BC);
  static const darkTextMuted = Color(0xFF737A6D);

  static const darkError = Color(0xFFFFB4AB);
  static const darkErrorContainer = Color(0xFF93000A);

  // ── Semantic: warning / bill-due (amber family) ──────────────────────────
  // Extracted from inline Color(0xFF…) literals so screens never hardcode.
  static const warning            = Color(0xFFD97706); // progress > 80%, alerts
  static const warningSurface     = Color(0xFFFFF8EE); // bill-alert bg (light)
  static const warningBorder      = Color(0xFFF5E0B8); // bill-alert border (light)
  static const warningText        = Color(0xFF7A4900); // bill-alert text (light)
  static const darkWarningSurface = Color(0xFF2A2218);
  static const darkWarningBorder  = Color(0xFF4A3A20);
  static const darkWarningText    = Color(0xFFE8C87A);

  // Dark primary container — used by the dark theme + chips.
  static const darkPrimaryContainer = Color(0xFF3B4C2C);

  // ── Onboarding illustration accents (decorative, per intro slide) ─────────
  static const introAccent1 = primary;           // brand green
  static const introAccent2 = Color(0xFF3A5C7A);  // blue
  static const introAccent3 = Color(0xFF7A4E2D);  // terracotta
}

// ─── Typography ───────────────────────────────────────────────────────────────
class SageTextStyles {
  SageTextStyles._();

  static TextStyle headlineXL(Color color) => GoogleFonts.hankenGrotesk(
        fontSize: 40,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.02 * 40,
        height: 1.2,
        color: color,
      );

  static TextStyle headlineLG(Color color) => GoogleFonts.hankenGrotesk(
        fontSize: 32,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.01 * 32,
        height: 1.25,
        color: color,
      );

  static TextStyle headlineMD(Color color) => GoogleFonts.hankenGrotesk(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: color,
      );

  static TextStyle bodyLG(Color color) => GoogleFonts.hankenGrotesk(
        fontSize: 18,
        fontWeight: FontWeight.w400,
        height: 1.55,
        color: color,
      );

  static TextStyle bodyMD(Color color) => GoogleFonts.hankenGrotesk(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: color,
      );

  static TextStyle bodySM(Color color) => GoogleFonts.hankenGrotesk(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.42,
        color: color,
      );

  static TextStyle labelMD(Color color) => GoogleFonts.hankenGrotesk(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.02 * 14,
        height: 1.14,
        color: color,
      );

  static TextStyle labelSM(Color color) => GoogleFonts.hankenGrotesk(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.04 * 12,
        height: 1.33,
        color: color,
      );
}

// ─── Theme factory ────────────────────────────────────────────────────────────
class SageTheme {
  SageTheme._();

  static ThemeData get light {
    final base = ThemeData(useMaterial3: true);
    return base.copyWith(
      colorScheme: const ColorScheme.light(
        primary: SageColors.primary,
        onPrimary: SageColors.onPrimary,
        primaryContainer: SageColors.primaryLight,
        onPrimaryContainer: SageColors.onPrimaryContainer,
        surface: SageColors.surface,
        onSurface: SageColors.textPrimary,
        onSurfaceVariant: SageColors.textSecondary,
        outline: SageColors.border,
        outlineVariant: SageColors.surfaceLow,
        error: SageColors.error,
        onError: SageColors.onPrimary,
        errorContainer: SageColors.errorLight,
      ),
      scaffoldBackgroundColor: SageColors.background,
      textTheme: _textTheme(SageColors.textPrimary),
      appBarTheme: AppBarTheme(
        backgroundColor: SageColors.background,
        foregroundColor: SageColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: GoogleFonts.hankenGrotesk(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.01 * 20,
          color: SageColors.primary,
        ),
      ),
      cardTheme: CardThemeData(
        color: SageColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: SageColors.border),
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: const DividerThemeData(
        color: SageColors.border,
        thickness: 1,
        space: 1,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: SageColors.surface,
        selectedItemColor: SageColors.primary,
        unselectedItemColor: SageColors.textMuted,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle: GoogleFonts.hankenGrotesk(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.04 * 11,
        ),
        unselectedLabelStyle: GoogleFonts.hankenGrotesk(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.04 * 11,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: SageColors.primaryLight.withValues(alpha: 0.5),
        labelStyle: GoogleFonts.hankenGrotesk(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: SageColors.primary,
        ),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
    );
  }

  static ThemeData get dark {
    final base = ThemeData(useMaterial3: true, brightness: Brightness.dark);
    return base.copyWith(
      colorScheme: const ColorScheme.dark(
        primary: SageColors.darkPrimary,
        onPrimary: SageColors.darkOnPrimary,
        primaryContainer: SageColors.darkPrimaryContainer,
        onPrimaryContainer: SageColors.darkPrimary,
        surface: SageColors.darkSurface,
        onSurface: SageColors.darkTextPrimary,
        onSurfaceVariant: SageColors.darkTextSecondary,
        outline: SageColors.darkBorder,
        outlineVariant: SageColors.darkSurfaceLow,
        error: SageColors.darkError,
        errorContainer: SageColors.darkErrorContainer,
      ),
      scaffoldBackgroundColor: SageColors.darkBackground,
      textTheme: _textTheme(SageColors.darkTextPrimary),
      appBarTheme: AppBarTheme(
        backgroundColor: SageColors.darkBackground,
        foregroundColor: SageColors.darkTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: GoogleFonts.hankenGrotesk(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.01 * 20,
          color: SageColors.darkPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: SageColors.darkSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: SageColors.darkBorder),
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: const DividerThemeData(
        color: SageColors.darkBorder,
        thickness: 1,
        space: 1,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: SageColors.darkSurface,
        selectedItemColor: SageColors.darkPrimary,
        unselectedItemColor: SageColors.darkTextMuted,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle: GoogleFonts.hankenGrotesk(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.04 * 11,
        ),
        unselectedLabelStyle: GoogleFonts.hankenGrotesk(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.04 * 11,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: SageColors.darkPrimaryContainer,
        labelStyle: GoogleFonts.hankenGrotesk(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: SageColors.darkPrimary,
        ),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
    );
  }

  static TextTheme _textTheme(Color color) {
    return TextTheme(
      displayLarge: GoogleFonts.hankenGrotesk(
          fontSize: 40, fontWeight: FontWeight.w700, color: color),
      headlineLarge: GoogleFonts.hankenGrotesk(
          fontSize: 32, fontWeight: FontWeight.w600, color: color),
      headlineMedium: GoogleFonts.hankenGrotesk(
          fontSize: 24, fontWeight: FontWeight.w600, color: color),
      headlineSmall: GoogleFonts.hankenGrotesk(
          fontSize: 20, fontWeight: FontWeight.w600, color: color),
      titleLarge: GoogleFonts.hankenGrotesk(
          fontSize: 18, fontWeight: FontWeight.w600, color: color),
      titleMedium: GoogleFonts.hankenGrotesk(
          fontSize: 16, fontWeight: FontWeight.w500, color: color),
      titleSmall: GoogleFonts.hankenGrotesk(
          fontSize: 14, fontWeight: FontWeight.w600, color: color),
      bodyLarge: GoogleFonts.hankenGrotesk(
          fontSize: 16, fontWeight: FontWeight.w400, color: color),
      bodyMedium: GoogleFonts.hankenGrotesk(
          fontSize: 14, fontWeight: FontWeight.w400, color: color),
      bodySmall: GoogleFonts.hankenGrotesk(
          fontSize: 12, fontWeight: FontWeight.w400, color: color),
      labelLarge: GoogleFonts.hankenGrotesk(
          fontSize: 14, fontWeight: FontWeight.w600, color: color),
      labelMedium: GoogleFonts.hankenGrotesk(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.5,
          color: color),
      labelSmall: GoogleFonts.hankenGrotesk(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.5,
          color: color),
    );
  }
}

// ─── Responsive layout helper ────────────────────────────────────────────────
// SageDimens holds fixed design tokens (spacing, radii, font sizes).
// SageLayout holds values that genuinely depend on screen real estate.
// Rule: if a value is a design decision → SageDimens.
//       if a value changes because the screen is physically bigger → SageLayout.
class SageLayout {
  SageLayout._();

  // Screen size breakpoints (logical pixels, portrait width)
  static bool isSmall(BuildContext context) =>
      MediaQuery.sizeOf(context).height < 700;   // iPhone SE etc.
  static bool isLarge(BuildContext context) =>
      MediaQuery.sizeOf(context).height > 900;   // Pro Max, Plus

  /// Card height for the account summary slider.
  /// On a small phone the card would dominate the screen; scale it down.
  static double accountCardHeight(BuildContext context) {
    if (isSmall(context)) return 148.0;
    if (isLarge(context)) return 176.0;
    return SageDimens.accountCardHeight; // 164 — standard
  }

  /// Hero amount font size on the summary card.
  /// Scale down slightly on narrow phones so it never clips.
  static double heroFontSize(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w < 380) return 34.0;
    return SageDimens.fontHeroAmount; // 40
  }

  /// Horizontal screen margin.
  /// Stays 20 on phones; could increase on tablets in the future.
  static double screenMargin(BuildContext context) => SageDimens.lg;
}

// ─── Design dimensions ────────────────────────────────────────────────────────
// Single source of truth for spacing, radii, and component sizes.
// Use these everywhere instead of magic numbers.
class SageDimens {
  SageDimens._();

  // ── Spacing (8 px base unit from DESIGN.md) ──────────────────────────────
  static const double xs      =  8.0;   // tight gaps, icon padding
  static const double sm      = 12.0;   // between related items
  static const double md      = 16.0;   // internal card gaps
  static const double lg      = 20.0;   // screen horizontal margin
  static const double xl      = 24.0;   // between sections (small)
  static const double xxl     = 28.0;   // between sections (large)
  static const double section = 32.0;   // major section breaks

  // ── Border radius ─────────────────────────────────────────────────────────
  static const double radiusSM   =  8.0;  // chips, buttons, small containers
  static const double radiusMD   = 12.0;  // medium containers
  static const double radiusLG   = 16.0;  // alert banners
  static const double radiusXL   = 24.0;  // cards (signature Sage shape)

  // ── Component sizes ───────────────────────────────────────────────────────
  static const double cardPadding       = 20.0;
  static const double accountCardHeight = 164.0;
  static const double avatarRadius      =  18.0;
  static const double iconBoxSize       =  40.0;
  static const double iconBoxRadius     =  12.0;
  static const double progressBarHeight =   5.0;

  // ── Account slider ────────────────────────────────────────────────────────
  // 0.88 means the active card takes 88% of screen width,
  // leaving ~6% peeking on each side to hint at swipeability.
  static const double cardViewportFraction = 0.88;

  // ── Amount font sizes (used with numStyle()) ──────────────────────────────
  static const double fontHeroAmount =  40.0; // home screen total spend
  static const double fontCardAmount =  22.0; // account summary cards
  static const double fontListAmount =  14.0; // transaction rows
}
