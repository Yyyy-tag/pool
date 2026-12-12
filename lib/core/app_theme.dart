import 'package:flutter/material.dart';

class AppTheme {
  // Campus Water & Electric Blue/Teal palette inspired by HBWE (水利电力)
  static const Color primarySeed = Color(0xFF1565C0);
  static const Color accentTeal = Color(0xFF00897B);
  // Spotless clean white-porcelain canvas (zero muddy fog, maximum glass contrast)
  static const Color surfaceBg = Color(0xFFF7F8FA);

  // Floating LiquidBottomTabs dock geometry so scrolling content clears the dock cleanly
  static const double floatingDockHeight = 62.0;
  static const double floatingDockMarginBottom = 10.0;

  /// Bottom clearance for scrollable lists / grids flowing behind the floating
  /// Liquid Glass dock (accounts for system navigation bar inset automatically).
  static double dockBottomClearance(BuildContext context, {double extra = 18.0}) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    return floatingDockHeight + floatingDockMarginBottom + safeBottom + extra;
  }

  // Unified hero banner palette & geometry (high-contrast white text, exact 172px tier height)
  static const double heroBannerHeight = 172.0;
  static const Color bannerGrades = Color(0xFF1565C0); // 学业·成绩 (水池主蓝)
  static const Color bannerExams = Color(0xFF00796B); // 学业·考试 (青碧绿)
  static const Color bannerSecondClass = Color(0xFF5E35B1); // 二课 (靛紫)

  static const List<Color> courseColors = [
    Color(0xFF1E88E5), // Ocean Blue
    Color(0xFF00897B), // Deep Teal
    Color(0xFF5E35B1), // Indigo Purple
    Color(0xFFEF6C00), // Warm Amber
    Color(0xFFD81B60), // Berry Rose
    Color(0xFF2E7D32), // Forest Green
    Color(0xFF00838F), // Cyan Slate
    Color(0xFF6D4C41), // Earth Brown
    Color(0xFF3949AB), // Royal Indigo
    Color(0xFF9E9D24), // Deep Olive
  ];

  static Color colorForCourse(String name) {
    if (name.isEmpty) return courseColors.first;
    var hash = 0;
    for (final code in name.codeUnits) {
      hash = ((hash << 5) - hash) + code;
    }
    return courseColors[hash.abs() % courseColors.length];
  }

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: primarySeed,
      brightness: Brightness.light,
      surface: Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: surfaceBg,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 18.5,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.25,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: const Color(0xFF0F172A).withValues(alpha: 0.04),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
            width: 1.0,
          ),
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: DividerThemeData(
        color: const Color(0xFF0F172A).withValues(alpha: 0.06),
        thickness: 0.8,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: const Color(0xFF0F172A).withValues(alpha: 0.08),
            width: 1.0,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: const Color(0xFF0F172A).withValues(alpha: 0.08),
            width: 1.0,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.white,
        selectedColor: scheme.primary.withValues(alpha: 0.12),
        side: BorderSide(color: const Color(0xFF0F172A).withValues(alpha: 0.08)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.65),
          side: BorderSide(color: const Color(0xFF0F294A).withValues(alpha: 0.12)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.white.withValues(alpha: 0.94),
        elevation: 6,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.08)),
        ),
        contentTextStyle: const TextStyle(
          color: Color(0xFF0F172A),
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        actionTextColor: scheme.primary,
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: primarySeed,
      brightness: Brightness.dark,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
        ),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
