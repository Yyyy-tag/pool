import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';

/// Interactive simulated bottom NavBar customizer:
/// - Tap any customizable tab (课表 / 空教室 / 学业 / 二课) to toggle enabled/disabled
/// - Long-press & drag horizontally to reorder
/// - "我的" is permanently locked on the far right (2–5 tabs)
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
  AppTabId? _draggingTab;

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
    final nextDefault = active.contains(_defaultTab) ? _defaultTab : active.first;
    setState(() => _defaultTab = nextDefault);

    await widget.controller.updateUiPreferences(
      widget.controller.uiPrefs.copyWith(
        allCustomizableOrder: _order,
        navTabs: active,
        defaultTab: nextDefault,
      ),
    );
  }

  void _toggleTab(AppTabId tab) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_enabled.contains(tab)) {
        if (_enabled.length <= 1) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('至少保留一个功能页'),
                duration: Duration(milliseconds: 1100),
              ),
            );
          return;
        }
        _enabled.remove(tab);
      } else {
        if (_enabled.length >= 4) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('底栏最多显示 5 项，请先取消一项'),
                duration: Duration(milliseconds: 1200),
              ),
            );
          return;
        }
        _enabled.add(tab);
      }
    });
    _persist();
  }

  void _moveTab(AppTabId dragged, int targetIndex) {
    final oldIndex = _order.indexOf(dragged);
    if (oldIndex == -1 || oldIndex == targetIndex) return;
    HapticFeedback.lightImpact();
    setState(() {
      _order.removeAt(oldIndex);
      _order.insert(targetIndex, dragged);
    });
    _persist();
  }

  Future<void> _resetDefaults() async {
    const def = UiPreferences();
    await widget.controller.updateUiPreferences(
      widget.controller.uiPrefs.copyWith(
        defaultTab: def.defaultTab,
        navTabs: def.navTabs,
        allCustomizableOrder: def.allCustomizableOrder,
      ),
    );
    setState(_loadFromPrefs);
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

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final primaryContainer = Theme.of(context).colorScheme.primaryContainer;
    final activeTabs = _activeNavTabs;

    return Scaffold(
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
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Text(
                '编辑导航栏',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.black54,
                ),
              ),
              const Spacer(),
              const Text(
                '点按启停 · 长按拖拽',
                style: TextStyle(fontSize: 11.5, color: Colors.black45),
              ),
            ],
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.fromLTRB(6, 14, 6, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.black.withValues(alpha: 0.07)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    ...List.generate(_order.length, (idx) {
                      final tab = _order[idx];
                      final isEnabled = _enabled.contains(tab);
                      final isBeingDragged = _draggingTab == tab;

                      return Expanded(
                        child: DragTarget<AppTabId>(
                          onWillAcceptWithDetails: (details) {
                            if (details.data != tab) {
                              _moveTab(details.data, idx);
                            }
                            return true;
                          },
                          builder: (context, _, _) {
                            return LongPressDraggable<AppTabId>(
                              data: tab,
                              axis: Axis.horizontal,
                              delay: const Duration(milliseconds: 200),
                              hapticFeedbackOnStart: true,
                              onDragStarted: () =>
                                  setState(() => _draggingTab = tab),
                              onDragEnd: (_) =>
                                  setState(() => _draggingTab = null),
                              feedback: Material(
                                color: Colors.transparent,
                                child: Container(
                                  width: 60,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                    horizontal: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: primary,
                                    borderRadius: BorderRadius.circular(14),
                                    boxShadow: [
                                      BoxShadow(
                                        color: primary.withValues(alpha: 0.35),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(_iconFor(tab),
                                          size: 20, color: Colors.white),
                                      const SizedBox(height: 3),
                                      Text(
                                        tab.label,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              child: GestureDetector(
                                onTap: () => _toggleTab(tab),
                                child: AnimatedOpacity(
                                  duration: const Duration(milliseconds: 160),
                                  opacity: isBeingDragged ? 0.25 : 1.0,
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                      horizontal: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isEnabled
                                          ? primaryContainer.withValues(
                                              alpha: 0.65)
                                          : const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(13),
                                      border: Border.all(
                                        color: isEnabled
                                            ? primary.withValues(alpha: 0.35)
                                            : Colors.black
                                                .withValues(alpha: 0.08),
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          _iconFor(tab, filled: isEnabled),
                                          size: 20,
                                          color: isEnabled
                                              ? primary
                                              : Colors.black26,
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          tab.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: isEnabled
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                            color: isEnabled
                                                ? primary
                                                : Colors.black38,
                                            decoration: isEnabled
                                                ? null
                                                : TextDecoration.lineThrough,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    }),

                    // Far right: "我的" permanently locked
                    Expanded(
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        padding: const EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _iconFor(AppTabId.profile),
                                  size: 20,
                                  color: Colors.black54,
                                ),
                                const SizedBox(height: 3),
                                const Text(
                                  '我的',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                            const Positioned(
                              top: -3,
                              right: 1,
                              child: Icon(
                                Icons.lock_outline_rounded,
                                size: 10,
                                color: Colors.black38,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: 84,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),

          const Text(
            '默认首页',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: activeTabs.map((tab) {
                  final selected = _defaultTab == tab;
                  return ChoiceChip(
                    avatar: Icon(
                      _iconFor(tab),
                      size: 16,
                      color: selected ? primary : Colors.black54,
                    ),
                    label: Text(
                      tab.label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    selected: selected,
                    onSelected: (_) {
                      setState(() => _defaultTab = tab);
                      _persist();
                    },
                  );
                }).toList(),
              ),
            ),
          ),

          const SizedBox(height: 22),

          const Text(
            '实际底栏预览',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Colors.black.withValues(alpha: 0.07)),
              borderRadius: BorderRadius.circular(18),
            ),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Row(
              children: activeTabs.map((tab) {
                final isDefault = tab == _defaultTab;
                return Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isDefault
                              ? primaryContainer
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          _iconFor(tab, filled: isDefault),
                          size: 21,
                          color: isDefault ? primary : Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        tab.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              isDefault ? FontWeight.w800 : FontWeight.w500,
                          color: isDefault ? primary : Colors.black54,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
