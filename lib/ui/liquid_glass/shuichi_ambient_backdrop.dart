import 'package:flutter/material.dart';

/// Clean, pure white backdrop canvas for 水池 (Shuichi).
/// Keeps every page spotless and free of muddy colored ambient fog so vibrant
/// course cards, semantic banners, and floating Liquid Glass surfaces stand out
/// with crisp gallery clarity.
class ShuichiAmbientBackdrop extends StatelessWidget {
  final Color primaryGlow;
  final Color secondaryGlow;
  final Color baseColor;
  final Widget child;

  const ShuichiAmbientBackdrop({
    super.key,
    this.primaryGlow = const Color(0xFF0EA5E9),
    this.secondaryGlow = const Color(0xFF6366F1),
    this.baseColor = const Color(0xFFF7F8FA),
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: baseColor,
      child: child,
    );
  }
}
