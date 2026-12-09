import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import 'shuichi_refresh_wrapper.dart';

/// Floating overlay sync capsule for background/programmatic syncs
/// (cold start auto-sync, term switches, silent re-login, offline retries).
/// Automatically yields to [ShuichiRefreshWrapper] during pull-to-refresh so
/// there is only ever ONE unified refresh/sync indicator, and retains the last
/// capsule during exit so the upward retraction animation is clearly visible.
class SyncStatusBar extends StatefulWidget {
  final AppController controller;
  final VoidCallback? onRetry;

  const SyncStatusBar({
    super.key,
    required this.controller,
    this.onRetry,
  });

  @override
  State<SyncStatusBar> createState() => _SyncStatusBarState();
}

class _SyncStatusBarState extends State<SyncStatusBar> {
  Timer? _hideTimer;
  bool _showSyncedToast = false;
  int _lastHandledPulse = 0;
  bool _dismissedError = false;
  Widget? _lastRenderedPill;

  @override
  void initState() {
    super.initState();
    _lastHandledPulse = widget.controller.syncPulseId;
    widget.controller.addListener(_onControllerChanged);
    ShuichiRefreshCoordinator.pullOverlayActive
        .addListener(_onPullCoordinatorChanged);
  }

  @override
  void didUpdateWidget(covariant SyncStatusBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    widget.controller.removeListener(_onControllerChanged);
    ShuichiRefreshCoordinator.pullOverlayActive
        .removeListener(_onPullCoordinatorChanged);
    super.dispose();
  }

  void _onPullCoordinatorChanged() {
    if (!mounted) return;
    if (ShuichiRefreshCoordinator.pullOverlayActive.value) {
      _hideTimer?.cancel();
      _showSyncedToast = false;
      _lastHandledPulse = widget.controller.syncPulseId;
    }
    setState(() {});
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final phase = widget.controller.syncPhase;
    final pulse = widget.controller.syncPulseId;

    // Pull-to-refresh renders its own integrated syncing/done pill; swallow duplicate pulses.
    if (ShuichiRefreshCoordinator.pullOverlayActive.value) {
      _lastHandledPulse = pulse;
      if (_showSyncedToast) {
        _hideTimer?.cancel();
        _showSyncedToast = false;
      }
      return;
    }

    if (phase == SyncPhase.syncing || phase == SyncPhase.silentRelogin) {
      _dismissedError = false;
    }

    if (phase == SyncPhase.synced && pulse != _lastHandledPulse) {
      _lastHandledPulse = pulse;
      _hideTimer?.cancel();
      setState(() => _showSyncedToast = true);
      _hideTimer = Timer(const Duration(milliseconds: 1100), () {
        if (mounted) {
          setState(() => _showSyncedToast = false);
        }
      });
    } else if (phase != SyncPhase.synced && _showSyncedToast) {
      _hideTimer?.cancel();
      setState(() => _showSyncedToast = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pullActive = ShuichiRefreshCoordinator.pullOverlayActive.value;
    final phase = widget.controller.syncPhase;
    final primary = Theme.of(context).colorScheme.primary;

    Widget? pill;

    if (!pullActive) {
      if (phase == SyncPhase.syncing || phase == SyncPhase.silentRelogin) {
        final isRelogin = phase == SyncPhase.silentRelogin;
        final bg = isRelogin ? const Color(0xFFFFF8E1) : primary;
        final fg = isRelogin ? const Color(0xFFB45309) : Colors.white;
        pill = _buildCapsule(
          bg: bg,
          fg: fg,
          borderColor: isRelogin ? fg.withValues(alpha: 0.25) : primary,
          leading: SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2.1, color: fg),
          ),
          text: isRelogin ? '正在自动续登...' : '正在同步...',
        );
      } else if (phase == SyncPhase.synced && _showSyncedToast) {
        pill = _buildCapsule(
          bg: const Color(0xFFECFDF5),
          fg: const Color(0xFF15803D),
          borderColor: const Color(0xFF86EFAC),
          leading: const Icon(
            Icons.check_circle_rounded,
            size: 16,
            color: Color(0xFF15803D),
          ),
          text: '已同步',
        );
      } else if ((phase == SyncPhase.cachedOffline ||
              phase == SyncPhase.error) &&
          !_dismissedError) {
        final isErr = phase == SyncPhase.error;
        final bg = isErr ? const Color(0xFFFEF2F2) : const Color(0xFFFFF7ED);
        final fg = isErr ? const Color(0xFFB91C1C) : const Color(0xFFC2410C);
        pill = _buildCapsule(
          bg: bg,
          fg: fg,
          borderColor: fg.withValues(alpha: 0.22),
          leading: Icon(
            isErr ? Icons.error_outline_rounded : Icons.cloud_off_rounded,
            size: 15,
            color: fg,
          ),
          text: widget.controller.syncMessage ?? '离线缓存',
          onTap: widget.onRetry ?? widget.controller.syncAllRealtime,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 6),
              Text(
                '重试',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => setState(() => _dismissedError = true),
                child: Icon(Icons.close_rounded, size: 15, color: fg),
              ),
            ],
          ),
        );
      }
    }

    if (pill != null) {
      _lastRenderedPill = pill;
    }
    final visible = pill != null;

    return ClipRect(
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          duration: Duration(milliseconds: visible ? 220 : 260),
          curve: visible ? Curves.easeOutCubic : Curves.easeInCubic,
          offset: visible ? Offset.zero : const Offset(0, -1.6),
          child: AnimatedOpacity(
            duration: Duration(milliseconds: visible ? 180 : 240),
            curve: visible ? Curves.easeOut : Curves.easeIn,
            opacity: visible ? 1.0 : 0.0,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
                child: pill ?? _lastRenderedPill ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCapsule({
    required Color bg,
    required Color fg,
    required Color borderColor,
    required Widget leading,
    required String text,
    VoidCallback? onTap,
    Widget? trailing,
  }) {
    return Material(
      color: bg,
      elevation: 6,
      shadowColor: Colors.black.withValues(alpha: 0.15),
      shape: StadiumBorder(side: BorderSide(color: borderColor, width: 1.2)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              leading,
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: fg,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}
