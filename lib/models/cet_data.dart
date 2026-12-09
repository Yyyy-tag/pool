import 'exam_item.dart';

enum CetLevel { cet4, cet6 }

extension CetLevelX on CetLevel {
  String get code => this == CetLevel.cet4 ? 'CET-4' : 'CET-6';
  String get zhName => this == CetLevel.cet4 ? '英语四级' : '英语六级';
  String get storageKey => this == CetLevel.cet4 ? 'cet4' : 'cet6';

  static CetLevel fromKey(String raw) {
    final s = raw.toLowerCase();
    if (s.contains('6') || s.contains('六')) return CetLevel.cet6;
    return CetLevel.cet4;
  }
}

/// One historical CET-4 or CET-6 score record scraped from `cjcx.neea.edu.cn`,
/// optionally linked to its downloaded official electronic report card (PDF + rendered image).
class CetScoreRecord {
  final String id;
  final CetLevel level;
  final String examSession; // e.g. '2025年12月'
  final int totalScore;
  final int listeningScore;
  final int readingScore;
  final int writingScore;
  final String ticketNumber;
  final String reportNumber;
  final String spokenGrade;
  final String school;
  final String reportImagePath; // Cached local preview image of 电子成绩报告单
  final String reportPdfPath; // Cached local official PDF of 电子成绩报告单

  const CetScoreRecord({
    required this.id,
    required this.level,
    required this.examSession,
    required this.totalScore,
    this.listeningScore = 0,
    this.readingScore = 0,
    this.writingScore = 0,
    this.ticketNumber = '',
    this.reportNumber = '',
    this.spokenGrade = '',
    this.school = '',
    this.reportImagePath = '',
    this.reportPdfPath = '',
  });

  bool get isPassed => totalScore >= 425;

  bool get hasSubScores =>
      listeningScore > 0 || readingScore > 0 || writingScore > 0;

  bool get hasReportImage => reportImagePath.trim().isNotEmpty;

  bool get hasReportPdf => reportPdfPath.trim().isNotEmpty;

  bool get hasReport => hasReportImage || hasReportPdf;

  bool get hasConcreteSession =>
      examSession.trim().isNotEmpty && examSession != 'CET成绩';

  /// Chronological sort key (YYYYMM) so newest sessions sort first.
  int get sessionSortKey {
    final m = RegExp(r'(20\d{2})\D*(\d{1,2})').firstMatch(examSession);
    if (m != null) {
      final y = int.tryParse(m.group(1)!) ?? 0;
      final mo = int.tryParse(m.group(2)!) ?? 0;
      return y * 100 + mo;
    }
    final yOnly = RegExp(r'(20\d{2})').firstMatch(examSession);
    if (yOnly != null) {
      return (int.tryParse(yOnly.group(1)!) ?? 0) * 100;
    }
    return 0;
  }

  CetScoreRecord copyWith({
    String? id,
    CetLevel? level,
    String? examSession,
    int? totalScore,
    int? listeningScore,
    int? readingScore,
    int? writingScore,
    String? ticketNumber,
    String? reportNumber,
    String? spokenGrade,
    String? school,
    String? reportImagePath,
    String? reportPdfPath,
  }) =>
      CetScoreRecord(
        id: id ?? this.id,
        level: level ?? this.level,
        examSession: examSession ?? this.examSession,
        totalScore: totalScore ?? this.totalScore,
        listeningScore: listeningScore ?? this.listeningScore,
        readingScore: readingScore ?? this.readingScore,
        writingScore: writingScore ?? this.writingScore,
        ticketNumber: ticketNumber ?? this.ticketNumber,
        reportNumber: reportNumber ?? this.reportNumber,
        spokenGrade: spokenGrade ?? this.spokenGrade,
        school: school ?? this.school,
        reportImagePath: reportImagePath ?? this.reportImagePath,
        reportPdfPath: reportPdfPath ?? this.reportPdfPath,
      );

