import 'package:html/parser.dart' as html_parser;

import '../core/bitmask_utils.dart';
import '../core/constants.dart';
import '../models/models.dart';

class LoginPageInfo {
  final String csrfToken;
  final bool hasVisibleCaptcha;
  final String? errorTips;

  const LoginPageInfo({
    required this.csrfToken,
    required this.hasVisibleCaptcha,
    this.errorTips,
  });
}

class EmptyRoomsPageResult {
  final List<EmptyRoomItem> rooms;
  final int totalCount;
  final int totalPage;
  final int currentPage;

  const EmptyRoomsPageResult({
    required this.rooms,
    required this.totalCount,
    required this.totalPage,
    required this.currentPage,
  });
}

/// Pure, unit-testable parser for Zhengfang JWGLXT v9 HTML and JSON payloads.
class JwxtParser {
  /// Parses `/xtgl/login_slogin.html` HTML to extract `csrftoken`, captcha state,
  /// and any `<p id="tips">` error message.
  static LoginPageInfo parseLoginPage(String htmlText) {
    final doc = html_parser.parse(htmlText);

    final csrfInput = doc.querySelector('input#csrftoken') ??
        doc.querySelector('input[name="csrftoken"]');
    final csrfToken = csrfInput?.attributes['value']?.trim() ?? '';

    final yzmDiv = doc.querySelector('#yzmDiv');
    final yzmInput = doc.querySelector('input#yzm') ??
        doc.querySelector('input[name="yzm"]');
    final divStyle = (yzmDiv?.attributes['style'] ?? '').toLowerCase();
    final isHiddenByStyle =
        divStyle.contains('display:none') || divStyle.contains('display: none');
    final hasVisibleCaptcha = yzmInput != null && !isHiddenByStyle;

    final tipsEl = doc.querySelector('#tips') ?? doc.querySelector('.alert-danger');
    final tipsText = tipsEl?.text.trim();
    final cleanTips = (tipsText != null && tipsText.isNotEmpty) ? tipsText : null;

    return LoginPageInfo(
      csrfToken: csrfToken,
      hasVisibleCaptcha: hasVisibleCaptcha,
      errorTips: cleanTips,
    );
  }

