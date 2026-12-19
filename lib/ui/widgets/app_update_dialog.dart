import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../models/hub_models.dart';
import '../../services/app_update_service.dart';
import '../../services/hub_cloud_service.dart';
import '../liquid_glass/liquid_glass.dart';

enum _UpdatePhase {
  idle,
  downloading,
  readyToInstall,
  permissionRequired,
  error,
}

class AppUpdateDialog extends StatefulWidget {
  final AppReleaseInfo release;
  final VoidCallback? onDismissed;
  final Future<void> Function(String url) onOpenExternalUrl;
  final AppUpdateService? updateService;

  const AppUpdateDialog({
    super.key,
    required this.release,
    required this.onOpenExternalUrl,
    this.onDismissed,
    this.updateService,
  });

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog>
    with WidgetsBindingObserver {
  late final AppUpdateService _service;
  late final List<AppUpdateRoute> _routes;

  _UpdatePhase _phase = _UpdatePhase.idle;
  AppUpdateProgress? _progress;
  CancelToken? _cancelToken;

  String? _downloadedFilePath;
  int _downloadedFileSize = 0;
  String _errorMessage = '';
  bool _waitingForPermissionReturn = false;
  bool _installingNow = false;

  bool get _canInAppDownload =>
      _service.supportsInAppInstall && _routes.isNotEmpty;

  String get _browserFallbackUrl {
    if (!_service.supportsInAppInstall) {
      final pref = widget.release.preferredDownloadUrl;
      if (pref.isNotEmpty && !AppUpdateService.isDirectApkUrl(pref)) {
        return pref;
      }
      if (widget.release.htmlUrl.trim().isNotEmpty) {
        return widget.release.htmlUrl.trim();
      }
      return JwxtConstants.releasesUrl;
    }
    if (widget.release.preferredDownloadUrl.isNotEmpty) {
      return widget.release.preferredDownloadUrl;
    }
    return JwxtConstants.releasesUrl;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _service = widget.updateService ?? AppUpdateService();
    _routes = AppUpdateService.buildCandidateRoutes(widget.release);
    if (_canInAppDownload) {
      unawaited(_probeCachedApk());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelToken?.cancel('dialog disposed');
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingForPermissionReturn) {
      _waitingForPermissionReturn = false;
      unawaited(_resumeInstallAfterPermission());
    }
  }

  Future<void> _probeCachedApk() async {
    final cached = await _service.findCachedApk(widget.release);
    if (!mounted || cached == null || _phase != _UpdatePhase.idle) return;
    setState(() {
      _downloadedFilePath = cached.filePath;
      _downloadedFileSize = cached.fileSize;
    });
  }

  Future<void> _resumeInstallAfterPermission() async {
    final path = _downloadedFilePath;
    if (path == null || !mounted) return;
    final granted = await _service.canRequestPackageInstalls();
    if (!mounted) return;
    if (granted) {
      await _triggerInstall(path);
    }
  }

  Future<void> _startDownload({bool forceRedownload = false}) async {
    if (_phase == _UpdatePhase.downloading) return;
    _cancelToken?.cancel();
    final token = CancelToken();
    _cancelToken = token;

    setState(() {
      _phase = _UpdatePhase.downloading;
      _errorMessage = '';
      _progress = AppUpdateProgress(
        receivedBytes: 0,
        totalBytes: -1,
        routeLabel: _routes.isNotEmpty ? _routes.first.label : '',
        routeIndex: 0,
        routeCount: _routes.length,
      );
    });

    final result = await _service.downloadApk(
      widget.release,
      cancelToken: token,
      forceRedownload: forceRedownload,
      onProgress: (p) {
        if (!mounted || token.isCancelled) return;
        setState(() => _progress = p);
      },
    );

    if (!mounted) return;
    if (result.isCancelled) {
      setState(() {
        _phase = _UpdatePhase.idle;
        _progress = null;
      });
      return;
    }

    if (!result.isSuccess || result.filePath == null) {
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage =
            result.errorMessage.isNotEmpty ? result.errorMessage : '下载失败，请重试';
      });
      return;
    }

