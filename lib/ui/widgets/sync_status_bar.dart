import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import 'shuichi_refresh_wrapper.dart';

/// Floating Liquid Glass sync status capsule identical in optical finish to the
/// sculpted 3D pull-to-refresh pill — mounted cleanly at its anchored slot with
/// zero transition-transform distortion.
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
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ShuichiRefreshCoordinator.pullOverlayActive.value) {
      return const SizedBox.shrink();
    }

    final phase = widget.controller.syncPhase;
    final primary = Theme.of(context).colorScheme.primary;

    Widget? pill;
    if (phase == SyncPhase.syncing || phase == SyncPhase.silentRelogin) {
      final isRelogin = phase == SyncPhase.silentRelogin;
      pill = LiquidJellyPill(
        coreColor: isRelogin ? const Color(0xFFD97706) : primary,
        coreOpacity: 0.72,
        foregroundColor: Colors.white,
        leading: const SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 2.1,
            color: Colors.white,
          ),
        ),
        label: isRelogin ? '正在自动续登...' : '正在同步...',
      );
    } else if (phase == SyncPhase.synced && _showSyncedToast) {
      pill = const LiquidJellyPill(
        coreColor: Color(0xFF16A34A),
        coreOpacity: 0.72,
        foregroundColor: Colors.white,
        leading: Icon(
          Icons.check_circle_rounded,
          size: 16,
          color: Colors.white,
        ),
        label: '已同步',
      );
    } else if ((phase == SyncPhase.cachedOffline || phase == SyncPhase.error) &&
        !_dismissedError) {
      final isErr = phase == SyncPhase.error;
      pill = LiquidJellyPill(
        coreColor: isErr ? const Color(0xFFDC2626) : const Color(0xFFEA580C),
        coreOpacity: 0.72,
        foregroundColor: Colors.white,
        leading: Icon(
          isErr ? Icons.error_outline_rounded : Icons.cloud_off_rounded,
          size: 15,
          color: Colors.white,
        ),
        label: widget.controller.syncMessage ?? '离线缓存',
        onTap: widget.onRetry ?? widget.controller.syncAllRealtime,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(999),
              ),
              child: const Text(
                '重试',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => setState(() => _dismissedError = true),
              child: const Icon(
                Icons.close_rounded,
                size: 15,
                color: Colors.white,
              ),
            ),
          ],
        ),
      );
    }

    if (pill == null) return const SizedBox.shrink();

    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
        child: pill,
      ),
    );
  }
}
