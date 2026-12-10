import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../models/hub_models.dart';
import '../../state/app_controller.dart';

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
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('已复制链接，请在浏览器中打开')),
        );
    }
  }
}

/// Consistent top-right 「池」 button anchored at the exact same pixel
/// position across ALL 5 main tabs (课表 / 空教室 / 学业 / 二课 / 我的).
/// Opens the 水池中心 sheet (GitHub, feedback, update check, diagnostic copy).
class ShuichiHubButton extends StatelessWidget {
  final AppController controller;

  const ShuichiHubButton({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final hasUpdate = controller.availableUpdate != null;
        return Tooltip(
          message: '水池中心',
          child: SizedBox(
            width: 32,
            height: 32,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Material(
                  color: primary.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => showShuichiHubSheet(context, controller),
                    child: Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: primary.withValues(alpha: 0.18),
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
                ),
                if (hasUpdate)
                  Positioned(
                    right: -1,
                    top: -1,
                    child: IgnorePointer(
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE53935),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.2),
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

/// Presents the extensible 水池中心 bottom sheet (GitHub / 反馈 / 更新 / 诊断).
Future<void> showShuichiHubSheet(
  BuildContext context,
  AppController controller,
) async {
  unawaited(controller.refreshHubOnSheetOpen());
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: const Color(0xFFF4F7FB),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => _ShuichiHubSheetBody(
      hostContext: context,
      controller: controller,
    ),
  );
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
    await showModalBottomSheet<void>(
      context: hostContext,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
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
    final messenger = ScaffoldMessenger.of(hostContext)..hideCurrentSnackBar();
    if (release != null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('当前已是最新版本 v${JwxtConstants.appVersion}'),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: const Text('暂未获取到新版本'),
          action: SnackBarAction(
            label: '发布页',
            onPressed: () {
              if (hostContext.mounted) {
                _openUrlOrCopy(hostContext, JwxtConstants.releasesUrl);
              }
            },
          ),
        ),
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
      ScaffoldMessenger.of(hostContext)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('已复制脱敏诊断日志')),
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
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.black.withValues(alpha: 0.06),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        JwxtConstants.logoAssetPath,
                        fit: BoxFit.cover,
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
                              fontSize: 17,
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
                        horizontal: 9,
                        vertical: 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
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
                Card(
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
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: 0.24)),
          ),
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
        ),
      ),
    );
  }
}

Future<void> showShuichiUpdateDialog(
  BuildContext context,
  AppReleaseInfo release, {
  VoidCallback? onDismissed,
}) async {
  final primary = Theme.of(context).colorScheme.primary;
  await showDialog<void>(
    context: context,
    barrierDismissible: !release.forceUpdate,
    builder: (dialogCtx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          const Expanded(
            child: Text(
              '发现新版本',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'v${release.version}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: primary,
              ),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 260),
        child: SingleChildScrollView(
          child: Text(
            release.notes.isNotEmpty
                ? release.notes
                : '包含体验优化与问题修复。',
            style: const TextStyle(fontSize: 13.5, height: 1.45),
          ),
        ),
      ),
      actions: [
        if (!release.forceUpdate)
          TextButton(
            onPressed: () {
              onDismissed?.call();
              Navigator.of(dialogCtx).pop();
            },
            child: const Text('稍后'),
          ),
        if (release.mirrorUrl.isNotEmpty && release.downloadUrl.isNotEmpty)
          TextButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              _openUrlOrCopy(context, release.downloadUrl);
            },
            child: const Text('GitHub 原链'),
          )
        else if (release.htmlUrl.isNotEmpty &&
            release.htmlUrl != release.preferredDownloadUrl)
          TextButton(
            onPressed: () {
              Navigator.of(dialogCtx).pop();
              _openUrlOrCopy(context, release.htmlUrl);
            },
            child: const Text('发布页'),
          ),
        FilledButton(
          onPressed: () {
            Navigator.of(dialogCtx).pop();
            _openUrlOrCopy(
              context,
              release.preferredDownloadUrl.isNotEmpty
                  ? release.preferredDownloadUrl
                  : JwxtConstants.releasesUrl,
            );
          },
          child: Text(release.mirrorUrl.isNotEmpty ? '加速下载' : '下载更新'),
        ),
      ],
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

  @override
  void dispose() {
    _contentCtrl.dispose();
    _contactCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    final res = await widget.controller.submitHubFeedback(
      category: _category,
      content: _contentCtrl.text,
      contact: _contactCtrl.text,
      attachDiagnostics: _attachDiagnostics,
    );
    if (!mounted) return;
    setState(() => _submitting = false);

    if (res.ok) {
      Navigator.of(context).pop();
      if (widget.hostContext.mounted) {
        ScaffoldMessenger.of(widget.hostContext)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(res.message)));
      }
    } else {
      final isNetErr = res.message.contains('网络');
      if (isNetErr && _contentCtrl.text.trim().isNotEmpty) {
        final draft = StringBuffer()
          ..writeln('[${_category.label}] ${_contentCtrl.text.trim()}');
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
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              isNetErr ? '云端直连失败，已复制内容，可前往 GitHub 粘贴反馈' : res.message,
            ),
            action: isNetErr
                ? SnackBarAction(
                    label: '去 GitHub',
                    onPressed: () {
                      Navigator.of(context).pop();
                      if (widget.hostContext.mounted) {
                        _openUrlOrCopy(
                          widget.hostContext,
                          JwxtConstants.feedbackUrl,
                        );
                      }
                    },
                  )
                : null,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottomInset),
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
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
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
                decoration: const InputDecoration(
                  labelText: '反馈内容',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _contactCtrl,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: '联系方式（选填）',
                  counterText: '',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _attachDiagnostics,
                onChanged: (v) => setState(() => _attachDiagnostics = v),
                title: const Text(
                  '附带脱敏诊断日志',
                  style: TextStyle(fontSize: 14),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 44,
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
                      : const Text('提交'),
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
