import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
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
        await showLiquidDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => CaptchaDialog(controller: widget.controller),
        );
        _captchaDialogOpen = false;
      });
    }
  }

  LiquidTabItem _tabItemFor(AppTabId tab) => switch (tab) {
        AppTabId.timetable => const LiquidTabItem(
            icon: Icons.calendar_view_week_outlined,
            selectedIcon: Icons.calendar_view_week_rounded,
            label: '课表',
            accentColor: AppTheme.primarySeed,
          ),
        AppTabId.emptyRoom => const LiquidTabItem(
            icon: Icons.meeting_room_outlined,
            selectedIcon: Icons.meeting_room_rounded,
            label: '空教室',
            accentColor: AppTheme.accentTeal,
          ),
        AppTabId.academics => const LiquidTabItem(
            icon: Icons.school_outlined,
            selectedIcon: Icons.school_rounded,
            label: '学业',
            accentColor: AppTheme.bannerGrades,
          ),
        AppTabId.secondClass => const LiquidTabItem(
            icon: Icons.workspace_premium_outlined,
            selectedIcon: Icons.workspace_premium_rounded,
            label: '二课',
            accentColor: AppTheme.bannerSecondClass,
          ),
        AppTabId.profile => const LiquidTabItem(
            icon: Icons.person_outline_rounded,
            selectedIcon: Icons.person_rounded,
            label: '我的',
            accentColor: AppTheme.primarySeed,
          ),
      };

  (Color primaryGlow, Color secondaryGlow, Color accent) _atmosphereFor(
    AppTabId tab,
  ) =>
      switch (tab) {
        AppTabId.timetable => (
            const Color(0xFF38BDF8),
            const Color(0xFF3B82F6),
            AppTheme.primarySeed,
          ),
        AppTabId.emptyRoom => (
            const Color(0xFF14B8A6),
            const Color(0xFF38BDF8),
            AppTheme.accentTeal,
          ),
        AppTabId.academics => (
            const Color(0xFF2563EB),
            const Color(0xFF10B981),
            AppTheme.bannerGrades,
          ),
        AppTabId.secondClass => (
            const Color(0xFF7C3AED),
            const Color(0xFF38BDF8),
            AppTheme.bannerSecondClass,
          ),
        AppTabId.profile => (
            const Color(0xFF0EA5E9),
            const Color(0xFF6366F1),
            AppTheme.primarySeed,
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

    final (primaryGlow, secondaryGlow, tabAccent) = _atmosphereFor(activeTab);
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      // Keep the entire shell & floating Liquid Glass dock rock-solid when soft
      // keyboard rises or dismisses in Empty Rooms / Grades search (zero bounce!).
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.white,
      body: ShuichiAmbientBackdrop(
        primaryGlow: primaryGlow,
        secondaryGlow: secondaryGlow,
        baseColor: Colors.white,
        child: Stack(
          children: [
            // 1. Full-bleed tab pages flowing cleanly underneath the floating Liquid Glass dock
            Positioned.fill(
              child: SafeArea(
                top: true,
                bottom: false,
                child: Material(
                  color: activeTab == AppTabId.timetable
                      ? Colors.white
                      : AppTheme.surfaceBg,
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
              ),
            ),

            // 2. Unified Liquid Glass Sync Capsule (strictly below top header & weekday bar)
            Positioned.fill(
              child: SafeArea(
                top: true,
                bottom: false,
                child: Stack(
                  children: [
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
            ),

            // 3. Floating Kyant0 LiquidBottomTabs Dock with smooth keyboard-aware glide
            Positioned(
              left: 16,
              right: 16,
              bottom: safeBottom + AppTheme.floatingDockMarginBottom,
              child: _KeyboardAwareDockSlot(
                safeBottom: safeBottom,
                dockHeight: AppTheme.floatingDockHeight,
                builder: (repaintListenable) => LiquidBottomTabs(
                  key: const ValueKey('shuichi_liquid_bottom_tabs'),
                  items: navTabs.map(_tabItemFor).toList(),
                  selectedIndex: currentIndex,
                  accentColor: tabAccent,
                  height: AppTheme.floatingDockHeight,
                  repaintListenable: repaintListenable,
                  onSelected: (i) => setState(() => _activeTab = navTabs[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Isolates soft-keyboard [MediaQuery.viewInsetsOf] updates away from [MainShell]
/// and drives a silky, zero-OpacityLayer slide-out / slide-in so the floating
/// Liquid Glass dock never collides with a closing IME and never loses live
/// backdrop refraction mid-transition.
class _KeyboardAwareDockSlot extends StatefulWidget {
  final double safeBottom;
  final double dockHeight;
  final Widget Function(Listenable repaintListenable) builder;

  const _KeyboardAwareDockSlot({
    required this.safeBottom,
    required this.dockHeight,
    required this.builder,
  });

  @override
  State<_KeyboardAwareDockSlot> createState() => _KeyboardAwareDockSlotState();
}

class _KeyboardAwareDockSlotState extends State<_KeyboardAwareDockSlot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _revealCtrl;
  Timer? _restoreDelayTimer;
  bool _keyboardActive = false;

  @override
  void initState() {
    super.initState();
    _revealCtrl = AnimationController(
      vsync: this,
      value: 1.0,
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 160),
    );
  }

  @override
  void dispose() {
    _restoreDelayTimer?.cancel();
    _revealCtrl.dispose();
    super.dispose();
  }

  void _syncWithInset(double bottomInset) {
    if (bottomInset > 2.0) {
      _restoreDelayTimer?.cancel();
      _restoreDelayTimer = null;
      if (!_keyboardActive) {
        _keyboardActive = true;
        _revealCtrl.animateBack(0.0, curve: Curves.easeOutCubic);
      }
    } else if (bottomInset <= 1.0 && _keyboardActive) {
      _keyboardActive = false;
      _restoreDelayTimer?.cancel();
      // Let Android IME finish its final surface commit & search header collapse
      // before smoothly gliding the floating glass dock back into view.
      _restoreDelayTimer = Timer(const Duration(milliseconds: 70), () {
        if (!mounted || _keyboardActive) return;
        _revealCtrl.animateTo(1.0, curve: Curves.easeOutQuart);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    _syncWithInset(inset);

    final child = widget.builder(_revealCtrl);
    final travelDistance =
        widget.dockHeight + widget.safeBottom + AppTheme.floatingDockMarginBottom + 28.0;

    return AnimatedBuilder(
      animation: _revealCtrl,
      child: child,
      builder: (context, dockChild) {
        final t = _revealCtrl.value;
        final isHidden = t <= 0.002;
        final dy = (1.0 - t) * travelDistance;
        final scale = 0.94 + 0.06 * t;

        return Visibility(
          visible: !isHidden,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: false,
          child: IgnorePointer(
            ignoring: _keyboardActive || t < 0.25,
            child: Transform.translate(
              offset: Offset(0, dy),
              child: Transform.scale(
                scale: scale,
                alignment: Alignment.bottomCenter,
                child: dockChild,
              ),
            ),
          ),
        );
      },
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
