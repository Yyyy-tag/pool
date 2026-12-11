import 'dart:async';

import 'package:flutter/material.dart';

enum ShuichiToastTone { info, success, warning, error }

/// Sleek, light, top-floating capsule toast rendered on the root [Overlay],
/// so it stays clearly visible above modal bottom sheets, dialogs, and soft
/// keyboards without ugly dark full-width SnackBar blocks.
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

class _ShuichiToastOverlayState extends State<_ShuichiToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  late final Animation<double> _fade;
  late final Animation<Offset> _slide;
  Timer? _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 210),
      reverseDuration: const Duration(milliseconds: 150),
    );
    _fade = CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic);
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.35),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));

    widget.controller.onForceDismiss = () {
      _timer?.cancel();
    };

    _anim.forward();
    _timer = Timer(widget.duration, _close);
  }

  Future<void> _close() async {
    if (_closing || widget.controller.disposed) return;
    _closing = true;
    _timer?.cancel();
    try {
      await _anim.reverse();
    } catch (_) {}
    if (!widget.controller.disposed) {
      widget.onFinished();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _anim.dispose();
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
    final primary = Theme.of(context).colorScheme.primary;

    return Positioned(
      top: topPad + 12,
      left: 16,
      right: 16,
      child: IgnorePointer(
        ignoring: widget.actionLabel == null,
        child: Align(
          alignment: Alignment.topCenter,
          child: FadeTransition(
            opacity: _fade,
            child: SlideTransition(
              position: _slide,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: EdgeInsets.fromLTRB(
                      13,
                      10,
                      widget.actionLabel != null ? 8 : 14,
                      10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFAFFFFFF),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.18),
                        width: 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.09),
                          blurRadius: 20,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 18, color: accent),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            widget.message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF0F172A),
                              height: 1.3,
                            ),
                          ),
                        ),
                        if (widget.actionLabel != null &&
                            widget.onAction != null) ...[
                          const SizedBox(width: 6),
                          TextButton(
                            onPressed: () {
                              final cb = widget.onAction;
                              _close();
                              cb?.call();
                            },
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              foregroundColor: primary,
                              textStyle: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            child: Text(widget.actionLabel!),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