  /// Checks whether a response body indicates an expired session / redirect to login.
  static bool isSessionExpiredBody(dynamic body) {
    if (body is! String) return false;
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      return false;
    }
    return body.contains('login_slogin') ||
        body.contains('name="csrftoken"') ||
        body.contains('id="csrftoken"') ||
        body.contains('用户登录') ||
        body.contains('统一身份认证');
  }

  /// Parses `/xtgl/index_initMenu.html` to dynamically discover the school's
  /// actual `gnmkdm` module codes and student name if embedded.
  static ({DiscoveredEndpoints endpoints, String studentName}) parseInitMenu(
    String htmlText,
  ) {
    String timetable = JwxtConstants.defaultTimetableGnmkdm;
    String emptyRoom = JwxtConstants.defaultEmptyRoomGnmkdm;
    String roomScheduleCode = JwxtConstants.defaultEmptyRoomGnmkdm;
    String roomSchedulePath = '';
    String grades = JwxtConstants.defaultGradesGnmkdm;
    String exams = JwxtConstants.defaultExamsGnmkdm;

    final menuRegex = RegExp(
      r'''clickMenu\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]*)['"]''',
    );

    for (final m in menuRegex.allMatches(htmlText)) {
      final code = m.group(1) ?? '';
      final url = m.group(2) ?? '';
      final title = m.group(3) ?? '';

      if (url.contains('xskbcx') || title.contains('个人课表') || title.contains('学生课表')) {
        timetable = code;
      } else if (url.contains('cdjy_cxKxcdlb') || title.contains('空教室') || title.contains('空闲教室')) {
        emptyRoom = code;
      } else if (url.contains('cdkb') ||
          url.contains('jxcdkb') ||
          title.contains('场地课表') ||
          title.contains('教室课表')) {
        roomScheduleCode = code;
        roomSchedulePath = url;
      } else if (url.contains('cjcx_cxDgXscj') || title.contains('学生成绩查询')) {
        grades = code;
      } else if (url.contains('kscx_cxXsksxx') || title.contains('考试信息')) {
        exams = code;
      }
    }

    String studentName = '';
    final doc = html_parser.parse(htmlText);
    final nameCandidates = [
      doc.querySelector('.media-heading')?.text,
      doc.querySelector('#yhxm')?.text,
      doc.querySelector('input#sessionUserKey')?.attributes['value'],
    ];
    for (final c in nameCandidates) {
      final t = c?.trim() ?? '';
      if (t.isNotEmpty && t.length <= 20) {
        studentName = t;
        break;
      }
    }

    return (
      endpoints: DiscoveredEndpoints(
        timetableGnmkdm: timetable,
        emptyRoomGnmkdm: emptyRoom,
        roomScheduleGnmkdm: roomScheduleCode,
        roomSchedulePath: roomSchedulePath,
        gradesGnmkdm: grades,
        examsGnmkdm: exams,
      ),
      studentName: studentName,
    );
  }

  /// Parses `/cdjy/cdjy_cxKxcdlb.html` HTML to extract real campus (`xqh_id`),
  /// building (`lh`), and room category (`cdlb_id`) `<select>` options.
  static RoomFilterOptions parseRoomFilterOptions(String htmlText) {
    final doc = html_parser.parse(htmlText);

    List<SelectOption> extractOptions(List<String> selectors) {
      for (final selector in selectors) {
        final select = doc.querySelector(selector);
        if (select == null) continue;
        final opts = <SelectOption>[];
        for (final opt in select.querySelectorAll('option')) {
          final val = (opt.attributes['value'] ?? '').trim();
          final label = opt.text.trim();
          if (label.isEmpty || label.contains('全部') || label.contains('请选择')) {
            continue;
          }
          if (val.isNotEmpty) {
            opts.add(SelectOption(value: val, label: label));
          }
        }
        if (opts.isNotEmpty) return opts;
      }
      return const [];
    }

    return RoomFilterOptions(
      campuses: extractOptions(['select#xqh_id', 'select[name="xqh_id"]'])
          .where((o) => !RegExp(r'(高新|沧州师院|师范学院|师院)').hasMatch(o.label))
          .toList(),
      buildings: extractOptions(['select#lh', 'select[name="lh"]', 'select#jxl'])
          .where((o) =>
              !RegExp(r'(第?[7七]号?教学楼|[7七]号楼|[7七]教|沧州师院|师范学院|师院|^校园$)')
                  .hasMatch(o.label))
          .toList(),
      roomTypes: extractOptions(['select#cdlb_id', 'select[name="cdlb_id"]']),
    );
  }

  /// Case-insensitive field lookup across Zhengfang JSON objects (`xsxx`,
  /// grade rows, exam rows) where deployments vary between `BJMC`/`bjmc`/`xzb`.
  static String _pickField(Map<String, dynamic> map, List<String> candidates) {
    if (map.isEmpty) return '';
    Map<String, dynamic>? lowerMap;
    for (final key in candidates) {
      final direct = map[key];
      if (direct != null) {
        final s = direct.toString().trim();
        if (s.isNotEmpty) return s;
      }
      final upper = map[key.toUpperCase()];
      if (upper != null) {
        final s = upper.toString().trim();
        if (s.isNotEmpty) return s;
      }
      final lower = map[key.toLowerCase()];
      if (lower != null) {
        final s = lower.toString().trim();
        if (s.isNotEmpty) return s;
      }
    }
    lowerMap = {
      for (final e in map.entries) e.key.toLowerCase(): e.value,
    };
    for (final key in candidates) {
      final v = lowerMap[key.toLowerCase()];
      if (v != null) {
        final s = v.toString().trim();
        if (s.isNotEmpty) return s;
      }
    }
    return '';
  }

  /// Parses Zhengfang timetable JSON (`/kbcx/xskbcx_cxXsgrkb.html`).
  static TimetableData parseTimetableJson(
    Map<String, dynamic> json, {
    required String xnm,
    required String xqm,
  }) {
    final xsxx = json['xsxx'] is Map
        ? Map<String, dynamic>.from(json['xsxx'] as Map)
        : <String, dynamic>{};

    final kbList = (json['kbList'] as List?) ??
        (json['items'] as List?) ??
        const <dynamic>[];

    final courses = <CourseItem>[];
    for (final raw in kbList) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final jcs = (item['jcs'] ?? item['jcor'] ?? '1-2').toString();
      final period = ZhengfangBitmask.parsePeriodRange(jcs);
      final zcd = (item['zcd'] ?? '').toString();
      final day = int.tryParse('${item['xqj']}') ?? 1;

      courses.add(
        CourseItem(
          courseId: (item['kch_id'] ?? item['kch'] ?? '').toString(),
          name: (item['kcmc'] ?? '未命名课程').toString().trim(),
          teacher: (item['xm'] ?? '').toString().trim(),
          room: (item['cdmc'] ?? '').toString().trim(),
          campus: (item['xqmc'] ?? '').toString().trim(),
          dayOfWeek: day.clamp(1, 7),
          startPeriod: period.start,
          endPeriod: period.end,
          weeksText: zcd,
          weeks: ZhengfangBitmask.parseWeeksText(zcd),
          credits: (item['xf'] ?? '').toString().trim(),
          courseType: (item['kclb'] ?? item['kcxz'] ?? '').toString().trim(),
          classGroup: (item['jxbmc'] ?? '').toString().trim(),
          examType: (item['khfsmc'] ?? '').toString().trim(),
        ),
      );
    }

    return TimetableData(
      xnm: xnm,
      xqm: xqm,
      studentId: _pickField(xsxx, const ['XH', 'XH_ID', 'XSXH']),
      studentName: _pickField(xsxx, const ['XM', 'XSXM']),
      className: _pickField(xsxx, const ['BJMC', 'BJ', 'XZBMC', 'XZB', 'BJM']),
      college: _pickField(
        xsxx,
        const ['JGMC', 'XYMC', 'BMMC', 'YXMC', 'XY', 'KKXY'],
      ),
      major: _pickField(xsxx, const ['ZYMC', 'ZYFXMC', 'ZYM', 'ZY']),
      gradeYear: _pickField(
        xsxx,
        const ['NJDM_ID', 'NJMC', 'NJ', 'RXNJ', 'DQSZJ'],
      ),
      courses: courses,
      syncedAt: DateTime.now(),
    );
  }

  /// Parses Zhengfang empty classroom JSON along with pagination totals so
  /// callers never lose buildings (like 4号楼) on page 2+.
  static EmptyRoomsPageResult parseEmptyRoomsPage(Map<String, dynamic> json) {
    final rooms = parseEmptyRoomsJson(json);
    final totalCount = int.tryParse(
          '${json['totalResult'] ?? json['totalCount'] ?? json['records'] ?? rooms.length}',
        ) ??
        rooms.length;
    final totalPage = int.tryParse(
          '${json['totalPage'] ?? json['total'] ?? 1}',
        ) ??
        1;
    final currentPage = int.tryParse(
          '${json['currentPage'] ?? json['page'] ?? 1}',
        ) ??
        1;

    return EmptyRoomsPageResult(
      rooms: rooms,
      totalCount: totalCount,
      totalPage: totalPage,
      currentPage: currentPage,
    );
  }

  /// Parses Zhengfang empty classroom JSON (`/cdjy/cdjy_cxKxcdlb.html`).
  static List<EmptyRoomItem> parseEmptyRoomsJson(Map<String, dynamic> json) {
    final items = (json['items'] as List?) ?? const <dynamic>[];
    final rooms = <EmptyRoomItem>[];

    for (final raw in items) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final roomName = (m['cdmc'] ?? m['cdbh'] ?? '').toString().trim();
      if (roomName.isEmpty) continue;

      final room = EmptyRoomItem(
        roomId: (m['cd_id'] ?? m['cdbh'] ?? roomName).toString().trim(),
        roomCode: (m['cdbh'] ?? m['cd_id'] ?? roomName).toString().trim(),
        roomName: roomName,
        building: (m['jxlmc'] ?? m['lh'] ?? '').toString().trim(),
        campus: (m['xqmc'] ?? '').toString().trim(),
        roomType: (m['cdlbmc'] ?? '').toString().trim(),
        seats: int.tryParse('${m['zws'] ?? m['zdskzws'] ?? 0}') ?? 0,
        examSeats: int.tryParse('${m['kszws1'] ?? m['kszws'] ?? 0}') ?? 0,
        floor: (m['lc'] ?? '').toString().trim(),
        department: (m['sybm'] ?? m['glbm'] ?? m['tgbm'] ?? '').toString().trim(),
      );
      if (room.isExcludedClassroom) continue;
      rooms.add(room);
    }
    return rooms;
  }

  /// Parses Zhengfang venue/classroom schedule JSON (`kbList` / `items` / `cdkbList`).
  static List<RoomScheduleEntry> parseRoomScheduleJson(
    Map<String, dynamic> json,
  ) {
    final list = (json['kbList'] as List?) ??
        (json['cdkbList'] as List?) ??
        (json['items'] as List?) ??
        const <dynamic>[];

    final out = <RoomScheduleEntry>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final name = (m['kcmc'] ?? m['kc'] ?? m['jxbmc'] ?? '').toString().trim();
      final jcs = (m['jcs'] ?? m['jcor'] ?? m['jc'] ?? '').toString().trim();
      final day = int.tryParse('${m['xqj'] ?? ''}') ?? 0;
      if (day < 1 || day > 7 || jcs.isEmpty) continue;

      final period = ZhengfangBitmask.parsePeriodRange(jcs);
      final zcd = (m['zcd'] ?? m['zs'] ?? '').toString().trim();
      out.add(
        RoomScheduleEntry(
          dayOfWeek: day,
          startPeriod: period.start,
          endPeriod: period.end,
          courseName: name.isNotEmpty ? name : '已排课程',
          teacher: (m['xm'] ?? m['jsxm'] ?? '').toString().trim(),
          classGroup: (m['jxbmc'] ?? m['bjmc'] ?? '').toString().trim(),
          weeksText: zcd,
          weeks: ZhengfangBitmask.parseWeeksText(zcd),
          isStatusOnly: false,
        ),
      );
    }
    return out;
  }

  /// Parses Zhengfang grades JSON (`/cjcx/cjcx_cxXsgrcj.html`).
  static List<GradeItem> parseGradesJson(Map<String, dynamic> json) {
    final items = (json['items'] as List?) ?? const <dynamic>[];
    final grades = <GradeItem>[];

    for (final raw in items) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final scoreText = (m['cj'] ?? '').toString().trim();
      final numeric = double.tryParse('${m['bfzcj'] ?? ''}') ??
          double.tryParse(scoreText);

      grades.add(
        GradeItem(
          courseId: (m['kch'] ?? m['kch_id'] ?? '').toString().trim(),
          courseName: (m['kcmc'] ?? '未命名课程').toString().trim(),
          xnm: (m['xnmmc'] ?? m['xnm'] ?? '').toString().trim(),
          xqm: (m['xqmmc'] ?? m['xqm'] ?? '').toString().trim(),
          scoreText: scoreText.isNotEmpty ? scoreText : '--',
          numericScore: numeric,
          credit: double.tryParse('${m['xf'] ?? 0}') ?? 0.0,
          gpa: double.tryParse('${m['jd'] ?? 0}') ?? 0.0,
          courseNature: (m['kcxzmc'] ?? '').toString().trim(),
          courseCategory: (m['kclbmc'] ?? '').toString().trim(),
          examNature: (m['ksxz'] ?? '正常考试').toString().trim(),
          teacher: (m['jsxm'] ?? '').toString().trim(),
          college: (m['kkbmmc'] ?? '').toString().trim(),
          regularScore: (m['pscj'] ?? '').toString().trim(),
          finalScore: (m['qmcj'] ?? '').toString().trim(),
          jxbId: (m['jxb_id'] ?? '').toString().trim(),
        ),
      );
    }
    return grades;
  }

  /// Extracts student cohort metadata (`college`, `major`, `className`, `gradeYear`)
  /// embedded on Zhengfang list rows (grades or exams) as a zero-extra-request
  /// fallback when timetable `xsxx` omits fields such as `ZYMC` or `JGMC`.
  static ({String college, String major, String className, String gradeYear})
      extractProfileMetaFromRows(Map<String, dynamic> json) {
    final items = (json['items'] as List?) ?? const <dynamic>[];
    String college = '';
    String major = '';
    String className = '';
    String gradeYear = '';
    for (final raw in items) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      if (college.isEmpty) {
        college = _pickField(m, const ['jgmc', 'xymc', 'yxmc', 'bmmc']);
      }
      if (major.isEmpty) {
        major = _pickField(m, const ['zymc', 'zyfxmc', 'zym']);
      }
      if (className.isEmpty) {
        className = _pickField(m, const ['bj', 'bjmc', 'xzbmc', 'xzb', 'bjm']);
      }
      if (gradeYear.isEmpty) {
        gradeYear = _pickField(m, const ['njdm_id', 'njmc', 'nj', 'rxnj']);
      }
      if (college.isNotEmpty &&
          major.isNotEmpty &&
          className.isNotEmpty &&
          gradeYear.isNotEmpty) {
        break;
      }
    }
    return (
      college: college,
      major: major,
      className: className,
      gradeYear: gradeYear,
    );
  }

  /// Backward-compatible alias for grades row cohort extraction.
  static ({String college, String major, String className, String gradeYear})
      extractProfileMetaFromGradesJson(Map<String, dynamic> json) =>
          extractProfileMetaFromRows(json);

  /// Extracts student cohort metadata embedded on Zhengfang exam rows.
  static ({String college, String major, String className, String gradeYear})
      extractProfileMetaFromExamsJson(Map<String, dynamic> json) =>
          extractProfileMetaFromRows(json);

  /// Parses Zhengfang exam schedule JSON (`/kwgl/kscx_cxXsksxxIndex.html`).
  static List<ExamItem> parseExamsJson(Map<String, dynamic> json) {
    final items = (json['items'] as List?) ?? const <dynamic>[];
    final exams = <ExamItem>[];

    for (final raw in items) {
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);
      final kssj = (m['kssj'] ?? '').toString().trim();
      final parsedTime = ExamItem.parseExamTime(kssj);

      exams.add(
        ExamItem(
          courseId: (m['kch'] ?? m['kch_id'] ?? '').toString().trim(),
          courseName: (m['kcmc'] ?? '未命名考试').toString().trim(),
          examTimeText: kssj.isNotEmpty ? kssj : '时间待公布',
          startTime: parsedTime.start,
          endTime: parsedTime.end,
          campus: (m['cdxqmc'] ?? m['xqmc'] ?? '').toString().trim(),
          room: (m['cdmc'] ?? '考场待公布').toString().trim(),
          seatNumber: (m['zwh'] ?? '').toString().trim(),
          examBatch: (m['ksmc'] ?? '期末考试').toString().trim(),
          examMethod: (m['ksfs'] ?? m['khfs'] ?? '').toString().trim(),
          credits: (m['xf'] ?? '').toString().trim(),
          studentClass: (m['jxbmc'] ?? '').toString().trim(),
          xnm: (m['xnmc'] ?? m['xnm'] ?? '').toString().trim(),
          xqm: (m['xqmmc'] ?? m['xqm'] ?? '').toString().trim(),
        ),
      );
    }

    exams.sort((a, b) {
      if (a.startTime == null && b.startTime == null) return 0;
      if (a.startTime == null) return 1;
      if (b.startTime == null) return -1;
      return a.startTime!.compareTo(b.startTime!);
    });
    return exams;
  }
}
