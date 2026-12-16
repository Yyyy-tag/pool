import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// A [PageController] whose attached [PageView] keeps all child buttons, tabs,
/// and scrollable lists immediately interactive even while a page-flip spring
/// or programmatic [animateToPage] transition is still settling.
///
/// By default Flutter's [ScrollPosition.beginActivity] calls
/// `context.setIgnorePointer(true)` for both [BallisticScrollActivity] and
/// [DrivenScrollActivity], causing taps immediately after swiping or switching
/// pages to be silently swallowed for 300–700ms.
class InteractivePageController extends PageController {
  InteractivePageController({
    super.initialPage,
    super.keepPage,
    super.viewportFraction,
  });

  double? _intendedPage;
  DateTime? _intendedSetAt;

  void _recordIntendedPage(double page) {
    _intendedPage = page;
    _intendedSetAt = DateTime.now();
  }

  void _clearIntendedPage() {
    _intendedPage = null;
    _intendedSetAt = null;
  }

  /// Returns a recently started flip target page if still fresh (< 600ms).
  double? consumeFreshIntendedPage() {
    final target = _intendedPage;
    final at = _intendedSetAt;
    if (target == null || at == null) return null;
    if (DateTime.now().difference(at).inMilliseconds > 600) {
      _clearIntendedPage();
      return null;
    }
    return target;
  }

  @override
  Future<void> animateToPage(
    int page, {
    required Duration duration,
    required Curve curve,
  }) {
    _recordIntendedPage(page.toDouble());
    return super.animateToPage(page, duration: duration, curve: curve);
  }

  @override
  void jumpToPage(int page) {
    _clearIntendedPage();
    super.jumpToPage(page);
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return super.createScrollPosition(
      physics,
      _AlwaysInteractiveScrollContext(context),
      oldPosition,
    );
  }
}

/// Delegates everything to the underlying [ScrollContext] except
/// [setIgnorePointer], ensuring buttons inside a settling [PageView] are never
/// blocked by Flutter's ballistic/driven `IgnorePointer`.
class _AlwaysInteractiveScrollContext implements ScrollContext {
  final ScrollContext _inner;

  const _AlwaysInteractiveScrollContext(this._inner);

  @override
  BuildContext? get notificationContext => _inner.notificationContext;

  @override
  BuildContext get storageContext => _inner.storageContext;

  @override
  TickerProvider get vsync => _inner.vsync;

  @override
  AxisDirection get axisDirection => _inner.axisDirection;

  @override
  double get devicePixelRatio => _inner.devicePixelRatio;

  @override
  void setIgnorePointer(bool value) {
    _inner.setIgnorePointer(false);
  }

  @override
  void setCanDrag(bool value) => _inner.setCanDrag(value);

  @override
  void setSemanticsActions(Set<SemanticsAction> actions) =>
      _inner.setSemanticsActions(actions);

  @override
  void saveOffset(double offset) => _inner.saveOffset(offset);
}

/// Crisp, critically-damped [PageScrollPhysics] paired with
/// [InteractivePageController]:
/// - Eliminates Flutter's sluggish 700ms overdamped default spring tail
/// - Preserves forward page completion if a quick tap interrupts an in-flight
///   page flip before the 50% midpoint without dragging.
class InteractivePageScrollPhysics extends PageScrollPhysics {
  final InteractivePageController? controller;

  const InteractivePageScrollPhysics({this.controller, super.parent});

  static final SpringDescription _crispSpring =
      SpringDescription.withDampingRatio(
    mass: 0.5,
    stiffness: 320.0,
    ratio: 1.0,
  );

  @override
  SpringDescription get spring => _crispSpring;

  @override
  InteractivePageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return InteractivePageScrollPhysics(
      controller: controller,
      parent: buildParent(ancestor),
    );
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    // A real user drag overrides any previously recorded programmatic/fling target.
    if (offset.abs() > 0.5) {
      controller?._clearIntendedPage();
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      controller?._clearIntendedPage();
      return super.createBallisticSimulation(position, velocity);
    }

    final tolerance = toleranceFor(position);
    final viewport = position.viewportDimension;
    final currentPage =
        viewport > 0 ? (position.pixels / viewport) : 0.0;

    double targetPage;
    if (velocity.abs() >= tolerance.velocity) {
      final shifted =
          velocity < 0 ? currentPage - 0.5 : currentPage + 0.5;
      targetPage = shifted.roundToDouble();
      final maxPage = viewport > 0
          ? (position.maxScrollExtent / viewport).roundToDouble()
          : 0.0;
      targetPage = targetPage.clamp(0.0, maxPage);
      controller?._recordIntendedPage(targetPage);
    } else {
      // Zero-velocity settle: if a quick tap briefly held an in-flight flip
      // without dragging, continue smoothly toward the intended page instead
      // of snapping backward.
      final freshTarget = controller?.consumeFreshIntendedPage();
      final isIdleUserDir = position is ScrollPosition &&
          position.userScrollDirection == ScrollDirection.idle;
      final maxPage = viewport > 0
          ? (position.maxScrollExtent / viewport).roundToDouble()
          : 0.0;
      if (freshTarget != null &&
          isIdleUserDir &&
          freshTarget >= 0.0 &&
          freshTarget <= maxPage) {
        targetPage = freshTarget;
      } else {
        targetPage = currentPage.roundToDouble();
      }
      controller?._clearIntendedPage();
    }

    final targetPixels = (targetPage * viewport)
        .clamp(position.minScrollExtent, position.maxScrollExtent);

    if ((targetPixels - position.pixels).abs() > tolerance.distance) {
      return ScrollSpringSimulation(
        spring,
        position.pixels,
        targetPixels,
        velocity,
        tolerance: tolerance,
      );
    }
    return null;
  }
}
