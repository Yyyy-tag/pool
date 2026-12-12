import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../liquid_glass/liquid_glass.dart';

void _triggerWeekTickHaptic() => ShuichiHaptics.tick();

/// Compact, floating Liquid Glass bottom sheet with Kyant0's magnifying
/// chromatic-droplet [LiquidSlider] (1–20 weeks).
/// Uses a scoped [ValueNotifier] so continuous dragging NEVER rebuilds the
/// sheet or [LiquidSlider] subtree — keeping drags locked at 120fps while the
/// timetable or empty-room weekday header behind the glass updates live.
Future<void> showWeekSliderSheet(
  BuildContext context, {
  required int initialWeek,
  required int currentWeek,
  required DateTime termStartMonday,
  required ValueChanged<int> onWeekChanged,
  int totalWeeks = 20,
}) async {
  await showLiquidBottomSheet<void>(
    context: context,
    barrierColor: const Color(0xFF0F172A).withValues(alpha: 0.14),
    tintColor: const Color(0xE2FFFFFF),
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
  late final ValueNotifier<int> _weekNotifier;

  @override
  void initState() {
    super.initState();
    _weekNotifier = ValueNotifier<int>(widget.initialWeek);
  }

  @override
  void dispose() {
    _weekNotifier.dispose();
    super.dispose();
  }

  void _selectWeek(int next) {
    final clamped = next.clamp(1, widget.totalWeeks);
    if (clamped == _weekNotifier.value) return;
    _weekNotifier.value = clamped;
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

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header row reacts exclusively to _weekNotifier without rebuilding slider
            ValueListenableBuilder<int>(
              valueListenable: _weekNotifier,
              builder: (context, week, _) {
                final isCurrent = week == widget.currentWeek;
                return Row(
                  children: [
                    Text(
                      '第$week周',
                      key: const ValueKey('week_slider_label'),
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: primary,
                        letterSpacing: -0.3,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _weekDateRange(week),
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
                          horizontal: 10,
                          vertical: 4.5,
                        ),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.11),
                          borderRadius: BorderRadius.circular(999),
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
                      LiquidButton(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        useBackdropShader: false,
                        surfaceColor: primary.withValues(alpha: 0.12),
                        elevationOpacity: 0.0,
                        enableHaptics: false,
                        onTap: () => _selectWeek(widget.currentWeek),
                        child: Text(
                          '回本周',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: primary,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                ValueListenableBuilder<int>(
                  valueListenable: _weekNotifier,
                  builder: (_, week, _) => _StepWeekButton(
                    icon: Icons.remove_rounded,
                    enabled: week > 1,
                    onTap: () => _selectWeek(week - 1),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _weekNotifier,
                    builder: (_, week, _) => LiquidSlider(
                      key: const ValueKey('week_slider_control'),
                      value: week.toDouble(),
                      min: 1,
                      max: widget.totalWeeks.toDouble(),
                      divisions: widget.totalWeeks - 1,
                      accentColor: primary,
                      onChanged: (v) => _selectWeek(v.round()),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ValueListenableBuilder<int>(
                  valueListenable: _weekNotifier,
                  builder: (_, week, _) => _StepWeekButton(
                    icon: Icons.add_rounded,
                    enabled: week < widget.totalWeeks,
                    onTap: () => _selectWeek(week + 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 46),
              child: ValueListenableBuilder<int>(
                valueListenable: _weekNotifier,
                builder: (_, week, _) => Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: const [1, 5, 10, 15, 20].map((mark) {
                    final active = week == mark;
                    final isCurMark = widget.currentWeek == mark;
                    return GestureDetector(
                      onTap: () => _selectWeek(mark),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Text(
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
                        ),
                      ),
                    );
                  }).toList(),
                ),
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
    return LiquidButton(
      width: 34,
      height: 34,
      padding: EdgeInsets.zero,
      borderRadius: BorderRadius.circular(12),
      useBackdropShader: false,
      enableHaptics: false,
      elevationOpacity: 0.0,
      surfaceColor: enabled
          ? primary.withValues(alpha: 0.11)
          : Colors.black.withValues(alpha: 0.04),
      onTap: enabled ? onTap : null,
      child: Icon(
        icon,
        size: 18,
        color: enabled ? primary : Colors.black26,
      ),
    );
  }
}
