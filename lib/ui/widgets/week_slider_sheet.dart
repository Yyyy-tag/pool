import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _hapticChannel = MethodChannel('cn.edu.hbwe.shuichi/oiia');

void _triggerWeekTickHaptic() {
  unawaited(
    _hapticChannel.invokeMethod<bool>('tickVibrate').catchError((_) {
      HapticFeedback.selectionClick();
      return false;
    }),
  );
}

/// Compact, translucent bottom sheet with a tactile haptic week slider (1–20).
/// Calls [onWeekChanged] immediately as the user drags so the timetable or
/// empty-room weekday header behind the sheet updates in real time.
Future<void> showWeekSliderSheet(
  BuildContext context, {
  required int initialWeek,
  required int currentWeek,
  required DateTime termStartMonday,
  required ValueChanged<int> onWeekChanged,
  int totalWeeks = 20,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    barrierColor: Colors.black.withValues(alpha: 0.14),
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _WeekSliderSheetBody(
      initialWeek: initialWeek.clamp(1, totalWeeks),
      currentWeek: currentWeek.clamp(1, totalWeeks),
      totalWeeks: totalWeeks,
      termStartMonday: termStartMonday,
      onWeekChanged: onWeekChanged,
    ),
  );
}

class _WeekSliderSheetBody extends StatefulWidget {
  final int initialWeek;
  final int currentWeek;
  final int totalWeeks;
  final DateTime termStartMonday;
  final ValueChanged<int> onWeekChanged;

  const _WeekSliderSheetBody({
    required this.initialWeek,
    required this.currentWeek,
    required this.totalWeeks,
    required this.termStartMonday,
    required this.onWeekChanged,
  });

  @override
  State<_WeekSliderSheetBody> createState() => _WeekSliderSheetBodyState();
}

class _WeekSliderSheetBodyState extends State<_WeekSliderSheetBody> {
  late int _week;

  @override
  void initState() {
    super.initState();
    _week = widget.initialWeek;
  }

  void _selectWeek(int next) {
    final clamped = next.clamp(1, widget.totalWeeks);
    if (clamped == _week) return;
    setState(() => _week = clamped);
    _triggerWeekTickHaptic();
    widget.onWeekChanged(clamped);
  }

  String _weekDateRange(int week) {
    final mon = widget.termStartMonday.add(Duration(days: (week - 1) * 7));
    final sun = mon.add(const Duration(days: 6));
    return '${mon.month}.${mon.day} – ${sun.month}.${sun.day}';
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final isCurrent = _week == widget.currentWeek;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  '第$_week周',
                  key: const ValueKey('week_slider_label'),
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                    color: primary,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _weekDateRange(_week),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.black45,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (isCurrent)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '本周',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: primary,
                      ),
                    ),
                  )
                else
                  Material(
                    color: primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _selectWeek(widget.currentWeek),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Text(
                          '回本周',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: primary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _StepWeekButton(
                  icon: Icons.remove_rounded,
                  enabled: _week > 1,
                  onTap: () => _selectWeek(_week - 1),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 6,
                      activeTrackColor: primary,
                      inactiveTrackColor: primary.withValues(alpha: 0.13),
                      activeTickMarkColor: Colors.white.withValues(alpha: 0.65),
                      inactiveTickMarkColor: primary.withValues(alpha: 0.25),
                      thumbColor: primary,
                      overlayColor: primary.withValues(alpha: 0.14),
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 11,
                        elevation: 2,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 20,
                      ),
                      tickMarkShape: const RoundSliderTickMarkShape(
                        tickMarkRadius: 1.5,
                      ),
                    ),
                    child: Slider(
                      key: const ValueKey('week_slider_control'),
                      value: _week.toDouble(),
                      min: 1,
                      max: widget.totalWeeks.toDouble(),
                      divisions: widget.totalWeeks - 1,
                      onChanged: (v) => _selectWeek(v.round()),
                    ),
                  ),
                ),
                _StepWeekButton(
                  icon: Icons.add_rounded,
                  enabled: _week < widget.totalWeeks,
                  onTap: () => _selectWeek(_week + 1),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 42),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: const [1, 5, 10, 15, 20].map((mark) {
                  final active = _week == mark;
                  final isCurMark = widget.currentWeek == mark;
                  return Text(
                    isCurMark ? '$mark·今' : '$mark周',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: active || isCurMark
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: active
                          ? primary
                          : isCurMark
                              ? primary.withValues(alpha: 0.72)
                              : Colors.black38,
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepWeekButton extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _StepWeekButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: enabled
          ? primary.withValues(alpha: 0.08)
          : Colors.black.withValues(alpha: 0.04),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? onTap : null,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(
            icon,
            size: 18,
            color: enabled ? primary : Colors.black26,
          ),
        ),
      ),
    );
  }
}
