import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../models/hub_models.dart';
import '../../services/app_update_service.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import 'app_update_dialog.dart';
import 'shuichi_toast.dart';

const _externalLauncherChannel = MethodChannel('cn.edu.hbwe.shuichi/launcher');

Future<bool> _launchExternalUrl(String url) async {
  if (url.trim().isEmpty) return false;
  try {
    final res = await _externalLauncherChannel
        .invokeMethod<bool>('openExternalUrl', {'url': url.trim()});
    return res == true;
  } catch (_) {
    return false;
  }
}

Future<void> _openUrlOrCopy(BuildContext context, String url) async {
  final target = url.trim();
  if (target.isEmpty) return;
  final opened = await _launchExternalUrl(target);
  if (!opened) {
    await Clipboard.setData(ClipboardData(text: target));
    if (context.mounted) {
      ShuichiToast.show(context, '已复制链接，请在浏览器中打开');
    }
  }
}

/// Consistent top-right 「池」 button anchored at the exact same pixel
/// position across ALL 5 main tabs (课表 / 空教室 / 学业 / 二课 / 我的).
/// Upgraded with Kyant0 interactive Liquid Glass rubber-band press & rim glow.
class ShuichiHubButton extends StatelessWidget {
  final AppController controller;

  const ShuichiHubButton({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final showRedDot = controller.hasHubRedDot;
        return Tooltip(
          message: '水池中心',
          child: SizedBox(
            width: 32,
            height: 32,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                LiquidButton(
                  width: 32,
                  height: 32,
                  padding: EdgeInsets.zero,
                  borderRadius: BorderRadius.circular(11),
                  useBackdropShader: false,
                  surfaceColor: primary.withValues(alpha: 0.11),
                  elevationOpacity: 0.06,
                  onTap: () => showShuichiHubSheet(context, controller),
                  child: Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: primary.withValues(alpha: 0.22),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      '池',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: primary,
                        height: 1.0,
                      ),
                    ),
                  ),
                ),
                if (showRedDot)
                  Positioned(
                    right: -1,
                    top: -1,
                    child: IgnorePointer(
                      child: Container(
                        key: const ValueKey('hub_unread_red_dot'),
                        width: 7.5,
                        height: 7.5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE53935),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.3),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFE53935)
                                  .withValues(alpha: 0.45),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Presents the extensible 水池中心 floating Liquid Glass sheet.
Future<void> showShuichiHubSheet(
  BuildContext context,
  AppController controller,
) async {
  controller.setHubSheetOpen(true);
  unawaited(controller.refreshHubOnSheetOpen());
  try {
    await showLiquidBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => _ShuichiHubSheetBody(
        hostContext: context,
        controller: controller,
      ),
    );
  } finally {
    controller.setHubSheetOpen(false);
  }
}

class _ShuichiHubSheetBody extends StatelessWidget {
  final BuildContext hostContext;
  final AppController controller;

  const _ShuichiHubSheetBody({
    required this.hostContext,
    required this.controller,
  });

  Future<void> _openFromSheet(BuildContext sheetCtx, String url) async {
    Navigator.of(sheetCtx).pop();
    if (hostContext.mounted) {
      await _openUrlOrCopy(hostContext, url);
    }
  }

  Future<void> _handleFeedbackTap(BuildContext sheetCtx) async {
    if (!controller.hubService.isCloudConfigured) {
      await _openFromSheet(sheetCtx, JwxtConstants.feedbackUrl);
      return;
    }
    Navigator.of(sheetCtx).pop();
    if (!hostContext.mounted) return;
    await showLiquidBottomSheet<void>(
      context: hostContext,
      builder: (_) => _HubFeedbackSheet(
        hostContext: hostContext,
        controller: controller,
      ),
    );
  }

  Future<void> _handleCheckUpdate(BuildContext sheetCtx) async {
    if (controller.checkingUpdate) return;
    final existing = controller.availableUpdate;
    if (existing != null) {
      Navigator.of(sheetCtx).pop();
      if (hostContext.mounted) {
        await showShuichiUpdateDialog(hostContext, existing);
      }
      return;
    }

    final result = await controller.checkForUpdates();
    if (!sheetCtx.mounted) return;

    final release = result?.latestRelease;
    if (release != null &&
        release.isNewerThan(
          currentVersion: JwxtConstants.appVersion,
          currentBuild: JwxtConstants.appBuildNumber,
        )) {
      Navigator.of(sheetCtx).pop();
      if (hostContext.mounted) {
        await showShuichiUpdateDialog(hostContext, release);
      }
      return;
    }

    Navigator.of(sheetCtx).pop();
    if (!hostContext.mounted) return;
    if (release != null) {
      ShuichiToast.show(
        hostContext,
        '当前已是最新版本 v${JwxtConstants.appVersion}',
        tone: ShuichiToastTone.success,
      );
    } else {
      ShuichiToast.show(
        hostContext,
        '暂未获取到新版本',
        actionLabel: '发布页',
        onAction: () {
          if (hostContext.mounted) {
            _openUrlOrCopy(hostContext, JwxtConstants.releasesUrl);
          }
        },
      );
    }
  }

