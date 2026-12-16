import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import 'liquid_glass_physics.dart';
import 'liquid_glass_surface.dart';

/// Zero-slop, 120fps Flutter port of Kyant0/AndroidLiquidGlass `LiquidButton`:
/// - Responds on pixel 0 of touch-down with 1-Ticker spring bloom
/// - Lively hyperbolic rubber-band pull & directional stretch following your finger
/// - Pointer-tracking specular light sheen (both GPU shader & lightweight crystal modes)
/// - Cancels cleanly if user drags away to scroll without accidental triggers
class LiquidButton extends StatefulWidget {
  final VoidCallback? onTap;
  final Widget child;
  final Color? tintColor;
  final Color? surfaceColor;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry padding;
  final double? height;
  final double? width;
  final bool useBackdropShader;
  final bool enableHaptics;
  final double elevationOpacity;
  final Listenable? repaint;

  const LiquidButton({
    super.key,
    required this.onTap,
    required this.child,
    this.tintColor,
    this.surfaceColor,
    this.borderRadius,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    this.height,
    this.width,
    this.useBackdropShader = true,
    this.enableHaptics = true,
    this.elevationOpacity = 0.10,
    this.repaint,
  });

  @override
  State<LiquidButton> createState() => _LiquidButtonState();
}

class _LiquidButtonState extends State<LiquidButton>
    with SingleTickerProviderStateMixin {
  late final LiquidInteractiveController _interactive;
  late Listenable _surfaceRepaint;
  Size _lastSize = const Size(80, 40);
  int? _activePointer;
  Offset _downGlobal = Offset.zero;
  bool _tapCanceled = false;

  @override
  void initState() {
    super.initState();
    _interactive = LiquidInteractiveController(vsync: this);
    _rebuildRepaint();
  }

  void _rebuildRepaint() {
    final ext = widget.repaint;
    _surfaceRepaint =
        ext == null ? _interactive : Listenable.merge([_interactive, ext]);
  }

  @override
  void didUpdateWidget(covariant LiquidButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repaint != widget.repaint) {
      _rebuildRepaint();
    }
  }

  @override
  void dispose() {
    _interactive.dispose();
    super.dispose();
  }

  bool get _enabled => widget.onTap != null;

  void _onPointerDown(PointerDownEvent e) {
    if (!_enabled || _activePointer != null) return;
    _activePointer = e.pointer;
    _downGlobal = e.position;
    _tapCanceled = false;
    _interactive.onPointerDown(e.localPosition);
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer) return;
    _interactive.onPointerMove(e.localPosition);
    if ((e.position - _downGlobal).distance > 18.0) {
      _tapCanceled = true;
    }
  }

  void _onPointerUp(PointerUpEvent e) {
    if (e.pointer != _activePointer) return;
    _activePointer = null;
    _interactive.onPointerUp();
    if (!_tapCanceled && _enabled) {
      if (widget.enableHaptics) ShuichiHaptics.tick();
      widget.onTap?.call();
    }
  }

  void _onPointerCancel(PointerCancelEvent e) {
    if (e.pointer != _activePointer) return;
    _activePointer = null;
    _tapCanceled = true;
    _interactive.onPointerUp();
  }

  @override
  Widget build(BuildContext context) {
    final effectiveRadius =
        widget.borderRadius ?? BorderRadius.circular((widget.height ?? 44) / 2);

    final Color effectiveTint;
    if (widget.tintColor != null) {
      effectiveTint = widget.tintColor!.withValues(alpha: 0.78);
    } else if (widget.surfaceColor != null) {
      effectiveTint = widget.surfaceColor!;
    } else {
      effectiveTint = const Color(0x64F8FBFF);
    }

    final glassStyle = LiquidGlassStyle.pill.copyWith(
      refractionHeight: 11.0,
      refractionAmount: 16.0,
      chromaticAberration: 0.25,
      blurRadius: 4.0,
      tintColor: effectiveTint,
      highlightAlpha: widget.tintColor != null ? 0.80 : 0.94,
      shadowOpacity: _enabled ? widget.elevationOpacity : 0.02,
      shadowBlur: 14.0,
      shadowOffset: const Offset(0, 4),
    );

    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: AnimatedBuilder(
        animation: _interactive,
        builder: (context, _) {
          final press = _interactive.pressProgress;
          final tx = _interactive.rubberBandTranslation(_lastSize);
          final (sx, sy) = _interactive.interactiveScale(_lastSize);

          return LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.hasBoundedWidth && constraints.hasBoundedHeight) {
                _lastSize = Size(constraints.maxWidth, constraints.maxHeight);
              }

              Widget content = Padding(
                padding: widget.padding,
                child: Center(
                  widthFactor: 1.0,
                  heightFactor: 1.0,
                  child: widget.child,
                ),
              );
              if (widget.width != null || widget.height != null) {
                content = SizedBox(
                  width: widget.width,
                  height: widget.height,
                  child: Center(
                    child: Padding(padding: widget.padding, child: widget.child),
                  ),
                );
              }

              // Never wrap ImageFilter.shader in Transform.scale/translate (prevents Impeller UV shift):
              // apply tactile motion to inner content + pointer specular bloom when shader-backed,
              // and transform the lightweight glass container directly when non-shader.
              if (widget.useBackdropShader) {
                return Opacity(
                  opacity: _enabled ? 1.0 : 0.48,
                  child: LiquidGlassSurface(
                    borderRadius: effectiveRadius,
                    style: glassStyle,
                    pressPosition: _interactive.position,
                    pressProgress: press,
                    repaint: _surfaceRepaint,
                    child: Transform.translate(
                      offset: tx * 0.45,
                      child: Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.diagonal3Values(sx, sy, 1.0),
                        child: content,
                      ),
                    ),
                  ),
                );
              }

              return Opacity(
                opacity: _enabled ? 1.0 : 0.48,
                child: Transform.translate(
                  offset: tx,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.diagonal3Values(sx, sy, 1.0),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: effectiveRadius,
                        color: effectiveTint,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color.lerp(
                              effectiveTint,
                              Colors.white,
                              0.24 + 0.14 * press,
                            )!,
                            effectiveTint,
                          ],
                        ),
                        border: Border.all(
                          color: Colors.white
                              .withValues(alpha: 0.78 + 0.18 * press),
                          width: 1.05,
                        ),
                        boxShadow: [
                          if (_enabled && widget.elevationOpacity > 0)
                            BoxShadow(
                              color: (widget.tintColor ?? Colors.black)
                                  .withValues(
                                alpha: widget.elevationOpacity + 0.05 * press,
                              ),
                              blurRadius: 12 + 4 * press,
                              offset: const Offset(0, 4),
                            ),
                        ],
                      ),
                      child: content,
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
