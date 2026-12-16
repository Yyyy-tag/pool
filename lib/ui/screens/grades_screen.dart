import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import '../widgets/shuichi_refresh_wrapper.dart';
import '../widgets/term_picker_sheet.dart';

class GradesScreen extends StatefulWidget {
  final AppController controller;

  const GradesScreen({super.key, required this.controller});

  @override
  State<GradesScreen> createState() => _GradesScreenState();
}

class _GradesScreenState extends State<GradesScreen> {
  String _filterType = 'all'; // all, required, elective, failed

  Future<void> _pickTerm() async {
    final picked = await showTermPickerSheet(
      context,
      current: widget.controller.gradesTerm,
      enrollmentYear: widget.controller.enrollmentYear,
      includeAllOption: true,
    );
    if (picked != null) {
      await widget.controller.changeGradesTerm(picked);
    }
  }

  Color _scoreColor(GradeItem g) {
    if (!g.isPassed) return const Color(0xFFD32F2F);
    final s = g.effectiveNumericScore;
    if (s >= 90) return const Color(0xFF2E7D32);
    if (s >= 80) return const Color(0xFF1565C0);
    if (s >= 70) return const Color(0xFF00897B);
    return const Color(0xFFEF6C00);
  }

  void _showGradeDetail(GradeItem g) {
    showLiquidBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      g.courseName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: _scoreColor(g).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      g.scoreText,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: _scoreColor(g),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _MetricPill(label: '学分', value: g.credit.toStringAsFixed(1)),
                  _MetricPill(label: '绩点', value: g.gpa.toStringAsFixed(2)),
                  if (g.regularScore.isNotEmpty)
                    _MetricPill(label: '平时成绩', value: g.regularScore),
                  if (g.finalScore.isNotEmpty)
                    _MetricPill(label: '期末成绩', value: g.finalScore),
                ],
              ),
              const SizedBox(height: 16),
              LiquidGlassCard(
                opacity: 0.72,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                child: Column(
                  children: [
                    _InfoLine(label: '课程代码', value: g.courseId),
                    _InfoLine(label: '课程性质', value: g.courseNature),
                    _InfoLine(label: '考试性质', value: g.examNature),
                    _InfoLine(label: '授课教师', value: g.teacher),
                    _InfoLine(label: '开课学院', value: g.college),
                    _InfoLine(
                      label: '修读学期',
                      value: widget.controller.formatRawTerm(g.xnm, g.xqm),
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

  @override
  Widget build(BuildContext context) {
    final allGrades = widget.controller.grades;

    final filtered = allGrades.where((g) {
      if (_filterType == 'required' && !g.courseNature.contains('必修')) {
        return false;
      }
      if (_filterType == 'elective' && !g.courseNature.contains('选修')) {
        return false;
      }
      if (_filterType == 'failed' && g.isPassed) {
        return false;
      }
      return true;
    }).toList();

    final summary = GradeSummary.fromGrades(filtered);

    return ShuichiRefreshWrapper(
      onRefresh: () =>
          widget.controller.changeGradesTerm(widget.controller.gradesTerm),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          14,
          14,
          14,
          AppTheme.dockBottomClearance(context),
        ),
        children: [
          // Unified 172px GPA Summary Hero Banner with Liquid Glass bevel rim & glass pills
          Container(
            constraints:
                const BoxConstraints(minHeight: AppTheme.heroBannerHeight),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            decoration: BoxDecoration(
              color: AppTheme.bannerGrades,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.28),
                width: 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.bannerGrades.withValues(alpha: 0.26),
                  blurRadius: 18,
                  spreadRadius: -3,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Material(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: _pickTerm,
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4.5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.date_range_outlined,
                                size: 14,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                widget.controller
                                    .formatTerm(widget.controller.gradesTerm),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              const Icon(
                                Icons.arrow_drop_down,
                                size: 18,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${summary.totalCourses} 门',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        summary.weightedGpa.toStringAsFixed(2),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '平均绩点 GPA',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.82),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  height: 38,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '加权均分',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              summary.weightedAverage.toStringAsFixed(1),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 16,
                        color: Colors.white.withValues(alpha: 0.24),
                      ),
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '已获学分',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              summary.earnedCredits.toStringAsFixed(1),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Filter Chips (clean, without CET or course search)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterChip('all', '全部 (${allGrades.length})'),
                const SizedBox(width: 8),
                _buildFilterChip('required', '必修课'),
                const SizedBox(width: 8),
                _buildFilterChip('elective', '选修课'),
                const SizedBox(width: 8),
                _buildFilterChip('failed', '待补考/未过'),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Column(
                children: [
                  Icon(Icons.assignment_outlined,
                      size: 52, color: Colors.grey.shade400),
                  const SizedBox(height: 10),
                  const Text(
                    '暂无成绩记录',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            )
          else
            ...filtered.map((g) {
              final color = _scoreColor(g);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _showGradeDetail(g),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  g.courseName,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    if (g.courseNature.isNotEmpty)
                                      _TinyTag(text: g.courseNature),
                                    _TinyTag(
                                        text: '${g.credit.toStringAsFixed(1)} 学分'),
                                    _TinyTag(
                                        text: '绩点 ${g.gpa.toStringAsFixed(2)}'),
                                    if (g.examNature.isNotEmpty &&
                                        g.examNature != '正常考试')
                                      _TinyTag(
                                        text: g.examNature,
                                        highlight: true,
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            constraints: const BoxConstraints(minWidth: 56),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              g.scoreText,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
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
            }),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String value, String label) {
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12.5)),
      selected: _filterType == value,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _filterType = value),
    );
  }
}

class _TinyTag extends StatelessWidget {
  final String text;
  final bool highlight;

  const _TinyTag({
    required this.text,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = highlight ? Colors.orange.shade50 : const Color(0xFFF1F5F9);
    final fg = highlight ? Colors.orange.shade800 : Colors.black54;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _MetricPill extends StatelessWidget {
  final String label;
  final String value;

  const _MetricPill({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(label,
              style: const TextStyle(fontSize: 11, color: Colors.black54)),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  final String label;
  final String value;

  const _InfoLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(label,
                style: const TextStyle(fontSize: 13, color: Colors.black54)),
          ),
          Expanded(
            child: Text(
              value,
              style:
                  const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
