import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';

/// Shows full classroom details and live/cached Venue Timetable (场地课表)
/// inside a floating Liquid Glass sheet.
Future<void> showRoomDetailSheet(
  BuildContext context, {
  required AppController controller,
  required EmptyRoomItem room,
  required int initialWeek,
  required int initialDayOfWeek,
  CourseItem? highlightedCourse,
  Color? highlightedCourseColor,
  bool resolveCourseRoom = false,
}) {
  return showLiquidBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (_) => RepaintBoundary(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        builder: (context, scrollCtrl) => RoomDetailContent(
          controller: controller,
          room: room,
          initialWeek: initialWeek,
          initialDayOfWeek: initialDayOfWeek,
          scrollController: scrollCtrl,
          highlightedCourse: highlightedCourse,
          highlightedCourseColor: highlightedCourseColor,
          resolveCourseRoom: resolveCourseRoom,
        ),
      ),
    ),
  );
}

/// Reusable full classroom detail + daily Venue Timetable view.
/// Used both in standalone [showRoomDetailSheet] and as Page 1 of the
/// two-page Timetable course detail sheet.
class RoomDetailContent extends StatefulWidget {
  final AppController controller;
  final EmptyRoomItem room;
  final int initialWeek;
  final int initialDayOfWeek;
  final ScrollController? scrollController;
  final CourseItem? highlightedCourse;
  final Color? highlightedCourseColor;
  final bool resolveCourseRoom;
  final EdgeInsetsGeometry padding;

  const RoomDetailContent({
    super.key,
    required this.controller,
    required this.room,
    required this.initialWeek,
    required this.initialDayOfWeek,
    this.scrollController,
    this.highlightedCourse,
    this.highlightedCourseColor,
    this.resolveCourseRoom = false,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 20, 24),
  });

  @override
  State<RoomDetailContent> createState() => _RoomDetailContentState();
}

