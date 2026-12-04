import 'package:flutter/material.dart';

/// Sadeed's centralized design tokens inspired by the official logo:
/// Deep Forest Green, Muted Champagne Gold, Warm Ivory, Soft Sage, Charcoal.
abstract final class SadeedColors {
  // Surfaces & Backgrounds
  static const Color warmIvory = Color(0xFFFAF6EE);
  static const Color purePaper = Color(0xFFFFFDF8);
  static const Color recessedIvory = Color(0xFFF3EDE0);
  static const Color softSage = Color(0xFFE7EFE9);
  static const Color softSageHover = Color(0xFFDCE7DF);

  // Brand Primary & Accents
  static const Color deepForestGreen = Color(0xFF143B31);
  static const Color deepForestDark = Color(0xFF0E2B23);
  static const Color deepForestSoft = Color(0xFF1E4F42);
  static const Color champagneGold = Color(0xFFC4974C);
  static const Color champagneGoldDark = Color(0xFF946C2B);
  static const Color champagneGoldTint = Color(0xFFF6EEDF);

  // Typography & Ink
  static const Color charcoal = Color(0xFF1E2623);
  static const Color charcoalSecondary = Color(0xFF525D58);
  static const Color charcoalTertiary = Color(0xFF7D8882);
  static const Color sageMuted = Color(0xFF5B756A);

  // Borders & Dividers
  static const Color hairlineBorder = Color(0xFFE4DDD0);
  static const Color sageBorder = Color(0xFFCDE0D4);
  static const Color goldBorder = Color(0xFFE2CCA4);

  // Semantic Status (calm, low-glare)
  static const Color successGreen = Color(0xFF266549);
  static const Color successTint = Color(0xFFE6F2EC);
  static const Color warningAmber = Color(0xFF9B6B20);
  static const Color warningTint = Color(0xFFFBF2E0);
  static const Color errorCrimson = Color(0xFFA63A3A);
  static const Color errorTint = Color(0xFFFBEEEE);
  static const Color infoTeal = Color(0xFF2B5B6B);
  static const Color infoTint = Color(0xFFE7F1F4);
}

abstract final class SadeedSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
}

abstract final class SadeedRadii {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 18;
  static const double xl = 24;
  static const double pill = 28;
}

abstract final class SadeedTheme {
  static ThemeData lightTheme() {
    const colorScheme = ColorScheme(
      brightness: Brightness.light,
      primary: SadeedColors.deepForestGreen,
      onPrimary: Colors.white,
      primaryContainer: SadeedColors.softSage,
      onPrimaryContainer: SadeedColors.deepForestDark,
      secondary: SadeedColors.champagneGold,
      onSecondary: Colors.white,
      secondaryContainer: SadeedColors.champagneGoldTint,
      onSecondaryContainer: SadeedColors.champagneGoldDark,
      tertiary: SadeedColors.sageMuted,
      onTertiary: Colors.white,
      tertiaryContainer: SadeedColors.recessedIvory,
      onTertiaryContainer: SadeedColors.charcoal,
      error: SadeedColors.errorCrimson,
      onError: Colors.white,
      errorContainer: SadeedColors.errorTint,
      onErrorContainer: SadeedColors.errorCrimson,
      surface: SadeedColors.purePaper,
      onSurface: SadeedColors.charcoal,
      surfaceContainerHighest: SadeedColors.recessedIvory,
      onSurfaceVariant: SadeedColors.charcoalSecondary,
      outline: SadeedColors.hairlineBorder,
      outlineVariant: SadeedColors.hairlineBorder,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: SadeedColors.warmIvory,
      dividerColor: SadeedColors.hairlineBorder,
      dividerTheme: const DividerThemeData(
        color: SadeedColors.hairlineBorder,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: SadeedColors.warmIvory,
        surfaceTintColor: Colors.transparent,
        foregroundColor: SadeedColors.charcoal,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: SadeedColors.charcoal,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        iconTheme: IconThemeData(color: SadeedColors.charcoal, size: 22),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: SadeedColors.purePaper,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: SadeedColors.softSage,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected
                ? SadeedColors.deepForestGreen
                : SadeedColors.charcoalTertiary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: isSelected
                ? SadeedColors.deepForestGreen
                : SadeedColors.charcoalTertiary,
          );
        }),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: SadeedColors.purePaper,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SadeedRadii.lg),
          side: const BorderSide(color: SadeedColors.hairlineBorder),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: SadeedColors.deepForestGreen,
          foregroundColor: Colors.white,
          disabledBackgroundColor: SadeedColors.hairlineBorder,
          disabledForegroundColor: SadeedColors.charcoalTertiary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SadeedRadii.md),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: SadeedColors.deepForestGreen,
          side: const BorderSide(color: SadeedColors.sageBorder, width: 1.2),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SadeedRadii.md),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: SadeedColors.deepForestGreen,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SadeedRadii.sm),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: SadeedColors.deepForestGreen,
        foregroundColor: Colors.white,
        elevation: 1,
        highlightElevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SadeedRadii.lg),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: SadeedColors.purePaper,
        hintStyle: const TextStyle(
          color: SadeedColors.charcoalTertiary,
          fontSize: 13.5,
        ),
        labelStyle: const TextStyle(
          color: SadeedColors.charcoalSecondary,
          fontSize: 13.5,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SadeedRadii.md),
          borderSide: const BorderSide(color: SadeedColors.hairlineBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SadeedRadii.md),
          borderSide: const BorderSide(color: SadeedColors.hairlineBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SadeedRadii.md),
          borderSide: const BorderSide(
            color: SadeedColors.deepForestGreen,
            width: 1.4,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: SadeedColors.softSage,
        labelStyle: const TextStyle(
          color: SadeedColors.deepForestGreen,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        side: const BorderSide(color: SadeedColors.sageBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SadeedRadii.pill),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: SadeedColors.purePaper,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SadeedRadii.xl),
          side: const BorderSide(color: SadeedColors.hairlineBorder),
        ),
        titleTextStyle: const TextStyle(
          color: SadeedColors.charcoal,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: const TextStyle(
          color: SadeedColors.charcoalSecondary,
          fontSize: 14,
          height: 1.5,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: SadeedColors.warmIvory,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: SadeedColors.purePaper,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SadeedRadii.md),
          side: const BorderSide(color: SadeedColors.hairlineBorder),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: SadeedColors.deepForestGreen,
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SadeedRadii.md),
        ),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: SadeedColors.deepForestGreen,
        unselectedLabelColor: SadeedColors.charcoalTertiary,
        indicatorColor: SadeedColors.deepForestGreen,
        dividerColor: SadeedColors.hairlineBorder,
        labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        unselectedLabelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: SadeedColors.deepForestGreen,
        linearTrackColor: SadeedColors.softSage,
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          color: SadeedColors.charcoal,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          height: 1.35,
        ),
        titleLarge: TextStyle(
          color: SadeedColors.charcoal,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          height: 1.35,
        ),
        titleMedium: TextStyle(
          color: SadeedColors.charcoal,
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        bodyLarge: TextStyle(
          color: SadeedColors.charcoal,
          fontSize: 15,
          height: 1.6,
        ),
        bodyMedium: TextStyle(
          color: SadeedColors.charcoalSecondary,
          fontSize: 13.5,
          height: 1.55,
        ),
        bodySmall: TextStyle(
          color: SadeedColors.charcoalTertiary,
          fontSize: 12,
          height: 1.45,
        ),
      ),
    );
  }
}