  Future<void> _copyDiagnostics(BuildContext sheetCtx) async {
    final sanitized = controller.buildSanitizedDiagnostics();
    await Clipboard.setData(ClipboardData(text: sanitized));
    if (sheetCtx.mounted) {
      Navigator.of(sheetCtx).pop();
    }
    if (hostContext.mounted) {
      ShuichiToast.show(
        hostContext,
        '已复制脱敏诊断日志',
        tone: ShuichiToastTone.success,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final update = controller.availableUpdate;
        final announcement = controller.activeAnnouncement;
        final checking = controller.checkingUpdate;

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Row(
                  children: [
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(11),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFF0EA5E9)
                                          .withValues(alpha: 0.24),
                                      blurRadius: 12,
                                      spreadRadius: -1,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Image.asset(
                            JwxtConstants.logoAssetPath,
                            width: 44,
                            height: 44,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            JwxtConstants.appName,
                            style: TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 1),
                          Text(
                            JwxtConstants.schoolName,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black45,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.11),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: primary.withValues(alpha: 0.18),
                        ),
                      ),
                      child: Text(
                        'v${JwxtConstants.appVersion}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: primary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (announcement != null) ...[
                  const SizedBox(height: 12),
                  _AnnouncementCard(
                    announcement: announcement,
                    onTap: announcement.linkUrl.isEmpty
                        ? null
                        : () => _openFromSheet(context, announcement.linkUrl),
                  ),
                ],
                const SizedBox(height: 14),
                LiquidGlassCard(
                  opacity: 0.72,
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.code_rounded),
                        title: const Text('GitHub 开源仓库'),
                        trailing: const _HubTrailing('访问'),
                        onTap: () => _openFromSheet(
                          context,
                          JwxtConstants.githubRepoUrl,
                        ),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.feedback_outlined),
                        title: const Text('问题反馈与建议'),
                        trailing: const _HubTrailing('提交'),
                        onTap: () => _handleFeedbackTap(context),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.system_update_outlined),
                        title: const Text('检查更新'),
                        trailing: checking
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : _HubTrailing(
                                update != null
                                    ? 'v${update.version}'
                                    : 'v${JwxtConstants.appVersion}',
                                highlight: update != null,
                              ),
                        onTap: () => _handleCheckUpdate(context),
                      ),
                      const Divider(height: 1, indent: 56),
                      ListTile(
                        leading: const Icon(Icons.bug_report_outlined),
                        title: const Text('复制诊断日志'),
                        trailing: const Icon(
                          Icons.copy_rounded,
                          size: 17,
                          color: Colors.black38,
                        ),
                        onTap: () => _copyDiagnostics(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AnnouncementCard extends StatelessWidget {
  final HubAnnouncement announcement;
  final VoidCallback? onTap;

  const _AnnouncementCard({required this.announcement, this.onTap});

  @override
  Widget build(BuildContext context) {
    final accent = announcement.isWarn
        ? const Color(0xFFD97706)
        : Theme.of(context).colorScheme.primary;
    return LiquidGlassCard(
      borderRadius: BorderRadius.circular(18),
      borderAccent: accent,
      opacity: 0.78,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              announcement.isWarn
                  ? Icons.campaign_rounded
                  : Icons.info_outline_rounded,
              size: 18,
              color: accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  announcement.title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (announcement.body.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    announcement.body,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.black54,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onTap != null)
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: Colors.black38,
            ),
        ],
      ),
    );
  }
}

Future<void> showShuichiUpdateDialog(
  BuildContext context,
  AppReleaseInfo release, {
  VoidCallback? onDismissed,
  AppUpdateService? updateService,
}) async {
  await showLiquidDialog<void>(
    context: context,
    barrierDismissible: !release.forceUpdate,
    builder: (_) => AppUpdateDialog(
      release: release,
      onDismissed: onDismissed,
      updateService: updateService,
      onOpenExternalUrl: (url) => _openUrlOrCopy(context, url),
    ),
  );
}

