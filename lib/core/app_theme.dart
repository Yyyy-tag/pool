import 'package:flutter/material.dart';

class AppTheme {
  // Campus Water & Electric Blue/Teal palette inspired by HBWE (水利电力)
  static const Color primarySeed = Color(0xFF1565C0);
  static const Color accentTeal = Color(0xFF00897B);
  static const Color surfaceBg = Color(0xFFF4F7FB);

  // Unified flat solid hero banner palette & geometry (high-contrast white text, no gradients)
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
    Color(0xFFC0CA33), // Lime Olive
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
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0.5,
        shadowColor: Colors.black.withValues(alpha: 0.05),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.055)),
        ),
        margin: EdgeInsets.zero,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        elevation: 4,
        indicatorColor: scheme.primaryContainer,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          );
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF1F5F9),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.white,
        elevation: 6,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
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
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        margin: EdgeInsets.zero,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