  /// Field-level merge combining richer details from [other] without losing existing fields.
  CetScoreRecord mergeDetails(CetScoreRecord other) => CetScoreRecord(
        id: id.isNotEmpty ? id : other.id,
        level: level,
        examSession: other.hasConcreteSession
            ? other.examSession
            : (hasConcreteSession ? examSession : other.examSession),
        totalScore: totalScore > 0 ? totalScore : other.totalScore,
        listeningScore:
            other.listeningScore > 0 ? other.listeningScore : listeningScore,
        readingScore:
            other.readingScore > 0 ? other.readingScore : readingScore,
        writingScore:
            other.writingScore > 0 ? other.writingScore : writingScore,
        ticketNumber:
            other.ticketNumber.isNotEmpty ? other.ticketNumber : ticketNumber,
        reportNumber:
            other.reportNumber.isNotEmpty ? other.reportNumber : reportNumber,
        spokenGrade:
            other.spokenGrade.isNotEmpty ? other.spokenGrade : spokenGrade,
        school: other.school.isNotEmpty ? other.school : school,
        reportImagePath: other.reportImagePath.isNotEmpty
            ? other.reportImagePath
            : reportImagePath,
        reportPdfPath: other.reportPdfPath.isNotEmpty
            ? other.reportPdfPath
            : reportPdfPath,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'level': level.storageKey,
        'examSession': examSession,
        'totalScore': totalScore,
        'listeningScore': listeningScore,
        'readingScore': readingScore,
        'writingScore': writingScore,
        'ticketNumber': ticketNumber,
        'reportNumber': reportNumber,
        'spokenGrade': spokenGrade,
        'school': school,
        'reportImagePath': reportImagePath,
        'reportPdfPath': reportPdfPath,
      };

  factory CetScoreRecord.fromJson(Map<String, dynamic> json) => CetScoreRecord(
        id: (json['id'] ?? '').toString(),
        level: CetLevelX.fromKey((json['level'] ?? 'cet4').toString()),
        examSession: (json['examSession'] ?? '').toString(),
        totalScore: int.tryParse('${json['totalScore']}') ?? 0,
        listeningScore: int.tryParse('${json['listeningScore']}') ?? 0,
        readingScore: int.tryParse('${json['readingScore']}') ?? 0,
        writingScore: int.tryParse('${json['writingScore']}') ?? 0,
        ticketNumber: (json['ticketNumber'] ?? '').toString(),
        reportNumber: (json['reportNumber'] ?? '').toString(),
        spokenGrade: (json['spokenGrade'] ?? '').toString(),
        school: (json['school'] ?? '').toString(),
        reportImagePath: (json['reportImagePath'] ?? '').toString(),
        reportPdfPath: (json['reportPdfPath'] ?? '').toString(),
      );
}

/// One CET-4 or CET-6 exam arrangement scraped from `cet-bm.neea.edu.cn`.
class CetExamSchedule {
  final String id;
  final CetLevel level;
  final String title;
  final String examTimeText;
  final DateTime? startTime;
  final DateTime? endTime;
  final String campus;
  final String room;
  final String seatNumber;
  final String ticketNumber;
  final String examSession;
  final String status;

  const CetExamSchedule({
    required this.id,
    required this.level,
    required this.title,
    required this.examTimeText,
    this.startTime,
    this.endTime,
    this.campus = '',
    this.room = '',
    this.seatNumber = '',
    this.ticketNumber = '',
    this.examSession = '',
    this.status = '已报名',
  });

  bool isFinished(DateTime now) {
    final ref = endTime ?? startTime;
    if (ref == null) return false;
    return ref.isBefore(now);
  }

