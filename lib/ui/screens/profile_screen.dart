import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import '../widgets/oiia_cat_easter_egg.dart';
import '../widgets/shuichi_hub_button.dart';
import '../widgets/shuichi_tgs_avatar.dart';
import 'navbar_settings_screen.dart';
import 'schedule_settings_screen.dart';
import 'timetable_screen.dart';
import 'webview_portal_screen.dart';
import 'zq2ke_webview_screen.dart';

class ProfileScreen extends StatefulWidget {
  final AppController controller;

  const ProfileScreen({super.key, required this.controller});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int _versionTapCount = 0;
  bool _devToolsUnlocked = false;
  int? _cacheBytes;
  bool _cleaningCache = false;

  AppController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _refreshCacheSize();
    // Gently pre-warm avatar compositions on background isolates once ProfileScreen settles
    // so tapping the avatar pops open the picker sheet with 0ms parse jank.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ShuichiTgsCache.startPrewarm(
        ShuichiAvatars.all.map((e) => e.assetPath),
      );
    });
  }

  @override
  void dispose() {
    ShuichiTgsCache.cancelPrewarm();
    super.dispose();
  }

  Future<void> _refreshCacheSize() async {
    final bytes = await controller.computeClearableCacheBytes();
    if (mounted) {
      setState(() => _cacheBytes = bytes);
    }
  }

  Future<void> _handleClearCache() async {
    if (_cleaningCache) return;
    setState(() => _cleaningCache = true);
    await controller.clearTemporaryCache();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    final remaining = await controller.computeClearableCacheBytes();
    if (!mounted) return;
    setState(() {
      _cleaningCache = false;
      _cacheBytes = remaining;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清理临时缓存')),
    );
  }

  void _onVersionTap() {
    if (_devToolsUnlocked) return;
    _versionTapCount++;
    if (_versionTapCount >= 5) {
      setState(() => _devToolsUnlocked = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已展开高级诊断')),
      );
    }
  }

  Future<void> _showAvatarPicker(BuildContext context) async {
    ShuichiHaptics.tick();
    final currentId = ShuichiAvatars.normalizeId(controller.uiPrefs.avatarId);
    final selected = await showLiquidBottomSheet<String>(
      context: context,
      builder: (ctx) => _AvatarPickerSheet(currentId: currentId),
    );

    if (selected != null && selected != currentId) {
      await controller.updateUiPreferences(
        controller.uiPrefs.copyWith(avatarId: selected),
      );
    }
  }

  Future<void> _showServerConfigDialog(BuildContext context) async {
    final urlCtrl = TextEditingController(text: controller.baseUrl);
    bool allowBadCert = controller.allowBadCert;

    final saved = await showLiquidDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => LiquidDialogContainer(
          title: const Text('教务连接设置'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Base URL',
                  hintText: JwxtConstants.defaultBaseUrl,
                ),
              ),
              const SizedBox(height: 10),
              LiquidSwitchTile(
                contentPadding: EdgeInsets.zero,
                value: allowBadCert,
                onChanged: (v) => setLocal(() => allowBadCert = v),
                title: const Text('兼容自签证书', style: TextStyle(fontSize: 14)),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                urlCtrl.text = JwxtConstants.defaultBaseUrl;
              },
              child: const Text('默认'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await controller.updateServerConfig(
        baseUrl: urlCtrl.text.trim().isEmpty
            ? JwxtConstants.defaultBaseUrl
            : urlCtrl.text.trim(),
        allowBadCert: allowBadCert,
      );
    }
    urlCtrl.dispose();
  }

  void _showDiagnosticsSheet(BuildContext context) {
    final logs = controller.client.diagnostics;
    showLiquidBottomSheet<void>(
      context: context,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        builder: (context, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  const Text(
                    '诊断日志',
                    style:
                        TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      controller.client.clearDiagnostics();
                      Navigator.pop(context);
                    },
                    child: const Text('清空'),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: logs.isEmpty
                  ? const Center(child: Text('暂无日志'))
                  : ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.all(14),
                      itemCount: logs.length,
                      separatorBuilder: (_, _) => const Divider(height: 12),
                      itemBuilder: (context, i) {
                        final item = logs[i];
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ShuichiTimeFormat.hhmmss(item.timestamp),
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.black45,
                                fontFamily: 'monospace',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: item.isError
                                    ? Colors.red.shade50
                                    : Colors.blue.shade50,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                item.category,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: item.isError
                                      ? Colors.red.shade700
                                      : Colors.blue.shade800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                item.message,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: item.isError
                                      ? Colors.red.shade800
                                      : Colors.black87,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = controller.profile;
    final isDemo = controller.isDemoMode;
    final schedule = controller.scheduleConfig;
    final uiPrefs = controller.uiPrefs;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: ScheduleGridMetrics.headerHeight + 0.8,
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              AppTheme.dockBottomClearance(context),
            ),
            children: [
        // Clean Profile Header with 1-tap Telegram Animated Avatar switcher
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                GestureDetector(
                  key: const ValueKey('profile_dynamic_avatar'),
                  onTap: () => _showAvatarPicker(context),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ShuichiTgsAvatar(
                        assetPath: ShuichiAvatars.assetFor(uiPrefs.avatarId),
                        size: 56,
                        backgroundColor: const Color(0xFFF3F6FB),
                        innerPadding: 5,
                      ),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.black.withValues(alpha: 0.1),
                            ),
                          ),
                          child: const Icon(
                            Icons.auto_awesome_rounded,
                            size: 11,
                            color: Color(0xFF1565C0),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            profile?.displayName ?? '未登录',
                            style: const TextStyle(
                              fontSize: 17.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (isDemo) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.deepPurple.shade50,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                '演示',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.deepPurple,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        [
                          if (profile?.studentId.isNotEmpty == true)
                            profile!.studentId,
                          if (profile?.className.isNotEmpty == true)
                            profile!.className,
                        ].join(' · '),
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),

        if (isDemo) ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => controller.logout(clearCredentials: false),
            icon: const Icon(Icons.login_rounded, size: 18),
            label: const Text('登录真实教务账号'),
          ),
        ],

        const SizedBox(height: 14),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.public_rounded),
                title: const Text('教务原版网页'),
                trailing: const Icon(Icons.chevron_right_rounded,
                    color: Colors.black38),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WebViewPortalScreen(
                        controller: controller,
                        loginMode: false,
                      ),
                    ),
                  );
                },
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.workspace_premium_outlined),
                title: const Text('二课原版网页'),
                trailing: const Icon(Icons.chevron_right_rounded,
                    color: Colors.black38),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => Zq2keWebViewScreen(
                        controller: controller,
                        loginMode: false,
                        initialUrl: JwxtConstants.zq2keWebUrl,
                        title: '中青二课',
                      ),
                    ),
                  );
                  if (controller.isZq2keLinked) {
                    controller.syncSecondClass();
                  }
                },
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.sync_rounded),
                title: const Text('同步数据'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (controller.lastSyncedAt != null)
                      Text(
                        ShuichiTimeFormat.hhmm(controller.lastSyncedAt!),
                        style: const TextStyle(
                            fontSize: 12.5, color: Colors.black45),
                      ),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_rounded,
                        color: Colors.black38),
                  ],
                ),
                onTap: () => controller.syncAllRealtime(),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.access_time_rounded),
                title: const Text('作息与校历'),
                trailing: _TrailingValue(schedule.seasonLabel),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          ScheduleSettingsScreen(controller: controller),
                    ),
                  );
                },
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.dashboard_customize_outlined),
                title: const Text('首页与底部导航'),
                trailing: _TrailingValue(uiPrefs.defaultTab.label),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          NavbarSettingsScreen(controller: controller),
                    ),
                  );
                },
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('清理缓存'),
                trailing: _TrailingValue(
                  _cleaningCache
                      ? '清理中...'
                      : (_cacheBytes != null
                          ? ShuichiTimeFormat.formatBytes(_cacheBytes!)
                          : '计算中'),
                ),
                onTap: _cleaningCache ? null : _handleClearCache,
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),
        Card(
          child: Column(
            children: [
              LiquidSwitchTile(
                leading: const Icon(Icons.vpn_key_outlined),
                value: controller.autoLoginEnabled,
                onChanged: isDemo
                    ? null
                    : (v) async {
                        final hasCreds =
                            await controller.setAutoLoginEnabled(v);
                        if (v && !hasCreds && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('请退出后重新登录一次以保存凭据并启用自动续登'),
                            ),
                          );
                        }
                      },
                title: const Text('自动续登'),
              ),
              const Divider(height: 1, indent: 56),
              ListTile(
                leading: Icon(Icons.logout_rounded, color: Colors.red.shade700),
                title: Text(
                  '退出登录',
                  style: TextStyle(
                    color: Colors.red.shade700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () async {
                  final ok = await showLiquidDialog<bool>(
                    context: context,
                    builder: (context) => LiquidDialogContainer(
                      title: const Text('退出登录？'),
                      content: const Text(
                        '将清除本机保存的账号与登录状态。',
                        style: TextStyle(fontSize: 14, color: Colors.black54),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.red.shade700,
                          ),
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('退出'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    await controller.logout(clearCredentials: true);
                  }
                },
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),
        const OiiaCatEasterEgg(key: ValueKey('oiia_cat_easter_egg')),

        // Hidden Advanced / Diagnostics (tap version 5 times)
        if (_devToolsUnlocked) ...[
          const SizedBox(height: 14),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('教务地址与证书'),
                  trailing: const Icon(Icons.chevron_right_rounded,
                      color: Colors.black38),
                  onTap: () => _showServerConfigDialog(context),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(Icons.terminal_rounded),
                  title: const Text('诊断日志'),
                  trailing: const Icon(Icons.chevron_right_rounded,
                      color: Colors.black38),
                  onTap: () => _showDiagnosticsSheet(context),
                ),
                const Divider(height: 1, indent: 56),
                ListTile(
                  leading: const Icon(Icons.cleaning_services_outlined),
                  title: const Text('清除缓存'),
                  onTap: () async {
                    await controller.clearLocalCache();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已清理缓存')),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 24),
        GestureDetector(
          onTap: _onVersionTap,
          child: const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '${JwxtConstants.appName} v${JwxtConstants.appVersion}',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.black38),
            ),
          ),
        ),
      ],
    ),
        ),
        Positioned(
          top: ScheduleGridMetrics.headerHeight,
          left: 0,
          right: 0,
          height: 0.8,
          child: ColoredBox(
            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: ScheduleGridMetrics.headerHeight,
          child: Container(
            height: ScheduleGridMetrics.headerHeight,
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
            child: Row(
              children: [
                const Text(
                  '我的',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                const Spacer(),
                ShuichiHubButton(controller: controller),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AvatarPickerSheet extends StatefulWidget {
  final String currentId;

  const _AvatarPickerSheet({required this.currentId});

  @override
  State<_AvatarPickerSheet> createState() => _AvatarPickerSheetState();
}

class _AvatarPickerSheetState extends State<_AvatarPickerSheet> {
  Animation<double>? _routeAnim;
  bool _animateGrid = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final anim = ModalRoute.of(context)?.animation;
    if (anim != _routeAnim) {
      _routeAnim?.removeStatusListener(_onRouteStatus);
      _routeAnim = anim;
      if (anim == null || anim.status == AnimationStatus.completed) {
        _animateGrid = true;
      } else {
        _animateGrid = false;
        anim.addStatusListener(_onRouteStatus);
      }
    }
  }

  void _onRouteStatus(AnimationStatus status) {
    final shouldPlay = status == AnimationStatus.completed;
    if (mounted && _animateGrid != shouldPlay) {
      setState(() => _animateGrid = shouldPlay);
    }
  }

  @override
  void dispose() {
    _routeAnim?.removeStatusListener(_onRouteStatus);
    super.dispose();
  }

  Widget _buildGrid(BuildContext context, List<ShuichiAvatarOption> items) {
    final primary = Theme.of(context).colorScheme.primary;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 5,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: items.length,
      itemBuilder: (_, idx) {
        final opt = items[idx];
        final isSelected = opt.id == widget.currentId;
        return GestureDetector(
          key: ValueKey('avatar_opt_${opt.id}'),
          onTap: () {
            ShuichiHaptics.tick();
            Navigator.pop(context, opt.id);
          },
          child: LayoutBuilder(
            builder: (_, constraints) {
              final side = constraints.biggest.shortestSide;
              return Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  ShuichiTgsAvatar(
                    assetPath: opt.assetPath,
                    size: side,
                    backgroundColor: isSelected
                        ? primary.withValues(alpha: 0.08)
                        : const Color(0xFFF3F6FB),
                    borderColor: isSelected ? primary : null,
                    borderWidth: isSelected ? 2.2 : 0,
                    innerPadding: side * 0.11,
                    animate: _animateGrid,
                    frameRate: FrameRate.composition,
                  ),
                  if (isSelected)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.8),
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 11,
                          color: Colors.white,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '动态头像',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            const Text(
              '表情',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.black45,
              ),
            ),
            const SizedBox(height: 10),
            _buildGrid(context, ShuichiAvatars.emojis),
            const SizedBox(height: 16),
            const Text(
              '鸭子',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.black45,
              ),
            ),
            const SizedBox(height: 10),
            _buildGrid(context, ShuichiAvatars.ducks),
          ],
        ),
      ),
    );
  }
}

class _TrailingValue extends StatelessWidget {
  final String text;
  const _TrailingValue(this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: const TextStyle(fontSize: 13, color: Colors.black45),
        ),
        const SizedBox(width: 4),
        const Icon(Icons.chevron_right_rounded, color: Colors.black38),
      ],
    );
  }
}
