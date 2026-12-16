import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/haptics.dart';
import 'liquid_glass_physics.dart';
import 'liquid_glass_surface.dart';

@immutable
class LiquidSegmentItem {
  final String label;
  final IconData? icon;

  const LiquidSegmentItem({required this.label, this.icon});
}

/// Zero-slop, 120fps Liquid Glass sliding segmented control:
/// - Responds on pixel 0 via raw pointer events
/// - Supports live [pageController] sync (swiping PageView slides the pill 1:1!)
/// - Blooms into a crystal-clear magnifying droplet ON TOP of labels during drag
class LiquidSegmentedControl extends StatefulWidget {
  final List<LiquidSegmentItem> items;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final PageController? pageController;
  final Color? accentColor;
  final double height;
  final bool compact;

  const LiquidSegmentedControl({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onChanged,
    this.pageController,
    this.accentColor,
    this.height = 34.0,
    this.compact = false,
  });

  @override
  State<LiquidSegmentedControl> createState() => _LiquidSegmentedControlState();
}

class _LiquidSegmentedControlState extends State<LiquidSegmentedControl>
    with TickerProviderStateMixin {
  static const double _pad = 2.5;
  static const double _borderW = 0.8;
  static const double _inset = _pad + _borderW;

  late LiquidDampedDragController _drag;
  int? _activePointer;
  double _downX = 0.0;
  double _downGlobalX = 0.0;
  double _downGlobalY = 0.0;
  double _lastX = 0.0;
  int _lastMoveMicros = 0;
  double _fingerVelocityPx = 0.0;
  double _startSlot = 0.0;
  bool _hasDragged = false;
  int _lastHapticIdx = -1;
  double _segWidth = 80.0;
  // Suppresses PageController.animateToPage echo frames after a tap/drag release
  // so the pill NEVER bounces back toward the previous page!
  int? _suppressPageSyncTarget;

  @override
  void initState() {
    super.initState();
    _lastHapticIdx = widget.selectedIndex;
    _drag = _createDrag(widget.selectedIndex.toDouble());
    widget.pageController?.addListener(_onPageScroll);
  }

  LiquidDampedDragController _createDrag(double initial) {
    final maxIdx = math.max(widget.items.length - 1, 1).toDouble();
    return LiquidDampedDragController(
      vsync: this,
      initialValue: initial.clamp(0.0, maxIdx),
      minValue: 0.0,
      maxValue: maxIdx,
      initialScale: 1.0,
      pressedScale: 1.07,
      velocityDivisor: 9.0,
      valueStiffness: 460.0,
      valueDampingRatio: 0.84,
    );
  }

  void _onPageScroll() {
    final pc = widget.pageController;
    if (_activePointer != null || pc == null || !pc.hasClients) return;
    final page = pc.page;
    if (page == null) return;

    // If the user starts manually swiping the PageView body, immediately resume 1:1 tracking
    if (pc.position.userScrollDirection != ScrollDirection.idle) {
      _suppressPageSyncTarget = null;
    }

    final suppressed = _suppressPageSyncTarget;
    if (suppressed != null) {
      if ((page - suppressed).abs() <= 0.02) {
        _suppressPageSyncTarget = null;
      } else {
        // Ignore programmatic animateToPage intermediate frames so our smooth spring
        // never gets yanked backward to the old page!
        return;
      }
    }

    _drag.snapValue(page.clamp(0.0, (widget.items.length - 1).toDouble()));
  }

  @override
  void didUpdateWidget(covariant LiquidSegmentedControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageController != widget.pageController) {
      oldWidget.pageController?.removeListener(_onPageScroll);
      widget.pageController?.addListener(_onPageScroll);
      _suppressPageSyncTarget = null;
    }
    if (oldWidget.items.length != widget.items.length) {
      _drag.dispose();
      _drag = _createDrag(widget.selectedIndex.toDouble());
      _lastHapticIdx = widget.selectedIndex;
      _suppressPageSyncTarget = null;
    } else if (_activePointer == null &&
        oldWidget.selectedIndex != widget.selectedIndex &&
        widget.pageController == null) {
      _lastHapticIdx = widget.selectedIndex;
      _drag.animateToValue(widget.selectedIndex.toDouble(), pulseLens: true);
    }
  }

  @override
  void dispose() {
    widget.pageController?.removeListener(_onPageScroll);
    _drag.dispose();
    super.dispose();
  }

  int _indexForX(double localX) {
    if (widget.items.isEmpty) return 0;
    return ((localX - _inset) / _segWidth)
        .floor()
        .clamp(0, widget.items.length - 1);
  }

  void _scrubLinkedPage(double slot) {
    final pc = widget.pageController;
    if (pc == null || !pc.hasClients) return;
    final pos = pc.position;
    if (!pos.hasViewportDimension || pos.viewportDimension <= 1.0) return;
    final targetPx =
        (slot * pos.viewportDimension).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    pos.jumpTo(targetPx);
  }

  void _settleLinkedPage(int target) {
    final pc = widget.pageController;
    if (pc == null || !pc.hasClients) return;
    final current = pc.page;
    if (current != null && (current - target).abs() > 0.005) {
      pc.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _onPointerDown(PointerDownEvent e) {
    if (_activePointer != null || widget.items.isEmpty) return;
    _activePointer = e.pointer;
    _downX = e.localPosition.dx;
    _downGlobalX = e.position.dx;
    _downGlobalY = e.position.dy;
    _lastX = _downX;
    _lastMoveMicros = DateTime.now().microsecondsSinceEpoch;
    _fingerVelocityPx = 0.0;
    _hasDragged = false;
    _suppressPageSyncTarget = null;
    _lastHapticIdx = widget.selectedIndex;

    final tappedIdx = _indexForX(_downX);
    _startSlot = tappedIdx == widget.selectedIndex
        ? _drag.value
        : tappedIdx.toDouble();

    _drag.press();
    if (tappedIdx != widget.selectedIndex) {
      _drag.glideTo(tappedIdx.toDouble());
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (e.pointer != _activePointer || _segWidth <= 1.0) return;

    // Yield cleanly to vertical scrolling inside enclosing ListViews/sheets
    final globalDx = e.position.dx - _downGlobalX;
    final globalDy = e.position.dy - _downGlobalY;
    if (!_hasDragged &&
        globalDy.abs() > 10.0 &&
        globalDy.abs() > globalDx.abs() * 1.25) {
      _onPointerEnd(e.pointer, canceled: true);
      return;
    }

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
      final maxIdx = math.max(widget.items.length - 1, 0).toDouble();
      // True 1:1 incremental follow from exact finger touchdown pixel (zero jump!)
      final next = (_startSlot + totalDx / _segWidth).clamp(0.0, maxIdx);
      _drag.dragTo(next);
      // Keep linked PageView (成绩|考试, 作息|校历) gliding 1:1 under finger!
      _scrubLinkedPage(next);

      final nearest = next.round().clamp(0, widget.items.length - 1);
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
      _suppressPageSyncTarget = widget.selectedIndex;
      _drag.release(snapTarget: widget.selectedIndex.toDouble());
      _settleLinkedPage(widget.selectedIndex);
      return;
    }

    final int target;
    if (!_hasDragged) {
      target = _indexForX(upX ?? _downX);
    } else {
      double projected = _drag.targetValue;
      if (_fingerVelocityPx.abs() > 220.0) {
        projected += _fingerVelocityPx > 0 ? 0.35 : -0.35;
      }
      target = projected.round().clamp(0, widget.items.length - 1);
    }

    // Lock out programmatic PageController echo frames until it reaches `target`
    if (widget.pageController != null) {
      _suppressPageSyncTarget = target;
    }
    _drag.release(snapTarget: target.toDouble());

    if (target != widget.selectedIndex) {
      if (target != _lastHapticIdx) {
        _lastHapticIdx = target;
        ShuichiHaptics.tick();
      }
      widget.onChanged(target);
    } else if (_hasDragged || widget.pageController != null) {
      // Smoothly return PageView if user dragged partially or tapped back while
      // an opposite page-flip animation was still in flight.
      _settleLinkedPage(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.items.length;
    if (count == 0) return const SizedBox.shrink();
    final accent = widget.accentColor ?? Theme.of(context).colorScheme.primary;
    final outerRadius = BorderRadius.circular(widget.height / 2);
    final pillH = math.max(widget.height - _inset * 2, 1.0);
    final innerRadius = BorderRadius.circular(pillH / 2);

    return LayoutBuilder(
      builder: (context, constraints) {
        final hasWidth =
            constraints.hasBoundedWidth && constraints.maxWidth.isFinite;
        final totalWidth = hasWidth
            ? constraints.maxWidth
            : (count * (widget.compact ? 74.0 : 96.0));
        _segWidth = math.max((totalWidth - _inset * 2) / count, 1.0);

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
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (_) {},
            onHorizontalDragUpdate: (_) {},
            child: Container(
              width: totalWidth,
              height: widget.height,
              padding: const EdgeInsets.all(_pad),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A).withValues(alpha: 0.055),
                borderRadius: outerRadius,
                border: Border.all(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                  width: _borderW,
                ),
              ),
              child: AnimatedBuilder(
                animation: _drag,
                builder: (context, _) {
                  final val = _drag.value.clamp(0.0, (count - 1).toDouble());
                  final press = _drag.pressProgress;
                  final pillLeft = val * _segWidth;
                  // Layout-sized droplet bounds (direct child of Stack, ZERO Transform above shader!)
                  final scaledW = _segWidth * _drag.jellyScaleX;
                  final scaledH = pillH * _drag.jellyScaleY;
                  final centerX = pillLeft + _segWidth * 0.5;
                  final centerY = pillH * 0.5;

                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // 1. Resting crystalline glass pill
                      Positioned(
                        left: pillLeft,
                        top: 0,
                        bottom: 0,
                        width: _segWidth,
                        child: Opacity(
                          opacity: (1.0 - press * 0.75).clamp(0.25, 1.0),
                          child: Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.diagonal3Values(
                              _drag.jellyScaleX,
                              _drag.jellyScaleY,
                              1.0,
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: innerRadius,
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Colors.white.withValues(alpha: 0.96),
                                    const Color(0xFFF6FAFF)
                                        .withValues(alpha: 0.90),
                                  ],
                                ),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.0,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: accent.withValues(alpha: 0.14),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // 2. Segment Labels
                      Row(
                        children: List.generate(count, (i) {
                          final item = widget.items[i];
                          final proximity =
                              (1.0 - (val - i).abs()).clamp(0.0, 1.0);
                          final fg = Color.lerp(
                            const Color(0xFF475569),
                            accent,
                            proximity,
                          )!;

                          return Expanded(
                            child: Center(
                              child: Transform.scale(
                                scale: 1.0 + 0.05 * proximity * press,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (item.icon != null) ...[
                                        Icon(item.icon, size: 14.5, color: fg),
                                        const SizedBox(width: 4),
                                      ],
                                      Flexible(
                                        child: Text(
                                          item.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize:
                                                widget.compact ? 11.5 : 12.5,
                                            fontWeight: proximity > 0.5
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            color: fg,
                                            height: 1.1,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                      // 3. ON-TOP Crystal Glass Refraction Droplet (direct Positioned child of Stack,
                      //    ZERO Transform.scale above ImageFilter.shader -> 0.0px text shift!)
                      if (press > 0.03)
                        Positioned(
                          left: centerX - scaledW * 0.5,
                          top: centerY - scaledH * 0.5,
                          width: scaledW,
                          height: scaledH,
                          child: IgnorePointer(
                            child: LiquidGlassSurface(
                              borderRadius:
                                  BorderRadius.circular(scaledH * 0.5),
                              repaint: _drag,
                              style: LiquidGlassStyle.lensDroplet.copyWith(
                                refractionHeight: 5.5 * press,
                                refractionAmount: 9.5 * press,
                                chromaticAberration: 0.40 * press,
                                blurRadius: 0.0,
                                tintColor: Colors.white
                                    .withValues(alpha: 0.06 * press),
                                highlightAlpha: 0.94 * press,
                                highlightWidth: 1.2,
                                shadowOpacity: 0.09 * press,
                                shadowBlur: 10.0 * press,
                                innerShadowBlur: 3.5 * press,
                                innerShadowOpacity: 0.06 * press,
                              ),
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
        );
      },
    );
  }
}