  int? daysRemaining(DateTime now) {
    if (startTime == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    final examDay = DateTime(startTime!.year, startTime!.month, startTime!.day);
    return examDay.difference(today).inDays;
  }

  ExamItem toExamItem() => ExamItem(
        courseId: level.code,
        courseName: title.isNotEmpty
            ? title
            : '全国大学${level.zhName}笔试 (${level.code})',
        examTimeText: examTimeText.isNotEmpty ? examTimeText : '待公布',
        startTime: startTime,
        endTime: endTime,
        campus: campus,
        room: room.isNotEmpty ? room : '考场待公布',
        seatNumber: seatNumber,
        examBatch: [
          level.code,
          if (examSession.isNotEmpty) examSession,
          if (status.isNotEmpty) status,
        ].join(' · '),
        examMethod: ticketNumber.isNotEmpty ? '准考证 $ticketNumber' : '全国统考',
        credits: '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'level': level.storageKey,
        'title': title,
        'examTimeText': examTimeText,
        'startTime': startTime?.toIso8601String(),
        'endTime': endTime?.toIso8601String(),
        'campus': campus,
        'room': room,
        'seatNumber': seatNumber,
        'ticketNumber': ticketNumber,
        'examSession': examSession,
        'status': status,
      };

  factory CetExamSchedule.fromJson(Map<String, dynamic> json) =>
      CetExamSchedule(
        id: (json['id'] ?? '').toString(),
        level: CetLevelX.fromKey((json['level'] ?? 'cet4').toString()),
        title: (json['title'] ?? '').toString(),
        examTimeText: (json['examTimeText'] ?? '').toString(),
        startTime: json['startTime'] != null
            ? DateTime.tryParse('${json['startTime']}')
            : null,
        endTime: json['endTime'] != null
            ? DateTime.tryParse('${json['endTime']}')
            : null,
        campus: (json['campus'] ?? '').toString(),
        room: (json['room'] ?? '').toString(),
        seatNumber: (json['seatNumber'] ?? '').toString(),
        ticketNumber: (json['ticketNumber'] ?? '').toString(),
        examSession: (json['examSession'] ?? '').toString(),
        status: (json['status'] ?? '已报名').toString(),
      );
}

/// Aggregated offline CET-4 & CET-6 dataset (best scores, history, report cards, and exams).
class CetData {
  final List<CetScoreRecord> scores;
  final List<CetExamSchedule> exams;
  final DateTime? syncedAt;

  const CetData({
    this.scores = const [],
    this.exams = const [],
    this.syncedAt,
  });

  bool get isEmpty => scores.isEmpty && exams.isEmpty;

  int get reportImageCount => scores.where((s) => s.hasReportImage).length;

  int get reportCount => scores.where((s) => s.hasReport).length;

  List<CetScoreRecord> get cet4Scores =>
      scores.where((s) => s.level == CetLevel.cet4).toList();

  List<CetScoreRecord> get cet6Scores =>
      scores.where((s) => s.level == CetLevel.cet6).toList();

  CetScoreRecord? get bestCet4 => _bestOf(cet4Scores);
  CetScoreRecord? get bestCet6 => _bestOf(cet6Scores);

  static CetScoreRecord? _bestOf(List<CetScoreRecord> list) {
    if (list.isEmpty) return null;
    CetScoreRecord best = list.first;
    for (final r in list.skip(1)) {
      if (r.totalScore > best.totalScore ||
          (r.totalScore == best.totalScore &&
              r.sessionSortKey > best.sessionSortKey)) {
        best = r;
      }
    }
    return best;
  }

  static bool _isSameScoreRecord(CetScoreRecord a, CetScoreRecord b) {
    if (a.reportNumber.trim().isNotEmpty &&
        b.reportNumber.trim().isNotEmpty &&
        a.reportNumber.trim() == b.reportNumber.trim()) {
      return true;
    }
    if (a.ticketNumber.trim().isNotEmpty &&
        b.ticketNumber.trim().isNotEmpty &&
        a.ticketNumber.trim() == b.ticketNumber.trim()) {
      return true;
    }
    if (a.level == b.level && a.totalScore == b.totalScore) {
      if (!a.hasConcreteSession || !b.hasConcreteSession) return true;
      if (a.sessionSortKey > 0 && a.sessionSortKey == b.sessionSortKey) {
        return true;
      }
      if (a.examSession.replaceAll(RegExp(r'\s+'), '') ==
          b.examSession.replaceAll(RegExp(r'\s+'), '')) {
        return true;
      }
    }
    return false;
  }

