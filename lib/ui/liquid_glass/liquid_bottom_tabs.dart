import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import 'liquid_glass_physics.dart';
import 'liquid_glass_surface.dart';

/// Descriptor for a single item inside [LiquidBottomTabs].
@immutable
class LiquidTabItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final Color? accentColor;

  const LiquidTabItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.accentColor,
  });
}

/// High-craft Flutter port of Kyant0/AndroidLiquidGlass `LiquidBottomTabs`:
/// - Zero-slop raw pointer tracking (responds on pixel 0 of touch-down!)
/// - Single-Ticker 120fps damped spring + velocity-coupled jelly squash/stretch
/// - Magnifying crystal-clear chromatic-dispersion droplet rendered ON TOP OF
///   tab icons & labels while pressed/dragging so icons genuinely magnify, bend,
///   and prism-disperse right through the water droplet!
class LiquidBottomTabs extends StatefulWidget {
  final List<LiquidTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Color? accentColor;
  final double height;
  final Listenable? repaintListenable;

  const LiquidBottomTabs({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.accentColor,
    this.height = 62.0,
    this.repaintListenable,
  });

  @override
  State<LiquidBottomTabs> createState() => _LiquidBottomTabsState();
}

class _LiquidBottomTabsState extends State<LiquidBottomTabs>
    with TickerProviderStateMixin {
  static const double _innerPad = 4.0;

  late LiquidDampedDragController _drag;
  late Listenable _surfaceRepaint;

  int? _activePointer;
  double _downX = 0.0;
  double _lastX = 0.0;
  int _lastMoveMicros = 0;
  double _fingerVelocityPx = 0.0;
  double _startSlot = 0.0;
  bool _hasDragged = false;
  int _lastHapticIdx = -1;
  double _tabWidth = 72.0;

  @override
  void initState() {
    super.initState();
    _lastHapticIdx = widget.selectedIndex;
    _drag = _createDragController(widget.selectedIndex.toDouble());
    _rebuildRepaintListenable();
  }

  void _rebuildRepaintListenable() {
    final ext = widget.repaintListenable;
    _surfaceRepaint =
        ext == null ? _drag : Listenable.merge([_drag, ext]);
  }

  LiquidDampedDragController _createDragController(double initial) {
    final maxIdx = math.max(widget.items.length - 1, 1).toDouble();
    return LiquidDampedDragController(
      vsync: this,
      initialValue: initial.clamp(0.0, maxIdx),
      minValue: 0.0,
      maxValue: maxIdx,
      initialScale: 1.0,
      pressedScale: 1.26, // Lush magnifying crystal droplet without giant vertical bulge
      velocityDivisor: 7.5,
      valueStiffness: 520.0,
      valueDampingRatio: 0.90,
    );
  }

  @override
  void didUpdateWidget(covariant LiquidBottomTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    bool rebuildRepaint =
        oldWidget.repaintListenable != widget.repaintListenable;
    if (oldWidget.items.length != widget.items.length) {
      _drag.dispose();
      _drag = _createDragController(widget.selectedIndex.toDouble());
      _lastHapticIdx = widget.selectedIndex;
      rebuildRepaint = true;
    } else if (_activePointer == null &&
        oldWidget.selectedIndex != widget.selectedIndex) {
      _lastHapticIdx = widget.selectedIndex;
      _drag.animateToValue(widget.selectedIndex.toDouble(), pulseLens: true);
    }
    if (rebuildRepaint) {
      _rebuildRepaintListenable();
    }
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  double _computePanelOffset(double totalWidth) {
    final raw = _drag.panelOffsetRaw;
    if (raw.abs() < 0.01 || totalWidth <= 1.0) return 0.0;
    final frac = (raw / totalWidth).clamp(-1.0, 1.0);
    final eased = Curves.easeOut.transform(frac.abs());
    return 5.0 * frac.sign * eased;
  }

  int _indexForX(double localX) {
    if (widget.items.isEmpty) return 0;
    return ((localX - _innerPad) / _tabWidth)
        .floor()
        .clamp(0, widget.items.length - 1);
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_activePointer != null || widget.items.isEmpty) return;
    _activePointer = e.pointer;
    _downX = e.localPosition.dx;
    _lastX = _downX;
    _lastMoveMicros = DateTime.now().microsecondsSinceEpoch;
    _fingerVelocityPx = 0.0;
    _hasDragged = false;
    _lastHapticIdx = widget.selectedIndex;

    final tappedIdx = _indexForX(_downX);
    _startSlot = tappedIdx == widget.selectedIndex
        ? _drag.value
        : tappedIdx.toDouble();

    _drag.press();
    if (tappedIdx != widget.selectedIndex) {
      // Smooth ease-out (先快后慢) horizontal glide from current tab -> pressed tab
      _drag.glideTo(tappedIdx.toDouble());
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer || _tabWidth <= 1.0) return;

    final x = e.localPosition.dx;
    final totalDx = x - _downX;
    final nowMicros = DateTime.now().microsecondsSinceEpoch;
    final dt = (nowMicros - _lastMoveMicros) / 1e6;
    if (dt > 0.001 && dt < 0.2) {
      final instVx = (x - _lastX) / dt;
      _fingerVelocityPx = _fingerVelocityPx * 0.55 + instVx * 0.45;
    }
    _lastX = x;
    _lastMoveMicros = nowMicros;

    if (!_hasDragged && totalDx.abs() > 2.0) {
      _hasDragged = true;
    }

    if (_hasDragged) {
      // Kyant0 zero-dead-zone 1:1 incremental tracking from exact touchdown pixel
      final maxIdx = math.max(widget.items.length - 1, 0).toDouble();
      final nextSlot = (_startSlot + totalDx / _tabWidth).clamp(0.0, maxIdx);
      _drag.dragTo(nextSlot, panelDeltaAccum: totalDx);

      final nearest = nextSlot.round().clamp(0, widget.items.length - 1);
      if (nearest != _lastHapticIdx) {
        _lastHapticIdx = nearest;
        ShuichiHaptics.tick();
      }
    }
  }

  void _onPointerEnd(int pointer, {required bool canceled, double? upX}) {
    if (pointer != _activePointer) return;
    _activePointer = null;

    if (canceled) {
      _drag.release(snapTarget: widget.selectedIndex.toDouble());
      return;
    }

    final int targetIdx;
    if (!_hasDragged) {
      targetIdx = _indexForX(upX ?? _downX);
    } else {
      double projected = _drag.targetValue;
      if (_fingerVelocityPx.abs() > 280.0) {
        projected += _fingerVelocityPx > 0 ? 0.35 : -0.35;
      }
      targetIdx = projected.round().clamp(0, widget.items.length - 1);
    }

    _drag.release(snapTarget: targetIdx.toDouble());
    if (targetIdx != widget.selectedIndex) {
      if (targetIdx != _lastHapticIdx) {
        _lastHapticIdx = targetIdx;
        ShuichiHaptics.tick();
      }
      widget.onSelected(targetIdx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallbackAccent =
        widget.accentColor ?? Theme.of(context).colorScheme.primary;
    final count = widget.items.length;
    if (count == 0) return const SizedBox.shrink();

    final pillHeight = widget.height - _innerPad * 2;
    final capsuleRadius = BorderRadius.circular(widget.height / 2);
    final lensRadius = BorderRadius.circular(pillHeight / 2);

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth;
        _tabWidth = math.max((totalWidth - _innerPad * 2) / count, 1.0);

        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: (e) => _onPointerEnd(
            e.pointer,
            canceled: false,
            upX: e.localPosition.dx,
          ),
          onPointerCancel: (e) => _onPointerEnd(e.pointer, canceled: true),
          // Claim both horizontal & vertical pan gestures so holding & sliding up/down
          // stays 1:1 responsive and never scrolls enclosing ListViews (e.g. NavbarSettings preview)
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) {},
            onPanUpdate: (_) {},
            child: AnimatedBuilder(
              animation: _drag,
              builder: (context, _) {
                final press = _drag.pressProgress;
                final val = _drag.value.clamp(0.0, (count - 1).toDouble());
                final panelDx = _computePanelOffset(totalWidth);

                // Continuously interpolate per-tab accent color in real time as finger slides!
                final lowIdx = val.floor().clamp(0, count - 1);
                final highIdx = val.ceil().clamp(0, count - 1);
                final frac = val - lowIdx;
                final lowColor =
                    widget.items[lowIdx].accentColor ?? fallbackAccent;
                final highColor =
                    widget.items[highIdx].accentColor ?? fallbackAccent;
                final liveAccent = Color.lerp(lowColor, highColor, frac)!;

                final highlightX =
                    _innerPad + (val + 0.5) * _tabWidth + panelDx;
                final lensLeft = _innerPad + val * _tabWidth;
                final activeNearest = val.round().clamp(0, count - 1);
                final showMagnifyingLens = press > 0.015;

                // Layout-sized crystal droplet bounds strictly locked to horizontal centerline
                // (NO Transform above ImageFilter.shader -> 0.0px Impeller offset!)
                final dropletW = _tabWidth * _drag.jellyScaleX;
                final dropletH = pillHeight * _drag.jellyScaleY;
                final dropletCenterX = lensLeft + _tabWidth * 0.5 + panelDx;
                final dropletCenterY = _innerPad + pillHeight * 0.5;

                // Real single-pass GLSL crystal-clear magnifying water droplet!
                final dropletStyle = LiquidGlassStyle.lensDroplet.copyWith(
                  refractionHeight: 10.5 * (0.25 + 0.75 * press),
                  refractionAmount: 16.5 * press,
                  chromaticAberration: 0.65 * press,
                  blurRadius: 0.0,
                  tintColor: liveAccent.withValues(alpha: 0.05 * press),
                  highlightAlpha: 0.98 * press,
                  highlightWidth: 1.35,
                  shadowOpacity: 0.12 * press,
                  shadowBlur: 15.0 * press,
                  innerShadowBlur: 5.5 * press,
                  innerShadowOpacity: 0.08 * press,
                );

                return SizedBox(
                  height: widget.height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // 1. Outer Uniform Frosted Glass Dock (silky hardware Gaussian blur:
                      //    ZERO center ghosting & ZERO edge text distortion!)
                      Positioned(
                        left: panelDx,
                        right: -panelDx,
                        top: 0,
                        bottom: 0,
                        child: LiquidGlassSurface(
                          borderRadius: capsuleRadius,
                          useShader: false,
                          style: LiquidGlassStyle.dock,
                          pressPosition:
                              Offset(highlightX - panelDx, widget.height / 2),
                          pressProgress: press,
                          repaint: _surfaceRepaint,
                          child: const SizedBox.expand(),
                        ),
                      ),

                      // 2. Soft Resting Active Pill (live-interpolates color while gliding!)
                      if (press < 0.98)
                        Positioned(
                          left: lensLeft + panelDx,
                          top: _innerPad,
                          width: _tabWidth,
                          height: pillHeight,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: (1.0 - press).clamp(0.0, 1.0),
                              child: Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.diagonal3Values(
                                  _drag.jellyScaleX,
                                  _drag.jellyScaleY,
                                  1.0,
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: lensRadius,
                                    color: liveAccent.withValues(alpha: 0.14),
                                    border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.85),
                                      width: 1.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),

                      // 3. Tab Icons & Labels (each tab lights up in its OWN semantic color!)
                      Positioned(
                        left: panelDx,
                        right: -panelDx,
                        top: 0,
                        bottom: 0,
                        child: Padding(
                          padding: const EdgeInsets.all(_innerPad),
                          child: Row(
                            children: List.generate(count, (i) {
                              final item = widget.items[i];
                              final itemAccent =
                                  item.accentColor ?? fallbackAccent;
                              final proximity =
                                  (1.0 - (val - i).abs()).clamp(0.0, 1.0);
                              final isSelected = i == activeNearest;
                              final color = Color.lerp(
                                const Color(0xFF334155),
                                itemAccent,
                                proximity,
                              )!;
                              final itemScale =
                                  1.0 + 0.16 * proximity * press;

                              return Expanded(
                                child: Semantics(
                                  button: true,
                                  selected: isSelected,
                                  label: item.label,
                                  child: Transform.scale(
                                    scale: itemScale,
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          isSelected
                                              ? item.selectedIcon
                                              : item.icon,
                                          size: 22,
                                          color: color,
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: proximity > 0.5
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            color: color,
                                            height: 1.1,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ),
                      ),

                      // 4. ON-TOP Crystal Magnifying GLSL Droplet (layout-sized, ZERO Transform above shader -> 0px UV shift!)
                      if (showMagnifyingLens)
                        Positioned(
                          left: dropletCenterX - dropletW * 0.5,
                          top: dropletCenterY - dropletH * 0.5,
                          width: dropletW,
                          height: dropletH,
                          child: IgnorePointer(
                            child: LiquidGlassSurface(
                              borderRadius:
                                  BorderRadius.circular(dropletH * 0.5),
                              style: dropletStyle,
                              repaint: _surfaceRepaint,
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
