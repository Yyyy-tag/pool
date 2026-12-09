import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';

/// Shows full classroom details and live/cached Venue Timetable (场地课表).
Future<void> showRoomDetailSheet(
  BuildContext context, {
  required AppController controller,
  required EmptyRoomItem room,
  required int initialWeek,
  required int initialDayOfWeek,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => RepaintBoundary(
      child: _RoomDetailSheet(
        controller: controller,
        room: room,
        initialWeek: initialWeek,
        initialDayOfWeek: initialDayOfWeek,
      ),
    ),
  );
}

class _RoomDetailSheet extends StatefulWidget {
  final AppController controller;
  final EmptyRoomItem room;
  final int initialWeek;
  final int initialDayOfWeek;

  const _RoomDetailSheet({
    required this.controller,
    required this.room,
    required this.initialWeek,
    required this.initialDayOfWeek,
  });

  @override
  State<_RoomDetailSheet> createState() => _RoomDetailSheetState();
}

class _RoomDetailSheetState extends State<_RoomDetailSheet> {
  static const _dayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  static const _blocks = [
    (label: '1-2节', tag: '上午1', periods: [1, 2]),
    (label: '3-4节', tag: '上午2', periods: [3, 4]),
    (label: '第5节', tag: '午间', periods: [5]),
    (label: '6-7节', tag: '下午1', periods: [6, 7]),
    (label: '8-9节', tag: '下午2', periods: [8, 9]),
    (label: '10-11节', tag: '晚自习', periods: [10, 11]),
  ];

  late int _day;
  bool _loading = true;
  String? _error;
  RoomScheduleData? _schedule;
  Animation<double>? _routeAnim;
  bool _initialLoadTriggered = false;

  @override
  void initState() {
    super.initState();
    _day = widget.initialDayOfWeek;
    // Fast-path: if already in L1 memory cache, render immediately on Frame 1!
    final cached = widget.controller.peekRoomSchedule(
      room: widget.room,
      week: widget.initialWeek,
      dayOfWeek: _day,
    );
    if (cached != null) {
      _schedule = cached;
      _loading = false;
      _initialLoadTriggered = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialLoadTriggered) return;
    final anim = ModalRoute.of(context)?.animation;
    if (anim != _routeAnim) {
      _routeAnim?.removeStatusListener(_onRouteStatus);
      _routeAnim = anim;
      if (anim == null || anim.status == AnimationStatus.completed) {
        _initialLoadTriggered = true;
        _load(forceRefresh: false);
      } else {
        // Defer disk I/O & HTTP probes until the slide-up animation finishes so
        // the very first popup open runs at a locked 60/120fps!
        anim.addStatusListener(_onRouteStatus);
      }
    }
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !_initialLoadTriggered) {
      _initialLoadTriggered = true;
      _routeAnim?.removeStatusListener(_onRouteStatus);
      if (mounted) _load(forceRefresh: false);
    }
  }

  @override
  void dispose() {
    _routeAnim?.removeStatusListener(_onRouteStatus);
    super.dispose();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.controller.loadRoomSchedule(
        room: widget.room,
        week: widget.initialWeek,
        dayOfWeek: _day,
        forceRefresh: forceRefresh,
      );
      if (mounted) {
        setState(() {
          _schedule = data;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '获取场地课表失败：$e';
          _loading = false;
        });
      }
    }
  }

  RoomScheduleEntry? _matchEntry(List<RoomScheduleEntry> dayEntries, List<int> periods) {
    for (final e in dayEntries) {
      for (final p in periods) {
        if (p >= e.startPeriod && p <= e.endPeriod) {
          return e;
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.room;
    final scheduleCfg = widget.controller.scheduleConfig;
    final dayEntries = _schedule?.entriesForDay(_day, widget.initialWeek) ??
        const <RoomScheduleEntry>[];

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.45,
      maxChildSize: 0.92,
      builder: (context, scrollCtrl) {
        return ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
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

            const SizedBox(height: 14),

            // Classroom metadata strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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

            const SizedBox(height: 18),

            // Venue Timetable section header
            Row(
              children: [
                Text(
                  '场地课表 · 第${widget.initialWeek}周',
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                if (_schedule != null)
                  Text(
                    '更新于 ${ShuichiTimeFormat.hhmm(_schedule!.syncedAt)}',
                    style: const TextStyle(fontSize: 11.5, color: Colors.black45),
                  ),
              ],
            ),
            const SizedBox(height: 10),

            // Weekday switcher inside detail sheet
            Row(
              children: List.generate(7, (idx) {
                final d = idx + 1;
                final selected = d == _day;
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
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
                              : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _dayLabels[idx].substring(1),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: selected ? Colors.white : Colors.black87,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }),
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
                final isOccupied = entry != null;
                final startTime = scheduleCfg.periodAt(block.periods.first).start;
                final endTime = scheduleCfg.periodAt(block.periods.last).end;

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: isOccupied
                        ? const Color(0xFFFFF7ED)
                        : const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: isOccupied
                          ? const Color(0xFFFED7AA)
                          : const Color(0xFFBBF7D0),
                    ),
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
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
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
                                    entry.courseName,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF9A3412),
                                    ),
                                  ),
                                  if (entry.teacher.isNotEmpty ||
                                      entry.classGroup.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Text(
                                        [entry.teacher, entry.classGroup]
                                            .where((s) => s.isNotEmpty)
                                            .join(' · '),
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFFC2410C),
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
                          color: isOccupied
                              ? const Color(0xFFEA580C).withValues(alpha: 0.14)
                              : const Color(0xFF16A34A).withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          isOccupied ? '占用' : '空闲',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: isOccupied
                                ? const Color(0xFFEA580C)
                                : const Color(0xFF15803D),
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
      },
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
