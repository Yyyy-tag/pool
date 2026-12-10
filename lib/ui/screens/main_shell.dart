import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../widgets/captcha_dialog.dart';
import '../widgets/shuichi_hub_button.dart';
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
  final Set<AppTabId> _mountedTabs = {};
  bool _captchaDialogOpen = false;
  bool _updateDialogOpen = false;
  String? _promptedUpdateVersion;

  @override
  void initState() {
    super.initState();
    _activeTab = widget.controller.uiPrefs.defaultTab;
    _mountedTabs.add(_activeTab);
    widget.controller.addListener(_handleControllerUpdates);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerUpdates);
    super.dispose();
  }

  void _handleControllerUpdates() {
    if (!mounted) return;
    final navTabs = widget.controller.uiPrefs.navTabs;
    if (!navTabs.contains(_activeTab)) {
      setState(() => _activeTab = navTabs.first);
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
    final update = widget.controller.availableUpdate;
    if (update != null &&
        !widget.controller.isDemoMode &&
        !_captchaDialogOpen &&
        !_updateDialogOpen &&
        _promptedUpdateVersion != update.version) {
      _promptedUpdateVersion = update.version;
      unawaited(_maybeShowAutoUpdateDialog(update));
    }
  }

  Future<void> _maybeShowAutoUpdateDialog(AppReleaseInfo release) async {
    final shouldShow =
        await widget.controller.hubService.shouldAutoPromptUpdate(release);
    if (!shouldShow || !mounted || _captchaDialogOpen || _updateDialogOpen) {
      return;
    }
    _updateDialogOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _updateDialogOpen = false;
        return;
      }
      try {
        await showShuichiUpdateDialog(
          context,
          release,
          onDismissed: () => widget.controller.hubService
              .markUpdatePromptDismissed(release.version),
        );
      } finally {
        _updateDialogOpen = false;
      }
    });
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
                    child: RepaintBoundary(child: _pageFor(tab)),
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