class _HubFeedbackSheet extends StatefulWidget {
  final BuildContext hostContext;
  final AppController controller;

  const _HubFeedbackSheet({
    required this.hostContext,
    required this.controller,
  });

  @override
  State<_HubFeedbackSheet> createState() => _HubFeedbackSheetState();
}

class _HubFeedbackSheetState extends State<_HubFeedbackSheet> {
  final _contentCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  HubFeedbackCategory _category = HubFeedbackCategory.bug;
  bool _attachDiagnostics = true;
  bool _submitting = false;
  String? _contentError;

  @override
  void dispose() {
    _contentCtrl.dispose();
    _contactCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final trimmed = _contentCtrl.text.trim();
    if (trimmed.length < 4) {
      setState(() => _contentError = '请至少输入 4 个字的反馈说明');
      ShuichiToast.show(
        context,
        '请至少输入 4 个字的反馈说明',
        tone: ShuichiToastTone.warning,
      );
      return;
    }
    setState(() {
      _contentError = null;
      _submitting = true;
    });
    final res = await widget.controller.submitHubFeedback(
      category: _category,
      content: trimmed,
      contact: _contactCtrl.text,
      attachDiagnostics: _attachDiagnostics,
    );
    if (!mounted) return;
    setState(() => _submitting = false);

    if (res.ok) {
      Navigator.of(context).pop();
      if (widget.hostContext.mounted) {
        ShuichiToast.show(
          widget.hostContext,
          res.message,
          tone: ShuichiToastTone.success,
        );
      }
    } else {
      final isNetErr = res.message.contains('网络');
      if (isNetErr && trimmed.isNotEmpty) {
        final draft = StringBuffer()..writeln('[${_category.label}] $trimmed');
        if (_contactCtrl.text.trim().isNotEmpty) {
          draft.writeln('联系方式：${_contactCtrl.text.trim()}');
        }
        if (_attachDiagnostics) {
          draft
            ..writeln()
            ..writeln(widget.controller.buildSanitizedDiagnostics());
        }
        await Clipboard.setData(ClipboardData(text: draft.toString()));
      }
      if (!mounted) return;
      ShuichiToast.show(
        context,
        isNetErr ? '云端直连失败，已复制内容，可前往 GitHub 粘贴' : res.message,
        tone: ShuichiToastTone.error,
        duration: const Duration(milliseconds: 3400),
        actionLabel: isNetErr ? '去 GitHub' : null,
        onAction: isNetErr
            ? () {
                if (mounted) Navigator.of(context).pop();
                if (widget.hostContext.mounted) {
                  _openUrlOrCopy(
                    widget.hostContext,
                    JwxtConstants.feedbackUrl,
                  );
                }
              }
            : null,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 2, 18, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '问题反馈与建议',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      if (widget.hostContext.mounted) {
                        _openUrlOrCopy(
                          widget.hostContext,
                          JwxtConstants.feedbackUrl,
                        );
                      }
                    },
                    child: const Text('GitHub Issues'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: HubFeedbackCategory.values.map((cat) {
                  return ChoiceChip(
                    label: Text(cat.label),
                    selected: _category == cat,
                    onSelected: (_) => setState(() => _category = cat),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _contentCtrl,
                maxLines: 4,
                maxLength: 1000,
                onChanged: (_) {
                  if (_contentError != null &&
                      _contentCtrl.text.trim().length >= 4) {
                    setState(() => _contentError = null);
                  }
                },
                decoration: InputDecoration(
                  labelText: '反馈内容',
                  alignLabelWithHint: true,
                  errorText: _contentError,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _contactCtrl,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: '联系方式（选填）',
                  counterText: '',
                ),
              ),
              const SizedBox(height: 6),
              LiquidSwitchTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _attachDiagnostics,
                onChanged: (v) => setState(() => _attachDiagnostics = v),
                title: const Text(
                  '附带脱敏诊断日志',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          '提交',
                          style: TextStyle(fontWeight: FontWeight.w700),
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

class _HubTrailing extends StatelessWidget {
  final String text;
  final bool highlight;

  const _HubTrailing(this.text, {this.highlight = false});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: highlight ? FontWeight.w700 : FontWeight.normal,
            color: highlight ? primary : Colors.black45,
          ),
        ),
        const SizedBox(width: 2),
        Icon(
          Icons.chevron_right_rounded,
          color: highlight ? primary : Colors.black38,
        ),
      ],
    );
  }
}
