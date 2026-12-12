import 'dart:async';

import 'package:flutter/material.dart';

import '../liquid_glass/liquid_glass.dart';

enum ShuichiToastTone { info, success, warning, error }

/// Pure single-surface Liquid Glass capsule toast rendered on the root
/// [Overlay] — identical in translucent 3D bevel quality to the pull-to-refresh
/// and sync capsules, with zero transform-animation UV glitches.
class ShuichiToast {
  static _ToastController? _active;

  static void dismiss() {
    _active?.disposeImmediately();
    _active = null;
  }

  static void show(
    BuildContext context,
    String message, {
    ShuichiToastTone tone = ShuichiToastTone.info,
    Duration duration = const Duration(milliseconds: 2400),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final text = message.trim();
    if (text.isEmpty) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _active?.disposeImmediately();
    _active = null;

    final ctrl = _ToastController();
    _active = ctrl;

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (overlayCtx) => _ShuichiToastOverlay(
        controller: ctrl,
        message: text,
        tone: tone,
        duration: duration,
        actionLabel: actionLabel,
        onAction: onAction,
        onFinished: () {
          if (entry.mounted) {
            entry.remove();
          }
          if (identical(_active, ctrl)) {
            _active = null;
          }
        },
      ),
    );
    ctrl.entry = entry;
    overlay.insert(entry);
  }
}

class _ToastController {
  OverlayEntry? entry;
  VoidCallback? onForceDismiss;
  bool disposed = false;

  void disposeImmediately() {
    if (disposed) return;
    disposed = true;
    onForceDismiss?.call();
    if (entry?.mounted == true) {
      entry?.remove();
    }
    entry = null;
  }
}

class _ShuichiToastOverlay extends StatefulWidget {
  final _ToastController controller;
  final String message;
  final ShuichiToastTone tone;
  final Duration duration;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onFinished;

  const _ShuichiToastOverlay({
    required this.controller,
    required this.message,
    required this.tone,
    required this.duration,
    required this.onFinished,
    this.actionLabel,
    this.onAction,
  });

  @override
  State<_ShuichiToastOverlay> createState() => _ShuichiToastOverlayState();
}

class _ShuichiToastOverlayState extends State<_ShuichiToastOverlay> {
  Timer? _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    widget.controller.onForceDismiss = () {
      _timer?.cancel();
    };
    _timer = Timer(widget.duration, _close);
  }

  void _close() {
    if (_closing || widget.controller.disposed) return;
    _closing = true;
    _timer?.cancel();
    if (!widget.controller.disposed) {
      widget.onFinished();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  (IconData, Color) _visuals(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return switch (widget.tone) {
      ShuichiToastTone.success => (
          Icons.check_circle_rounded,
          const Color(0xFF16A34A),
        ),
      ShuichiToastTone.warning => (
          Icons.info_rounded,
          const Color(0xFFD97706),
        ),
      ShuichiToastTone.error => (
          Icons.error_rounded,
          const Color(0xFFDC2626),
        ),
      ShuichiToastTone.info => (
          Icons.notifications_none_rounded,
          primary,
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;
    final (icon, accent) = _visuals(context);

    return Positioned(
      top: topPad + 12,
      left: 16,
      right: 16,
      child: IgnorePointer(
        ignoring: widget.actionLabel == null,
        child: Align(
          alignment: Alignment.topCenter,
          child: LiquidJellyPill(
            coreColor: accent,
            coreOpacity: 0.72,
            foregroundColor: Colors.white,
            padding: EdgeInsets.fromLTRB(
              15,
              9.5,
              widget.actionLabel != null ? 10 : 16,
              9.5,
            ),
            leading: Icon(
              icon,
              size: 17,
              color: Colors.white,
            ),
            label: widget.message,
            trailing: (widget.actionLabel != null && widget.onAction != null)
                ? Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: GestureDetector(
                      onTap: () {
                        final cb = widget.onAction;
                        _close();
                        cb?.call();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          widget.actionLabel!,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}
