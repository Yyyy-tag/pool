import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import 'liquid_glass_physics.dart';
import 'liquid_glass_surface.dart';

/// High-craft Flutter port of Kyant0/AndroidLiquidGlass `LiquidToggle`:
/// - Zero-slop raw pointer tracking (responds on pixel 0 of touch-down!)
/// - Single-Ticker 120fps spring + jelly squash/stretch
/// - Thumb morphs from crisp white capsule into a 100% transparent crystal
///   chromatic-dispersion magnifying water droplet ON TOP OF the track!
class LiquidToggle extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  const LiquidToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
  });

  @override
  State<LiquidToggle> createState() => _LiquidToggleState();
}

class _LiquidToggleState extends State<LiquidToggle>
    with SingleTickerProviderStateMixin {
  static const double _trackW = 60.0;
  static const double _trackH = 28.0;
  static const double _thumbW = 36.0;
  static const double _thumbH = 24.0;
  static const double _pad = 2.0;
  static const double _travel = _trackW - _thumbW - _pad * 2; // 20.0

  late final LiquidDampedDragController _drag;
  int? _activePointer;
  double _downX = 0.0;
  double _downGlobalX = 0.0;
  double _downGlobalY = 0.0;
  double _startFraction = 0.0;
  double _dragFraction = 0.0;
  bool _didDrag = false;

  @override
  void initState() {
    super.initState();
    _dragFraction = widget.value ? 1.0 : 0.0;
    _drag = LiquidDampedDragController(
      vsync: this,
      initialValue: _dragFraction,
      minValue: 0.0,
      maxValue: 1.0,
      initialScale: 1.0,
      pressedScale: 1.28,
      velocityDivisor: 16.0,
    );
  }

  @override
  void didUpdateWidget(covariant LiquidToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_activePointer == null && oldWidget.value != widget.value) {
      final target = widget.value ? 1.0 : 0.0;
      _dragFraction = target;
      _drag.animateToValue(target, pulseLens: true);
    }
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  bool get _enabled => widget.onChanged != null;

  void _onPointerDown(PointerDownEvent e) {
    if (!_enabled || _activePointer != null) return;
    _activePointer = e.pointer;
    _downX = e.localPosition.dx;
    _downGlobalX = e.position.dx;
    _downGlobalY = e.position.dy;
    _startFraction = widget.value ? 1.0 : 0.0;
    _dragFraction = _startFraction;
    _didDrag = false;
    _drag.press();
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer) return;
    // If enclosing ListView begins vertical scrolling while finger holds toggle,
    // immediately cancel press so the droplet never stays open or toggles accidentally!
    final globalDx = e.position.dx - _downGlobalX;
    final globalDy = e.position.dy - _downGlobalY;
    if (!_didDrag &&
        globalDy.abs() > 10.0 &&
        globalDy.abs() > globalDx.abs() * 1.2) {
      _onPointerEnd(e.pointer, canceled: true);
      return;
    }

    final dx = e.localPosition.dx - _downX;
    if (dx.abs() > 2.5) _didDrag = true;
    if (_didDrag) {
      _dragFraction = (_startFraction + dx / _travel).clamp(0.0, 1.0);
      _drag.dragTo(_dragFraction);
    }
  }

  void _onPointerEnd(int pointer, {required bool canceled}) {
    if (pointer != _activePointer) return;
    _activePointer = null;
    if (canceled) {
      _drag.release(snapTarget: widget.value ? 1.0 : 0.0);
      return;
    }
    final next = _didDrag ? (_dragFraction >= 0.5) : !widget.value;
    _dragFraction = next ? 1.0 : 0.0;
    _drag.release(snapTarget: _dragFraction);
    if (next != widget.value) {
      ShuichiHaptics.tick();
      widget.onChanged?.call(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeColor = widget.activeColor ?? const Color(0xFF34C759);
    final inactiveColor = const Color(0xFF64748B).withValues(alpha: 0.22);

    return Semantics(
      toggled: widget.value,
      enabled: _enabled,
      child: Opacity(
        opacity: _enabled ? 1.0 : 0.45,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: (e) => _onPointerEnd(e.pointer, canceled: false),
          onPointerCancel: (e) => _onPointerEnd(e.pointer, canceled: true),
          // Claim BOTH tap and horizontal drag in Flutter's gesture arena so
          // enclosing ListTile/InkWell never fires a duplicate tap or haptic!
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {},
            onHorizontalDragStart: (_) {},
            onHorizontalDragUpdate: (_) {},
            child: SizedBox(
              width: _trackW,
              height: _trackH,
              child: AnimatedBuilder(
                animation: _drag,
                builder: (context, _) {
                  final frac = _drag.value.clamp(0.0, 1.0);
                  final press = _drag.pressProgress;
                  final trackColor =
                      Color.lerp(inactiveColor, activeColor, frac)!;
                  final thumbLeft = _pad + _travel * frac;
                  final scaledW = _thumbW * _drag.jellyScaleX;
                  final scaledH = _thumbH * _drag.jellyScaleY;
                  final centerX = thumbLeft + _thumbW * 0.5;
                  final centerY = _trackH * 0.5;

                  // Pure crystal droplet mounted ONLY while pressed (identical
                  // 3-layer architecture to LiquidSegmentedControl — zero
                  // compositing flip, zero self-refracting shadow, 0px UV shift!)
                  final dropletStyle = LiquidGlassStyle.lensDroplet.copyWith(
                    refractionHeight: 5.0 * press,
                    refractionAmount: 9.0 * press,
                    chromaticAberration: 0.35 * press,
                    blurRadius: 0.0,
                    tintColor: Colors.white.withValues(alpha: 0.07 * press),
                    highlightStyle: LiquidHighlightStyle.specular,
                    highlightAlpha: 0.96 * press,
                    highlightWidth: 1.15,
                    shadowOpacity: 0.0,
                    shadowBlur: 0.0,
                    innerShadowBlur: 3.5 * press,
                    innerShadowOpacity: 0.06 * press,
                  );

                  return Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerLeft,
                    children: [
                      // 1. Capsule track
                      Container(
                        width: _trackW,
                        height: _trackH,
                        decoration: BoxDecoration(
                          color: trackColor,
                          borderRadius: BorderRadius.circular(_trackH / 2),
                          border: Border.all(
                            color: Colors.black.withValues(alpha: 0.05),
                            width: 0.5,
                          ),
                        ),
                      ),
                      // 2. Resting glossy white thumb (fades smoothly into droplet on press)
                      if (press < 0.98)
                        Positioned(
                          left: centerX - scaledW * 0.5,
                          top: centerY - scaledH * 0.5,
                          width: scaledW,
                          height: scaledH,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: (1.0 - press).clamp(0.0, 1.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius:
                                      BorderRadius.circular(scaledH * 0.5),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 0.8,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF0F172A)
                                          .withValues(alpha: 0.11),
                                      blurRadius: 6,
                                      offset: const Offset(0, 1.5),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      // 3. ON-TOP Crystal Magnifying GLSL Droplet (direct Positioned child of Stack,
                      //    always useShader: true, ZERO Transform above shader -> 0.0px UV shift!)
                      if (press > 0.02)
                        Positioned(
                          left: centerX - scaledW * 0.5,
                          top: centerY - scaledH * 0.5,
                          width: scaledW,
                          height: scaledH,
                          child: IgnorePointer(
                            child: LiquidGlassSurface(
                              borderRadius:
                                  BorderRadius.circular(scaledH * 0.5),
                              style: dropletStyle,
                              repaint: _drag,
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Clean drop-in replacement for [SwitchListTile.adaptive] powered by [LiquidToggle].
/// Keeps the row crisp without dimming/darkening the entire tile when toggled.
class LiquidSwitchTile extends StatelessWidget {
  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? contentPadding;
  final bool dense;
  final Color? activeColor;

  const LiquidSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.leading,
    this.contentPadding,
    this.dense = false,
    this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
      ),
      child: ListTile(
        dense: dense,
        contentPadding: contentPadding,
        splashColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        leading: leading,
        title: title,
        subtitle: subtitle,
        trailing: LiquidToggle(
          value: value,
          onChanged: onChanged,
          activeColor: activeColor ?? theme.colorScheme.primary,
        ),
        onTap: onChanged != null
            ? () {
                ShuichiHaptics.tick();
                onChanged!(!value);
              }
            : null,
      ),
    );
  }
}
