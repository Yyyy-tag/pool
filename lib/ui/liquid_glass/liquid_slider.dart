import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'liquid_glass_physics.dart';
import 'liquid_glass_surface.dart';

/// High-craft Flutter port of Kyant0/AndroidLiquidGlass `LiquidSlider`:
/// - Zero-slop raw pointer tracking (responds immediately on pixel 0 of touch-down!)
/// - Continuous 120fps liquid thumb glide with 1-Ticker jelly squash/stretch
/// - Thumb morphs from glossy white capsule into a 100% transparent crystal
///   chromatic-dispersion magnifying water droplet ON TOP OF the track!
class LiquidSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final Color? accentColor;
  final double trackHeight;

  const LiquidSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.accentColor,
    this.trackHeight = 7.0,
  });

  @override
  State<LiquidSlider> createState() => _LiquidSliderState();
}

class _LiquidSliderState extends State<LiquidSlider>
    with SingleTickerProviderStateMixin {
  static const double _thumbW = 38.0;
  static const double _thumbH = 22.0;

  late final LiquidDampedDragController _drag;
  int? _activePointer;
  double _trackWidth = 200.0;
  double _dragRawValue = 0.0;
  double _lastEmitted = 0.0;

  @override
  void initState() {
    super.initState();
    _dragRawValue = widget.value.clamp(widget.min, widget.max);
    _lastEmitted = _quantize(_dragRawValue);
    _drag = LiquidDampedDragController(
      vsync: this,
      initialValue: _dragRawValue,
      minValue: widget.min,
      maxValue: widget.max,
      initialScale: 1.0,
      pressedScale: 1.32,
      velocityDivisor: 8.5,
    );
  }

  @override
  void didUpdateWidget(covariant LiquidSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    final clamped = widget.value.clamp(widget.min, widget.max);
    if (_activePointer == null && (clamped - _drag.targetValue).abs() > 1e-4) {
      _dragRawValue = clamped;
      _lastEmitted = _quantize(clamped);
      _drag.springTo(clamped);
    }
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  double _quantize(double raw) {
    final clamped = raw.clamp(widget.min, widget.max);
    final divs = widget.divisions;
    if (divs == null || divs <= 0) return clamped;
    final step = (widget.max - widget.min) / divs;
    final snapped = widget.min + ((clamped - widget.min) / step).round() * step;
    return snapped.clamp(widget.min, widget.max);
  }

  double _valueForX(double localX) {
    final usable = math.max(_trackWidth - _thumbW, 1.0);
    final frac = ((localX - _thumbW / 2) / usable).clamp(0.0, 1.0);
    return widget.min + (widget.max - widget.min) * frac;
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_activePointer != null) return;
    _activePointer = e.pointer;
    final raw = _valueForX(e.localPosition.dx);
    _dragRawValue = raw;
    _drag.press();
    _drag.dragTo(raw);

    final quantized = _quantize(raw);
    if ((quantized - _lastEmitted).abs() > 1e-4) {
      _lastEmitted = quantized;
      widget.onChanged(quantized);
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer) return;
    final raw = _valueForX(e.localPosition.dx);
    _dragRawValue = raw;
    // Continuous 1:1 silky glide (zero step stutter!)
    _drag.dragTo(raw);

    final quantized = _quantize(raw);
    if ((quantized - _lastEmitted).abs() > 1e-4) {
      _lastEmitted = quantized;
      widget.onChanged(quantized);
    }
  }

  void _onPointerEnd(int pointer, {required bool canceled}) {
    if (pointer != _activePointer) return;
    _activePointer = null;
    final snapped = _quantize(_dragRawValue);
    _dragRawValue = snapped;
    _drag.release(snapTarget: snapped);
    if (!canceled && (snapped - _lastEmitted).abs() > 1e-4) {
      _lastEmitted = snapped;
      widget.onChanged(snapped);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accentColor ?? Theme.of(context).colorScheme.primary;
    final trackBg = const Color(0xFF64748B).withValues(alpha: 0.18);
    final trackRadius = BorderRadius.circular(widget.trackHeight / 2);

    return LayoutBuilder(
      builder: (context, constraints) {
        _trackWidth = math.max(constraints.maxWidth, 1.0);

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: (e) => _onPointerEnd(e.pointer, canceled: false),
          onPointerCancel: (e) => _onPointerEnd(e.pointer, canceled: true),
          // Claim pan gestures so modal bottom sheets / scrollables never steal slider drags
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onPanStart: (_) {},
            onPanUpdate: (_) {},
            child: SizedBox(
              height: 46,
              child: AnimatedBuilder(
                animation: _drag,
                builder: (context, _) {
                  final progress = _drag.progress;
                  final press = _drag.pressProgress;
                  final usable = math.max(_trackWidth - _thumbW, 1.0);
                  final thumbLeft = (usable * progress).clamp(0.0, usable).toDouble();
                  final activeW =
                      (thumbLeft + _thumbW / 2).clamp(0.0, _trackWidth).toDouble();

                  final thumbStyle = LiquidGlassStyle.lensDroplet.copyWith(
                    chromaticAberration: 0.55 * press,
                    blurRadius: 0.0,
                    tintColor: Colors.white.withValues(
                      alpha: (1.0 - press * 0.88).clamp(0.12, 1.0),
                    ),
                    highlightStyle: press > 0.2
                        ? LiquidHighlightStyle.specular
                        : LiquidHighlightStyle.ambient,
                    highlightAlpha: 0.55 + 0.43 * press,
                    highlightWidth: 1.25,
                    shadowBlur: 9.0 + 6.0 * press,
                    shadowOpacity: 0.12 + 0.06 * press,
                    shadowOffset: const Offset(0, 2.5),
                    innerShadowBlur: 4.5 * press,
                    innerShadowOpacity: 0.07 * press,
                  );

                  return Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerLeft,
                    children: [
                      // Inactive capsule track
                      Container(
                        height: widget.trackHeight,
                        width: _trackWidth,
                        decoration: BoxDecoration(
                          color: trackBg,
                          borderRadius: trackRadius,
                        ),
                      ),
                      // Active luminous track
                      Container(
                        height: widget.trackHeight,
                        width: activeW,
                        decoration: BoxDecoration(
                          borderRadius: trackRadius,
                          gradient: LinearGradient(
                            colors: [
                              accent.withValues(alpha: 0.82),
                              accent,
                            ],
                          ),
                        ),
                      ),
                      // Step dots aligned precisely to thumb center travel range
                      if (widget.divisions != null &&
                          widget.divisions! > 1 &&
                          widget.divisions! <= 25)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: _thumbW / 2 - 1.5,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children:
                                    List.generate(widget.divisions! + 1, (i) {
                                  final tickFrac = i / widget.divisions!;
                                  final active = tickFrac <= progress + 0.001;
                                  return Container(
                                    width: 2.5,
                                    height: 2.5,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: active
                                          ? Colors.white.withValues(alpha: 0.65)
                                          : accent.withValues(alpha: 0.28),
                                    ),
                                  );
                                }),
                              ),
                            ),
                          ),
                        ),
                      // ON-TOP Crystal Magnifying Chromatic Droplet Thumb
                      Positioned(
                        left: thumbLeft,
                        child: Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.diagonal3Values(
                            _drag.jellyScaleX,
                            _drag.jellyScaleY,
                            1.0,
                          ),
                          child: SizedBox(
                            width: _thumbW,
                            height: _thumbH,
                            child: LiquidGlassSurface(
                              borderRadius: BorderRadius.circular(_thumbH / 2),
                              style: thumbStyle,
                              useShader: false,
                              repaint: _drag,
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
