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
    Color(0xFF2563EB), // 1. Cobalt Blue (221°)
    Color(0xFF0D9488), // 2. Deep Teal (175°)
    Color(0xFFEA580C), // 3. Tangerine Orange (21°)
    Color(0xFF7C3AED), // 4. Royal Violet (262°)
    Color(0xFFE11D48), // 5. Berry Rose (347°)
    Color(0xFF16A34A), // 6. Emerald Green (142°)
    Color(0xFF0284C7), // 7. Cerulean Sky (200°)
    Color(0xFFC026D3), // 8. Orchid Fuchsia (292°)
    Color(0xFFD97706), // 9. Warm Amber (32°)
    Color(0xFF0891B2), // 10. Lagoon Cyan (192°)
    Color(0xFF4F46E5), // 11. Indigo Blue (243°)
    Color(0xFFDB2777), // 12. Cherry Pink (333°)
    Color(0xFF65A30D), // 13. Lime Moss (85°)
    Color(0xFFDC2626), // 14. Coral Red (0°)
    Color(0xFF059669), // 15. Jade Mint (160°)
    Color(0xFF9333EA), // 16. Amethyst Purple (271°)
    Color(0xFF8D5524), // 17. Warm Cocoa (28°)
    Color(0xFF475569), // 18. Cool Slate
    Color(0xFFB45309), // 19. Ochre Bronze (32° deep)
    Color(0xFF9D174D), // 20. Plum Wine (335° deep)
  ];

  static int _stableCourseHash(String name) {
    // 32-bit FNV-1a hash for uniform dispersion across short Chinese course names
    var hash = 0x811c9dc5;
    for (final code in name.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }

  /// Assigns deterministic, collision-free colors across all unique courses in a
  /// timetable so up to 20 distinct courses in one semester NEVER repeat colors,
  /// while the same course always keeps the same color across every week/view.
  static Map<String, Color> buildCourseColorMap(Iterable<String> names) {
    final unique = <String>{};
    for (final raw in names) {
      final n = raw.trim();
      if (n.isNotEmpty) unique.add(n);
    }
    final sorted = unique.toList()..sort();
    final usedIndices = <int>{};
    final result = <String, Color>{};
    final len = courseColors.length;

    for (final name in sorted) {
      var idx = _stableCourseHash(name) % len;
      if (usedIndices.length < len) {
        // Step 7 is coprime to 20, spreading any hash collision far apart in hue
        while (usedIndices.contains(idx)) {
          idx = (idx + 7) % len;
        }
        usedIndices.add(idx);
      }
      result[name] = courseColors[idx];
    }
    return result;
  }

  static Color colorForCourse(
    String name, {
    Map<String, Color>? colorMap,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return courseColors.first;
    final mapped = colorMap?[trimmed];
    if (mapped != null) return mapped;
    return courseColors[_stableCourseHash(trimmed) % courseColors.length];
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
