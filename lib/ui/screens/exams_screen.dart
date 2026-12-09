import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../widgets/shuichi_refresh_wrapper.dart';
import '../widgets/term_picker_sheet.dart';
import 'cet_webview_screen.dart';

class ExamsScreen extends StatefulWidget {
  final AppController controller;

  const ExamsScreen({super.key, required this.controller});

  @override
  State<ExamsScreen> createState() => _ExamsScreenState();
}

class _ExamsScreenState extends State<ExamsScreen> {
  String _tab = 'upcoming'; // upcoming, finished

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

  Future<void> _openCetExamPortal() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CetWebViewScreen(
          controller: widget.controller,
          initialMode: CetPortalMode.exams,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final cetItems = widget.controller.cetData.exams
        .map((c) => c.toExamItem())
        .toList();
    final all = <ExamItem>[...widget.controller.exams, ...cetItems]
      ..sort((a, b) {
        final at = a.startTime;
        final bt = b.startTime;
        if (at == null && bt == null) return a.courseName.compareTo(b.courseName);
        if (at == null) return 1;
        if (bt == null) return -1;
        return at.compareTo(bt);
      });

    final upcoming = all.where((e) => !e.isFinished(now)).toList();
    final finished = all.where((e) => e.isFinished(now)).toList();

    final list = switch (_tab) {
      'finished' => finished,
      _ => upcoming,
    };

    final nextExam = upcoming.isNotEmpty ? upcoming.first : null;

    return ShuichiRefreshWrapper(
      onRefresh: widget.controller.syncAllRealtime,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(14),
        children: [
          // Top Next Exam Countdown Hero (unified 172px flat solid banner)
          if (nextExam != null) _NextExamBanner(exam: nextExam, now: now),
          if (nextExam != null) const SizedBox(height: 12),

          // Term + CET Official Sync + Segmented Filter Row
          Row(
            children: [
              Flexible(
                child: InkWell(
                  onTap: _pickTerm,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.date_range_outlined, size: 15),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            widget.controller
                                .formatTerm(widget.controller.selectedTerm),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(Icons.expand_more, size: 16),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: _openCetExamPortal,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(
                    color: AppTheme.bannerExams.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.translate_rounded,
                        size: 14,
                        color: AppTheme.bannerExams,
                      ),
                      SizedBox(width: 4),
                      Text(
                        '四六级',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.bannerExams,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'upcoming',
                    label: Text('待考(${upcoming.length})',
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                  ButtonSegment(
                    value: 'finished',
                    label: Text('已考(${finished.length})',
                        style: const TextStyle(fontSize: 11.5)),
                  ),
                ],
                selected: {_tab == 'finished' ? 'finished' : 'upcoming'},
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 9),
                  ),
                ),
                onSelectionChanged: (v) => setState(() => _tab = v.first),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 54),
              child: Column(
                children: [
                  Icon(Icons.event_available_outlined,
                      size: 54, color: Colors.grey.shade400),
                  const SizedBox(height: 12),
                  Text(
                    _tab == 'upcoming' ? '暂无待考安排' : '暂无已结束的考试',
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            )
          else
            ...list.map((exam) => _ExamCard(exam: exam, now: now)),
        ],
      ),
    );
  }
}

class _NextExamBanner extends StatelessWidget {
  final ExamItem exam;
  final DateTime now;

  const _NextExamBanner({required this.exam, required this.now});

  @override
  Widget build(BuildContext context) {
    final days = exam.daysRemaining(now);
    final countdownText = days == null
        ? '即将开考'
        : (days <= 0 ? '今天' : '还有 $days 天');
    final isCet = exam.courseId == 'CET-4' || exam.courseId == 'CET-6';

    return Container(
      constraints: const BoxConstraints(minHeight: AppTheme.heroBannerHeight),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: AppTheme.bannerExams,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: AppTheme.bannerExams.withValues(alpha: 0.18),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.timer_outlined,
                size: 15,
                color: Colors.white.withValues(alpha: 0.88),
              ),
              const SizedBox(width: 6),
              Text(
                isCet ? '下一场考试 · ${exam.courseId}' : '下一场考试',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.88),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  countdownText,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  exam.courseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  exam.examTimeText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.84),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(Icons.place_outlined, color: Colors.white, size: 16),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    exam.room,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                if (exam.seatNumber.isNotEmpty)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${exam.seatNumber}号座',
                      style: const TextStyle(
                        color: AppTheme.bannerExams,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ExamCard extends StatelessWidget {
  final ExamItem exam;
  final DateTime now;

  const _ExamCard({required this.exam, required this.now});

  @override
  Widget build(BuildContext context) {
    final finished = exam.isFinished(now);
    final days = exam.daysRemaining(now);
    final isCet = exam.courseId == 'CET-4' || exam.courseId == 'CET-6';

    final badgeColor = finished
        ? Colors.grey
        : (days != null && days <= 3
            ? const Color(0xFFD32F2F)
            : (isCet ? AppTheme.bannerExams : const Color(0xFF1565C0)));
    final badgeText = finished
        ? '已结束'
        : (days == null
            ? '待考'
            : (days <= 0 ? '今天' : '剩 $days 天'));

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (isCet) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                margin: const EdgeInsets.only(right: 6),
                                decoration: BoxDecoration(
                                  color: AppTheme.bannerExams
                                      .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  exam.courseId,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.bannerExams,
                                  ),
                                ),
                              ),
                            ],
                            Expanded(
                              child: Text(
                                exam.courseName,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: finished
                                      ? Colors.black54
                                      : Colors.black87,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            exam.examBatch,
                            if (exam.examMethod.isNotEmpty) exam.examMethod,
                            if (exam.credits.isNotEmpty) '${exam.credits}学分',
                          ].join(' · '),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: badgeColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.schedule_rounded,
                      size: 16, color: Colors.black54),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      exam.examTimeText,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // High-visibility Room + Seat box
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: finished
                      ? Colors.grey.shade100
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.meeting_room_outlined,
                      size: 18,
                      color: finished
                          ? Colors.grey
                          : (isCet
                              ? AppTheme.bannerExams
                              : Theme.of(context).colorScheme.primary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        [exam.campus, exam.room]
                            .where((s) => s.isNotEmpty)
                            .join(' · '),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (exam.seatNumber.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: finished
                              ? Colors.grey.shade300
                              : (isCet
                                  ? AppTheme.bannerExams
                                  : Theme.of(context).colorScheme.primary),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${exam.seatNumber}号座',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: finished ? Colors.black54 : Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