  /// Merges incoming scraped CET records with existing offline records via field-level union.
  CetData mergeWith({
    List<CetScoreRecord>? incomingScores,
    List<CetExamSchedule>? incomingExams,
    DateTime? syncedAt,
  }) {
    final mergedScores = List<CetScoreRecord>.from(scores);
    for (final inc in incomingScores ?? const <CetScoreRecord>[]) {
      final idx = mergedScores.indexWhere((e) => _isSameScoreRecord(e, inc));
      if (idx >= 0) {
        mergedScores[idx] = mergedScores[idx].mergeDetails(inc);
      } else {
        mergedScores.add(inc);
      }
    }
    mergedScores.sort((a, b) {
      final sc = b.sessionSortKey.compareTo(a.sessionSortKey);
      if (sc != 0) return sc;
      return b.totalScore.compareTo(a.totalScore);
    });

    final examMap = <String, CetExamSchedule>{};
    for (final e in exams) {
      examMap[_examDedupeKey(e)] = e;
    }
    for (final e in incomingExams ?? const <CetExamSchedule>[]) {
      examMap[_examDedupeKey(e)] = e;
    }
    final mergedExams = examMap.values.toList()
      ..sort((a, b) {
        final at = a.startTime;
        final bt = b.startTime;
        if (at == null && bt == null) return a.title.compareTo(b.title);
        if (at == null) return 1;
        if (bt == null) return -1;
        return at.compareTo(bt);
      });

    return CetData(
      scores: mergedScores,
      exams: mergedExams,
      syncedAt: syncedAt ?? DateTime.now(),
    );
  }

  /// Attaches a captured official report-card image (legacy convenience wrapper).
  CetData attachReportImage({
    required String imagePath,
    CetLevel? levelHint,
    int? totalScoreHint,
    String? sessionHint,
    String? reportNoHint,
  }) =>
      attachReportFiles(
        imagePath: imagePath,
        levelHint: levelHint,
        totalScoreHint: totalScoreHint,
        sessionHint: sessionHint,
        reportNoHint: reportNoHint,
      );

  /// Attaches downloaded official report-card files (preview image and/or PDF)
  /// to the best-matching score record with strict level & ID guards so a CET-6
  /// report can NEVER overwrite a CET-4 record (or vice versa).
  ({CetData data, CetScoreRecord? attachedTo}) attachReportFilesWithMatch({
    String? imagePath,
    String? pdfPath,
    CetLevel? levelHint,
    int? totalScoreHint,
    String? sessionHint,
    String? reportNoHint,
    String? ticketHint,
  }) {
    final cleanImg = (imagePath ?? '').trim();
    final cleanPdf = (pdfPath ?? '').trim();
    if (scores.isEmpty || (cleanImg.isEmpty && cleanPdf.isEmpty)) {
      return (data: this, attachedTo: null);
    }

    final cleanReportNo = (reportNoHint ?? '').trim();
    final cleanTicket = (ticketHint ?? '').trim();
    final cleanSession = (sessionHint ?? '').trim();

    final list = List<CetScoreRecord>.from(scores);
    int bestIdx = -1;
    int bestWeight = -1;

    for (int i = 0; i < list.length; i++) {
      final r = list[i];

      // Strict level guard: NEVER attach a report of one level onto a different level!
      if (levelHint != null && r.level != levelHint) continue;

      // Strict ID conflict guard: if the report explicitly carries a different reportNo/ticketNo
      // than a record that already has its own reportNo/ticketNo, skip that record.
      if (cleanReportNo.isNotEmpty &&
          r.reportNumber.trim().isNotEmpty &&
          r.reportNumber.trim() != cleanReportNo) {
        continue;
      }
      if (cleanTicket.isNotEmpty &&
          r.ticketNumber.trim().isNotEmpty &&
          r.ticketNumber.trim() != cleanTicket) {
        continue;
      }

      int w = 0;
      if (cleanReportNo.isNotEmpty && r.reportNumber.trim() == cleanReportNo) {
        w += 1000;
      }
      if (cleanTicket.isNotEmpty && r.ticketNumber.trim() == cleanTicket) {
        w += 1000;
      }
      if (totalScoreHint != null && r.totalScore == totalScoreHint) {
        w += 40;
      }
      if (cleanSession.isNotEmpty && r.examSession == cleanSession) {
        w += 35;
      }
      if (levelHint != null && r.level == levelHint) {
        w += 20;
      }

      if (w > bestWeight) {
        bestWeight = w;
        bestIdx = i;
      }
    }

    // Only allow single-record fallback when there is literally 1 record and NO contradicting hint!
    if (bestIdx < 0 || bestWeight < 20) {
      if (list.length == 1 &&
          (levelHint == null || list.first.level == levelHint) &&
          (cleanReportNo.isEmpty ||
              list.first.reportNumber.isEmpty ||
              list.first.reportNumber == cleanReportNo)) {
        bestIdx = 0;
      } else {
        return (data: this, attachedTo: null);
      }
    }

    final updated = list[bestIdx].copyWith(
      reportImagePath: cleanImg.isNotEmpty ? cleanImg : null,
      reportPdfPath: cleanPdf.isNotEmpty ? cleanPdf : null,
    );
    list[bestIdx] = updated;
    return (
      data: CetData(
        scores: list,
        exams: exams,
        syncedAt: DateTime.now(),
      ),
      attachedTo: updated,
    );
  }

