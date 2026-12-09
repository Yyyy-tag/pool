import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _refreshHapticChannel = MethodChannel('cn.edu.hbwe.shuichi/oiia');

/// Coordinates active pull-to-refresh overlays with [SyncStatusBar] so
/// pull-triggered syncs show a single unified pill (no duplicate toasts).
class ShuichiRefreshCoordinator {
  static final ValueNotifier<bool> pullOverlayActive =
      ValueNotifier<bool>(false);
}

enum _RefreshStage { idle, pulling, armed, refreshing, done }

/// Shared mutable state between [ShuichiRefreshWrapper] pointer handling
/// and [_PullLockScrollPhysics] so the underlying page stays 100% stationary
/// during BOTH pull-down and push-up-to-cancel (including release flings).
class _PullLockController {
  bool startedAtTop = true;
  bool engaged = false;
  bool blockNextBallistic = false;
  double lastScrollPixels = 0.0;
}

class _PullLockScrollPhysics extends ScrollPhysics {
  final _PullLockController controller;

  const _PullLockScrollPhysics({
    required this.controller,
    super.parent,
  });

  @override
  _PullLockScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _PullLockScrollPhysics(
      controller: controller,
      parent: buildParent(ancestor),
    );
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (position.axis == Axis.vertical && controller.engaged) {
      return 0.0;
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.axis == Axis.vertical &&
        (controller.engaged || controller.blockNextBallistic)) {
      return null;
    }
    return super.createBallisticSimulation(position, velocity);
  }
}

class _ShuichiRefreshScrollBehavior extends MaterialScrollBehavior {
  final _PullLockController controller;

  const _ShuichiRefreshScrollBehavior(this.controller);

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (details.direction == AxisDirection.down ||
        details.direction == AxisDirection.up) {
      return child;
    }
    return super.buildOverscrollIndicator(context, child, details);
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return AlwaysScrollableScrollPhysics(
      parent: _PullLockScrollPhysics(
        controller: controller,
        parent: const ClampingScrollPhysics(),
      ),
    );
  }
}

/// Custom high-visibility, stationary pull-to-refresh wrapper with integrated sync feedback:
/// - Page content stays completely still during pull-down AND push-up-to-cancel
/// - Prominent floating stadium pill (`下拉刷新` -> `松手刷新` [vibrate] -> `正在同步...` -> `已同步` -> smooth upward retract)
/// - Suppresses duplicate [SyncStatusBar] pills while active
/// - Guaranteed clean animated retraction on cancel or completion (never sticks)
class ShuichiRefreshWrapper extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final Widget child;
  final double topOffset;

  const ShuichiRefreshWrapper({
    super.key,
    required this.onRefresh,
    required this.child,
    this.topOffset = 12.0,
  });

  @override
  State<ShuichiRefreshWrapper> createState() => _ShuichiRefreshWrapperState();
}

