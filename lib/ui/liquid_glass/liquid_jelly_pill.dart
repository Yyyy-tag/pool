import 'package:flutter/material.dart';

import 'liquid_glass_surface.dart';

/// Pure single-surface Liquid Glass capsule matching the sculpted 3D beveled
/// translucent glass look (tinted directly via GLSL `u_tint` so the convex rim
/// refraction, inner caustic, outer meniscus, and 45° Fresnel highlight wrap
/// cleanly over the colored glass with zero transition or width-mismatch bugs).
class LiquidJellyPill extends StatelessWidget {
  final Color coreColor;
  final double coreOpacity;
  final Color foregroundColor;
  final Widget leading;
  final String label;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Listenable? repaint;
  final double maxWidth;
  final double contentScale;

  const LiquidJellyPill({
    super.key,
    required this.coreColor,
    required this.foregroundColor,
    required this.leading,
    required this.label,
    this.coreOpacity = 0.72,
    this.trailing,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
    this.repaint,
    this.maxWidth = 340,
    this.contentScale = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(999);
    final tint = coreColor.withValues(alpha: coreOpacity.clamp(0.15, 0.92));

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: LiquidGlassSurface(
        borderRadius: radius,
        repaint: repaint,
        style: LiquidGlassStyle.pill.copyWith(
          refractionHeight: 12.0,
          refractionAmount: 20.0,
          depthEffect: true,
          chromaticAberration: 0.25,
          blurRadius: 4.8,
          saturation: 1.32,
          brightness: 0.04,
          tintColor: tint,
          highlightStyle: LiquidHighlightStyle.specular,
          highlightAlpha: 0.96,
          highlightWidth: 1.45,
          shadowBlur: 18.0,
          shadowOpacity: 0.14,
          shadowOffset: const Offset(0, 6),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            splashColor: Colors.white.withValues(alpha: 0.22),
            highlightColor: Colors.white.withValues(alpha: 0.12),
            child: Padding(
              padding: padding,
              child: Transform.scale(
                scale: contentScale,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    leading,
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: foregroundColor,
                          height: 1.25,
                        ),
                      ),
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
