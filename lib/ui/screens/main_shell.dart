import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../widgets/captcha_dialog.dart';
import '../widgets/sync_status_bar.dart';
import 'academics_screen.dart';
import 'empty_room_screen.dart';
import 'profile_screen.dart';
import 'second_class_screen.dart';
import 'timetable_screen.dart';

class MainShell extends StatefulWidget {
  final AppController controller;

  const MainShell({super.key, required this.controller});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  late AppTabId _activeTab;
  late List<AppTabId> _navTabs;
  final Set<AppTabId> _mountedTabs = {};
  bool _captchaDialogOpen = false;

  @override
  void initState() {
    super.initState();
    _navTabs = List<AppTabId>.from(widget.controller.uiPrefs.navTabs);
    _activeTab = widget.controller.uiPrefs.defaultTab;
    _mountedTabs.add(_activeTab);
    widget.controller.addListener(_handleControllerUpdates);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerUpdates);
    super.dispose();
  }

  bool _sameTabs(List<AppTabId> a, List<AppTabId> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _handleControllerUpdates() {
    if (!mounted) return;
    final navTabs = widget.controller.uiPrefs.navTabs;
    final tabsChanged = !_sameTabs(_navTabs, navTabs);
    final activeMissing = !navTabs.contains(_activeTab);
    if (tabsChanged || activeMissing) {
      setState(() {
        _navTabs = List<AppTabId>.from(navTabs);
        if (activeMissing) {
          _activeTab = _navTabs.first;
        }
      });
    }
    if (widget.controller.pendingCaptcha != null && !_captchaDialogOpen) {
      _captchaDialogOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => CaptchaDialog(controller: widget.controller),
        );
        _captchaDialogOpen = false;
      });
    }
  }

  NavigationDestination _destinationFor(AppTabId tab) => switch (tab) {
        AppTabId.timetable => const NavigationDestination(
            icon: Icon(Icons.calendar_view_week_outlined),
            selectedIcon: Icon(Icons.calendar_view_week_rounded),
            label: '课表',
          ),
        AppTabId.emptyRoom => const NavigationDestination(
            icon: Icon(Icons.meeting_room_outlined),
            selectedIcon: Icon(Icons.meeting_room_rounded),
            label: '空教室',
          ),
        AppTabId.academics => const NavigationDestination(
            icon: Icon(Icons.school_outlined),
            selectedIcon: Icon(Icons.school_rounded),
            label: '学业',
          ),
        AppTabId.secondClass => const NavigationDestination(
            icon: Icon(Icons.workspace_premium_outlined),
            selectedIcon: Icon(Icons.workspace_premium_rounded),
            label: '二课',
          ),
        AppTabId.profile => const NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: '我的',
          ),
      };

  Widget _pageFor(AppTabId tab) => switch (tab) {
        AppTabId.timetable => TimetableScreen(controller: widget.controller),
        AppTabId.emptyRoom => EmptyRoomScreen(controller: widget.controller),
        AppTabId.academics => AcademicsScreen(controller: widget.controller),
        AppTabId.secondClass =>
          SecondClassScreen(controller: widget.controller),
        AppTabId.profile => ProfileScreen(controller: widget.controller),
      };

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final navTabs = c.uiPrefs.navTabs;
    final currentIndex =
        navTabs.indexOf(_activeTab).clamp(0, navTabs.length - 1);
    final activeTab = navTabs[currentIndex];
    _mountedTabs.add(activeTab);

    return Scaffold(
      // Keep Empty Rooms left period rail completely stationary when search keyboard rises!
      resizeToAvoidBottomInset: activeTab != AppTabId.emptyRoom,
      body: SafeArea(
        top: true,
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(
              child: IndexedStack(
                index: currentIndex,
                children: navTabs.map((tab) {
                  if (!_mountedTabs.contains(tab)) {
                    return const SizedBox.shrink();
                  }
                  return TickerMode(
                    enabled: tab == activeTab,
                    child: RepaintBoundary(
                      child: _ActiveTabScope(
                        controller: c,
                        active: tab == activeTab,
                        builder: (_) => _pageFor(tab),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            Positioned(
              key: const ValueKey('sync_status_bar_slot'),
              top: (activeTab == AppTabId.emptyRoom ||
                      activeTab == AppTabId.timetable)
                  ? 90
                  : 48,
              left: activeTab == AppTabId.emptyRoom ? 64 : 0,
              right: 0,
              child: SyncStatusBar(
                controller: c,
                onRetry: c.syncAllRealtime,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        height: 64,
        selectedIndex: currentIndex,
        onDestinationSelected: (i) => setState(() => _activeTab = navTabs[i]),
        destinations: navTabs.map(_destinationFor).toList(),
      ),
    );
  }
}

/// Scopes [AppController] rebuilds exclusively to the currently visible tab so
/// inactive tabs inside [IndexedStack] never perform wasted rebuild/layout work
/// during cold start, empty-room switching, or background syncs.
class _ActiveTabScope extends StatefulWidget {
  final AppController controller;
  final bool active;
  final WidgetBuilder builder;

  const _ActiveTabScope({
    required this.controller,
    required this.active,
    required this.builder,
  });

  @override
  State<_ActiveTabScope> createState() => _ActiveTabScopeState();
}

class _ActiveTabScopeState extends State<_ActiveTabScope> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant _ActiveTabScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted || !widget.active) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
