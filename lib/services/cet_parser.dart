import 'dart:convert';
import 'dart:io';

import '../models/cet_data.dart';
import 'school_calendar_service.dart';

class CapturedCetImagePayload {
  final String dataUrl;
  final CetLevel? levelHint;
  final int? totalScoreHint;
  final String sessionHint;
  final String reportNoHint;

  const CapturedCetImagePayload({
    required this.dataUrl,
    this.levelHint,
    this.totalScoreHint,
    this.sessionHint = '',
    this.reportNoHint = '',
  });
}

class CapturedCetPdfPayload {
  /// Either a `data:application/pdf;base64,...` data URL OR a remote `https://...` download URL.
  final String source;
  final bool isDataUrl;
  final CetLevel? levelHint;
  final int? totalScoreHint;
  final String sessionHint;
  final String reportNoHint;

  const CapturedCetPdfPayload({
    required this.source,
    required this.isDataUrl,
    this.levelHint,
    this.totalScoreHint,
    this.sessionHint = '',
    this.reportNoHint = '',
  });
}

class CetContextHint {
  final CetLevel? level;
  final int? score;
  final String session;
  final String reportNo;
  final String ticketNo;

  const CetContextHint({
    this.level,
    this.score,
    this.session = '',
    this.reportNo = '',
    this.ticketNo = '',
  });

  bool get isEmpty =>
      level == null &&
      score == null &&
      session.isEmpty &&
      reportNo.isEmpty &&
      ticketNo.isEmpty;
}

class CetParseResult {
  final List<CetScoreRecord> scores;
  final List<CetExamSchedule> exams;
  final List<CapturedCetImagePayload> images;
  final List<CapturedCetPdfPayload> pdfs;

  const CetParseResult({
    this.scores = const [],
    this.exams = const [],
    this.images = const [],
    this.pdfs = const [],
  });

  bool get isEmpty =>
      scores.isEmpty && exams.isEmpty && images.isEmpty && pdfs.isEmpty;
}

/// High-precision, unit-testable parser for official NEEA CET portals:
/// - `cjcx.neea.edu.cn` / `cacheapi.neea.edu.cn` (当次与历史四六级总分、考试时间、听/读/写译分项与电子成绩报告单)
/// - `cet-bm.neea.edu.cn` (四六级报名与准考证考试安排)
class CetParser {
  static final _boilerplateLinePattern = RegExp(
    r'(满分\s*710|710\s*分制|及格线|合格线|425\s*分(?:及以上|以上)|样例|示例|注意事项|查询须知|版权所有|客服电话)',
  );

