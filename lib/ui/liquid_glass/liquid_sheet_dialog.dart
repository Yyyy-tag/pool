import 'package:flutter/material.dart';

import 'liquid_glass_surface.dart';

/// Custom [ModalBottomSheetRoute] subclass that exposes the route-owned
/// [AnimationController] to child scroll-overscroll dismiss bridges without
/// violating `@protected` or risking external ticker leaks.
class _LiquidModalBottomSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _LiquidModalBottomSheetRoute({
    required super.builder,
    required super.isScrollControlled,
    super.barrierLabel,
    super.backgroundColor,
    super.elevation,
    super.modalBarrierColor,
    super.isDismissible,
    super.enableDrag,
    super.showDragHandle,
    super.useSafeArea,
  });

  AnimationController? get sheetController => controller;
}

/// Presents a floating Liquid Glass modal bottom sheet with native Impeller
/// hardware frosted blur (zero background flashing on open/close!) and
/// seamless pull-down-to-dismiss even when dragging inside nested scroll views.
Future<T?> showLiquidBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = false,
  bool showDragHandle = true,
  bool isDismissible = true,
  bool enableDrag = true,
  Color? barrierColor,
  Color? tintColor,
  EdgeInsets? outerMargin,
  Listenable? repaint,
}) {
  final localizations = MaterialLocalizations.of(context);
  return Navigator.of(context).push<T>(
    _LiquidModalBottomSheetRoute<T>(
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      elevation: 0,
      modalBarrierColor:
          barrierColor ?? const Color(0xFF0F172A).withValues(alpha: 0.20),
      barrierLabel: localizations.scrimLabel,
      builder: (sheetCtx) {
        final margin = outerMargin ?? const EdgeInsets.fromLTRB(10, 0, 10, 10);
        final radius = BorderRadius.circular(30);
        final route = ModalRoute.of(sheetCtx);
        final routeAnim = route?.animation;
        final sheetCtrl = route is _LiquidModalBottomSheetRoute
            ? route.sheetController
            : null;
        final effectiveRepaint = repaint == null
            ? routeAnim
            : (routeAnim == null
                ? repaint
                : Listenable.merge([routeAnim, repaint]));
        final glassStyle = LiquidGlassStyle.modal.copyWith(
          tintColor: tintColor ?? const Color(0xCEFFFFFF),
        );

        Widget content = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showDragHandle)
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 8),
                child: Container(
                  width: 38,
                  height: 4.5,
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            Flexible(child: builder(sheetCtx)),
          ],
        );

        if (enableDrag && sheetCtrl != null) {
          content = _SheetScrollDismissBridge(
            sheetController: sheetCtrl,
            child: content,
          );
        }

        return Padding(
          padding: margin,
          child: LiquidGlassSurface(
            borderRadius: radius,
            style: glassStyle,
            // Keep GLSL u_rect locked 1:1 to every frame of sheet slide-in/out & resize (0 flash/jump!)
            repaint: effectiveRepaint,
            child: Material(
              color: Colors.transparent,
              child: content,
            ),
          ),
        );
      },
    ),
  );
}

/// Bridges downward overscroll at the top (`pixels <= 0`) of any nested
/// vertical `ListView` / `SingleChildScrollView` directly onto the parent
/// modal bottom sheet's [AnimationController], enabling silky 1:1 pull-down
/// dismissal from inside scrollable sheets (such as 2-page `PageView` sheets).
class _SheetScrollDismissBridge extends StatefulWidget {
  final AnimationController sheetController;
  final Widget child;

  const _SheetScrollDismissBridge({
    required this.sheetController,
    required this.child,
  });

  @override
  State<_SheetScrollDismissBridge> createState() =>
      _SheetScrollDismissBridgeState();
}

class _SheetScrollDismissBridgeState extends State<_SheetScrollDismissBridge> {
  static const double _minFlingVelocity = 650.0;
  static const double _dismissProgressThreshold = 0.72;

  bool _draggingSheet = false;
  bool _popped = false;
  double _lastVelocityY = 0.0;
  Duration? _lastStamp;

  bool get _dismissUnderway =>
      _popped || widget.sheetController.status == AnimationStatus.reverse;

  double _sheetHeight() {
    final box = context.findRenderObject() as RenderBox?;
    final h = box?.hasSize == true ? box!.size.height : 500.0;
    return h > 100.0 ? h : 500.0;
  }

