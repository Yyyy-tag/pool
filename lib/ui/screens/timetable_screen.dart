import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import '../widgets/interactive_page_view.dart';
import '../widgets/room_detail_sheet.dart';
import '../widgets/shuichi_hub_button.dart';
import '../widgets/shuichi_refresh_wrapper.dart';
import '../widgets/term_picker_sheet.dart';
import '../widgets/week_slider_sheet.dart';
import 'schedule_settings_screen.dart';

/// Shared geometry metrics so Timetable and Empty Rooms align vertically pixel-for-pixel.
class ScheduleGridMetrics {
  static const double headerHeight = 44.0;
  static const double weekdayHeight = 42.0;
  static const double noonRowWeight = 0.72;
  static const double normalRowWeight = 1.0;

  static List<double> periodWeights({required bool hasPeriod5Course}) =>
      List<double>.generate(11, (i) {
        if (i == 4 && !hasPeriod5Course) return noonRowWeight;
        return normalRowWeight;
      });
}

class TimetableScreen extends StatefulWidget {
  final AppController controller;

  const TimetableScreen({super.key, required this.controller});

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen>
    with SingleTickerProviderStateMixin {
  static const int _totalWeeks = 20;
  static const _dayLabels = ['一', '二', '三', '四', '五', '六', '日'];

  late int _selectedWeek;
  late InteractivePageController _pageController;
  late final AnimationController _backToWeekCtrl;

  bool get _agendaMode => widget.controller.uiPrefs.timetableAgendaMode;

  @override
  void initState() {
    super.initState();
    _selectedWeek = widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
    _pageController = InteractivePageController(initialPage: _selectedWeek - 1);
    _backToWeekCtrl = AnimationController(
      vsync: this,
      value: 0.0,
      duration: const Duration(milliseconds: 240),
      reverseDuration: const Duration(milliseconds: 180),
    );
  }

  @override
  void dispose() {
    _backToWeekCtrl.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _syncBackToWeekPill(bool show) {
    if (show) {
      if (_backToWeekCtrl.status != AnimationStatus.forward &&
          _backToWeekCtrl.status != AnimationStatus.completed) {
        _backToWeekCtrl.forward();
      }
    } else {
      if (_backToWeekCtrl.status != AnimationStatus.reverse &&
          _backToWeekCtrl.status != AnimationStatus.dismissed) {
        _backToWeekCtrl.reverse();
      }
    }
  }

  DateTime _dateFor(int week, int dayOfWeek) {
    final start = widget.controller.termStartMonday;
    return start.add(Duration(days: (week - 1) * 7 + (dayOfWeek - 1)));
  }

  void _jumpToWeek(int week, {bool animate = true}) {
    final clamped = week.clamp(1, _totalWeeks);
    if (_selectedWeek != clamped) {
      setState(() => _selectedWeek = clamped);
    }
    if (!_agendaMode && _pageController.hasClients) {
      if (animate) {
        _pageController.animateToPage(
          clamped - 1,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      } else {
        _pageController.jumpToPage(clamped - 1);
      }
    }
  }

  Future<void> _pickWeek() async {
    final currentWeek =
        widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
    await showWeekSliderSheet(
      context,
      initialWeek: _selectedWeek,
      currentWeek: currentWeek,
      totalWeeks: _totalWeeks,
      termStartMonday: widget.controller.termStartMonday,
      onWeekChanged: (week) => _jumpToWeek(week, animate: false),
    );
  }

  Future<void> _pickTerm() async {
    final picked = await showTermPickerSheet(
      context,
      current: widget.controller.selectedTerm,
      enrollmentYear: widget.controller.enrollmentYear,
    );
    if (picked != null) {
      await widget.controller.changeTimetableAndExamTerm(picked);
    }
  }

  Future<void> _pickTermStartDate() async {
    final current = widget.controller.termStartMonday;
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2022, 1, 1),
      lastDate: DateTime(2032, 12, 31),
      helpText: '选择学期第 1 周日期',
    );
    if (picked != null) {
      await widget.controller.updateTermStartDate(picked);
      if (mounted) {
        final nextWeek =
            widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
        _jumpToWeek(nextWeek);
      }
    }
  }

  void _showPersonalizationSheet() {
    showLiquidBottomSheet<void>(
      context: context,
      builder: (context) => AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final prefs = widget.controller.uiPrefs;
          final schedule = widget.controller.scheduleConfig;
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        '课表设置',
                        style: TextStyle(
                            fontSize: 17.5, fontWeight: FontWeight.w800),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ScheduleSettingsScreen(
                                controller: widget.controller,
                              ),
                            ),
                          );
                        },
                        child: const Text('作息与校历'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // All presets: Winter / Summer / saved Custom presets
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: const Text('冬季作息',
                                style: TextStyle(fontSize: 12)),
                            selected: schedule.season == ScheduleSeason.winter,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) {
                              ShuichiHaptics.tick();
                              widget.controller
                                  .switchSeason(ScheduleSeason.winter);
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: const Text('夏季作息',
                                style: TextStyle(fontSize: 12)),
                            selected: schedule.season == ScheduleSeason.summer,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) {
                              ShuichiHaptics.tick();
                              widget.controller
                                  .switchSeason(ScheduleSeason.summer);
                            },
                          ),
                        ),
                        ...schedule.customPresets.map(
                          (preset) => Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text(preset.name,
                                  style: const TextStyle(fontSize: 12)),
                              selected:
                                  schedule.season == ScheduleSeason.custom &&
                                      schedule.activePresetId == preset.id,
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) {
                                ShuichiHaptics.tick();
                                widget.controller
                                    .activateCustomPreset(preset.id);
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text(
                        '卡片风格',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      SizedBox(
                        width: 146,
                        child: LiquidSegmentedControl(
                          height: 32,
                          compact: true,
                          accentColor: Theme.of(context).colorScheme.primary,
                          selectedIndex:
                              prefs.cardStyle == TimetableCardStyle.pastel
                                  ? 0
                                  : 1,
                          items: const [
                            LiquidSegmentItem(label: '柔光'),
                            LiquidSegmentItem(label: '饱满'),
                          ],
                          onChanged: (idx) =>
                              widget.controller.updateUiPreferences(
                            prefs.copyWith(
                              cardStyle: idx == 0
                                  ? TimetableCardStyle.pastel
                                  : TimetableCardStyle.vibrant,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  LiquidSwitchTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: prefs.showWeekends,
                    onChanged: (v) => widget.controller.updateUiPreferences(
                      prefs.copyWith(showWeekends: v),
                    ),
                    title: const Text('显示周末'),
                  ),
                  LiquidSwitchTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: prefs.showPeriodTimes,
                    onChanged: (v) => widget.controller.updateUiPreferences(
                      prefs.copyWith(showPeriodTimes: v),
                    ),
                    title: const Text('显示上课时间'),
                  ),
                  LiquidSwitchTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: prefs.showNonCurrentWeek,
                    onChanged: (v) => widget.controller.updateUiPreferences(
                      prefs.copyWith(showNonCurrentWeek: v),
                    ),
                    title: const Text('显示非本周课程'),
                  ),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.calendar_month_outlined, size: 19),
                    title: const Text('学期第 1 周'),
                    trailing: Text(
                      '${ShuichiTimeFormat.yyyyMmDd(widget.controller.termStartMonday)} · 第${widget.controller.currentTeachingWeek}周',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      _pickTermStartDate();
                    },
                  ),
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.date_range_outlined, size: 19),
                    title: const Text('切换学期'),
                    trailing: Text(
                      widget.controller
                          .formatTerm(widget.controller.selectedTerm),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      _pickTerm();
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showCourseDetail(
    CourseItem course, {
    required int week,
    required Color courseColor,
  }) {
    ShuichiHaptics.tick();
    final hasRoom = course.room.trim().isNotEmpty;
    final pageCtrl = hasRoom ? InteractivePageController(initialPage: 0) : null;
    showLiquidBottomSheet<void>(
      context: context,
      useSafeArea: hasRoom,
      repaint: pageCtrl,
      builder: (_) => _CourseDetailSheet(
        controller: widget.controller,
        course: course,
        courseColor: courseColor,
        week: week,
        pageController: pageCtrl,
      ),
    ).whenComplete(() {
      if (pageCtrl != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          pageCtrl.dispose();
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tt = widget.controller.timetable;
    final currentWeek = widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
    final isCurrentWeek = _selectedWeek == currentWeek;
    final prefs = widget.controller.uiPrefs;
    final schedule = widget.controller.scheduleConfig;
    final primary = Theme.of(context).colorScheme.primary;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final courseColorMap = tt == null
        ? const <String, Color>{}
        : AppTheme.buildCourseColorMap(tt.courses.map((c) => c.name));
    _syncBackToWeekPill(!isCurrentWeek);

    // Exact 44px Clean White Header Bar (painted LAST in Stack so dragged
    // `水池标` & season pill float cleanly ON TOP of the weekday bar!)
    final headerBar = Container(
      height: ScheduleGridMetrics.headerHeight,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
      child: Row(
        children: [
              InkWell(
                onTap: _pickWeek,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '第$_selectedWeek周',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: LiquidButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  useBackdropShader: false,
                  surfaceColor: const Color(0xFFF1F5F9),
                  elevationOpacity: 0.0,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ScheduleSettingsScreen(
                        controller: widget.controller,
                      ),
                    ),
                  ),
                  child: Text(
                    schedule.shortTag,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF475569),
                    ),
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: _agendaMode ? '周课表' : '今日日程',
                icon: Icon(
                  _agendaMode
                      ? Icons.grid_view_rounded
                      : Icons.view_agenda_outlined,
                  size: 20,
                ),
                onPressed: () {
                  final nextAgenda = !_agendaMode;
                  widget.controller.updateUiPreferences(
                    widget.controller.uiPrefs
                        .copyWith(timetableAgendaMode: nextAgenda),
                  );
                  if (!nextAgenda) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (_pageController.hasClients) {
                        _pageController.jumpToPage(_selectedWeek - 1);
                      }
                    });
                  }
                },
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '课表设置',
                icon: const Icon(Icons.tune_rounded, size: 20),
                onPressed: _showPersonalizationSheet,
              ),
              const SizedBox(width: 4),
              ShuichiHubButton(controller: widget.controller),
            ],
          ),
    );

    final backToWeekBottom = safeBottom +
        AppTheme.floatingDockHeight +
        AppTheme.floatingDockMarginBottom +
        12.0;

    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        // Main Content (starts cleanly below exact 44px header)
        Positioned.fill(
          top: ScheduleGridMetrics.headerHeight,
          child: tt == null || tt.courses.isEmpty
              ? ShuichiRefreshWrapper(
                  onRefresh: widget.controller.syncAllRealtime,
                  child: _buildEmptyView(),
                )
              : (_agendaMode
                  ? ShuichiRefreshWrapper(
                      onRefresh: widget.controller.syncAllRealtime,
                      child: _buildAgendaView(tt, schedule, courseColorMap),
                    )
                  : PageView.builder(
                      controller: _pageController,
                      physics: InteractivePageScrollPhysics(
                        controller: _pageController,
                      ),
                      itemCount: _totalWeeks,
                      onPageChanged: (page) {
                        setState(() => _selectedWeek = page + 1);
                      },
                      itemBuilder: (context, index) {
                        final week = index + 1;
                        return _WeekGridPage(
                          week: week,
                          isCurrentWeek: week == currentWeek,
                          timetable: tt,
                          schedule: schedule,
                          prefs: prefs,
                          courseColorMap: courseColorMap,
                          dateForDay: (day) => _dateFor(week, day),
                          onCourseTap: (course) => _showCourseDetail(
                            course,
                            week: week,
                            courseColor: AppTheme.colorForCourse(
                              course.name,
                              colorMap: courseColorMap,
                            ),
                          ),
                          onRefresh: widget.controller.syncAllRealtime,
                        );
                      },
                    )),
        ),
        // Floating Liquid Glass 「回本周」 pill at bottom-right above the dock
        // (direct Positioned animation, ZERO Transform/OpacityLayer -> 0px Impeller UV shift!)
        Positioned(
          right: 0,
          bottom: backToWeekBottom,
          width: 136,
          height: 48,
          child: AnimatedBuilder(
            animation: _backToWeekCtrl,
            child: LiquidButton(
              key: const ValueKey('timetable_back_to_current_week'),
              useBackdropShader: true,
              repaint: _backToWeekCtrl,
              borderRadius: BorderRadius.circular(999),
              surfaceColor: Color.lerp(Colors.white, primary, 0.09)!
                  .withValues(alpha: 0.72),
              elevationOpacity: 0.14,
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 9,
              ),
              onTap: () => _jumpToWeek(currentWeek),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.today_rounded,
                    size: 15.5,
                    color: primary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '回本周',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: primary,
                      letterSpacing: -0.1,
                    ),
                  ),
                ],
              ),
            ),
            builder: (context, child) {
              final rawT = _backToWeekCtrl.value;
              if (rawT <= 0.001) return const SizedBox.shrink();
              final t = Curves.easeOutCubic.transform(rawT);
              final rightPos = lerpDouble(-128.0, 16.0, t)!;
              return IgnorePointer(
                ignoring: rawT <= 0.05,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      right: rightPos,
                      bottom: 0,
                      child: child!,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        // Paint header bar LAST so dragged `水池标` floats above weekday bar
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: ScheduleGridMetrics.headerHeight,
          child: headerBar,
        ),
      ],
    );
  }

  Widget _buildEmptyView() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 60),
        Icon(Icons.calendar_today_outlined,
            size: 52, color: Colors.grey.shade400),
        const SizedBox(height: 12),
        const Text(
          '暂无课表',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  Widget _buildAgendaView(
    TimetableData tt,
    ScheduleConfig schedule,
    Map<String, Color> courseColorMap,
  ) {
    final now = DateTime.now();
    final todayDay = now.weekday;
    final currentWeek = widget.controller.currentTeachingWeek;
    final todayCourses = tt.coursesForDay(_selectedWeek, todayDay);
    final tomorrowDay = todayDay == 7 ? 1 : todayDay + 1;
    final tomorrowWeek = todayDay == 7 ? _selectedWeek + 1 : _selectedWeek;
    final tomorrowCourses = tt.coursesForDay(tomorrowWeek, tomorrowDay);

    final isPastel =
        widget.controller.uiPrefs.cardStyle == TimetableCardStyle.pastel;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        AppTheme.dockBottomClearance(context),
      ),
      children: [
        _AgendaSectionHeader(
          title: _selectedWeek == currentWeek
              ? '今日 · 周${_dayLabels[todayDay - 1]}'
              : '第$_selectedWeek周 · 周${_dayLabels[todayDay - 1]}',
          subtitle:
              ShuichiTimeFormat.mmDdCn(_dateFor(_selectedWeek, todayDay)),
          count: todayCourses.length,
        ),
        const SizedBox(height: 10),
        if (todayCourses.isEmpty)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(18),
              child: Text('今日无课'),
            ),
          )
        else
          ...todayCourses.map((c) {
            final cColor =
                AppTheme.colorForCourse(c.name, colorMap: courseColorMap);
            return _AgendaCourseCard(
              course: c,
              courseColor: cColor,
              schedule: schedule,
              isPastel: isPastel,
              onTap: () => _showCourseDetail(
                c,
                week: _selectedWeek,
                courseColor: cColor,
              ),
            );
          }),
        const SizedBox(height: 20),
        _AgendaSectionHeader(
          title: '明日 · 周${_dayLabels[tomorrowDay - 1]}',
          subtitle:
              ShuichiTimeFormat.mmDdCn(_dateFor(tomorrowWeek, tomorrowDay)),
          count: tomorrowCourses.length,
        ),
        const SizedBox(height: 10),
        if (tomorrowCourses.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Text('明日无课', style: TextStyle(color: Colors.grey.shade600)),
            ),
          )
        else
          ...tomorrowCourses.map((c) {
            final cColor =
                AppTheme.colorForCourse(c.name, colorMap: courseColorMap);
            return _AgendaCourseCard(
              course: c,
              courseColor: cColor,
              schedule: schedule,
              isPastel: isPastel,
              onTap: () => _showCourseDetail(
                c,
                week: tomorrowWeek.clamp(1, _totalWeeks),
                courseColor: cColor,
              ),
            );
          }),
      ],
    );
  }
}

