import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../widgets/shuichi_hub_button.dart';
import '../widgets/shuichi_refresh_wrapper.dart';
import '../widgets/term_picker_sheet.dart';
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

class _TimetableScreenState extends State<TimetableScreen> {
  static const int _totalWeeks = 20;
  static const _dayLabels = ['一', '二', '三', '四', '五', '六', '日'];

  late int _selectedWeek;
  late PageController _pageController;

  bool get _agendaMode => widget.controller.uiPrefs.timetableAgendaMode;

  @override
  void initState() {
    super.initState();
    _selectedWeek = widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
    _pageController = PageController(initialPage: _selectedWeek - 1);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  DateTime _dateFor(int week, int dayOfWeek) {
    final start = widget.controller.termStartMonday;
    return start.add(Duration(days: (week - 1) * 7 + (dayOfWeek - 1)));
  }

  void _jumpToWeek(int week) {
    final clamped = week.clamp(1, _totalWeeks);
    setState(() => _selectedWeek = clamped);
    if (!_agendaMode && _pageController.hasClients) {
      _pageController.animateToPage(
        clamped - 1,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _pickWeek() async {
    final currentWeek = widget.controller.currentTeachingWeek;
    final picked = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text(
                    '切换周次',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context, currentWeek),
                    child: Text('回本周 (第$currentWeek周)'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.85,
                ),
                itemCount: _totalWeeks,
                itemBuilder: (context, idx) {
                  final w = idx + 1;
                  final isSelected = w == _selectedWeek;
                  final isCurrent = w == currentWeek;
                  return InkWell(
                    onTap: () => Navigator.pop(context, w),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isSelected
                            ? Theme.of(context).colorScheme.primary
                            : isCurrent
                                ? Theme.of(context).colorScheme.primaryContainer
                                : Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        isCurrent ? '第$w周·今' : '第$w周',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isSelected
                              ? Colors.white
                              : Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) {
      _jumpToWeek(picked);
    }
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
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final prefs = widget.controller.uiPrefs;
          final schedule = widget.controller.scheduleConfig;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        '课表设置',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w800),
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
                            onSelected: (_) => widget.controller
                                .switchSeason(ScheduleSeason.winter),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: const Text('夏季作息',
                                style: TextStyle(fontSize: 12)),
                            selected: schedule.season == ScheduleSeason.summer,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => widget.controller
                                .switchSeason(ScheduleSeason.summer),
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
                              onSelected: (_) => widget.controller
                                  .activateCustomPreset(preset.id),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text(
                        '卡片风格',
                        style: TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      SegmentedButton<TimetableCardStyle>(
                        segments: const [
                          ButtonSegment(
                            value: TimetableCardStyle.vibrant,
                            label: Text('饱满', style: TextStyle(fontSize: 12)),
                          ),
                          ButtonSegment(
                            value: TimetableCardStyle.pastel,
                            label: Text('柔光', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                        selected: {prefs.cardStyle},
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onSelectionChanged: (s) => widget.controller
                            .updateUiPreferences(
                                prefs.copyWith(cardStyle: s.first)),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: prefs.showWeekends,
                    onChanged: (v) => widget.controller.updateUiPreferences(
                      prefs.copyWith(showWeekends: v),
                    ),
                    title: const Text('显示周末'),
                  ),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: prefs.showPeriodTimes,
                    onChanged: (v) => widget.controller.updateUiPreferences(
                      prefs.copyWith(showPeriodTimes: v),
                    ),
                    title: const Text('显示上课时间'),
                  ),
                  SwitchListTile.adaptive(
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

  void _showCourseDetail(CourseItem course) {
    final color = AppTheme.colorForCourse(course.name);
    final schedule = widget.controller.scheduleConfig;
    final startSlot = schedule.periodAt(course.startPeriod);
    final endSlot = schedule.periodAt(course.endPeriod);

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 6,
                    height: 24,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      course.name,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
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
                    '周${_dayLabels[course.dayOfWeek - 1]} ${course.periodLabel} (${startSlot.start}-${endSlot.end})',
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tt = widget.controller.timetable;
    final currentWeek = widget.controller.currentTeachingWeek;
    final isCurrentWeek = _selectedWeek == currentWeek;
    final prefs = widget.controller.uiPrefs;
    final schedule = widget.controller.scheduleConfig;

    return Column(
      children: [
        // Exact 44px Header Bar (aligned identically across all 5 tabs)
        Container(
          height: ScheduleGridMetrics.headerHeight,
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
          child: Row(
            children: [
              InkWell(
                onTap: _pickWeek,
                borderRadius: BorderRadius.circular(10),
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
              if (!isCurrentWeek)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: InkWell(
                    onTap: () => _jumpToWeek(currentWeek),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        '回本周',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ScheduleSettingsScreen(
                          controller: widget.controller,
                        ),
                      ),
                    ),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        schedule.shortTag,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.black54,
                        ),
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
        ),

        // Main Content
        Expanded(
          child: tt == null || tt.courses.isEmpty
              ? ShuichiRefreshWrapper(
                  onRefresh: widget.controller.syncAllRealtime,
                  child: _buildEmptyView(),
                )
              : (_agendaMode
                  ? ShuichiRefreshWrapper(
                      onRefresh: widget.controller.syncAllRealtime,
                      child: _buildAgendaView(tt, schedule),
                    )
                  : PageView.builder(
                      controller: _pageController,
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
                          dateForDay: (day) => _dateFor(week, day),
                          onCourseTap: _showCourseDetail,
                          onRefresh: widget.controller.syncAllRealtime,
                        );
                      },
                    )),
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

  Widget _buildAgendaView(TimetableData tt, ScheduleConfig schedule) {
    final now = DateTime.now();
    final todayDay = now.weekday;
    final currentWeek = widget.controller.currentTeachingWeek;
    final todayCourses = tt.coursesForDay(_selectedWeek, todayDay);
    final tomorrowDay = todayDay == 7 ? 1 : todayDay + 1;
    final tomorrowWeek = todayDay == 7 ? _selectedWeek + 1 : _selectedWeek;
    final tomorrowCourses = tt.coursesForDay(tomorrowWeek, tomorrowDay);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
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
          ...todayCourses.map((c) => _AgendaCourseCard(
                course: c,
                schedule: schedule,
                onTap: () => _showCourseDetail(c),
              )),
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
          ...tomorrowCourses.map((c) => _AgendaCourseCard(
                course: c,
                schedule: schedule,
                onTap: () => _showCourseDetail(c),
              )),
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
        // Exact 42px Weekday Header Row (matches EmptyRoomScreen!)
        Container(
          height: ScheduleGridMetrics.weekdayHeight,
          padding: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(
              bottom: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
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
                      borderRadius: BorderRadius.circular(10),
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

              return ShuichiRefreshWrapper(
                onRefresh: onRefresh,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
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
                          final baseColor = AppTheme.colorForCourse(course.name);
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
                          Border? border;

                          if (!inThisWeek) {
                            bgColor = Colors.grey.shade200;
                            titleColor = Colors.black45;
                            subColor = Colors.black38;
                          } else if (isPastel) {
                            bgColor = baseColor.withValues(alpha: 0.14);
                            titleColor = baseColor.withValues(alpha: 0.95);
                            subColor = baseColor.withValues(alpha: 0.78);
                            border = Border(
                              left: BorderSide(color: baseColor, width: 3.2),
                            );
                          } else {
                            bgColor = baseColor.withValues(alpha: 0.92);
                            titleColor = Colors.white;
                            subColor = Colors.white.withValues(alpha: 0.9);
                          }

                          return Positioned(
                            top: top,
                            left: left,
                            width: dayColWidth - 4,
                            height: height,
                            child: Material(
                              color: bgColor,
                              borderRadius: BorderRadius.circular(9),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => onCourseTap(course),
                                child: Container(
                                  decoration: BoxDecoration(border: border),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4.5,
                                    vertical: 4,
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
                                          fontSize: dayCount == 5 ? 11.5 : 10.5,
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
                                            fontSize: dayCount == 5 ? 10 : 9.2,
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
  final ScheduleConfig schedule;
  final VoidCallback onTap;

  const _AgendaCourseCard({
    required this.course,
    required this.schedule,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = AppTheme.colorForCourse(course.name);
    final startSlot = schedule.periodAt(course.startPeriod);
    final endSlot = schedule.periodAt(course.endPeriod);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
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
                  width: 4,
                  height: 44,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        course.name,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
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
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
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