  void _finishDrag({double? primaryVelocity}) {
    if (!_draggingSheet) return;
    _draggingSheet = false;
    _lastStamp = null;
    if (_dismissUnderway) return;

    final ctrl = widget.sheetController;
    final velocityY = primaryVelocity ?? _lastVelocityY;
    _lastVelocityY = 0.0;

    final shouldClose = velocityY > _minFlingVelocity ||
        ctrl.value < _dismissProgressThreshold;
    if (shouldClose) {
      _popped = true;
      if (mounted) {
        Navigator.of(context).maybePop();
      }
    } else if (ctrl.value < 1.0) {
      ctrl.forward();
    }
  }

  void _scheduleFallbackFinish() {
    if (!_draggingSheet) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _draggingSheet) {
        _finishDrag();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerUp: (_) => _scheduleFallbackFinish(),
      onPointerCancel: (_) => _scheduleFallbackFinish(),
      child: NotificationListener<OverscrollIndicatorNotification>(
        onNotification: (n) {
          if (n.leading) {
            n.disallowIndicator();
          }
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (_dismissUnderway) return false;
            if (notification.metrics.axis != Axis.vertical) return false;

            if (notification is OverscrollNotification) {
              // Only active user finger pulls (never ballistic scroll flings) drag the sheet.
              final details = notification.dragDetails;
              if (details != null && notification.overscroll < 0) {
                final dy = -notification.overscroll;
                final stamp = details.sourceTimeStamp;
                if (stamp != null && _lastStamp != null) {
                  final dtSec =
                      (stamp - _lastStamp!).inMicroseconds / 1000000.0;
                  if (dtSec > 0.001) {
                    final instVel = dy / dtSec;
                    _lastVelocityY = _lastVelocityY * 0.35 + instVel * 0.65;
                  }
                }
                _lastStamp = stamp;
                _draggingSheet = true;
                final ctrl = widget.sheetController;
                ctrl.value = (ctrl.value - dy / _sheetHeight()).clamp(0.0, 1.0);
              }
            } else if (notification is ScrollUpdateNotification) {
              // If user pulled the sheet down and then reversed upward without lifting,
              // glide the sheet smoothly back up toward 1.0.
              final details = notification.dragDetails;
              final delta = notification.scrollDelta ?? 0.0;
              if (_draggingSheet &&
                  details != null &&
                  widget.sheetController.value < 1.0 &&
                  delta > 0) {
                _lastVelocityY = -delta * 60.0;
                final ctrl = widget.sheetController;
                ctrl.value =
                    (ctrl.value + delta / _sheetHeight()).clamp(0.0, 1.0);
              }
            } else if (notification is ScrollEndNotification) {
              if (_draggingSheet) {
                // DragEndDetails.primaryVelocity is positive when dragging downward.
                _finishDrag(
                  primaryVelocity: notification.dragDetails?.primaryVelocity,
                );
              }
            }
            return false;
          },
          child: widget.child,
        ),
      ),
    );
  }
}

/// Floating Liquid Glass modal dialog without an outer OpacityLayer so the
/// frosted glass backdrop never blanks or flashes during open/close.
Future<T?> showLiquidDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor:
        barrierColor ?? const Color(0xFF0F172A).withValues(alpha: 0.24),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (dialogCtx, _, _) => builder(dialogCtx),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(
        parent: anim,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return ScaleTransition(
        scale: Tween<double>(begin: 0.90, end: 1.0).animate(curved),
        child: child,
      );
    },
  );
}

/// Reusable Liquid Glass dialog shell.
class LiquidDialogContainer extends StatelessWidget {
  final Widget? title;
  final Widget content;
  final List<Widget>? actions;
  final EdgeInsetsGeometry contentPadding;

  const LiquidDialogContainer({
    super.key,
    this.title,
    required this.content,
    this.actions,
    this.contentPadding = const EdgeInsets.fromLTRB(22, 12, 22, 14),
  });

  @override
  Widget build(BuildContext context) {
    final insetBottom = MediaQuery.viewInsetsOf(context).bottom;
    final routeAnim = ModalRoute.of(context)?.animation;
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + insetBottom),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: LiquidGlassSurface(
            borderRadius: BorderRadius.circular(30),
            repaint: routeAnim,
            style: LiquidGlassStyle.modal.copyWith(
              tintColor: const Color(0xD6FFFFFF),
            ),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 20, 22, 4),
                      child: DefaultTextStyle.merge(
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.2,
                        ),
                        child: title!,
                      ),
                    ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: contentPadding,
                      child: content,
                    ),
                  ),
                  if (actions != null && actions!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      child: OverflowBar(
                        alignment: MainAxisAlignment.end,
                        spacing: 8,
                        overflowSpacing: 6,
                        children: actions!,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