  /// Attaches downloaded official report-card files (preview image and/or PDF)
  /// to the best-matching score record.
  CetData attachReportFiles({
    String? imagePath,
    String? pdfPath,
    CetLevel? levelHint,
    int? totalScoreHint,
    String? sessionHint,
    String? reportNoHint,
    String? ticketHint,
  }) =>
      attachReportFilesWithMatch(
        imagePath: imagePath,
        pdfPath: pdfPath,
        levelHint: levelHint,
        totalScoreHint: totalScoreHint,
        sessionHint: sessionHint,
        reportNoHint: reportNoHint,
        ticketHint: ticketHint,
      ).data;

  /// Clears invalid/corrupted report preview images (e.g. legacy wide website banners)
  /// without disturbing any valid scores or downloaded PDFs.
  CetData sanitizeReportImages(bool Function(String path) isValidImageFile) {
    bool changed = false;
    final cleaned = scores.map((r) {
      if (r.hasReportImage && !isValidImageFile(r.reportImagePath)) {
        changed = true;
        return r.copyWith(reportImagePath: '');
      }
      return r;
    }).toList();
    if (!changed) return this;
    return CetData(scores: cleaned, exams: exams, syncedAt: syncedAt);
  }

  CetData updateScoreRecord(CetScoreRecord updated) {
    final list = scores
        .map((r) => (r.id == updated.id || _isSameScoreRecord(r, updated))
            ? updated
            : r)
        .toList();
    return CetData(scores: list, exams: exams, syncedAt: DateTime.now());
  }

  static String _examDedupeKey(CetExamSchedule e) {
    if (e.ticketNumber.trim().isNotEmpty) {
      return 'zkz:${e.ticketNumber.trim()}';
    }
    final t = e.examTimeText.replaceAll(RegExp(r'\s+'), '');
    return '${e.level.storageKey}|$t|${e.examSession}';
  }

  Map<String, dynamic> toJson() => {
        'scores': scores.map((e) => e.toJson()).toList(),
        'exams': exams.map((e) => e.toJson()).toList(),
        'syncedAt': syncedAt?.toIso8601String(),
      };

  factory CetData.fromJson(Map<String, dynamic> json) => CetData(
        scores: (json['scores'] as List? ?? const [])
            .map((e) =>
                CetScoreRecord.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        exams: (json['exams'] as List? ?? const [])
            .map((e) =>
                CetExamSchedule.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        syncedAt: json['syncedAt'] != null
            ? DateTime.tryParse('${json['syncedAt']}')
            : null,
      );
}
