import 'package:flutter/material.dart';

import 'liquid_glass_surface.dart';

/// Presents a floating Liquid Glass modal bottom sheet with native Impeller
/// hardware frosted blur (zero background flashing on open/close!).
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
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor:
        barrierColor ?? const Color(0xFF0F172A).withValues(alpha: 0.20),
    builder: (sheetCtx) {
      final margin = outerMargin ?? const EdgeInsets.fromLTRB(10, 0, 10, 10);
      final radius = BorderRadius.circular(30);
      final routeAnim = ModalRoute.of(sheetCtx)?.animation;
      final glassStyle = LiquidGlassStyle.modal.copyWith(
        tintColor: tintColor ?? const Color(0xCEFFFFFF),
      );

      return Padding(
        padding: margin,
        child: LiquidGlassSurface(
          borderRadius: radius,
          style: glassStyle,
          // Keep GLSL u_rect locked 1:1 to every frame of sheet slide-in/out (0 flash/jump!)
          repaint: routeAnim,
          child: Material(
            color: Colors.transparent,
            child: Column(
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
            ),
          ),
        ),
      );
    },
  );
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
