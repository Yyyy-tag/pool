import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../models/models.dart';
import '../../services/native_file_helper.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import '../widgets/shuichi_refresh_wrapper.dart';
import '../widgets/term_picker_sheet.dart';
import '../widgets/zoom_image_viewer.dart';
import 'cet_webview_screen.dart';

class GradesScreen extends StatefulWidget {
  final AppController controller;

  const GradesScreen({super.key, required this.controller});

  @override
  State<GradesScreen> createState() => _GradesScreenState();
}

class _GradesScreenState extends State<GradesScreen> {
  String _filterType = 'all'; // all, cet, required, elective, failed
  bool _cetHistoryExpanded = false;
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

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

  Future<void> _openCetPortal({
    CetPortalMode mode = CetPortalMode.history,
    CetScoreRecord? targetRecord,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CetWebViewScreen(
          controller: widget.controller,
          initialMode: mode,
          targetRecord: targetRecord,
        ),
      ),
    );
  }

  Color _scoreColor(GradeItem g) {
    if (!g.isPassed) return const Color(0xFFD32F2F);
    final s = g.effectiveNumericScore;
    if (s >= 90) return const Color(0xFF2E7D32);
    if (s >= 80) return const Color(0xFF1565C0);
    if (s >= 70) return const Color(0xFF00897B);
    return const Color(0xFFEF6C00);
  }

  Color _cetLevelColor(CetLevel level) =>
      level == CetLevel.cet4 ? const Color(0xFF1565C0) : const Color(0xFF5E35B1);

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

  Future<void> _editCetRecord(CetScoreRecord r) async {
    final sessionCtrl = TextEditingController(
      text: r.hasConcreteSession ? r.examSession : '',
    );
    final lCtrl = TextEditingController(
      text: r.listeningScore > 0 ? '${r.listeningScore}' : '',
    );
    final rCtrl = TextEditingController(
      text: r.readingScore > 0 ? '${r.readingScore}' : '',
    );
    final wCtrl = TextEditingController(
      text: r.writingScore > 0 ? '${r.writingScore}' : '',
    );

    final ok = await showLiquidDialog<bool>(
      context: context,
      builder: (context) => LiquidDialogContainer(
        title: const Text('编辑成绩信息'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: sessionCtrl,
              decoration: const InputDecoration(
                labelText: '考试时间',
                hintText: '2025年12月',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: lCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '听力'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: rCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '阅读'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: wCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '写作和翻译'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );

    if (ok == true) {
      final session = sessionCtrl.text.trim();
      final l = int.tryParse(lCtrl.text.trim()) ?? r.listeningScore;
      final rd = int.tryParse(rCtrl.text.trim()) ?? r.readingScore;
      final w = int.tryParse(wCtrl.text.trim()) ?? r.writingScore;
      await widget.controller.updateCetScoreRecord(
        r.copyWith(
          examSession: session.isNotEmpty ? session : r.examSession,
          listeningScore: l,
          readingScore: rd,
          writingScore: w,
        ),
      );
    }
    sessionCtrl.dispose();
    lCtrl.dispose();
    rCtrl.dispose();
    wCtrl.dispose();
  }

  Future<void> _exportCetReport(CetScoreRecord r) async {
    final hasPdf = r.hasReportPdf && File(r.reportPdfPath).existsSync();
    final hasImg = r.hasReportImage && File(r.reportImagePath).existsSync();
    final path = hasPdf ? r.reportPdfPath : (hasImg ? r.reportImagePath : '');
    if (path.isEmpty) return;

    final ext = hasPdf ? 'pdf' : (path.endsWith('.png') ? 'png' : 'jpg');
    final mime = hasPdf
        ? 'application/pdf'
        : (ext == 'png' ? 'image/png' : 'image/jpeg');
    final sessionPart = r.hasConcreteSession ? '_${r.examSession}' : '';
    final name = '${r.level.code}${sessionPart}_${r.totalScore}.$ext';

    final ok = await NativeFileHelper.saveToDownloads(
      filePath: path,
      displayName: name,
      mimeType: mime,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok ? '已保存到 Downloads/水池/$name' : '保存失败'),
      ),
    );
  }

  void _showCetScoreDetail(CetScoreRecord initial, {required bool isBest}) {
    showLiquidBottomSheet<void>(
      context: context,
      builder: (context) => AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final r = widget.controller.cetData.scores.firstWhere(
            (e) => e.id == initial.id,
            orElse: () => initial,
          );
          final accent =
              r.isPassed ? const Color(0xFF15803D) : const Color(0xFFEF6C00);
          final levelColor = _cetLevelColor(r.level);
          final imgFile =
              r.hasReportImage ? File(r.reportImagePath) : null;
          final hasImg = imgFile != null && imgFile.existsSync();
          final pdfFile = r.hasReportPdf ? File(r.reportPdfPath) : null;
          final hasPdf = pdfFile != null && pdfFile.existsSync();

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.86,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Header: Level + Session + Score Badge
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: levelColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(7),
                                    ),
                                    child: Text(
                                      r.level.code,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: levelColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    r.level.zhName,
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (isBest) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFF7ED),
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: const Text(
                                        '最高',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFFEA580C),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.calendar_today_outlined,
                                    size: 13.5,
                                    color: Colors.black45,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    r.hasConcreteSession
                                        ? r.examSession
                                        : '时间待同步',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.black54,
                                    ),
                                  ),
                                  if (r.spokenGrade.isNotEmpty) ...[
                                    const SizedBox(width: 10),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '口试 ${r.spokenGrade}',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.black54,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${r.totalScore}',
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                  height: 1.05,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                r.isPassed ? '已过' : '未过',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // 2. Equal-Width 3-Column Sub-Score Breakdown
                    Row(
                      children: [
                        const Text(
                          '分项成绩',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _editCetRecord(r),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.edit_outlined,
                                    size: 14, color: Colors.black45),
                                SizedBox(width: 3),
                                Text(
                                  '编辑',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.black54,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _CetSubScoreCard(
                            label: '听力',
                            score: r.listeningScore,
                            maxScore: 249,
                            color: const Color(0xFF1565C0),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _CetSubScoreCard(
                            label: '阅读',
                            score: r.readingScore,
                            maxScore: 249,
                            color: const Color(0xFF00796B),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _CetSubScoreCard(
                            label: '写作翻译',
                            score: r.writingScore,
                            maxScore: 212,
                            color: const Color(0xFF5E35B1),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // 3. Official Electronic Score Report Section (电子成绩报告单)
                    Row(
                      children: [
                        const Text(
                          '电子成绩报告单',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        if (hasImg || hasPdf)
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: () {
                              Navigator.pop(context);
                              _openCetPortal(
                                mode: CetPortalMode.history,
                                targetRecord: r,
                              );
                            },
                            child: const Text('重下',
                                style: TextStyle(fontSize: 12)),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    if (hasImg) ...[
                      GestureDetector(
                        onTap: () => ZoomImageViewer.open(
                          context,
                          title:
                              '${r.level.code} ${r.hasConcreteSession ? r.examSession : "成绩报告单"}',
                          filePath: r.reportImagePath,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              border: Border.all(
                                color: Colors.black.withValues(alpha: 0.08),
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Stack(
                              children: [
                                Image.file(
                                  imgFile,
                                  width: double.infinity,
                                  fit: BoxFit.fitWidth,
                                ),
                                Positioned(
                                  right: 10,
                                  bottom: 10,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.black.withValues(alpha: 0.56),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.zoom_in_rounded,
                                          size: 14,
                                          color: Colors.white,
                                        ),
                                        SizedBox(width: 4),
                                        Text(
                                          '全屏缩放',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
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
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          if (hasPdf) ...[
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => NativeFileHelper.openLocalFile(
                                  filePath: r.reportPdfPath,
                                  mimeType: 'application/pdf',
                                ),
                                icon: const Icon(
                                    Icons.picture_as_pdf_outlined,
                                    size: 16),
                                label: const Text('打开原版 PDF',
                                    style: TextStyle(fontSize: 12.5)),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => _exportCetReport(r),
                              icon: const Icon(Icons.download_rounded, size: 16),
                              label: Text(
                                hasPdf ? '导出 PDF' : '保存报告单',
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else if (hasPdf) ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF6F8FC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.black.withValues(alpha: 0.06),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.picture_as_pdf_rounded,
                              size: 28,
                              color: Color(0xFFD32F2F),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Text(
                                '已下载电子成绩报告单 (PDF)',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            FilledButton.tonal(
                              onPressed: () => NativeFileHelper.openLocalFile(
                                filePath: r.reportPdfPath,
                                mimeType: 'application/pdf',
                              ),
                              child: const Text('查看'),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF6F8FC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Colors.black.withValues(alpha: 0.06),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.description_outlined,
                              size: 24,
                              color: Colors.grey.shade500,
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Text(
                                '未下载报告单',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black54,
                                ),
                              ),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: () {
                                Navigator.pop(context);
                                _openCetPortal(
                                  mode: CetPortalMode.history,
                                  targetRecord: r,
                                );
                              },
                              icon: const Icon(Icons.download_rounded, size: 16),
                              label: const Text('下载'),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // 4. Structured Metadata Card
                    if (r.hasConcreteSession ||
                        r.ticketNumber.isNotEmpty ||
                        r.reportNumber.isNotEmpty ||
                        r.school.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          children: [
                            if (r.hasConcreteSession)
                              _InfoLine(label: '考试时间', value: r.examSession),
                            _InfoLine(label: '准考证号', value: r.ticketNumber),
                            _InfoLine(label: '报告单号', value: r.reportNumber),
                            _InfoLine(label: '学校', value: r.school),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allGrades = widget.controller.grades;
    final cet = widget.controller.cetData;
    final kw = _searchCtrl.text.trim().toLowerCase();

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
      if (kw.isNotEmpty &&
          !g.courseName.toLowerCase().contains(kw) &&
          !g.teacher.toLowerCase().contains(kw)) {
        return false;
      }
      return true;
    }).toList();

    final filteredCet = cet.scores.where((r) {
      if (kw.isEmpty) return true;
      return r.level.code.toLowerCase().contains(kw) ||
          r.level.zhName.toLowerCase().contains(kw) ||
          r.examSession.toLowerCase().contains(kw) ||
          '${r.totalScore}'.contains(kw);
    }).toList();

    final summary = GradeSummary.fromGrades(
      _filterType == 'cet' ? allGrades : filtered,
    );

    return ShuichiRefreshWrapper(
      onRefresh: () =>
          widget.controller.changeGradesTerm(widget.controller.gradesTerm),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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

          // CET-4 / CET-6 Summary Card (hidden when already in dedicated CET filter tab to avoid duplication)
          if (_filterType != 'cet') ...[
            _buildCetSummaryCard(context, cet),
            const SizedBox(height: 12),
          ],

          // Search & Filter Chips
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: _filterType == 'cet' ? '搜索四六级' : '搜索课程',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterChip('all', '全部 (${allGrades.length})'),
                const SizedBox(width: 8),
                _buildFilterChip(
                  'cet',
                  cet.scores.isNotEmpty
                      ? '四六级 (${cet.scores.length})'
                      : '四六级',
                ),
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

          if (_filterType == 'cet')
            ..._buildCetFullList(context, cet, filteredCet)
          else if (filtered.isEmpty)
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

  Widget _buildCetSummaryCard(BuildContext context, CetData cet) {
    final best4 = cet.bestCet4;
    final best6 = cet.bestCet6;
    final primary = Theme.of(context).colorScheme.primary;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 4,
                  height: 15,
                  decoration: BoxDecoration(
                    color: primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 7),
                const Text(
                  '英语四六级',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _openCetPortal(mode: CetPortalMode.history),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4.5,
                    ),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.download_rounded, size: 13.5, color: primary),
                        const SizedBox(width: 4),
                        Text(
                          '导入',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _CetBestTile(
                    label: 'CET-4',
                    accentColor: const Color(0xFF1565C0),
                    record: best4,
                    onTap: best4 != null
                        ? () => _showCetScoreDetail(best4, isBest: true)
                        : () => _openCetPortal(mode: CetPortalMode.history),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _CetBestTile(
                    label: 'CET-6',
                    accentColor: const Color(0xFF5E35B1),
                    record: best6,
                    onTap: best6 != null
                        ? () => _showCetScoreDetail(best6, isBest: true)
                        : () => _openCetPortal(mode: CetPortalMode.history),
                  ),
                ),
              ],
            ),
            if (cet.scores.isNotEmpty) ...[
              const SizedBox(height: 8),
              Divider(height: 1, color: Colors.black.withValues(alpha: 0.06)),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () =>
                    setState(() => _cetHistoryExpanded = !_cetHistoryExpanded),
                child: Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _cetHistoryExpanded
                            ? '收起历史记录'
                            : '全部记录 (${cet.scores.length})',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(width: 2),
                      AnimatedRotation(
                        turns: _cetHistoryExpanded ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        child: const Icon(
                          Icons.expand_more_rounded,
                          size: 16,
                          color: Colors.black45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ClipRect(
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _cetHistoryExpanded
                      ? Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Column(
                            children: cet.scores.map((r) {
                              final isBest =
                                  (r.level == CetLevel.cet4 &&
                                      best4?.id == r.id) ||
                                  (r.level == CetLevel.cet6 &&
                                      best6?.id == r.id);
                              return _CetHistoryRow(
                                record: r,
                                isBest: isBest,
                                levelColor: _cetLevelColor(r.level),
                                onTap: () =>
                                    _showCetScoreDetail(r, isBest: isBest),
                              );
                            }).toList(),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildCetFullList(
    BuildContext context,
    CetData cet,
    List<CetScoreRecord> records,
  ) {
    final primary = Theme.of(context).colorScheme.primary;
    if (records.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 42),
          child: Column(
            children: [
              Icon(Icons.translate_rounded,
                  size: 48, color: Colors.grey.shade400),
              const SizedBox(height: 10),
              const Text(
                '暂无四六级成绩',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _openCetPortal(mode: CetPortalMode.history),
                icon: const Icon(Icons.download_rounded, size: 17),
                label: const Text('导入成绩'),
              ),
            ],
          ),
        ),
      ];
    }

    final best4 = cet.bestCet4;
    final best6 = cet.bestCet6;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            Text(
              '共 ${records.length} 条记录',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.black54,
              ),
            ),
            const Spacer(),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _openCetPortal(mode: CetPortalMode.history),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.download_rounded, size: 14, color: primary),
                    const SizedBox(width: 4),
                    Text(
                      '导入成绩',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      ...records.map((r) {
        final isBest = (r.level == CetLevel.cet4 && best4?.id == r.id) ||
            (r.level == CetLevel.cet6 && best6?.id == r.id);
        final scoreColor =
            r.isPassed ? const Color(0xFF15803D) : const Color(0xFFEF6C00);
        final levelColor = _cetLevelColor(r.level);

        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _showCetScoreDetail(r, isBest: isBest),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: levelColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      r.level.code,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: levelColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    r.level.zhName,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (isBest) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFF7ED),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        '最高',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFFEA580C),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (r.hasConcreteSession)
                                    _TinyTag(text: r.examSession),
                                  if (r.spokenGrade.isNotEmpty)
                                    _TinyTag(text: '口试 ${r.spokenGrade}'),
                                  if (r.hasReport)
                                    const _TinyTag(
                                      text: '已存报告单',
                                      success: true,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          constraints: const BoxConstraints(minWidth: 64),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: scoreColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              Text(
                                '${r.totalScore}',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  color: scoreColor,
                                  height: 1.05,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ],
                                ),
                              ),
                              Text(
                                r.isPassed ? '已过' : '未过',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: scoreColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (r.hasSubScores) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _CetSubScoreCard(
                              label: '听力',
                              score: r.listeningScore,
                              maxScore: 249,
                              color: const Color(0xFF1565C0),
                              compact: true,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: _CetSubScoreCard(
                              label: '阅读',
                              score: r.readingScore,
                              maxScore: 249,
                              color: const Color(0xFF00796B),
                              compact: true,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: _CetSubScoreCard(
                              label: '写作翻译',
                              score: r.writingScore,
                              maxScore: 212,
                              color: const Color(0xFF5E35B1),
                              compact: true,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    ];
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

class _CetSubScoreCard extends StatelessWidget {
  final String label;
  final int score;
  final int maxScore;
  final Color color;
  final bool compact;

  const _CetSubScoreCard({
    required this.label,
    required this.score,
    required this.maxScore,
    required this.color,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = score > 0 ? (score / maxScore).clamp(0.0, 1.0) : 0.0;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 9,
        vertical: compact ? 7 : 10,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: const Color(0xFF0F172A).withValues(alpha: 0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 11 : 11,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 2),
                Text(
                  '/$maxScore',
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: 9.5,
                    color: Colors.black38,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: compact ? 3 : 5),
          Text(
            score > 0 ? '$score' : '--',
            style: TextStyle(
              fontSize: compact ? 15.5 : 18,
              fontWeight: FontWeight.w800,
              color: score > 0 ? Colors.black87 : Colors.black38,
              height: 1.05,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 3.5,
              backgroundColor: Colors.black.withValues(alpha: 0.06),
              valueColor: AlwaysStoppedAnimation<Color>(
                score > 0 ? color : Colors.transparent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CetBestTile extends StatelessWidget {
  final String label;
  final Color accentColor;
  final CetScoreRecord? record;
  final VoidCallback onTap;

  const _CetBestTile({
    required this.label,
    required this.accentColor,
    required this.record,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scoreColor = record == null
        ? Colors.black38
        : (record!.isPassed
            ? const Color(0xFF15803D)
            : const Color(0xFFEF6C00));

    return Material(
      color: const Color(0xFFF6F8FC),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: accentColor.withValues(alpha: record != null ? 0.14 : 0.06),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: accentColor,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (record != null)
                    Text(
                      record!.isPassed ? '已过' : '未过',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: scoreColor,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 7),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    record != null ? '${record!.totalScore}' : '--',
                    style: TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w800,
                      color: scoreColor,
                      height: 1.05,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      record == null
                          ? '去导入'
                          : (record!.hasConcreteSession
                              ? record!.examSession
                              : ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.black45,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              if (record != null && record!.hasSubScores)
                Text(
                  '听${record!.listeningScore} · 读${record!.readingScore} · 写${record!.writingScore}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.black45,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                )
              else if (record != null && record!.hasReport)
                const Row(
                  children: [
                    Icon(
                      Icons.description_outlined,
                      size: 12,
                      color: Color(0xFF15803D),
                    ),
                    SizedBox(width: 3),
                    Text(
                      '含报告单',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ],
                )
              else
                Text(
                  record != null ? '查看详情' : '点击导入',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: Colors.black38,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CetHistoryRow extends StatelessWidget {
  final CetScoreRecord record;
  final bool isBest;
  final Color levelColor;
  final VoidCallback onTap;

  const _CetHistoryRow({
    required this.record,
    required this.isBest,
    required this.levelColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scoreColor =
        record.isPassed ? const Color(0xFF15803D) : const Color(0xFFEF6C00);
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 3),
              decoration: BoxDecoration(
                color: levelColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                record.level.code,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: levelColor,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          record.hasConcreteSession
                              ? record.examSession
                              : record.level.zhName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (isBest) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF7ED),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            '最高',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFEA580C),
                            ),
                          ),
                        ),
                      ],
                      if (record.hasReport) ...[
                        const SizedBox(width: 5),
                        const Icon(
                          Icons.description_outlined,
                          size: 13.5,
                          color: Color(0xFF15803D),
                        ),
                      ],
                    ],
                  ),
                  if (record.hasSubScores) ...[
                    const SizedBox(height: 2),
                    Text(
                      '听力 ${record.listeningScore} · 阅读 ${record.readingScore} · 写译 ${record.writingScore}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black45,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${record.totalScore}',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: scoreColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: Colors.black26,
            ),
          ],
        ),
      ),
    );
  }
}

class _TinyTag extends StatelessWidget {
  final String text;
  final bool highlight;
  final bool success;

  const _TinyTag({
    required this.text,
    this.highlight = false,
    this.success = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = success
        ? const Color(0xFFECFDF5)
        : (highlight ? Colors.orange.shade50 : const Color(0xFFF1F5F9));
    final fg = success
        ? const Color(0xFF15803D)
        : (highlight ? Colors.orange.shade800 : Colors.black54);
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