    setState(() {
      _downloadedFilePath = result.filePath;
      _downloadedFileSize = result.fileSize;
      _phase = _UpdatePhase.readyToInstall;
    });
    await _triggerInstall(result.filePath!);
  }

  Future<void> _triggerInstall(String filePath) async {
    if (_installingNow) return;
    _installingNow = true;
    try {
      final res = await _service.installApk(filePath);
      if (!mounted) return;
      switch (res.status) {
        case AppInstallStatus.launched:
          setState(() {
            _phase = _UpdatePhase.readyToInstall;
            _errorMessage = '';
          });
          break;
        case AppInstallStatus.permissionRequired:
          setState(() {
            _phase = _UpdatePhase.permissionRequired;
            _errorMessage = res.message;
          });
          break;
        case AppInstallStatus.invalidFile:
          setState(() {
            _downloadedFilePath = null;
            _downloadedFileSize = 0;
            _phase = _UpdatePhase.error;
            _errorMessage =
                res.message.isNotEmpty ? res.message : '安装包文件损坏，请重新下载';
          });
          break;
        case AppInstallStatus.unsupported:
        case AppInstallStatus.error:
          setState(() {
            _phase = _UpdatePhase.error;
            _errorMessage =
                res.message.isNotEmpty ? res.message : '无法拉起系统安装器，请改用浏览器下载';
          });
          break;
      }
    } finally {
      _installingNow = false;
    }
  }

  Future<void> _openPermissionSettings() async {
    _waitingForPermissionReturn = true;
    final opened = await _service.openInstallPermissionSettings();
    if (!opened && mounted) {
      _waitingForPermissionReturn = false;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = '无法自动打开授权页面，请在系统设置中允许「水池」安装未知应用后重试';
      });
    }
  }

  void _cancelDownload() {
    _cancelToken?.cancel('user cancelled');
  }

  Future<void> _openInBrowser() async {
    final url = _browserFallbackUrl;
    if (!widget.release.forceUpdate) {
      Navigator.of(context).pop();
    }
    await widget.onOpenExternalUrl(url);
  }

  void _dismissLater() {
    widget.onDismissed?.call();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final canPopDialog =
        !widget.release.forceUpdate && _phase != _UpdatePhase.downloading;
    final hasCachedApk =
        _downloadedFilePath != null && _downloadedFileSize > 0;

    return PopScope(
      canPop: canPopDialog,
      child: LiquidDialogContainer(
        title: Row(
          children: [
            const Expanded(
              child: Text(
                '发现新版本',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            if (widget.release.forceUpdate) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: const Text(
                  '重要',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'v${widget.release.version}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: primary,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: _phase == _UpdatePhase.idle ? 220 : 120,
                  ),
                  child: SingleChildScrollView(
                    child: Builder(
                      builder: (context) {
                        final cleaned = HubCloudService.cleanReleaseNotes(
                          widget.release.notes,
                        );
                        final displayNotes = cleaned.isNotEmpty
                            ? cleaned
                            : (widget.release.notes.trim().isNotEmpty
                                ? widget.release.notes.trim()
                                : '包含体验优化与问题修复。');
                        return Text(
                          displayNotes,
                          style: const TextStyle(fontSize: 13.5, height: 1.5),
                        );
                      },
                    ),
                  ),
                ),
                if (_phase == _UpdatePhase.idle && hasCachedApk) ...[
                  const SizedBox(height: 12),
                  _StatusBanner(
                    icon: Icons.check_circle_outline_rounded,
                    color: const Color(0xFF15803D),
                    text:
                        '安装包已就绪（${AppUpdateProgress.formatBytes(_downloadedFileSize)}），可直接安装',
                  ),
                ],
                if (_phase == _UpdatePhase.downloading) ...[
                  const SizedBox(height: 14),
                  _DownloadProgressCard(
                    progress: _progress,
                    primary: primary,
                  ),
                ],
                if (_phase == _UpdatePhase.readyToInstall) ...[
                  const SizedBox(height: 12),
                  _StatusBanner(
                    icon: Icons.install_mobile_rounded,
                    color: const Color(0xFF15803D),
                    text:
                        '下载完成（${AppUpdateProgress.formatBytes(_downloadedFileSize)}），请在弹出的系统安装界面确认安装',
                  ),
                ],
                if (_phase == _UpdatePhase.permissionRequired) ...[
                  const SizedBox(height: 12),
                  const _StatusBanner(
                    icon: Icons.verified_user_outlined,
                    color: Color(0xFFD97706),
                    text: '首次应用内更新需开启「允许安装未知应用」权限，开启后返回水池将自动继续安装',
                  ),
                ],
                if (_phase == _UpdatePhase.error) ...[
                  const SizedBox(height: 12),
                  _StatusBanner(
                    icon: Icons.error_outline_rounded,
                    color: const Color(0xFFDC2626),
                    text: _errorMessage.isNotEmpty
                        ? _errorMessage
                        : '更新失败，请重试或改用浏览器下载',
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: _buildActions(hasCachedApk),
      ),
    );
  }

  List<Widget> _buildActions(bool hasCachedApk) {
    switch (_phase) {
      case _UpdatePhase.idle:
        if (!_canInAppDownload) {
          return [
            if (!widget.release.forceUpdate)
              TextButton(
                onPressed: _dismissLater,
                child: const Text('稍后'),
              ),
            FilledButton(
              onPressed: _openInBrowser,
              child: Text(Platform.isIOS ? '前往下载 IPA' : '前往下载'),
            ),
          ];
        }
        return [
          if (!widget.release.forceUpdate)
            TextButton(
              onPressed: _dismissLater,
              child: const Text('稍后'),
            ),
          if (hasCachedApk)
            TextButton(
              onPressed: () => _startDownload(forceRedownload: true),
              child: const Text('重新下载'),
            )
          else
            TextButton(
              onPressed: _openInBrowser,
              child: const Text('浏览器'),
            ),
          FilledButton(
            onPressed: hasCachedApk
                ? () => _triggerInstall(_downloadedFilePath!)
                : () => _startDownload(),
            child: Text(hasCachedApk ? '立即安装' : '立即更新'),
          ),
        ];

      case _UpdatePhase.downloading:
        return [
          TextButton(
            onPressed: _cancelDownload,
            child: const Text('取消下载'),
          ),
        ];

      case _UpdatePhase.readyToInstall:
        return [
          if (!widget.release.forceUpdate)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          FilledButton(
            onPressed: _downloadedFilePath == null
                ? () => _startDownload(forceRedownload: true)
                : () => _triggerInstall(_downloadedFilePath!),
            child: const Text('立即安装'),
          ),
        ];

      case _UpdatePhase.permissionRequired:
        return [
          if (!widget.release.forceUpdate)
            TextButton(
              onPressed: _dismissLater,
              child: const Text('稍后'),
            ),
          FilledButton(
            onPressed: _openPermissionSettings,
            child: const Text('前往授权'),
          ),
        ];

      case _UpdatePhase.error:
        return [
          if (!widget.release.forceUpdate)
            TextButton(
              onPressed: _dismissLater,
              child: const Text('稍后'),
            ),
          TextButton(
            onPressed: _openInBrowser,
            child: const Text('浏览器下载'),
          ),
          FilledButton(
            onPressed: () => _startDownload(forceRedownload: true),
            child: const Text('重试'),
          ),
        ];
    }
  }
}

class _DownloadProgressCard extends StatelessWidget {
  final AppUpdateProgress? progress;
  final Color primary;

  const _DownloadProgressCard({
    required this.progress,
    required this.primary,
  });

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final statusText = p == null
        ? '准备下载...'
        : p.switchingRoute
            ? '正在切换连接重试...'
            : '正在下载安装包';
    final percentText = p?.percent != null ? '${p!.percent}%' : '';
    final sizeText = p != null && p.receivedBytes > 0
        ? p.formattedSizeProgress
        : '连接服务器中...';
    final speedText = p?.formattedSpeed ?? '';

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: primary.withValues(alpha: 0.14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  statusText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87,
                  ),
                ),
              ),
              if (percentText.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  percentText,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: p?.fraction,
              minHeight: 7,
              backgroundColor: primary.withValues(alpha: 0.14),
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: Text(
                  sizeText,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Colors.black54,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (speedText.isNotEmpty)
                Text(
                  speedText,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;

  const _StatusBanner({
    required this.icon,
    required this.color,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