class _WeekGridPage extends StatelessWidget {
  final int week;
  final bool isCurrentWeek;
  final TimetableData timetable;
  final ScheduleConfig schedule;
  final UiPreferences prefs;
  final Map<String, Color> courseColorMap;
  final DateTime Function(int dayOfWeek) dateForDay;
  final ValueChanged<CourseItem> onCourseTap;
  final Future<void> Function() onRefresh;

  static const _dayLabels = ['一', '二', '三', '四', '五', '六', '日'];

  const _WeekGridPage({
    required this.week,
    required this.isCurrentWeek,
    required this.timetable,
    required this.schedule,
    required this.prefs,
    required this.courseColorMap,
    required this.dateForDay,
    required this.onCourseTap,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final visibleCourses = prefs.showNonCurrentWeek
        ? timetable.courses
        : timetable.coursesForWeek(week);

    final hasWeekendCourse = visibleCourses.any((c) => c.dayOfWeek >= 6);
    final dayCount = (prefs.showWeekends || hasWeekendCourse) ? 7 : 5;
    final hasPeriod5Course =
        visibleCourses.any((c) => c.startPeriod <= 5 && c.endPeriod >= 5);

    final timeColWidth = prefs.showPeriodTimes ? 40.0 : 24.0;
    final periods = schedule.periods;
    final weights =
        ScheduleGridMetrics.periodWeights(hasPeriod5Course: hasPeriod5Course);
    final totalWeight = weights.fold<double>(0, (a, b) => a + b);

    return Column(
      children: [
        // Exact 42px Clean White Weekday Header Row (matches EmptyRoomScreen!)
        Container(
          height: ScheduleGridMetrics.weekdayHeight,
          padding: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(
              bottom: BorderSide(
                color: const Color(0xFF0F172A).withValues(alpha: 0.06),
              ),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: timeColWidth,
                child: Text(
                  '${JwxtConstants.monthClosestTo(today, dateForDay(1))}月',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.black54,
                  ),
                ),
              ),
              ...List.generate(dayCount, (idx) {
                final dayNum = idx + 1;
                final date = dateForDay(dayNum);
                final isToday = date.year == today.year &&
                    date.month == today.month &&
                    date.day == today.day;
                return Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: isToday
                          ? Theme.of(context).colorScheme.primary
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: isToday
                          ? [
                              BoxShadow(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.28),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ]
                          : null,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _dayLabels[idx],
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: isToday ? Colors.white : Colors.black87,
                          ),
                        ),
                        Text(
                          '${date.day}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight:
                                isToday ? FontWeight.w700 : FontWeight.w500,
                            color: isToday ? Colors.white70 : Colors.black45,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        ),

        // Auto-fitted 11-period grid with exact schedule times shown on every row
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const minUnitHeight = 40.0;
              final unitHeight = (constraints.maxHeight / totalWeight)
                  .clamp(minUnitHeight, 74.0);
              final rowHeights =
                  weights.map((w) => w * unitHeight).toList(growable: false);
              final rowTops = <double>[];
              double acc = 0;
              for (final h in rowHeights) {
                rowTops.add(acc);
                acc += h;
              }
              final totalHeight = acc;
              final dayColWidth =
                  (constraints.maxWidth - timeColWidth) / dayCount;

              int? todayCol;
              for (int d = 1; d <= dayCount; d++) {
                final dt = dateForDay(d);
                if (dt.year == today.year &&
                    dt.month == today.month &&
                    dt.day == today.day) {
                  todayCol = d;
                  break;
                }
              }

              double? liveLineY;
              if (isCurrentWeek && todayCol != null) {
                final pos = schedule.currentTimePosition(now);
                if (pos != null) {
                  final idx = pos.floor().clamp(0, periods.length - 1);
                  final frac = (pos - idx).clamp(0.0, 1.0);
                  liveLineY = rowTops[idx] + rowHeights[idx] * frac;
                }
              }

              final dockClearance =
                  AppTheme.dockBottomClearance(context, extra: 6);
              return ShuichiRefreshWrapper(
                onRefresh: onRefresh,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.only(bottom: dockClearance),
                  child: SizedBox(
                    height: totalHeight,
                    child: Stack(
                      children: [
                        if (todayCol != null)
                          Positioned(
                            top: 0,
                            bottom: 0,
                            left: timeColWidth + (todayCol - 1) * dayColWidth,
                            width: dayColWidth,
                            child: Container(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.04),
                            ),
                          ),

                        // Horizontal period bands & exact synchronized left time rail
                        Column(
                          children: List.generate(periods.length, (i) {
                            final slot = periods[i];
                            final rowH = rowHeights[i];
                            final isNoonRow = slot.index == 5;
                            final showEndTime =
                                prefs.showPeriodTimes && rowH >= 52;
                            final isBlockBoundary = slot.index == 2 ||
                                slot.index == 4 ||
                                slot.index == 5 ||
                                slot.index == 7 ||
                                slot.index == 9;

                            return Container(
                              height: rowH,
                              decoration: BoxDecoration(
                                color: isNoonRow && !hasPeriod5Course
                                    ? const Color(0xFFF1F5F9)
                                        .withValues(alpha: 0.72)
                                    : null,
                                border: Border(
                                  bottom: BorderSide(
                                    color: Colors.black.withValues(
                                      alpha: isBlockBoundary ? 0.09 : 0.035,
                                    ),
                                    width: isBlockBoundary ? 0.9 : 0.6,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: timeColWidth,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Text(
                                            '${slot.index}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w800,
                                              color:
                                                  isNoonRow && !hasPeriod5Course
                                                      ? Colors.black45
                                                      : Colors.black87,
                                              height: 1.05,
                                            ),
                                          ),
                                          if (prefs.showPeriodTimes)
                                            Text(
                                              slot.start,
                                              style: const TextStyle(
                                                fontSize: 8.5,
                                                color: Colors.black54,
                                                height: 1.15,
                                                fontFeatures: [
                                                  FontFeature.tabularFigures()
                                                ],
                                              ),
                                            ),
                                          if (showEndTime)
                                            Text(
                                              slot.end,
                                              style: const TextStyle(
                                                fontSize: 8,
                                                color: Colors.black38,
                                                height: 1.1,
                                                fontFeatures: [
                                                  FontFeature.tabularFigures()
                                                ],
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: isNoonRow && !hasPeriod5Course
                                        ? const Center(
                                            child: Text(
                                              '午休',
                                              style: TextStyle(
                                                fontSize: 10,
                                                color: Colors.black26,
                                                letterSpacing: 3,
                                              ),
                                            ),
                                          )
                                        : Row(
                                            children: List.generate(
                                              dayCount,
                                              (_) => Expanded(
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    border: Border(
                                                      left: BorderSide(
                                                        color: Colors.black
                                                            .withValues(
                                                                alpha: 0.035),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ),

                        // Course blocks
                        ...visibleCourses
                            .where((c) => c.dayOfWeek <= dayCount)
                            .map((course) {
                          final inThisWeek = course.isInWeek(week);
                          final baseColor = AppTheme.colorForCourse(
                            course.name,
                            colorMap: courseColorMap,
                          );
                          final startIdx = (course.startPeriod - 1)
                              .clamp(0, periods.length - 1);
                          final endIdx = (course.endPeriod - 1)
                              .clamp(startIdx, periods.length - 1);

                          final top = rowTops[startIdx] + 2;
                          final bottom =
                              rowTops[endIdx] + rowHeights[endIdx] - 2;
                          final height = (bottom - top).clamp(24.0, 400.0);
                          final left = timeColWidth +
                              (course.dayOfWeek - 1) * dayColWidth +
                              2;

                          final isPastel =
                              prefs.cardStyle == TimetableCardStyle.pastel;

                          final Color bgColor;
                          final Color titleColor;
                          final Color subColor;
                          final BoxDecoration blockDeco;

                          if (!inThisWeek) {
                            bgColor = const Color(0xFFF4F6F9);
                            titleColor = Colors.black45;
                            subColor = Colors.black38;
                            blockDeco = BoxDecoration(
                              color: bgColor,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: Colors.black.withValues(alpha: 0.06),
                                width: 0.8,
                              ),
                            );
                          } else if (isPastel) {
                            // Redesigned Soft-Glow Liquid Glass card for spotless white canvas
                            final softTop = Color.lerp(
                              Colors.white,
                              baseColor,
                              0.09,
                            )!;
                            final softBottom = Color.lerp(
                              Colors.white,
                              baseColor,
                              0.21,
                            )!;
                            bgColor = softTop;
                            titleColor = Color.lerp(
                              baseColor,
                              const Color(0xFF0F172A),
                              0.30,
                            )!;
                            subColor = Color.lerp(
                              baseColor,
                              const Color(0xFF334155),
                              0.22,
                            )!
                                .withValues(alpha: 0.84);
                            blockDeco = BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [softTop, softBottom],
                              ),
                              border: Border.all(
                                color: baseColor.withValues(alpha: 0.26),
                                width: 1.0,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: baseColor.withValues(alpha: 0.14),
                                  blurRadius: 10,
                                  spreadRadius: -2,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            );
                          } else {
                            bgColor = baseColor.withValues(alpha: 0.90);
                            titleColor = Colors.white;
                            subColor = Colors.white.withValues(alpha: 0.92);
                            blockDeco = BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color.lerp(baseColor, Colors.white, 0.14)!
                                      .withValues(alpha: 0.94),
                                  bgColor,
                                ],
                              ),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.34),
                                width: 0.9,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: baseColor.withValues(alpha: 0.24),
                                  blurRadius: 9,
                                  spreadRadius: -2,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            );
                          }

                          return Positioned(
                            top: top,
                            left: left,
                            width: dayColWidth - 4,
                            height: height,
                            child: Container(
                              decoration: blockDeco,
                              clipBehavior: Clip.antiAlias,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  // Soft-Glow top crystal sheen & floating inner left accent pill
                                  if (inThisWeek && isPastel) ...[
                                    Positioned(
                                      top: 0,
                                      left: 0,
                                      right: 0,
                                      height: 14,
                                      child: IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Colors.white
                                                    .withValues(alpha: 0.65),
                                                Colors.white
                                                    .withValues(alpha: 0.0),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      left: 3,
                                      top: 6,
                                      bottom: 6,
                                      width: 2.6,
                                      child: IgnorePointer(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: baseColor
                                                .withValues(alpha: 0.78),
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      onTap: () => onCourseTap(course),
                                      child: Padding(
                                        padding: EdgeInsets.fromLTRB(
                                          inThisWeek && isPastel ? 8.5 : 4.5,
                                          4.5,
                                          4.5,
                                          4,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              course.name,
                                              maxLines: height > 76 ? 3 : 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: titleColor,
                                                fontSize:
                                                    dayCount == 5 ? 11.5 : 10.5,
                                                fontWeight: FontWeight.w800,
                                                height: 1.18,
                                              ),
                                        ),
                                        if (course.room.isNotEmpty) ...[
                                          const SizedBox(height: 2.5),
                                          Text(
                                            '@${course.room}',
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: subColor,
                                              fontSize:
                                                  dayCount == 5 ? 10 : 9.2,
                                              fontWeight: FontWeight.w600,
                                              height: 1.15,
                                            ),
                                          ),
                                        ],
                                        if (!inThisWeek && height > 58) ...[
                                          const Spacer(),
                                          const Text(
                                            '非本周',
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              color: Colors.black45,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                                ],
                              ),
                            ),
                          );
                        }),

                        if (liveLineY != null && todayCol != null)
                          Positioned(
                            top: liveLineY - 3,
                            left:
                                timeColWidth + (todayCol - 1) * dayColWidth - 2,
                            width: dayColWidth + 2,
                            child: IgnorePointer(
                              child: Row(
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFFE53935),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  Expanded(
                                    child: Container(
                                      height: 1.6,
                                      color: const Color(0xFFE53935)
                                          .withValues(alpha: 0.75),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _AgendaSectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final int count;

  const _AgendaSectionHeader({
    required this.title,
    required this.subtitle,
    required this.count,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 8),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 12.5, color: Colors.black54),
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '$count 节',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      ],
    );
  }
}

class _AgendaCourseCard extends StatelessWidget {
  final CourseItem course;
  final Color courseColor;
  final ScheduleConfig schedule;
  final bool isPastel;
  final VoidCallback onTap;

  const _AgendaCourseCard({
    required this.course,
    required this.courseColor,
    required this.schedule,
    required this.isPastel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = courseColor;
    final startSlot = schedule.periodAt(course.startPeriod);
    final endSlot = schedule.periodAt(course.endPeriod);
    final titleColor = isPastel
        ? Color.lerp(color, const Color(0xFF0F172A), 0.30)!
        : const Color(0xFF0F172A);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: isPastel
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color.lerp(Colors.white, color, 0.08)!,
                    Color.lerp(Colors.white, color, 0.17)!,
                  ],
                ),
                border: Border.all(
                  color: color.withValues(alpha: 0.24),
                  width: 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.12),
                    blurRadius: 12,
                    spreadRadius: -2,
                    offset: const Offset(0, 4),
                  ),
                ],
              )
            : BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.065),
                  width: 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                    blurRadius: 12,
                    spreadRadius: -2,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  SizedBox(
                    width: 54,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          startSlot.start,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                        Text(
                          endSlot.end,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Colors.black45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 3.5,
                    height: 44,
                    margin: const EdgeInsets.only(right: 12),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: isPastel ? 0.80 : 1.0),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          course.name,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: titleColor,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${course.room} · ${course.teacher}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Colors.black54,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: isPastel
                          ? Colors.white.withValues(alpha: 0.72)
                          : color.withValues(alpha: 0.11),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      course.periodLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CourseDetailSheet extends StatefulWidget {
  final AppController controller;
  final CourseItem course;
  final Color courseColor;
  final int week;
  final InteractivePageController? pageController;

  const _CourseDetailSheet({
    required this.controller,
    required this.course,
    required this.courseColor,
    required this.week,
    required this.pageController,
  });

  @override
  State<_CourseDetailSheet> createState() => _CourseDetailSheetState();
}

class _CourseDetailSheetState extends State<_CourseDetailSheet> {
  static const _dayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  int _page = 0;
  EmptyRoomItem? _initialRoom;

  bool get _hasRoom =>
      widget.course.room.trim().isNotEmpty && widget.pageController != null;

  @override
  void initState() {
    super.initState();
    if (_hasRoom) {
      final room = widget.controller.resolveRoomByName(
        widget.course.room,
        campus: widget.course.campus,
      );
      _initialRoom = room;
      // Pre-warm classroom schedule while user reads Page 0 so swiping left to Page 1 is instant!
      unawaited(
        widget.controller.prefetchRoomSchedule(
          room: room,
          week: widget.week,
          dayOfWeek: widget.course.dayOfWeek,
        ),
      );
    }
  }

  void _goToPage(int index) {
    final ctrl = widget.pageController;
    if (ctrl == null) return;
    ShuichiHaptics.tick();
    setState(() => _page = index);
    if (ctrl.hasClients) {
      ctrl.animateToPage(
        index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  double _pageFraction() {
    final ctrl = widget.pageController;
    if (ctrl == null || !ctrl.hasClients) return _page.toDouble();
    final pos = ctrl.position;
    if (!pos.hasContentDimensions) return _page.toDouble();
    return (ctrl.page ?? _page.toDouble()).clamp(0.0, 1.0);
  }

  Widget _buildCourseInfoPage(BuildContext context) {
    final course = widget.course;
    final color = widget.courseColor;
    final schedule = widget.controller.scheduleConfig;
    final startSlot = schedule.periodAt(course.startPeriod);
    final endSlot = schedule.periodAt(course.endPeriod);
    final dayIdx = (course.dayOfWeek - 1).clamp(0, 6);
    final dayLabel = _dayLabels[dayIdx];

    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 6,
                height: 26,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.35),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  course.name,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  course.periodLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LiquidGlassCard(
            opacity: 0.72,
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 2),
            child: Column(
              children: [
                _DetailRow(
                  icon: Icons.location_on_outlined,
                  label: '地点',
                  value: [course.campus, course.room]
                      .where((s) => s.isNotEmpty)
                      .join(' · '),
                ),
                _DetailRow(
                  icon: Icons.schedule_rounded,
                  label: '时间',
                  value:
                      '$dayLabel ${course.periodLabel} (${startSlot.start}-${endSlot.end})',
                ),
                _DetailRow(
                  icon: Icons.calendar_month_outlined,
                  label: '周次',
                  value: course.weeksText.isNotEmpty ? course.weeksText : '全学期',
                ),
                _DetailRow(
                  icon: Icons.person_outline,
                  label: '教师',
                  value: course.teacher.isNotEmpty ? course.teacher : '--',
                ),
                if (course.credits.isNotEmpty || course.courseType.isNotEmpty)
                  _DetailRow(
                    icon: Icons.bookmark_outline,
                    label: '属性',
                    value: [
                      if (course.credits.isNotEmpty) '${course.credits} 学分',
                      if (course.courseType.isNotEmpty) course.courseType,
                      if (course.examType.isNotEmpty) course.examType,
                    ].join(' · '),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasRoom) {
      return SafeArea(
        top: false,
        child: _buildCourseInfoPage(context),
      );
    }

    final pageCtrl = widget.pageController!;
    final primary = Theme.of(context).colorScheme.primary;
    final screenH = MediaQuery.sizeOf(context).height;
    final page0H = (screenH * 0.39).clamp(290.0, 350.0);
    final page1H = (screenH * 0.72).clamp(460.0, 640.0);

    final pager = PageView(
      key: const ValueKey('course_detail_page_view'),
      controller: pageCtrl,
      physics: InteractivePageScrollPhysics(controller: pageCtrl),
      onPageChanged: (idx) {
        if (_page != idx) {
          setState(() => _page = idx);
        }
      },
      children: [
        _buildCourseInfoPage(context),
        RoomDetailContent(
          controller: widget.controller,
          room: _initialRoom!,
          initialWeek: widget.week,
          initialDayOfWeek: widget.course.dayOfWeek,
          highlightedCourse: widget.course,
          highlightedCourseColor: widget.courseColor,
          resolveCourseRoom: true,
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
        ),
      ],
    );

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: LiquidSegmentedControl(
              key: const ValueKey('course_detail_segmented'),
              height: 32,
              compact: true,
              accentColor: primary,
              pageController: pageCtrl,
              selectedIndex: _page,
              items: const [
                LiquidSegmentItem(
                  label: '课程详情',
                  icon: Icons.menu_book_outlined,
                ),
                LiquidSegmentItem(
                  label: '教室详情',
                  icon: Icons.meeting_room_outlined,
                ),
              ],
              onChanged: _goToPage,
            ),
          ),
          AnimatedBuilder(
            animation: pageCtrl,
            child: pager,
            builder: (context, child) {
              final frac = _pageFraction();
              final height = lerpDouble(page0H, page1H, frac)!;
              return SizedBox(height: height, child: child);
            },
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 10),
          SizedBox(
            width: 48,
            child: Text(
              label,
              style: const TextStyle(color: Colors.black54, fontSize: 13.5),
            ),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '--' : value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
