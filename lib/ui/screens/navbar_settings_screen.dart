import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import '../widgets/shuichi_toast.dart';

/// Streamlined, WYSIWYG Navigation Bar settings:
/// 1. Live Liquid Glass bottom bar at top — tap or slide directly to pick default startup tab
/// 2. Single clean list — toggle visibility with [LiquidToggle] & drag handle to reorder
/// ("我的" stays anchored on the far right so settings are always reachable.)
class NavbarSettingsScreen extends StatefulWidget {
  final AppController controller;

  const NavbarSettingsScreen({super.key, required this.controller});

  @override
  State<NavbarSettingsScreen> createState() => _NavbarSettingsScreenState();
}

class _NavbarSettingsScreenState extends State<NavbarSettingsScreen> {
  late List<AppTabId> _order; // customizable tabs (excludes profile)
  late Set<AppTabId> _enabled; // enabled subset of _order (1..4 items)
  late AppTabId _defaultTab;

  @override
  void initState() {
    super.initState();
    _loadFromPrefs();
  }

  void _loadFromPrefs() {
    final prefs = widget.controller.uiPrefs;
    _order = List<AppTabId>.from(prefs.allCustomizableOrder);
    _enabled = prefs.navTabs.where((t) => t != AppTabId.profile).toSet();
    _defaultTab = prefs.defaultTab;
  }

  List<AppTabId> get _activeNavTabs => [
        ..._order.where(_enabled.contains),
        AppTabId.profile,
      ];

  Future<void> _persist() async {
    final active = _activeNavTabs;
    final nextDefault =
        active.contains(_defaultTab) ? _defaultTab : active.first;
    setState(() => _defaultTab = nextDefault);

    await widget.controller.updateUiPreferences(
      widget.controller.uiPrefs.copyWith(
        allCustomizableOrder: _order,
        navTabs: active,
        defaultTab: nextDefault,
      ),
    );
  }

  void _setTabEnabled(AppTabId tab, bool enabled) {
    if (enabled == _enabled.contains(tab)) return;
    if (!enabled && _enabled.length <= 1) {
      ShuichiToast.show(
        context,
        '底栏至少保留一个功能页',
        tone: ShuichiToastTone.warning,
        duration: const Duration(milliseconds: 1400),
      );
      return;
    }
    // LiquidToggle itself emits the single haptic tick on state change.
    setState(() {
      if (enabled) {
        _enabled.add(tab);
      } else {
        _enabled.remove(tab);
      }
    });
    _persist();
  }

  void _onReorderItem(int oldIndex, int newIndex) {
    if (oldIndex == newIndex) return;
    ShuichiHaptics.tick();
    setState(() {
      final moved = _order.removeAt(oldIndex);
      _order.insert(newIndex, moved);
    });
    _persist();
  }

  Future<void> _resetDefaults() async {
    ShuichiHaptics.tick();
    const def = UiPreferences();
    await widget.controller.updateUiPreferences(
      widget.controller.uiPrefs.copyWith(
        defaultTab: def.defaultTab,
        navTabs: def.navTabs,
        allCustomizableOrder: def.allCustomizableOrder,
      ),
    );
    setState(_loadFromPrefs);
    if (mounted) {
      ShuichiToast.show(
        context,
        '已恢复默认导航布局',
        tone: ShuichiToastTone.success,
        duration: const Duration(milliseconds: 1400),
      );
    }
  }

  IconData _iconFor(AppTabId tab, {bool filled = true}) => switch (tab) {
        AppTabId.timetable => filled
            ? Icons.calendar_view_week_rounded
            : Icons.calendar_view_week_outlined,
        AppTabId.emptyRoom => filled
            ? Icons.meeting_room_rounded
            : Icons.meeting_room_outlined,
        AppTabId.academics =>
            filled ? Icons.school_rounded : Icons.school_outlined,
        AppTabId.secondClass => filled
            ? Icons.workspace_premium_rounded
            : Icons.workspace_premium_outlined,
        AppTabId.profile =>
            filled ? Icons.person_rounded : Icons.person_outline_rounded,
      };