  /// Parses a captured XHR/fetch JSON or JSONP payload recursively.
  static CetParseResult parseJsonPayload(
    dynamic raw, {
    String? sourceUrl,
    CetContextHint? hint,
  }) {
    dynamic decoded = raw;
    if (raw is String) {
      var trimmed = raw.trim();
      if (trimmed.isEmpty) return const CetParseResult();
      // Unwrap JSONP callbacks such as `result({...})` or `jQuery123({...})`
      final jsonp =
          RegExp(r'^[A-Za-z0-9_.$]+\(([\s\S]*)\);?$').firstMatch(trimmed);
      if (jsonp != null) {
        trimmed = jsonp.group(1)!.trim();
      }
      if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) {
        return const CetParseResult();
      }
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        return const CetParseResult();
      }
    }

    final scores = <CetScoreRecord>[];
    final exams = <CetExamSchedule>[];
    final images = <CapturedCetImagePayload>[];
    final pdfs = <CapturedCetPdfPayload>[];
    final urlHint = (sourceUrl ?? '').trim();

    void visit(dynamic node, {String inheritedContext = ''}) {
      if (node is List) {
        for (final item in node) {
          visit(item, inheritedContext: inheritedContext);
        }
        return;
      }
      if (node is! Map) return;
      final map = Map<String, dynamic>.from(node);

      final score = _tryParseScoreMap(
        map,
        urlHint: urlHint,
        context: inheritedContext,
        hint: hint,
      );
      if (score != null) {
        scores.add(score);
      }

      final exam = _tryParseExamMap(map, urlHint: urlHint.toLowerCase());
      if (exam != null) {
        exams.add(exam);
      }

      final img = _tryExtractImageFromMap(
        map,
        scoreHint: score,
        context: inheritedContext,
      );
      if (img != null) {
        images.add(img);
      }

      final pdf = _tryExtractPdfFromMap(
        map,
        scoreHint: score,
        context: inheritedContext,
        sourceUrl: urlHint,
      );
      if (pdf != null) {
        pdfs.add(pdf);
      }

      final ctxParts = <String>[];
      for (final k in const [
        'TAB_TYPE',
        'tabType',
        'tab_type',
        'TAB_NAME',
        'tabName',
        'bkjb',
        'BKJB',
        'kmmc',
        'KMMC',
        'ksmc',
        'KSMC',
        'ksxm',
        'KSXM',
        'subject',
        'subjectName',
        'examName',
        'examType',
        'examTime',
        'EXAM_TIME',
        'kssj',
        'KSSJ',
        'ksrq',
        'KSRQ',
        'ksny',
        'KSNY',
      ]) {
        final v = map[k];
        if (v != null && '$v'.trim().isNotEmpty && v is! Map && v is! List) {
          ctxParts.add('$v'.trim());
        }
      }
      final nextCtx = ctxParts.isNotEmpty
          ? '${ctxParts.join(' ')} $inheritedContext'.trim()
          : inheritedContext;

      for (final entry in map.entries) {
        final val = entry.value;
        if (val is Map || val is List) {
          // If we already parsed nested `score` map on this parent, don't double-parse it as separate record
          if (score != null &&
              entry.key.toLowerCase() == 'score' &&
              val is Map) {
            continue;
          }
          visit(val, inheritedContext: nextCtx);
        }
      }
    }

    visit(decoded);
    final merged = const CetData().mergeWith(
      incomingScores: scores,
      incomingExams: exams,
    );
    return CetParseResult(
      scores: merged.scores,
      exams: merged.exams,
      images: images,
      pdfs: pdfs,
    );
  }

  /// Parses structured DOM snapshot from top document + accessible iframes:
  /// - [tableRows]: all `<tr>` cell arrays (legacy flat list OR grouped via [tables])
  /// - [tables]: optional per-`<table>` row arrays so header-mapped & KV detail tables stay isolated
  /// - [cardBlocks]: self-contained mobile list cards (`div`/`li`/`dl`)
  /// - [pageText]: cleaned visible text + PDF.js `.textLayer` text
  /// - [hint]: optional click context from the row the user tapped before opening details
  static CetParseResult parseDomSnapshot({
    required String pageText,
    required List<List<String>> tableRows,
    List<List<List<String>>> tables = const [],
    List<String> cardBlocks = const [],
    String? url,
    CetContextHint? hint,
  }) {
    final scores = <CetScoreRecord>[];
    final exams = <CetExamSchedule>[];
    final lowerUrl = (url ?? '').toLowerCase();

    final effectiveTables = <List<List<String>>>[
      ...tables,
      if (tables.isEmpty && tableRows.isNotEmpty) tableRows,
    ];

    // 1. Structured tables (header-mapped multi-column lists, 2-row horizontal sub-score tables,
    //    key-value vertical detail tables, and per-row scoped fallback)
    for (final tbl in effectiveTables) {
      final cleanRows = tbl
          .map((r) => r
              .map((c) => c.replaceAll(RegExp(r'\s+'), ' ').trim())
              .where((c) => c.isNotEmpty)
              .toList())
          .where((r) => r.length >= 2)
          .toList();
      if (cleanRows.isEmpty) continue;

      // 1a. Header-mapped horizontal tables (handles 历史成绩列表 & 横向分项表!)
      scores.addAll(_parseHeaderMappedTable(cleanRows, hint: hint));

      // 1b. Vertical Key-Value detail table (e.g. `<tr><td>听力</td><td>188</td></tr>`)
      final kvScore = _parseKeyValueTable(cleanRows, pageText: pageText, hint: hint);
      if (kvScore != null) {
        scores.add(kvScore);
      }

      // 1c. Per-row fallback for self-contained rows
      for (final cleaned in cleanRows) {
        final joined = cleaned.join(' | ');
        if (_isBoilerplate(joined)) continue;

        final level = detectLevelStrict(joined);
        if (level == null) continue;

        final rowScore = _tryParseScoreFromBlock(joined, level: level);
        if (rowScore != null) {
          scores.add(rowScore);
          continue;
        }

        final rowExam = _tryParseExamFromBlock(joined, level: level);
        if (rowExam != null) {
          exams.add(rowExam);
        }
      }
    }

    // 2. Self-contained mobile card blocks (`<li>`, `.card`, `.item`, etc.)
    for (final rawBlock in cardBlocks) {
      final block = rawBlock.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (block.length < 8 || block.length > 900) continue;
      if (_isBoilerplate(block)) continue;

      final level = detectLevelStrict(block);
      if (level == null) continue;

      final cardScore = _tryParseScoreFromBlock(block, level: level);
      if (cardScore != null) {
        scores.add(cardScore);
        continue;
      }
      final cardExam = _tryParseExamFromBlock(block, level: level);
      if (cardExam != null) {
        exams.add(cardExam);
      }
    }

    // 3. Line-window segmented text scan (handles detail pages, PDF.js textLayer,
    //    and non-table history lists without slicing off exam session or sub-scores!)
    final cleanedLines = pageText
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((l) => l.isNotEmpty && !_isBoilerplate(l))
        .toList();

    scores.addAll(_parseScoresFromLines(cleanedLines, hint: hint));

    if (lowerUrl.contains('cet-bm') ||
        cleanedLines.any((l) =>
            l.contains('准考证') ||
            l.contains('笔试时间') ||
            l.contains('考场') ||
            l.contains('座位号'))) {
      exams.addAll(_parseExamsFromLines(cleanedLines));
    }

    final merged = const CetData().mergeWith(
      incomingScores: scores,
      incomingExams: exams,
    );
    return CetParseResult(scores: merged.scores, exams: merged.exams);
  }

  /// Validates that captured image bytes genuinely look like a vertical/A4 official
  /// CET 电子成绩报告单 document, strictly rejecting horizontal site banners
  /// (such as the wide `中国教育考试网` top header), logos, icons, and QR codes.
  static bool isValidReportImageBytes(List<int> bytes) {
    if (bytes.length < 8000) return false;
    final isJpg = bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
    final isPng = bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47;
    final isWebp = bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50;
    if (!isJpg && !isPng && !isWebp) return false;

    final dims = SchoolCalendarService.decodeImageDimensions(bytes);
    if (dims != null) {
      if (dims.width < 420 || dims.height < 480) return false;
      final hwRatio = dims.height / dims.width;
      // Official A4 portrait report card is ~1.414; allow 0.95..1.95, reject wide banners (w > h)!
      if (hwRatio < 0.95 || hwRatio > 1.95) return false;
    }
    return true;
  }

  /// Non-blocking file header validator used during startup hydration so large
  /// report images are NEVER read synchronously on the UI thread.
  static Future<bool> isValidReportImageFileAsync(String path) async {
    try {
      final f = File(path);
      if (!await f.exists()) return false;
      final len = await f.length();
      if (len < 8000) return false;
      final header = <int>[];
      await for (final chunk in f.openRead(0, len < 16384 ? len : 16384)) {
        header.addAll(chunk);
        if (header.length >= 16384) break;
      }
      if (header.length < 12) return false;
      final isJpg = header[0] == 0xFF && header[1] == 0xD8 && header[2] == 0xFF;
      final isPng = header[0] == 0x89 &&
          header[1] == 0x50 &&
          header[2] == 0x4E &&
          header[3] == 0x47;
      final isWebp = header[0] == 0x52 &&
          header[1] == 0x49 &&
          header[2] == 0x46 &&
          header[3] == 0x46 &&
          header[8] == 0x57 &&
          header[9] == 0x45 &&
          header[10] == 0x42 &&
          header[11] == 0x50;
      if (!isJpg && !isPng && !isWebp) return false;

      final dims = SchoolCalendarService.decodeImageDimensions(header);
      if (dims != null) {
        if (dims.width < 420 || dims.height < 480) return false;
        final hwRatio = dims.height / dims.width;
        if (hwRatio < 0.95 || hwRatio > 1.95) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Extracts identity hints (level, session, 15-digit reportNo/ticketNo) directly
  /// from a downloaded PDF's bytes (including FlateDecode streams), URL, or filename
  /// so a CET-6 PDF is NEVER mistakenly bound to a CET-4 record.
  static CetContextHint extractHintsFromPdfOrUrl({
    List<int>? pdfBytes,
    String? url,
    String? filename,
  }) {
    final corpus = StringBuffer();
    if (url != null && url.isNotEmpty) {
      corpus.writeln(Uri.decodeFull(url));
    }
    if (filename != null && filename.isNotEmpty) {
      corpus.writeln(filename);
    }

    if (pdfBytes != null && pdfBytes.length > 100) {
      final rawLatin = latin1.decode(pdfBytes, allowInvalid: true);
      corpus.writeln(rawLatin);

      // Best-effort inflate PDF FlateDecode streams to expose embedded reportNo / zkzh / CET4 / CET6
      int pos = 0;
      int decodedStreams = 0;
      while (decodedStreams < 12) {
        final sIdx = rawLatin.indexOf('stream', pos);
        if (sIdx < 0) break;
        var dataStart = sIdx + 6;
        if (dataStart < pdfBytes.length && pdfBytes[dataStart] == 0x0D) {
          dataStart++;
        }
        if (dataStart < pdfBytes.length && pdfBytes[dataStart] == 0x0A) {
          dataStart++;
        }
        final eIdx = rawLatin.indexOf('endstream', dataStart);
        if (eIdx < 0) break;
        pos = eIdx + 9;
        final len = eIdx - dataStart;
        if (len > 16 && len < 250000) {
          try {
            final inflated = zlib.decode(pdfBytes.sublist(dataStart, eIdx));
            corpus.writeln(utf8.decode(inflated, allowMalformed: true));
            decodedStreams++;
          } catch (_) {}
        }
      }
    }

    final text = corpus.toString();
    String reportNo = _extractReportNo(text);
    String ticketNo = _extractTicket(text);
    CetLevel? level = detectLevelStrict(text);

    // Scan standalone 15-digit CET report numbers (`YY[12][12]...`) or ticket numbers (`XXXXXXYY[12][12]...`)
    for (final m in RegExp(r'(?<!\d)(\d{15})(?!\d)').allMatches(text)) {
      final d = m.group(1)!;
      final lvFromReport = deriveLevelFromTicketOrReport(reportNo: d);
      if (lvFromReport != null) {
        if (reportNo.isEmpty) reportNo = d;
        level ??= lvFromReport;
        break;
      }
      final lvFromTicket = deriveLevelFromTicketOrReport(ticket: d);
      if (lvFromTicket != null) {
        if (ticketNo.isEmpty) ticketNo = d;
        level ??= lvFromTicket;
        break;
      }
    }

    level ??= deriveLevelFromTicketOrReport(
      ticket: ticketNo,
      reportNo: reportNo,
    );
    var session = deriveSessionFromTicketOrReport(
      ticket: ticketNo,
      reportNo: reportNo,
      level: level,
    );
    if (session.isEmpty) {
      session = normalizeSession(text);
    }

    return CetContextHint(
      level: level,
      session: session,
      reportNo: reportNo,
      ticketNo: ticketNo,
    );
  }

  /// Extracts a hint record from a clicked row/card text (e.g. clicking "查看详情" on a row).
  static CetContextHint extractHintsFromText(String text) {
    final level = detectLevelStrict(text);
    final ticket = _extractTicket(text);
    final reportNo = _extractReportNo(text);
    var session = normalizeSession(text);
    if (session.isEmpty && level != null) {
      session = deriveSessionFromTicketOrReport(
        ticket: ticket,
        reportNo: reportNo,
        level: level,
      );
    }
    final score = _extractScoreFromBlock(text);
    return CetContextHint(
      level: level,
      score: score,
      session: session,
      reportNo: reportNo,
      ticketNo: ticket,
    );
  }

  static bool _isBoilerplate(String s) => _boilerplateLinePattern.hasMatch(s);

  /// Parses tables that have a column header row (`考试时间 | 考试科目 | 总分 | 听力 | 阅读 | 写作和翻译`).
  static List<CetScoreRecord> _parseHeaderMappedTable(
    List<List<String>> rows, {
    CetContextHint? hint,
  }) {
    final results = <CetScoreRecord>[];
    if (rows.length < 2) return results;

    Map<String, int>? colMap;
    for (final row in rows) {
      final candidateMap = _detectHeaderColumns(row);
      if (candidateMap != null) {
        colMap = candidateMap;
        continue;
      }
      if (colMap == null) continue;

      String cell(String key) {
        final idx = colMap![key];
        if (idx == null || idx >= row.length) return '';
        return row[idx];
      }

      final totalRaw = cell('total');
      final lRaw = cell('listening');
      final rRaw = cell('reading');
      final wRaw = cell('writing');
      final subjRaw = cell('subject');
      final timeRaw = cell('time');
      final ticketRaw = cell('ticket');
      final reportRaw = cell('report');
      final spokenRaw = cell('spoken');
      final schoolRaw = cell('school');

      final listening = _parseScoreInt(lRaw) ?? 0;
      final reading = _parseScoreInt(rRaw) ?? 0;
      final writing = _parseScoreInt(wRaw) ?? 0;
      var total = _parseScoreInt(totalRaw);
      if ((total == null || total < 100 || total > 710) &&
          listening > 0 &&
          reading > 0 &&
          writing > 0) {
        total = listening + reading + writing;
      }
      if (total == null || total < 100 || total > 710) continue;

      final rowJoined = row.join(' ');
      final level = detectLevelStrict(subjRaw) ??
          detectLevelStrict(rowJoined) ??
          (hint != null &&
                  (hint.score == null || hint.score == total)
              ? hint.level
              : null);
      if (level == null) continue;

      final ticket = ticketRaw.isNotEmpty
          ? (RegExp(r'\d{10,18}').firstMatch(ticketRaw)?.group(0) ?? '')
          : _extractTicket(rowJoined);
      final report = reportRaw.isNotEmpty
          ? (RegExp(r'[A-Za-z0-9]{10,24}').firstMatch(reportRaw)?.group(0) ?? '')
          : _extractReportNo(rowJoined);

      var session = normalizeSession(timeRaw);
      if (session.isEmpty) session = normalizeSession(subjRaw);
      if (session.isEmpty) session = normalizeSession(rowJoined);
      if (session.isEmpty) {
        session = deriveSessionFromTicketOrReport(
          ticket: ticket,
          reportNo: report,
          level: level,
        );
      }
      if (session.isEmpty &&
          hint != null &&
          hint.session.isNotEmpty &&
          (hint.level == null || hint.level == level) &&
          (hint.score == null || hint.score == total)) {
        session = hint.session;
      }

      results.add(
        CetScoreRecord(
          id: '${level.storageKey}_${session}_$total',
          level: level,
          examSession: session.isNotEmpty ? session : 'CET成绩',
          totalScore: total,
          listeningScore: listening,
          readingScore: reading,
          writingScore: writing,
          ticketNumber: ticket,
          reportNumber: report,
          spokenGrade: (spokenRaw == '--' || spokenRaw == '无') ? '' : spokenRaw,
          school: schoolRaw,
        ),
      );
    }
    return results;
  }

  static Map<String, int>? _detectHeaderColumns(List<String> row) {
    final map = <String, int>{};
    for (int i = 0; i < row.length; i++) {
      final h = row[i].replaceAll(RegExp(r'\s+'), '');
      if (h.length > 18) continue;
      if (RegExp(r'^(?:笔试)?(?:总分|总成绩|成绩|分数)$').hasMatch(h)) {
        map.putIfAbsent('total', () => i);
      } else if (h.contains('听力')) {
        map.putIfAbsent('listening', () => i);
      } else if (h.contains('阅读')) {
        map.putIfAbsent('reading', () => i);
      } else if (h.contains('写作') || h.contains('写译') || h.contains('翻译')) {
        map.putIfAbsent('writing', () => i);
      } else if (h.contains('时间') || h.contains('批次') || h.contains('日期') || h.contains('年份')) {
        map.putIfAbsent('time', () => i);
      } else if (h.contains('科目') || h.contains('级别') || h.contains('项目') || h.contains('考试名称')) {
        map.putIfAbsent('subject', () => i);
      } else if (h.contains('准考证')) {
        map.putIfAbsent('ticket', () => i);
      } else if (h.contains('报告单') || h.contains('证书编号') || h.contains('编号')) {
        map.putIfAbsent('report', () => i);
      } else if (h.contains('口试')) {
        map.putIfAbsent('spoken', () => i);
      } else if (h.contains('学校')) {
        map.putIfAbsent('school', () => i);
      }
    }
    final hasScoreCol = map.containsKey('total') ||
        (map.containsKey('listening') && map.containsKey('reading'));
    if (hasScoreCol && map.length >= 2) return map;
    return null;
  }

  /// Parses vertical key-value detail tables (`<tr><td>听力</td><td>188</td></tr>` or 4-col KV rows).
  static CetScoreRecord? _parseKeyValueTable(
    List<List<String>> rows, {
    required String pageText,
    CetContextHint? hint,
  }) {
    final kv = <String, String>{};
    for (final row in rows) {
      if (row.length == 2 || row.length == 4) {
        for (int i = 0; i + 1 < row.length; i += 2) {
          final k = row[i].replaceAll(RegExp(r'[\s:：]+'), '');
          final v = row[i + 1].trim();
          if (k.isNotEmpty && k.length <= 16 && v.isNotEmpty) {
            kv[k] = v;
          }
        }
      }
    }
    if (kv.isEmpty) return null;

    String findVal(List<String> keys) {
      for (final k in keys) {
        for (final e in kv.entries) {
          if (e.key == k || e.key.contains(k)) return e.value;
        }
      }
      return '';
    }

    final listening = _parseScoreInt(findVal(['听力'])) ?? 0;
    final reading = _parseScoreInt(findVal(['阅读'])) ?? 0;
    final writing = _parseScoreInt(findVal(['写作和翻译', '写作与翻译', '写作', '写译'])) ?? 0;
    var total = _parseScoreInt(findVal(['笔试总分', '总分', '总成绩', '笔试成绩', '成绩']));
    if ((total == null || total < 100 || total > 710) &&
        listening > 0 &&
        reading > 0 &&
        writing > 0) {
      total = listening + reading + writing;
    }
    if (total == null || total < 100 || total > 710) return null;

    final subject = findVal(['考试科目', '科目', '考试级别', '考试项目', '考试名称']);
    final timeStr = findVal(['考试时间', '考试批次', '考试日期', '时间', '批次']);
    final ticket = RegExp(r'\d{10,18}')
            .firstMatch(findVal(['准考证']))
            ?.group(0) ??
        '';
    final report = RegExp(r'[A-Za-z0-9]{10,24}')
            .firstMatch(findVal(['报告单编号', '报告单号', '证书编号']))
            ?.group(0) ??
        '';
    final spoken = findVal(['口试等级', '口试成绩', '口试']);
    final school = findVal(['学校', '院校']);

    final level = detectLevelStrict(subject) ??
        detectLevelStrict(pageText) ??
        (hint != null && (hint.score == null || hint.score == total)
            ? hint.level
            : null);
    if (level == null) return null;

    var session = normalizeSession(timeStr);
    if (session.isEmpty) session = normalizeSession(subject);
    if (session.isEmpty) {
      session = deriveSessionFromTicketOrReport(
        ticket: ticket,
        reportNo: report,
        level: level,
      );
    }
    if (session.isEmpty) session = normalizeSession(pageText);
    if (session.isEmpty && hint != null && hint.session.isNotEmpty) {
      session = hint.session;
    }

    return CetScoreRecord(
      id: '${level.storageKey}_${session}_$total',
      level: level,
      examSession: session.isNotEmpty ? session : 'CET成绩',
      totalScore: total,
      listeningScore: listening,
      readingScore: reading,
      writingScore: writing,
      ticketNumber: ticket,
      reportNumber: report,
      spokenGrade: (spoken == '--' || spoken == '无' || spoken == '不合格')
          ? ''
          : spoken,
      school: school,
    );
  }

  static List<CetScoreRecord> _parseScoresFromLines(
    List<String> lines, {
    CetContextHint? hint,
  }) {
    final results = <CetScoreRecord>[];
    if (lines.isEmpty) return results;

    final blocks = <List<String>>[];
    List<String> current = [];

    bool isExplicitFieldLine(String line) => RegExp(
          r'^(?:考试时间|考试批次|考试日期|听力|阅读|写作|写译|口试|准考证|成绩报告单|报告单|学校|姓名|证件)',
        ).hasMatch(line);

    for (final line in lines) {
      final curJoined = current.join(' ');
      final curHasScore = _extractScoreFromBlock(curJoined) != null;
      final curHasLevel = detectLevelStrict(curJoined) != null;
      final curHasSession = normalizeSession(curJoined).isNotEmpty;

      final lineLevel = line.length <= 90 ? detectLevelStrict(line) : null;
      final lineSession = line.length <= 90 ? normalizeSession(line) : '';

      // Start a new block ONLY when:
      // - Current block already has a score, AND
      // - New line explicitly announces a NEW exam level (not just a field of the current record),
      //   OR announces a new exam session when the current block ALREADY has BOTH level & session!
      final startsNewRecord = current.isNotEmpty &&
          curHasScore &&
          !isExplicitFieldLine(line) &&
          ((lineLevel != null && curHasLevel) ||
              (lineSession.isNotEmpty && curHasSession && curHasLevel));

      if (startsNewRecord) {
        blocks.add(current);
        current = [line];
      } else {
        current.add(line);
        if (current.length > 22) {
          if (_extractScoreFromBlock(current.join(' ')) != null) {
            blocks.add(List<String>.from(current));
          }
          current = current.sublist(current.length - 5);
        }
      }
    }
    if (current.isNotEmpty) blocks.add(current);

    for (final b in blocks) {
      final text = b.join('\n');
      final level = detectLevelStrict(text);
      if (level == null) continue;
      final rec = _tryParseScoreFromBlock(text, level: level, hint: hint);
      if (rec != null) results.add(rec);
    }

    // Detail-page fallback: e.g. official report/detail text with explicit `总分` + sub-scores
    // (works even when the detail modal omits `CET4`/`四级` by matching [hint]!)
    if (results.isEmpty || results.every((r) => !r.hasSubScores)) {
      final joined = lines.join('\n');
      final explicitTotal = _extractLabeledInt(
        joined,
        r'(?:笔试总分|总分|总成绩|笔试成绩)',
      );
      final listening = _extractLabeledInt(joined, r'听力') ?? 0;
      final reading = _extractLabeledInt(joined, r'阅读') ?? 0;
      final writing = _extractLabeledInt(joined, r'写作(?:和|与)?翻译|写译|写作') ?? 0;
      final sum = listening + reading + writing;
      final effTotal = (explicitTotal != null &&
              explicitTotal >= 100 &&
              explicitTotal <= 710)
          ? explicitTotal
          : (listening > 0 && reading > 0 && writing > 0 && sum >= 200 && sum <= 710
              ? sum
              : null);

      if (effTotal != null) {
        final level = detectLevelStrict(joined) ??
            (hint != null &&
                    (hint.score == null || (hint.score! - effTotal).abs() <= 2)
                ? hint.level
                : null);
        if (level != null) {
          final rec = _tryParseScoreFromBlock(joined, level: level, hint: hint);
          if (rec != null) results.add(rec);
        }
      }
    }

    return results;
  }

  static List<CetExamSchedule> _parseExamsFromLines(List<String> lines) {
    final results = <CetExamSchedule>[];
    if (lines.isEmpty) return results;
    final joined = lines.join('\n');
    final level = detectLevelStrict(joined);
    if (level == null) return results;
    final exam = _tryParseExamFromBlock(joined, level: level);
    if (exam != null) results.add(exam);
    return results;
  }

  static CetScoreRecord? _tryParseScoreMap(
    Map<String, dynamic> m, {
    required String urlHint,
    required String context,
    CetContextHint? hint,
  }) {
    // Support nested `score: { total, listening, reading, writingAndTranslation }`
    final nestedScore = m['score'] is Map
        ? Map<String, dynamic>.from(m['score'] as Map)
        : (m['scoreDetail'] is Map
            ? Map<String, dynamic>.from(m['scoreDetail'] as Map)
            : null);
    final scoreSource = nestedScore != null ? {...m, ...nestedScore} : m;

    // Also inspect array-of-items sub-scores like `[{"name":"听力","value":"188"}, ...]`
    int arrListening = 0;
    int arrReading = 0;
    int arrWriting = 0;
    for (final val in m.values) {
      if (val is List) {
        for (final el in val) {
          if (el is Map) {
            final em = Map<String, dynamic>.from(el);
            final lbl = _firstString(em, const ['name', 'label', 'title', 'itemName', 'kmmc']);
            final numVal = _parseScoreInt(_firstValue(em, const ['value', 'score', 'cj', 'fs']));
            if (numVal == null || numVal <= 0 || numVal > 300) continue;
            if (lbl.contains('听力')) arrListening = numVal;
            if (lbl.contains('阅读')) arrReading = numVal;
            if (lbl.contains('写作') || lbl.contains('写译') || lbl.contains('翻译')) {
              arrWriting = numVal;
            }
          }
        }
      }
    }

    final listening = _parseScoreInt(_firstValue(scoreSource, const [
          'SCO_LC',
          'sco_lc',
          'scoLc',
          'listening',
          'LISTENING',
          'listenerScore',
          'listeningScore',
          'listening_score',
          'listenScore',
          'listen_score',
          'listen',
          'bs_tl',
          'BS_TL',
          'bstl',
          'BSTL',
          'tlScore',
          'tl_score',
          'tlcj',
          'TLCJ',
          'tlf',
          'TLF',
          'tl',
          'TL',
          'lc',
          'LC',
          'l',
          'L',
          'sco1',
          'SCO1',
        ])) ??
        arrListening;

    final reading = _parseScoreInt(_firstValue(scoreSource, const [
          'SCO_RD',
          'sco_rd',
          'scoRd',
          'SCO_RC',
          'sco_rc',
          'scoRc',
          'reading',
          'READING',
          'readScore',
          'read_score',
          'readingScore',
          'reading_score',
          'read',
          'bs_yd',
          'BS_YD',
          'bsyd',
          'BSYD',
          'ydScore',
          'yd_score',
          'ydcj',
          'YDCJ',
          'ydf',
          'YDF',
          'yd',
          'YD',
          'rd',
          'RD',
          'rc',
          'RC',
          'r',
          'R',
          'sco2',
          'SCO2',
        ])) ??
        arrReading;

    final writing = _parseScoreInt(_firstValue(scoreSource, const [
          'SCO_WT',
          'sco_wt',
          'scoWt',
          'SCO_W_T',
          'sco_w_t',
          'writing',
          'WRITING',
          'writingScore',
          'writing_score',
          'writingAndTranslation',
          'writing_and_translation',
          'writeAndTranslate',
          'writeScore',
          'write_score',
          'write',
          'bs_xz',
          'BS_XZ',
          'bsxz',
          'BSXZ',
          'xzScore',
          'xz_score',
          'xzfy',
          'XZFY',
          'xzyfy',
          'XZYFY',
          'xzcj',
          'XZCJ',
          'xzf',
          'XZF',
          'xz',
          'XZ',
          'wt',
          'WT',
          'w',
          'W',
          'sco3',
          'SCO3',
        ])) ??
        arrWriting;

    var total = _parseScoreInt(_firstValue(scoreSource, const [
      'score',
      'SCORE',
      'total',
      'TOTAL',
      'totalScore',
      'total_score',
      'totScore',
      'tot_sco',
      'TOT_SCO',
      'sco_tot',
      'SCO_TOT',
      'allScore',
      'scoreTotal',
      'zf',
      'ZF',
      'cjzf',
      'CJZF',
      'cj',
      'CJ',
      'zongfen',
      'bszf',
      'BSZF',
      'bs_zf',
      'BS_ZF',
      'bs_score',
      'bsScore',
      'bscj',
      'BSCJ',
      'writtenScore',
      'written_score',
      'bshj',
      'BSHJ',
      'z',
      'Z',
    ]));

    if ((total == null || total < 100 || total > 710) &&
        listening > 0 &&
        reading > 0 &&
        writing > 0) {
      final sum = listening + reading + writing;
      if (sum >= 100 && sum <= 710) total = sum;
    }
    if (total == null || total < 100 || total > 710) return null;

    final ownLevelStr = _firstString(m, const [
      'subjectName',
      'subject',
      'kmmc',
      'KMMC',
      'ksmc',
      'KSMC',
      'ksxm',
      'KSXM',
      'xmmc',
      'XMMC',
      'km',
      'KM',
      'examName',
      'EXAM_NAME',
      'examType',
      'jb',
      'JB',
      'bkjb',
      'BKJB',
      'levelName',
      'level',
      'TAB_TYPE',
      'tabType',
      'tab_type',
      'TAB_NAME',
      'tabName',
      'certName',
      'projectName',
      'title',
      'TITLE',
      'mc',
      'MC',
      'name',
      'type',
    ]);

    final ticket = _extractCleanId(_firstString(m, const [
      'zkzh',
      'ZKZH',
      'bszkzh',
      'BSZKZH',
      'bs_zkz',
      'BS_ZKZ',
      'zkz',
      'ZKZ',
      'ticketNumber',
      'ticketNo',
      'ticket_no',
      'admissionTicket',
    ]));
    final report = _extractCleanId(_firstString(m, const [
      'cjbgdbh',
      'CJBGDBH',
      'bgdbh',
      'BGDBH',
      'reportNo',
      'reportNumber',
      'report_no',
      'report_number',
      'certCode',
      'certNo',
      'cert_no',
      'zsbh',
      'ZSBH',
      'bh',
      'BH',
      'ID',
      'id',
    ]));

    // Detect level strictly from own fields -> numeric codes -> zkzh/reportNo -> context -> url -> click hint
    CetLevel? level = detectLevelStrict(ownLevelStr);
    if (level == null) {
      final bkjb = _firstString(m, const ['bkjb', 'BKJB', 'jb', 'JB', 'km', 'KM']);
      if (bkjb == '1' || bkjb == '01') {
        level = CetLevel.cet4;
      } else if (bkjb == '2' || bkjb == '02') {
        level = CetLevel.cet6;
      }
    }
    level ??= deriveLevelFromTicketOrReport(ticket: ticket, reportNo: report);
    level ??= detectLevelStrict(context);
    if (level == null) {
      final lowerUrl = urlHint.toLowerCase();
      if (listening > 0 ||
          reading > 0 ||
          writing > 0 ||
          ticket.isNotEmpty ||
          report.isNotEmpty ||
          lowerUrl.contains('cet')) {
        level = detectLevelStrict(urlHint);
        if (level == null) {
          if (RegExp(r'(?:^|[?&])km=1(?:&|$)').hasMatch(lowerUrl)) {
            level = CetLevel.cet4;
          } else if (RegExp(r'(?:^|[?&])km=2(?:&|$)').hasMatch(lowerUrl)) {
            level = CetLevel.cet6;
          }
        }
      }
    }
    if (level == null &&
        hint != null &&
        hint.level != null &&
        (hint.score == null || hint.score == total)) {
      level = hint.level;
    }
    if (level == null) return null;

    // Extract exam session from explicit fields, combined year+month, examName, context, url, zkzh/reportNo, or hint
    final rawSession = _firstString(m, const [
      'examTime',
      'EXAM_TIME',
      'exam_time',
      'examDate',
      'EXAM_DATE',
      'examSession',
      'exam_session',
      'kssj',
      'KSSJ',
      'ks_sj',
      'KS_SJ',
      'ks_time',
      'KS_TIME',
      'ksTime',
      'kssjmc',
      'KSSJMC',
      'ksrq',
      'KSRQ',
      'ks_rq',
      'KS_RQ',
      'ksny',
      'KSNY',
      'ks_ny',
      'KS_NY',
      'examYearMonth',
      'yearMonth',
      'ny',
      'NY',
      'session',
      'term',
      'kspc',
      'KSPC',
      'bcmc',
      'BCMC',
      'examBatch',
      'pc',
      'PC',
      'TAB_TYPE',
      'tabType',
      'tab_type',
      'TAB_NAME',
      'tabName',
      'ksnf',
      'KSNF',
      'nf',
      'NF',
      'nd',
      'ND',
      'time',
      'date',
      'sj',
      'SJ',
      'examCode',
      'ksbh',
      'KSBH',
    ]);

    var session = normalizeSession(rawSession);
    if (session.isEmpty) {
      final y = _firstString(m, const ['year', 'ksnf', 'KSNF', 'nf', 'NF', 'nd', 'ND']);
      final mo = _firstString(m, const ['month', 'ksyf', 'KSYF', 'yf', 'YF']);
      if (y.isNotEmpty && mo.isNotEmpty) {
        session = normalizeSession('$y-$mo');
      }
    }
    if (session.isEmpty) session = normalizeSession(ownLevelStr);
    if (session.isEmpty) session = normalizeSession(context);
    if (session.isEmpty) session = normalizeSession(urlHint);
    if (session.isEmpty) {
      session = deriveSessionFromTicketOrReport(
        ticket: ticket,
        reportNo: report,
        level: level,
      );
    }
    if (session.isEmpty &&
        hint != null &&
        hint.session.isNotEmpty &&
        (hint.level == null || hint.level == level) &&
        (hint.score == null || hint.score == total)) {
      session = hint.session;
    }

    final spoken = _firstString(m, const [
      'KY_SCO',
      'ky_sco',
      'kySco',
      'SCO_KY',
      'sco_ky',
      'spokenGrade',
      'spokenScore',
      'oralScore',
      'oralGrade',
      'kycj',
      'KYCJ',
      'kydj',
      'KYDJ',
    ]);
    final school = _firstString(m, const [
      'xx',
      'XX',
      'school',
      'schoolName',
      'school_name',
      'xxmc',
      'XXMC',
      'yxmc',
      'YXMC',
    ]);

    return CetScoreRecord(
      id: '${level.storageKey}_${session}_$total',
      level: level,
      examSession: session.isNotEmpty ? session : 'CET成绩',
      totalScore: total,
      listeningScore: listening,
      readingScore: reading,
      writingScore: writing,
      ticketNumber: ticket,
      reportNumber: report,
      spokenGrade: (spoken == '--' || spoken == 'null' || spoken == '无')
          ? ''
          : spoken,
      school: school,
    );
  }

  static CapturedCetImagePayload? _tryExtractImageFromMap(
    Map<String, dynamic> m, {
    CetScoreRecord? scoreHint,
    required String context,
  }) {
    final raw = _firstString(m, const [
      'img',
      'image',
      'imgData',
      'imageData',
      'reportImg',
      'reportImage',
      'base64',
      'fileData',
      'pic',
      'picData',
      'cjImg',
      'cjdImg',
    ]);
    if (raw.length < 1500) return null;
    String? dataUrl;
    if (raw.startsWith('data:image/')) {
      dataUrl = raw;
    } else if (raw.startsWith('/9j/')) {
      dataUrl = 'data:image/jpeg;base64,$raw';
    } else if (raw.startsWith('iVBORw0KGgo')) {
      dataUrl = 'data:image/png;base64,$raw';
    }
    if (dataUrl == null) return null;

    return CapturedCetImagePayload(
      dataUrl: dataUrl,
      levelHint: scoreHint?.level ?? detectLevelStrict(context),
      totalScoreHint: scoreHint?.totalScore,
      sessionHint: scoreHint?.examSession ?? normalizeSession(context),
      reportNoHint: scoreHint?.reportNumber ?? '',
    );
  }

  static CapturedCetPdfPayload? _tryExtractPdfFromMap(
    Map<String, dynamic> m, {
    CetScoreRecord? scoreHint,
    required String context,
    required String sourceUrl,
  }) {
    // 1. Base64 PDF payload (`data:application/pdf;base64,...` or raw `JVBERi0...`)
    final b64Raw = _firstString(m, const [
      'pdf',
      'PDF',
      'pdfData',
      'pdfBase64',
      'fileData',
      'reportPdf',
      'data',
      'base64',
    ]);
    if (b64Raw.length >= 1200) {
      if (b64Raw.startsWith('data:application/pdf;base64,')) {
        return CapturedCetPdfPayload(
          source: b64Raw,
          isDataUrl: true,
          levelHint: scoreHint?.level ?? detectLevelStrict(context),
          totalScoreHint: scoreHint?.totalScore,
          sessionHint: scoreHint?.examSession ?? normalizeSession(context),
          reportNoHint: scoreHint?.reportNumber ?? '',
        );
      }
      if (b64Raw.startsWith('JVBERi0')) {
        return CapturedCetPdfPayload(
          source: 'data:application/pdf;base64,$b64Raw',
          isDataUrl: true,
          levelHint: scoreHint?.level ?? detectLevelStrict(context),
          totalScoreHint: scoreHint?.totalScore,
          sessionHint: scoreHint?.examSession ?? normalizeSession(context),
          reportNoHint: scoreHint?.reportNumber ?? '',
        );
      }
    }

    // 2. Direct PDF / report card URL field
    final urlRaw = _firstString(m, const [
      'pdfUrl',
      'pdf_url',
      'reportCardUrl',
      'reportUrl',
      'report_url',
      'downloadUrl',
      'download_url',
      'fileUrl',
      'file_url',
      'certUrl',
      'cert_url',
      'pdfPath',
      'downUrl',
    ]);
    if (urlRaw.isNotEmpty &&
        (urlRaw.startsWith('http://') ||
            urlRaw.startsWith('https://') ||
            urlRaw.startsWith('/'))) {
      String resolved = urlRaw;
      if (urlRaw.startsWith('/') && sourceUrl.startsWith('http')) {
        try {
          resolved = Uri.parse(sourceUrl).resolve(urlRaw).toString();
        } catch (_) {}
      }
      if (resolved.startsWith('http')) {
        return CapturedCetPdfPayload(
          source: resolved,
          isDataUrl: false,
          levelHint: scoreHint?.level ?? detectLevelStrict(context),
          totalScoreHint: scoreHint?.totalScore,
          sessionHint: scoreHint?.examSession ?? normalizeSession(context),
          reportNoHint: scoreHint?.reportNumber ?? '',
        );
      }
    }
    return null;
  }

  static CetExamSchedule? _tryParseExamMap(
    Map<String, dynamic> m, {
    required String urlHint,
  }) {
    final subject = _firstString(m, const [
      'subjectName',
      'kmmc',
      'KMMC',
      'examName',
      'bkkm',
      'BKKM',
      'subject',
      'km',
    ]);
    final level = detectLevelStrict('$subject $urlHint');
    if (level == null) return null;

    if (m.containsKey('SCORE') ||
        m.containsKey('score') ||
        m.containsKey('totalScore') ||
        m.containsKey('SCO_LC') ||
        m.containsKey('listeningScore')) {
      return null;
    }

    final timeRaw = _firstString(m, const [
      'examTime',
      'bskssj',
      'BSKSSJ',
      'kssj',
      'KSSJ',
      'examDate',
      'ksrq',
      'KSRQ',
      'writtenTime',
    ]);
    final room = _firstString(m, const [
      'examRoom',
      'kc',
      'KC',
      'kcmc',
      'KCMC',
      'kch',
      'KCH',
      'ksdd',
      'KSDD',
      'place',
      'room',
      'address',
    ]);
    final seat = _firstString(m, const [
      'seatNo',
      'zwh',
      'ZWH',
      'zw',
      'ZW',
      'seatNumber',
    ]);
    final ticket = _firstString(m, const [
      'zkzh',
      'ZKZH',
      'ticketNo',
      'ticketNumber',
      'admissionTicket',
    ]);
    final campus = _firstString(m, const [
      'campus',
      'campusName',
      'xq',
      'XQ',
      'xqmc',
      'XQMC',
      'schoolName',
    ]);
    final status = _firstString(m, const [
      'bmzt',
      'BMZT',
      'payStatus',
      'status',
      'stateName',
    ]);

    if (timeRaw.isEmpty && room.isEmpty && ticket.isEmpty) return null;

    final parsedRange = parseExamDateTimeRange(timeRaw);
    final batchRaw =
        _firstString(m, const ['examBatch', 'session', 'kspc', 'term']);
    final session = normalizeSession(batchRaw.isNotEmpty ? batchRaw : timeRaw);

    return CetExamSchedule(
      id: 'cet_exam_${level.storageKey}_${ticket.isNotEmpty ? ticket : timeRaw}',
      level: level,
      title: subject.isNotEmpty
          ? subject
          : '全国大学${level.zhName}笔试 (${level.code})',
      examTimeText: timeRaw.isNotEmpty ? timeRaw : '待公布',
      startTime: parsedRange.start,
      endTime: parsedRange.end,
      campus: campus,
      room: room,
      seatNumber: seat,
      ticketNumber: ticket,
      examSession: session,
      status: status.isNotEmpty ? status : '已报名',
    );
  }

  static int? _extractScoreFromBlock(String block) {
    final explicit = RegExp(
      r'(?:笔试总分|总分|总成绩|笔试成绩|成绩)(?:[\(（][^\n)）]{0,14}[\)）])?[\s:：|｜/\-—]*(\d{3})(?!\d)',
    ).firstMatch(block);
    if (explicit != null) {
      final v = int.tryParse(explicit.group(1)!);
      if (v != null && v >= 100 && v <= 710) return v;
    }

    var scrubbed = block
        .replaceAll(
            RegExp(r'20\d{2}\s*[年\-/.]\s*\d{1,2}(?:\s*[月\-/.]\s*\d{1,2}日?)?'),
            ' ')
        .replaceAll(RegExp(r'\d{1,2}:\d{2}'), ' ')
        .replaceAll(
            RegExp(
                r'(?:听力(?:理解)?|阅读(?:理解)?|写作(?:和|与)?翻译|写译|写作|座位号?|考场号?)(?:[\(（][^\n)）]{0,14}[\)）])?[\s:：|｜]*\d{1,3}'),
            ' ')
        .replaceAll(RegExp(r'[A-Za-z0-9]{9,}'), ' ');

    for (final m in RegExp(r'(?<!\d)(\d{3})(?!\d)').allMatches(scrubbed)) {
      final v = int.tryParse(m.group(1)!);
      if (v != null && v >= 220 && v <= 710) {
        return v;
      }
    }
    return null;
  }

  static CetScoreRecord? _tryParseScoreFromBlock(
    String block, {
    required CetLevel level,
    CetContextHint? hint,
  }) {
    if (block.contains('报名费') ||
        block.contains('缴费') ||
        block.contains('待支付')) {
      return null;
    }

    final listening = _extractLabeledInt(block, r'听力') ?? 0;
    final reading = _extractLabeledInt(block, r'阅读') ?? 0;
    final writing = _extractLabeledInt(block, r'写作(?:和|与)?翻译|写译|写作') ?? 0;

    var total = _extractScoreFromBlock(block);
    if (listening > 0 && reading > 0 && writing > 0) {
      final sum = listening + reading + writing;
      if (sum >= 200 && sum <= 710 && (total == null || (sum - total).abs() > 3)) {
        total = sum;
      }
    }
    if (total == null || total < 100 || total > 710) return null;

    final ticket = _extractTicket(block);
    final report = _extractReportNo(block);
    final spoken = _extractSpokenGrade(block);
    final school = _extractSchool(block);

    var session = normalizeSession(block);
    if (session.isEmpty) {
      session = deriveSessionFromTicketOrReport(
        ticket: ticket,
        reportNo: report,
        level: level,
      );
    }
    if (session.isEmpty &&
        hint != null &&
        hint.session.isNotEmpty &&
        (hint.level == null || hint.level == level) &&
        (hint.score == null || hint.score == total)) {
      session = hint.session;
    }

    return CetScoreRecord(
      id: '${level.storageKey}_${session}_$total',
      level: level,
      examSession: session.isNotEmpty ? session : 'CET成绩',
      totalScore: total,
      listeningScore: listening,
      readingScore: reading,
      writingScore: writing,
      ticketNumber: ticket,
      reportNumber: report,
      spokenGrade: spoken,
      school: school,
    );
  }

  static CetExamSchedule? _tryParseExamFromBlock(
    String block, {
    required CetLevel level,
  }) {
    final range = parseExamDateTimeRange(block);
    final ticket = _extractTicket(block);
    final room = RegExp(
            r'(?:考场名称|考场地点|考场号|考试地点|考场|教室)\s*[:：]?\s*([^|\n,，]{2,32})')
        .firstMatch(block)
        ?.group(1)
        ?.trim() ??
        '';
    final seat =
        RegExp(r'座位号?\s*[:：]?\s*(\d{1,3})').firstMatch(block)?.group(1) ?? '';

    if (range.start == null && ticket.isEmpty && room.isEmpty) return null;

    return CetExamSchedule(
      id: 'cet_exam_${level.storageKey}_${ticket.isNotEmpty ? ticket : range.matchedText}',
      level: level,
      title: '全国大学${level.zhName}笔试 (${level.code})',
      examTimeText: range.matchedText.isNotEmpty ? range.matchedText : '待公布',
      startTime: range.start,
      endTime: range.end,
      room: room,
      seatNumber: seat,
      ticketNumber: ticket,
      examSession: normalizeSession(block),
    );
  }

  /// Strict level detection: returns null if ambiguous (e.g. a page header saying
  /// "英语四、六级考试" with BOTH 四 and 六 in the same phrase!) so header text never
  /// mislabels a CET-4 record as CET-6.
  static CetLevel? detectLevelStrict(String raw) {
    final s = raw.toUpperCase();
    final scrubbed = s
        .replaceAll(
            RegExp(r'CET\s*[-/]?\s*4\s*[/、,，&和及]\s*(?:CET\s*[-/]?\s*)?6'), ' ')
        .replaceAll(RegExp(r'四[、,，/和及]?六级'), ' ')
        .replaceAll(RegExp(r'4[、,，/和及]?6级'), ' ');

    final has6 = scrubbed.contains('CET6') ||
        scrubbed.contains('CET-6') ||
        scrubbed.contains('CET 6') ||
        scrubbed.contains('六级') ||
        scrubbed.contains('英语6级');
    final has4 = scrubbed.contains('CET4') ||
        scrubbed.contains('CET-4') ||
        scrubbed.contains('CET 4') ||
        scrubbed.contains('四级') ||
        scrubbed.contains('英语4级');

    if (has6 && !has4) return CetLevel.cet6;
    if (has4 && !has6) return CetLevel.cet4;
    return null;
  }

  /// Derives exam session (`YYYY年M月`) from a standard 15-digit CET 准考证号
  /// (`XXXXXX` + `YY` + `1|2` + `1|2` + `NNNNN`) or 15-digit 成绩报告单编号
  /// (`YY` + `1|2` + `1|2` + `...`) when explicit date text is absent.
  static String deriveSessionFromTicketOrReport({
    String ticket = '',
    String reportNo = '',
    CetLevel? level,
  }) {
    String? tryDecode(String digits, int yearOffset) {
      if (digits.length != 15 || !RegExp(r'^\d{15}$').hasMatch(digits)) {
        return null;
      }
      final yy = int.tryParse(digits.substring(yearOffset, yearOffset + 2));
      final half = digits[yearOffset + 2];
      final lvDigit = digits[yearOffset + 3];
      if (yy == null || yy < 5 || yy > 35) return null;
      if (half != '1' && half != '2') return null;
      if (lvDigit != '1' && lvDigit != '2') return null;
      if (level != null) {
        final expected = level == CetLevel.cet4 ? '1' : '2';
        if (lvDigit != expected) return null;
      }
      final month = half == '1' ? 6 : 12;
      return '${2000 + yy}年$month月';
    }

    // 1. 15-digit 准考证号: YY is at index 6..8
    final fromTicket = tryDecode(ticket.trim(), 6);
    if (fromTicket != null) return fromTicket;

    // 2. 15-digit 成绩报告单编号 (2021+): YY is at index 0..2
    final fromReport = tryDecode(reportNo.trim(), 0);
    if (fromReport != null) return fromReport;

    return '';
  }

  static CetLevel? deriveLevelFromTicketOrReport({
    String ticket = '',
    String reportNo = '',
  }) {
    CetLevel? tryDecode(String digits, int yearOffset) {
      if (digits.length != 15 || !RegExp(r'^\d{15}$').hasMatch(digits)) {
        return null;
      }
      final yy = int.tryParse(digits.substring(yearOffset, yearOffset + 2));
      final half = digits[yearOffset + 2];
      final lvDigit = digits[yearOffset + 3];
      if (yy == null || yy < 5 || yy > 35) return null;
      if (half != '1' && half != '2') return null;
      if (lvDigit == '1') return CetLevel.cet4;
      if (lvDigit == '2') return CetLevel.cet6;
      return null;
    }

    return tryDecode(ticket.trim(), 6) ?? tryDecode(reportNo.trim(), 0);
  }

  /// Normalizes NEEA exam session strings across all official formats:
  /// `2025年12月`, `2025年下半年`, `25年下半年`, `2025-12-13`, `2025.06`,
  /// `CET4_252_DANGCI`, `202512`, `202509`, `2025-2`, etc.
  static String normalizeSession(String raw) {
    if (raw.trim().isEmpty) return '';

    final mCn = RegExp(r'(20\d{2})\s*年\s*(\d{1,2})\s*月').firstMatch(raw);
    if (mCn != null) {
      final mo = int.parse(mCn.group(2)!);
      if (mo >= 1 && mo <= 12) return '${mCn.group(1)}年$mo月';
    }
    final mHalf = RegExp(r'(20\d{2})\s*年?\s*(上|下)半年').firstMatch(raw);
    if (mHalf != null) {
      final month = mHalf.group(2) == '上' ? 6 : 12;
      return '${mHalf.group(1)}年$month月';
    }
    final mShortCn =
        RegExp(r'(?<!\d)([1-3]\d)\s*年\s*(\d{1,2})\s*月').firstMatch(raw);
    if (mShortCn != null) {
      final mo = int.parse(mShortCn.group(2)!);
      if (mo >= 1 && mo <= 12) {
        return '${2000 + int.parse(mShortCn.group(1)!)}年$mo月';
      }
    }
    final mShortHalf =
        RegExp(r'(?<!\d)([1-3]\d)\s*年?\s*(上|下)半年').firstMatch(raw);
    if (mShortHalf != null) {
      final month = mShortHalf.group(2) == '上' ? 6 : 12;
      return '${2000 + int.parse(mShortHalf.group(1)!)}年$month月';
    }
    final mIso =
        RegExp(r'(20\d{2})[-/.](\d{1,2})(?:[-/.]\d{1,2})?').firstMatch(raw);
    if (mIso != null) {
      final mo = int.tryParse(mIso.group(2)!) ?? 0;
      if (mo >= 3 && mo <= 12) return '${mIso.group(1)}年$mo月';
      if (mo == 1) return '${mIso.group(1)}年6月';
      if (mo == 2) return '${mIso.group(1)}年12月';
    }
    final mDangci = RegExp(r'CET[46]?[_-]?(\d{2})([12])', caseSensitive: false)
        .firstMatch(raw);
    if (mDangci != null) {
      final year = 2000 + int.parse(mDangci.group(1)!);
      final month = mDangci.group(2) == '1' ? 6 : 12;
      return '$year年$month月';
    }
    final mCompact =
        RegExp(r'(?<!\d)(20\d{2})(03|06|07|09|12)(?!\d)').firstMatch(raw);
    if (mCompact != null) {
      return '${mCompact.group(1)}年${int.parse(mCompact.group(2)!)}月';
    }
    final mHalfCode =
        RegExp(r'^(20\d{2})[_-]?([12])$').firstMatch(raw.trim());
    if (mHalfCode != null) {
      final month = mHalfCode.group(2) == '1' ? 6 : 12;
      return '${mHalfCode.group(1)}年$month月';
    }
    final mThreeDigit = RegExp(r'^([1-3]\d)([12])$').firstMatch(raw.trim());
    if (mThreeDigit != null) {
      final year = 2000 + int.parse(mThreeDigit.group(1)!);
      final month = mThreeDigit.group(2) == '1' ? 6 : 12;
      return '$year年$month月';
    }
    return '';
  }

  static ({DateTime? start, DateTime? end, String matchedText})
      parseExamDateTimeRange(String text) {
    final m = RegExp(
      r'(20\d{2})[-/年.](\d{1,2})[-/月.](\d{1,2})日?\s*[\(（]?\s*(\d{1,2}):(\d{2})\s*[-~—至]+\s*(\d{1,2}):(\d{2})\s*[\)）]?',
    ).firstMatch(text);
    if (m != null) {
      final y = int.parse(m.group(1)!);
      final mo = int.parse(m.group(2)!);
      final d = int.parse(m.group(3)!);
      final sh = int.parse(m.group(4)!);
      final sm = int.parse(m.group(5)!);
      final eh = int.parse(m.group(6)!);
      final em = int.parse(m.group(7)!);
      String two(int n) => n.toString().padLeft(2, '0');
      return (
        start: DateTime(y, mo, d, sh, sm),
        end: DateTime(y, mo, d, eh, em),
        matchedText:
            '$y-${two(mo)}-${two(d)} (${two(sh)}:${two(sm)}-${two(eh)}:${two(em)})',
      );
    }

    final dOnly =
        RegExp(r'(20\d{2})[-/年.](\d{1,2})[-/月.](\d{1,2})日?').firstMatch(text);
    if (dOnly != null) {
      final y = int.parse(dOnly.group(1)!);
      final mo = int.parse(dOnly.group(2)!);
      final d = int.parse(dOnly.group(3)!);
      String two(int n) => n.toString().padLeft(2, '0');
      return (
        start: DateTime(y, mo, d, 9, 0),
        end: DateTime(y, mo, d, 11, 20),
        matchedText: '$y-${two(mo)}-${two(d)}',
      );
    }

    return (start: null, end: null, matchedText: '');
  }

  static String _extractCleanId(String raw) {
    final s = raw.trim();
    if (s.length < 10 || s.length > 26) return '';
    if (!RegExp(r'^[A-Za-z0-9]+$').hasMatch(s)) return '';
    return s;
  }

  static String _extractTicket(String s) =>
      RegExp(r'准考证号?[\s:：|｜]*(\d{10,18})').firstMatch(s)?.group(1) ?? '';

  static String _extractReportNo(String s) =>
      RegExp(r'(?:成绩)?(?:报告单|证书)?编号[\s:：|｜]*([A-Za-z0-9]{10,24})')
          .firstMatch(s)
          ?.group(1) ??
      '';

  static String _extractSpokenGrade(String s) =>
      RegExp(r'口试(?:成绩|等级)?[\s:：|｜]*([A-D][+-]?)')
          .firstMatch(s)
          ?.group(1) ??
      '';

  static String _extractSchool(String s) =>
      RegExp(r'学校(?:名称)?[\s:：|｜]+([^\s|｜\n]{2,24})')
          .firstMatch(s)
          ?.group(1) ??
      '';

  static int? _extractLabeledInt(String text, String labelPattern) {
    final m = RegExp(
      '(?:$labelPattern)(?:理解|部分|成绩|分数|得分)?(?:[\\(（][^\\n)）]{0,16}[\\)）])?[\\s:：|｜/\\-—]*(\\d{2,3})(?!\\d)',
    ).firstMatch(text);
    return m != null ? int.tryParse(m.group(1)!) : null;
  }

  static dynamic _firstValue(Map<String, dynamic> m, List<String> keys) {
    for (final k in keys) {
      if (m.containsKey(k) && m[k] != null && '${m[k]}'.trim().isNotEmpty) {
        return m[k];
      }
    }
    return null;
  }

  static String _firstString(Map<String, dynamic> m, List<String> keys) {
    final v = _firstValue(m, keys);
    if (v == null || v is Map || v is List) return '';
    return v.toString().trim();
  }

  static int? _parseScoreInt(dynamic v) {
    if (v == null || v is Map || v is List) return null;
    if (v is int) return v;
    if (v is double) return v.round();
    final s = v.toString().trim();
    final d = double.tryParse(s);
    if (d != null) return d.round();
    final m = RegExp(r'^(\d{1,3}(?:\.\d+)?)\s*分?$').firstMatch(s);
    return m != null ? double.tryParse(m.group(1)!)?.round() : null;
  }
}