class _RoomDetailContentState extends State<RoomDetailContent>
    with AutomaticKeepAliveClientMixin {
  static const _shortDayLabels = ['一', '二', '三', '四', '五', '六', '日'];
  static const _blocks = [
    (label: '1-2节', tag: '上午1', periods: [1, 2]),
    (label: '3-4节', tag: '上午2', periods: [3, 4]),
    (label: '第5节', tag: '午间', periods: [5]),
    (label: '6-7节', tag: '下午1', periods: [6, 7]),
    (label: '8-9节', tag: '下午2', periods: [8, 9]),
    (label: '10-11节', tag: '晚自习', periods: [10, 11]),
  ];

  late EmptyRoomItem _room;
  late int _day;
  bool _loading = true;
  String? _error;
  RoomScheduleData? _schedule;
  int _loadSeq = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _room = widget.room;
    _day = widget.initialDayOfWeek.clamp(1, 7);

    // Fast-path: if already in L1 cache (or synthesized from empty-room blocks),
    // render immediately on Frame 1!
    final cached = widget.controller.peekRoomSchedule(
      room: _room,
      week: widget.initialWeek,
      dayOfWeek: _day,
    );
    if (cached != null) {
      _schedule = cached;
      _loading = false;
      _prefetchAdjacentDay(_day);
      if (widget.resolveCourseRoom &&
          widget.highlightedCourse != null &&
          _room.roomId.isEmpty) {
        unawaited(_resolveMetadataSilently());
      }
    } else {
      // Kick off fetch IMMEDIATELY on open in parallel with sheet slide-up
      unawaited(_initAndLoad());
    }
  }

  Future<void> _resolveMetadataSilently() async {
    final course = widget.highlightedCourse;
    if (course == null) return;
    try {
      final resolved = await widget.controller.resolveRoomForCourse(course);
      if (!mounted) return;
      if (resolved.roomId != _room.roomId ||
          resolved.seats != _room.seats ||
          resolved.roomCode != _room.roomCode) {
        setState(() => _room = resolved);
      }
    } catch (_) {
      // Best-effort metadata upgrade
    }
  }

  Future<void> _initAndLoad() async {
    if (widget.resolveCourseRoom &&
        widget.highlightedCourse != null &&
        _room.roomId.isEmpty) {
      try {
        final resolved = await widget.controller.resolveRoomForCourse(
          widget.highlightedCourse!,
        );
        if (mounted) {
          setState(() => _room = resolved);
        }
      } catch (_) {
        // Fallback to initial synthetic room
      }
    }
    if (mounted) {
      await _load(forceRefresh: false, quietInit: true);
    }
  }

  void _prefetchAdjacentDay(int fromDay) {
    final nextDay = fromDay < 7 ? fromDay + 1 : 1;
    unawaited(
      widget.controller.prefetchRoomSchedule(
        room: _room,
        week: widget.initialWeek,
        dayOfWeek: nextDay,
      ),
    );
  }

  Future<void> _load({
    bool forceRefresh = false,
    bool quietInit = false,
  }) async {
    final targetDay = _day;
    final seq = ++_loadSeq;

    if (!forceRefresh) {
      final hot = widget.controller.peekRoomSchedule(
        room: _room,
        week: widget.initialWeek,
        dayOfWeek: targetDay,
      );
      if (hot != null) {
        if (mounted && seq == _loadSeq) {
          setState(() {
            _schedule = hot;
            _loading = false;
            _error = null;
          });
        }
        _prefetchAdjacentDay(targetDay);
        return;
      }
    }

    if (!quietInit && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await widget.controller.loadRoomSchedule(
        room: _room,
        week: widget.initialWeek,
        dayOfWeek: targetDay,
        forceRefresh: forceRefresh,
      );
      if (mounted && seq == _loadSeq) {
        setState(() {
          _schedule = data;
          _loading = false;
          _error = null;
        });
        _prefetchAdjacentDay(targetDay);
      }
    } catch (e) {
      if (mounted && seq == _loadSeq) {
        setState(() {
          _error = '获取场地课表失败：$e';
          _loading = false;
        });
      }
    }
  }

  RoomScheduleEntry? _matchEntry(
    List<RoomScheduleEntry> dayEntries,
    List<int> periods,
  ) {
    for (final e in dayEntries) {
      for (final p in periods) {
        if (p >= e.startPeriod && p <= e.endPeriod) {
          return e;
        }
      }
    }
    return null;
  }

  bool _isHighlightedBlock(List<int> periods) {
    final c = widget.highlightedCourse;
    if (c == null || _day != c.dayOfWeek) return false;
    for (final p in periods) {
      if (p >= c.startPeriod && p <= c.endPeriod) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final r = _room;
    final scheduleCfg = widget.controller.scheduleConfig;
    final dayEntries = _schedule?.entriesForDay(_day, widget.initialWeek) ??
        const <RoomScheduleEntry>[];
    final course = widget.highlightedCourse;
    final courseInWeek =
        course != null && course.isInWeek(widget.initialWeek);
    final courseColor = course != null
        ? (widget.highlightedCourseColor ??
            AppTheme.colorForCourse(course.name))
        : null;

    return ListView(
      controller: widget.scrollController,
      physics: widget.scrollController == null
          ? const ClampingScrollPhysics()
          : null,
      padding: widget.padding,
      children: [
        // Header with classroom title & refresh button
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.roomName,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _InfoChip(
                        icon: Icons.apartment_rounded,
                        label: r.buildingGroupKey == 'other'
                            ? r.actualBuildingName
                            : r.buildingGroupLabel,
                        color: const Color(0xFF1565C0),
                      ),
                      if (r.wingLabel.isNotEmpty)
                        _InfoChip(
                          icon: Icons.domain_rounded,
                          label: r.wingLabel,
                          color: const Color(0xFF00897B),
                        ),
                      if (r.roomType.isNotEmpty)
                        _InfoChip(
                          icon: Icons.category_outlined,
                          label: r.roomType,
                          color: const Color(0xFF5E35B1),
                        ),
                      if (r.campus.isNotEmpty)
                        _InfoChip(
                          icon: Icons.location_on_outlined,
                          label: r.campus,
                          color: Colors.black54,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '重新从教务抓取场地课表',
              onPressed: _loading ? null : () => _load(forceRefresh: true),
              icon: _loading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // Classroom metadata strip
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFFF6F8FB),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.black.withValues(alpha: 0.05)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _StatColumn(
                label: '教室编号',
                value: r.roomCode.isNotEmpty ? r.roomCode : '--',
              ),
              _VerticalHairline(),
              _StatColumn(
                label: '上课座位',
                value: r.seats > 0 ? '${r.seats} 座' : '--',
              ),
              _VerticalHairline(),
              _StatColumn(
                label: '考试座位',
                value: r.examSeats > 0 ? '${r.examSeats} 座' : '--',
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Venue Timetable section header (explicitly showing current weekday)
        Builder(
          builder: (context) {
            final now = DateTime.now();
            final selectedDate = widget.controller.termStartMonday.add(
              Duration(days: (widget.initialWeek - 1) * 7 + (_day - 1)),
            );
            final isToday = selectedDate.year == now.year &&
                selectedDate.month == now.month &&
                selectedDate.day == now.day;
            final dayChar = _shortDayLabels[(_day - 1).clamp(0, 6)];
            return Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          '场地课表 · 第${widget.initialWeek}周 周$dayChar',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (isToday) ...[
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5.5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '今天',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_schedule != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    '更新于 ${ShuichiTimeFormat.hhmm(_schedule!.syncedAt)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.black45,
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 10),

        // Weekday switcher inside detail sheet (clean single-char 一 二 三 四 五 六 日)
        Builder(
          builder: (context) {
            final now = DateTime.now();
            return Row(
              children: List.generate(7, (idx) {
                final d = idx + 1;
                final selected = d == _day;
                final date = widget.controller.termStartMonday.add(
                  Duration(days: (widget.initialWeek - 1) * 7 + idx),
                );
                final isToday = date.year == now.year &&
                    date.month == now.month &&
                    date.day == now.day;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2.5),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () {
                        if (_day == d) return;
                        setState(() => _day = d);
                        _load(forceRefresh: false);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : (isToday
                                  ? Theme.of(context)
                                      .colorScheme
                                      .primaryContainer
                                      .withValues(alpha: 0.72)
                                  : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _shortDayLabels[idx],
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: selected
                                ? Colors.white
                                : (isToday
                                    ? Theme.of(context).colorScheme.primary
                                    : Colors.black87),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            );
          },
        ),
        const SizedBox(height: 12),

        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 36),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                Text(
                  _error!,
                  style: TextStyle(fontSize: 13, color: Colors.red.shade800),
                ),
                const SizedBox(height: 10),
                FilledButton.tonal(
                  onPressed: () => _load(forceRefresh: true),
                  child: const Text('重试'),
                ),
              ],
            ),
          )
        else ...[
          ..._blocks.map((block) {
            final entry = _matchEntry(dayEntries, block.periods);
            final isSelf = _isHighlightedBlock(block.periods);
            final isSelfActive = isSelf && courseInWeek;
            final isOccupied = isSelfActive || entry != null;
            final startTime = scheduleCfg.periodAt(block.periods.first).start;
            final endTime = scheduleCfg.periodAt(block.periods.last).end;

            final Color cardBg;
            final Color cardBorder;
            final Color badgeBg;
            final Color badgeFg;
            final String badgeText;

            if (isSelfActive && courseColor != null) {
              cardBg = courseColor.withValues(alpha: 0.09);
              cardBorder = courseColor.withValues(alpha: 0.36);
              badgeBg = courseColor.withValues(alpha: 0.16);
              badgeFg = courseColor;
              badgeText = '本节课';
            } else if (isOccupied) {
              cardBg = const Color(0xFFFFF7ED);
              cardBorder = const Color(0xFFFED7AA);
              badgeBg = const Color(0xFFEA580C).withValues(alpha: 0.14);
              badgeFg = const Color(0xFFEA580C);
              badgeText = '占用';
            } else {
              cardBg = const Color(0xFFF0FDF4);
              cardBorder = const Color(0xFFBBF7D0);
              badgeBg = const Color(0xFF16A34A).withValues(alpha: 0.14);
              badgeFg = const Color(0xFF15803D);
              badgeText = '空闲';
            }

            final displayTitle = isSelfActive
                ? course.name
                : (entry?.courseName ?? '');
            final displaySub = isSelfActive
                ? [
                    course.periodLabel,
                    if (course.teacher.isNotEmpty) course.teacher,
                  ].join(' · ')
                : (entry != null
                    ? [entry.teacher, entry.classGroup]
                        .where((s) => s.isNotEmpty)
                        .join(' · ')
                    : '');

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 11,
              ),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: cardBorder),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 78,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          block.label,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: isSelfActive && courseColor != null
                                ? courseColor
                                : Colors.black87,
                          ),
                        ),
                        Text(
                          '$startTime-$endTime',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Colors.black45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: isOccupied
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                displayTitle,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: isSelfActive && courseColor != null
                                      ? Color.lerp(
                                          courseColor,
                                          const Color(0xFF0F172A),
                                          0.30,
                                        )
                                      : const Color(0xFF9A3412),
                                ),
                              ),
                              if (displaySub.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    displaySub,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: isSelfActive
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isSelfActive && courseColor != null
                                          ? courseColor.withValues(alpha: 0.88)
                                          : const Color(0xFFC2410C),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                          )
                        : const Text(
                            '空闲可自习',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF15803D),
                            ),
                          ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: badgeFg,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _InfoChip({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatColumn extends StatelessWidget {
  final String label;
  final String value;

  const _StatColumn({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.black45),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }
}

class _VerticalHairline extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 26,
      color: Colors.black.withValues(alpha: 0.08),
    );
  }
}