  Color _accentFor(AppTabId tab) => switch (tab) {
        AppTabId.timetable => AppTheme.primarySeed,
        AppTabId.emptyRoom => AppTheme.accentTeal,
        AppTabId.academics => AppTheme.bannerGrades,
        AppTabId.secondClass => AppTheme.bannerSecondClass,
        AppTabId.profile => AppTheme.primarySeed,
      };

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final activeTabs = _activeNavTabs;
    final defaultIdx =
        activeTabs.indexOf(_defaultTab).clamp(0, activeTabs.length - 1);

    return Scaffold(
      backgroundColor: AppTheme.surfaceBg,
      appBar: AppBar(
        title: const Text('首页与底部导航'),
        actions: [
          TextButton(
            onPressed: _resetDefaults,
            child: const Text('恢复默认'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          // 1. Live WYSIWYG Liquid Glass Bottom Bar — tap/slide directly to pick default startup tab
          Row(
            children: [
              const Text(
                '默认首页与预览',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.black54,
                ),
              ),
              const Spacer(),
              Text(
                '点按或滑动设默认：${_defaultTab.label}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Non-clipping elevated stage so live GLSL LiquidBottomTabs renders
          // identically to MainShell (zero ClipRRect backdrop cutoff band!)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: const Color(0xFF0F172A).withValues(alpha: 0.065),
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 14,
                  spreadRadius: -2,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3F6FA),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: LiquidBottomTabs(
                    items: activeTabs
                        .map(
                          (tab) => LiquidTabItem(
                            icon: _iconFor(tab, filled: false),
                            selectedIcon: _iconFor(tab, filled: true),
                            label: tab.label,
                            accentColor: _accentFor(tab),
                          ),
                        )
                        .toList(),
                    selectedIndex: defaultIdx,
                    accentColor: _accentFor(_defaultTab),
                    height: AppTheme.floatingDockHeight,
                    onSelected: (idx) {
                      setState(() => _defaultTab = activeTabs[idx]);
                      _persist();
                    },
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  '高亮项即为启动时默认进入的首页',
                  style: TextStyle(fontSize: 11.5, color: Colors.black45),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          // 2. Single Intuitive List: Show/Hide Toggle + Direct Drag Reorder
          const Row(
            children: [
              Text(
                '页面显示与顺序',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.black54,
                ),
              ),
              Spacer(),
              Text(
                '开关显示 · 拖动排序',
                style: TextStyle(fontSize: 11.5, color: Colors.black45),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LiquidGlassCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  proxyDecorator: (child, index, animation) => Material(
                    color: Colors.white,
                    elevation: 6,
                    shadowColor: primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(16),
                    child: child,
                  ),
                  itemCount: _order.length,
                  onReorderItem: _onReorderItem,
                  itemBuilder: (context, index) {
                    final tab = _order[index];
                    final isEnabled = _enabled.contains(tab);
                    final isDefault = _defaultTab == tab;
                    final accent = _accentFor(tab);

                    return Column(
                      key: ValueKey('nav_row_${tab.name}'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.11),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Icon(
                                  _iconFor(tab, filled: true),
                                  size: 19,
                                  color: accent,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Row(
                                  children: [
                                    Text(
                                      tab.label,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    if (isDefault) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: primary.withValues(alpha: 0.10),
                                          borderRadius:
                                              BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '默认首页',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w800,
                                            color: primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              LiquidToggle(
                                value: isEnabled,
                                activeColor: accent,
                                onChanged: (v) => _setTabEnabled(tab, v),
                              ),
                              const SizedBox(width: 10),
                              ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.all(6),
                                  child: Icon(
                                    Icons.drag_handle_rounded,
                                    size: 20,
                                    color: Colors.black38,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1, indent: 60, endIndent: 14),
                      ],
                    );
                  },
                ),

                // Locked "我的" row
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          _iconFor(AppTabId.profile),
                          size: 19,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Row(
                          children: [
                            const Text(
                              '我的',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            if (_defaultTab == AppTabId.profile) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: primary.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '默认首页',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: primary,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 13.5,
                            color: Colors.black38,
                          ),
                          SizedBox(width: 4),
                          Text(
                            '固定在最右侧',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black45,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