class _ShuichiRefreshWrapperState extends State<ShuichiRefreshWrapper>
    with SingleTickerProviderStateMixin {
  static const double _triggerDistance = 76.0;
  static const double _disarmHysteresis = 6.0;
  static const double _maxVisualPull = 108.0;
  static const double _refreshDockPull = 76.0;

  final _PullLockController _lock = _PullLockController();
  late final AnimationController _settleCtrl;
  Animation<double>? _settleAnim;
  Timer? _doneHoldTimer;

  int? _activePointer;
  Offset? _downPos;
  double _rawDrag = 0.0;
  double _visualPull = 0.0;
  _RefreshStage _stage = _RefreshStage.idle;
  bool _ownsCoordinator = false;
  bool _retractingAfterDone = false;

  bool get _isBusy =>
      _stage == _RefreshStage.refreshing || _stage == _RefreshStage.done;

  @override
  void initState() {
    super.initState();
    _settleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )
      ..addListener(() {
        final anim = _settleAnim;
        if (anim != null && mounted) {
          setState(() => _visualPull = anim.value);
        }
      })
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed &&
            _visualPull <= 0.5 &&
            _stage != _RefreshStage.refreshing &&
            !_lock.engaged) {
          _retractingAfterDone = false;
          if (_stage != _RefreshStage.idle && mounted) {
            setState(() => _stage = _RefreshStage.idle);
          } else {
            _stage = _RefreshStage.idle;
          }
          _releaseCoordinator();
        }
      });
  }

  @override
  void dispose() {
    _doneHoldTimer?.cancel();
    _releaseCoordinator();
    _settleCtrl.dispose();
    super.dispose();
  }

  void _claimCoordinator() {
    if (!_ownsCoordinator) {
      _ownsCoordinator = true;
      ShuichiRefreshCoordinator.pullOverlayActive.value = true;
    }
  }

  void _releaseCoordinator() {
    if (_ownsCoordinator) {
      _ownsCoordinator = false;
      ShuichiRefreshCoordinator.pullOverlayActive.value = false;
    }
  }

  double _dampedPull(double raw) {
    if (raw <= 0) return 0.0;
    return _maxVisualPull * (1.0 - math.exp(-raw / 100.0));
  }

  Future<void> _vibrateArmed() async {
    try {
      await _refreshHapticChannel.invokeMethod<dynamic>('refreshVibrate');
    } catch (_) {
      HapticFeedback.mediumImpact();
    }
  }

  void _animatePullTo(
    double target, {
    int ms = 200,
    Curve curve = Curves.easeOutCubic,
  }) {
    _settleCtrl.stop();
    _settleCtrl.duration = Duration(milliseconds: ms);
    _settleAnim = Tween<double>(begin: _visualPull, end: target).animate(
      CurvedAnimation(parent: _settleCtrl, curve: curve),
    );
    _settleCtrl.forward(from: 0.0);
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical) {
      return false;
    }
    _lock.lastScrollPixels = notification.metrics.pixels;
    if (notification is OverscrollNotification && notification.overscroll < 0) {
      _lock.lastScrollPixels = 0.0;
    }
    return false;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_activePointer != null || _isBusy) return;
    _settleCtrl.stop();
    _activePointer = event.pointer;
    _downPos = event.position;
    _rawDrag = 0.0;
    _lock.startedAtTop = _lock.lastScrollPixels <= 0.5;
    _lock.engaged = false;
    _lock.blockNextBallistic = false;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointer || _isBusy) return;
    if (!_lock.startedAtTop) return;

    final down = _downPos;
    if (down == null) return;

    final totalDx = event.position.dx - down.dx;
    final totalDy = event.position.dy - down.dy;

    if (!_lock.engaged) {
      if (totalDy < -4.0 || totalDx.abs() > totalDy.abs() + 5.0) {
        _lock.startedAtTop = false;
        return;
      }
      if (totalDy > 6.0 &&
          totalDy > totalDx.abs() * 1.25 &&
          _lock.lastScrollPixels <= 0.5) {
        _lock.engaged = true;
        _lock.blockNextBallistic = true;
        _claimCoordinator();
        _rawDrag = (totalDy - 6.0).clamp(0.0, 280.0);
      } else {
        return;
      }
    } else {
      _rawDrag = (_rawDrag + event.delta.dy).clamp(0.0, 280.0);
    }

    final nextPull = _dampedPull(_rawDrag);
    var nextStage = _stage;
    if (_stage != _RefreshStage.armed && nextPull >= _triggerDistance) {
      nextStage = _RefreshStage.armed;
      unawaited(_vibrateArmed());
    } else if (_stage == _RefreshStage.armed &&
        nextPull < _triggerDistance - _disarmHysteresis) {
      nextStage = _RefreshStage.pulling;
    } else if (nextPull > 0 && _stage == _RefreshStage.idle) {
      nextStage = _RefreshStage.pulling;
    } else if (nextPull <= 0.5) {
      nextStage = _RefreshStage.pulling;
    }

    if (nextPull != _visualPull || nextStage != _stage) {
      setState(() {
        _visualPull = nextPull;
        _stage = nextStage;
      });
    }
  }

  void _onPointerEnd(int pointer, {required bool canceled}) {
    if (pointer != _activePointer) return;
    _activePointer = null;
    _downPos = null;

    if (!_lock.engaged) {
      _lock.startedAtTop = false;
      return;
    }

    final shouldRefresh =
        !canceled && _stage == _RefreshStage.armed && !_isBusy;
    _lock.engaged = false;
    _lock.startedAtTop = false;
    _rawDrag = 0.0;

    if (shouldRefresh) {
      _triggerRefresh();
    } else {
      if (_visualPull <= 0.5) {
        setState(() {
          _visualPull = 0.0;
          _stage = _RefreshStage.idle;
        });
        _releaseCoordinator();
      } else {
        setState(() => _stage = _RefreshStage.pulling);
        _animatePullTo(0.0, ms: 200, curve: Curves.easeInCubic);
      }
    }
  }

  Future<void> _triggerRefresh() async {
    _doneHoldTimer?.cancel();
    _retractingAfterDone = false;
    _claimCoordinator();
    setState(() => _stage = _RefreshStage.refreshing);
    _animatePullTo(_refreshDockPull, ms: 160, curve: Curves.easeOutCubic);

    try {
      await Future.wait<void>([
        widget.onRefresh(),
        Future<void>.delayed(const Duration(milliseconds: 380)),
      ]);
    } catch (_) {
      // Caller surfaces any offline/error state; always complete retract animation cleanly.
    }

    if (!mounted) {
      _releaseCoordinator();
      return;
    }

    setState(() => _stage = _RefreshStage.done);
    _doneHoldTimer = Timer(const Duration(milliseconds: 780), () {
      if (!mounted) return;
      _retractingAfterDone = true;
      _animatePullTo(0.0, ms: 260, curve: Curves.easeInCubic);
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final progress = (_visualPull / _triggerDistance).clamp(0.0, 1.0);
    final isArmed = _stage == _RefreshStage.armed;
    final isRefreshing = _stage == _RefreshStage.refreshing;
    final isDone = _stage == _RefreshStage.done;
    final showPill = isRefreshing || _visualPull > 1.5;

    final double pillTop;
    if (isRefreshing || (isDone && !_retractingAfterDone)) {
      pillTop = widget.topOffset;
    } else {
      final extra = math.max(0.0, _visualPull - _triggerDistance) * 0.25;
      pillTop = _lerp(-46.0, widget.topOffset, progress) + extra;
    }

    final double opacity;
    if (isRefreshing || (isDone && !_retractingAfterDone)) {
      opacity = 1.0;
    } else if (_retractingAfterDone) {
      opacity = progress.clamp(0.0, 1.0);
    } else {
      opacity = (progress * 1.4).clamp(0.0, 1.0);
    }

    final Color bgColor;
    final Color borderColor;
    final Color fgColor;
    final String label;

    if (isDone) {
      bgColor = const Color(0xFFECFDF5);
      borderColor = const Color(0xFF86EFAC);
      fgColor = const Color(0xFF15803D);
      label = '已同步';
    } else if (isRefreshing) {
      bgColor = primary;
      borderColor = primary;
      fgColor = Colors.white;
      label = '正在同步...';
    } else if (isArmed) {
      bgColor = primary;
      borderColor = primary;
      fgColor = Colors.white;
      label = '松手刷新';
    } else {
      bgColor = Colors.white;
      borderColor = primary.withValues(alpha: 0.24);
      fgColor = Colors.black87;
      label = '下拉刷新';
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: (e) => _onPointerEnd(e.pointer, canceled: false),
      onPointerCancel: (e) => _onPointerEnd(e.pointer, canceled: true),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
            _lock.lastScrollPixels = n.metrics.pixels;
          }
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              ScrollConfiguration(
                behavior: _ShuichiRefreshScrollBehavior(_lock),
                child: widget.child,
              ),
              if (showPill)
                Positioned(
                  top: pillTop,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: opacity,
                      child: Center(
                        child: AnimatedScale(
                          scale: isArmed ? 1.05 : 1.0,
                          duration: const Duration(milliseconds: 140),
                          curve: Curves.easeOutBack,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: bgColor,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: borderColor, width: 1.2),
                              boxShadow: [
                                BoxShadow(
                                  color: (isDone
                                          ? const Color(0xFF15803D)
                                          : (isArmed || isRefreshing)
                                              ? primary
                                              : Colors.black)
                                      .withValues(alpha: 0.16),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isDone)
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 16,
                                    color: fgColor,
                                  )
                                else if (isRefreshing)
                                  const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                    ),
                                  )
                                else
                                  SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        CircularProgressIndicator(
                                          value: progress,
                                          strokeWidth: 2.3,
                                          backgroundColor: isArmed
                                              ? Colors.white
                                                  .withValues(alpha: 0.25)
                                              : primary.withValues(alpha: 0.15),
                                          valueColor: AlwaysStoppedAnimation(
                                            isArmed ? Colors.white : primary,
                                          ),
                                        ),
                                        AnimatedRotation(
                                          turns: isArmed ? 0.5 : 0.0,
                                          duration:
                                              const Duration(milliseconds: 140),
                                          child: Icon(
                                            Icons.arrow_downward_rounded,
                                            size: 12.5,
                                            color:
                                                isArmed ? Colors.white : primary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                const SizedBox(width: 8),
                                Text(
                                  label,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: fgColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;
