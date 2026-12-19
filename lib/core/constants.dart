class JwxtConstants {
  static const String appName = '水池';
  static const String appVersion = '2.1.28';
  static const int appBuildNumber = 36;
  static const String schoolName = '河北水利电力学院';
  static const String defaultBaseUrl = 'https://jwxt.hbwe.edu.cn/jwglxt';
  static const String schoolCalendarUrl = 'https://jiaowu.hbwe.edu.cn/xl.htm';
  static const String cetScoreQueryUrl =
      'https://cjcx.neea.edu.cn/html1/folder/21083/9970-1.htm';
  static const String cetScoreHistoryUrl =
      'https://cjcx.neea.edu.cn/html1/folder/21033/653-1.htm';
  static const String cetExamRegisterUrl = 'https://cet-bm.neea.edu.cn/';
  static const String zq2keWebUrl = 'https://frant.zq2ke.com/#/home';
  static const String zq2keMineUrl = 'https://frant.zq2ke.com/#/mine';
  static const String zq2keLoginUrl = 'https://frant.zq2ke.com/#/login';
  static const String zq2keProjectReportUrl = 'https://frant.zq2ke.com/#/projectReport';
  static const String zq2keProjectRecordUrl = 'https://frant.zq2ke.com/#/projectRecord';
  static const String zq2kePointsListUrl = 'https://frant.zq2ke.com/#/pointsList';
  static const String zq2keSignInUrl = 'https://frant.zq2ke.com/#/signIn';
  static const String zq2keApiBaseUrl = 'https://api.zq2ke.com';
  static const String logoAssetPath = 'assets/images/shuichi_logo.png';

  // 水池中心 (Hub) & Cloudflare Worker + D1 cloud service endpoints
  static const String githubRepoUrl = 'https://github.com/Yyyy-tag/pool';
  static const String feedbackUrl =
      'https://github.com/Yyyy-tag/pool/issues/new/choose';
  static const String releasesUrl = 'https://github.com/Yyyy-tag/pool/releases';
  static const String githubLatestReleaseApiUrl =
      'https://api.github.com/repos/Yyyy-tag/pool/releases/latest';

  /// Default China-accessible GitHub Release APK download mirror prefix.
  static const String defaultDownloadMirrorPrefix = 'https://ghfast.top/';

  /// Production Cloudflare Worker custom domain (direct HTTPS in Mainland China).
  /// Still overridable at build time via `--dart-define=SHUICHI_API_BASE=...`.
  static const String defaultCloudApiBaseUrl = 'https://hbwepool.kdns.fr';

  static const String _envCloudApiBaseUrl = String.fromEnvironment(
    'SHUICHI_API_BASE',
    defaultValue: '',
  );

  static String get cloudApiBaseUrl => _envCloudApiBaseUrl.trim().isNotEmpty
      ? _envCloudApiBaseUrl.trim()
      : defaultCloudApiBaseUrl;

  static bool get hasCloudApi => cloudApiBaseUrl.isNotEmpty;

  // Standard Zhengfang JWGLXT v9 paths
  static const String loginPagePath = '/xtgl/login_slogin.html';
  static const String publicKeyPath = '/xtgl/login_getPublicKey.html';
  static const String captchaPath = '/kaptcha';
  static const String indexMenuPath = '/xtgl/index_initMenu.html';

  // Default module endpoints & gnmkdm (dynamically overridden from index_initMenu when available)
  static const String timetableIndexPath = '/kbcx/xskbcx_cxXskbcxIndex.html';
  static const String timetableApiPath = '/kbcx/xskbcx_cxXsgrkb.html';
  static const String timetableFallbackApiPath = '/kbcx/xskbcx_cxXsKb.html';
  static const String defaultTimetableGnmkdm = 'N2151';

  static const String emptyRoomIndexPath = '/cdjy/cdjy_cxKxcdlb.html';
  static const String emptyRoomApiPath = '/cdjy/cdjy_cxKxcdlb.html';
  static const String defaultEmptyRoomGnmkdm = 'N2155';

  static const String gradesIndexPath = '/cjcx/cjcx_cxDgXscj.html';
  static const String gradesApiPath = '/cjcx/cjcx_cxXsgrcj.html';
  static const String gradesFallbackApiPath = '/cjcx/cjcx_cxDgXscj.html';
  static const String defaultGradesGnmkdm = 'N305005';

  static const String examsIndexPath = '/kwgl/kscx_cxXsksxxIndex.html';
  static const String examsApiPath = '/kwgl/kscx_cxXsksxxIndex.html';
  static const String defaultExamsGnmkdm = 'N358105';

  static const String defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';

  /// Standard Zhengfang semester codes (xqm):
  /// '3' = 第1学期 (Fall / 上学期), '12' = 第2学期 (Spring / 下学期), '16' = 第3学期 (Summer)
  static const Map<String, String> semesterNames = {
    '3': '上学期',
    '1': '上学期',
    '12': '下学期',
    '2': '下学期',
    '16': '短学期',
  };

  static const List<String> _gradeYearLabels = [
    '大一',
    '大二',
    '大三',
    '大四',
    '大五',
    '大六',
  ];

  /// Infers a student's 4-digit enrollment year (e.g. `2024`) from gradeYear,
  /// studentId (`2024010815`), or className (`水工2402班`).
  static int? inferEnrollmentYear({
    String? gradeYear,
    String? studentId,
    String? className,
  }) {
    int? parseValidYear(int? y) =>
        (y != null && y >= 2010 && y <= 2045) ? y : null;

    if (gradeYear != null && gradeYear.trim().isNotEmpty) {
      final m = RegExp(r'(20\d{2})').firstMatch(gradeYear);
      final y = parseValidYear(int.tryParse(m?.group(1) ?? ''));
      if (y != null) return y;
    }

    if (studentId != null && studentId.trim().isNotEmpty) {
      final trimmed = studentId.trim();
      final m4 = RegExp(r'^(20\d{2})').firstMatch(trimmed);
      final y4 = parseValidYear(int.tryParse(m4?.group(1) ?? ''));
      if (y4 != null) return y4;
    }

    if (className != null && className.trim().isNotEmpty) {
      final cls = className.trim();
      final m4 = RegExp(r'(20[1-3]\d)').firstMatch(cls);
      final y4 = parseValidYear(int.tryParse(m4?.group(1) ?? ''));
      if (y4 != null) return y4;
      // Leading 2-digit year e.g. "24级土木1班", "24软件工程1班"
      final mLead = RegExp(r'^\s*([1-3]\d)(?:级|[\u4e00-\u9fa5])').firstMatch(cls);
      if (mLead != null) {
        final yLead = parseValidYear(2000 + (int.tryParse(mLead.group(1)!) ?? 0));
        if (yLead != null) return yLead;
      }
      // 2-digit year + 2-digit class no e.g. "水工2402班", "土木2301"
      final m2 = RegExp(r'(?:^|[^\d])([1-3]\d)\d{2}(?:[^\d]|$)').firstMatch(cls);
      if (m2 != null) {
        final y2 = parseValidYear(2000 + (int.tryParse(m2.group(1)!) ?? 0));
        if (y2 != null) return y2;
      }
      // 2-digit year + separator + class no e.g. "计算机24-1班", "软工24(1)"
      final mSep =
          RegExp(r'(?:^|[^\d])([1-3]\d)[-_.(（]\d{1,2}[)）]?班?').firstMatch(cls);
      if (mSep != null) {
        final ySep = parseValidYear(2000 + (int.tryParse(mSep.group(1)!) ?? 0));
        if (ySep != null) return ySep;
      }
      // 2-digit year + 1-digit class no after Chinese name e.g. "水工241班"
      final m3 = RegExp(r'[\u4e00-\u9fa5]([2-3]\d)[1-9]班?$').firstMatch(cls);
      if (m3 != null) {
        final y3 = parseValidYear(2000 + (int.tryParse(m3.group(1)!) ?? 0));
        if (y3 != null) return y3;
      }
    }

    return null;
  }

  /// Computes default academic year (xnm) and semester (xqm) for a given date.
  static ({String xnm, String xqm}) defaultTermForDate(DateTime date) {
    if (date.month >= 8) {
      return (xnm: '${date.year}', xqm: '3');
    } else if (date.month >= 2) {
      return (xnm: '${date.year - 1}', xqm: '12');
    } else {
      return (xnm: '${date.year - 1}', xqm: '3');
    }
  }

  /// Generates selectable academic terms strictly from enrollment to graduation
  /// (e.g. 大一上学期 .. 大四下学期 for a 4-year undergraduate cohort).
  static List<AcademicTerm> availableTerms({
    int? enrollmentYear,
    DateTime? referenceDate,
    int programYears = 4,
  }) {
    final now = referenceDate ?? DateTime.now();
    final currentAcademicYear = now.month >= 8 ? now.year : now.year - 1;
    final startYear = enrollmentYear ?? (currentAcademicYear - (programYears - 1));
    var endYear = startYear + programYears - 1;
    if (enrollmentYear != null &&
        currentAcademicYear > endYear &&
        currentAcademicYear <= startYear + 5) {
      endYear = currentAcademicYear;
    }

    final terms = <AcademicTerm>[];
    for (int y = startYear; y <= endYear; y++) {
      terms.add(AcademicTerm(xnm: '$y', xqm: '3'));
      terms.add(AcademicTerm(xnm: '$y', xqm: '12'));
    }
    return terms;
  }

  /// Shared calendar month helper: returns the month of [referenceDate] if it falls
  /// within the week `[weekMonday .. weekMonday + 6]`, otherwise returns the month of
  /// whichever weekday in that week is closest to [referenceDate].
  static int monthClosestTo(DateTime referenceDate, DateTime weekMonday) {
    final ref = DateTime(referenceDate.year, referenceDate.month, referenceDate.day);
    final mon = DateTime(weekMonday.year, weekMonday.month, weekMonday.day);
    final sun = mon.add(const Duration(days: 6));
    if (ref.isBefore(mon)) return mon.month;
    if (ref.isAfter(sun)) return sun.month;
    return ref.month;
  }
}

class AcademicTerm {
  final String xnm; // e.g. '2024' or '2024-2025' -> 2024-2025学年
  final String xqm; // '3'/'1' (上学期), '12'/'2' (下学期), '16' (短学期), or '' (all)

  const AcademicTerm({required this.xnm, required this.xqm});

  int? get startYear {
    final m = RegExp(r'(\d{4})').firstMatch(xnm);
    return m != null ? int.tryParse(m.group(1)!) : null;
  }

  String get yearLabel {
    final y = startYear;
    if (y == null) return xnm;
    return '$y-${y + 1}';
  }

  String get semesterLabel {
    if (xqm.isEmpty) return '全学年';
    return JwxtConstants.semesterNames[xqm.trim()] ?? '第$xqm学期';
  }

  /// Traditional numeric display name (e.g. `2024-2025 上学期` or `全部学期`).
  String get displayName {
    if (xnm.isEmpty && xqm.isEmpty) return '全部学期';
    return '$yearLabel $semesterLabel';
  }

  /// Student-friendly grade display name (e.g. `大一上学期`, `大二下学期`),
  /// falling back to [displayName] if [enrollmentYear] is unavailable or out of range.
  String gradeDisplayName({int? enrollmentYear}) {
    if (xnm.isEmpty && xqm.isEmpty) return '全部学期';
    final y = startYear;
    if (enrollmentYear != null && y != null) {
      final idx = y - enrollmentYear;
      if (idx >= 0 && idx < JwxtConstants._gradeYearLabels.length) {
        return '${JwxtConstants._gradeYearLabels[idx]}$semesterLabel';
      }
    }
    return displayName;
  }

  @override
  bool operator ==(Object other) =>
      other is AcademicTerm && other.xnm == xnm && other.xqm == xqm;

  @override
  int get hashCode => Object.hash(xnm, xqm);

  Map<String, dynamic> toJson() => {'xnm': xnm, 'xqm': xqm};

  factory AcademicTerm.fromJson(Map<String, dynamic> json) => AcademicTerm(
        xnm: (json['xnm'] ?? '').toString(),
        xqm: (json['xqm'] ?? '').toString(),
      );
}

/// Zero-dependency time & byte-size formatters replacing `package:intl`.
class ShuichiTimeFormat {
  static String _two(int n) => n.toString().padLeft(2, '0');

  static String hhmm(DateTime dt) => '${_two(dt.hour)}:${_two(dt.minute)}';

  static String hhmmss(DateTime dt) =>
      '${_two(dt.hour)}:${_two(dt.minute)}:${_two(dt.second)}';

  static String yyyyMmDd(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-${_two(dt.month)}-${_two(dt.day)}';

  static String mmDdCn(DateTime dt) => '${_two(dt.month)}月${_two(dt.day)}日';

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024 * 1024) {
      final kb = bytes / 1024.0;
      return '${kb < 0.1 ? 0.1 : kb.toStringAsFixed(kb >= 100 ? 0 : 1)} KB';
    }
    return '${(bytes / (1024.0 * 1024.0)).toStringAsFixed(1)} MB';
  }
}

class ShuichiAvatarOption {
  final String id;
  final String assetPath;
  final bool isDuck;

  const ShuichiAvatarOption({
    required this.id,
    required this.assetPath,
    required this.isDuck,
  });
}

/// Curated TelegramAnimatedEmoji vector animations (11 classic emojis + 7 ducks)
/// stored in original GZIP-compressed `.tgs` Lottie vector format (275 KB total,
/// native 60/120fps max frame rate, exact Telegram speed, pure transparent alpha).
class ShuichiAvatars {
  static const String defaultId = 'emoji_17';

  static const List<ShuichiAvatarOption> emojis = [
    ShuichiAvatarOption(id: 'emoji_17', assetPath: 'assets/avatars/emoji_17.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_23', assetPath: 'assets/avatars/emoji_23.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_48', assetPath: 'assets/avatars/emoji_48.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_54', assetPath: 'assets/avatars/emoji_54.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_65', assetPath: 'assets/avatars/emoji_65.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_123', assetPath: 'assets/avatars/emoji_123.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_130', assetPath: 'assets/avatars/emoji_130.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_128', assetPath: 'assets/avatars/emoji_128.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_207', assetPath: 'assets/avatars/emoji_207.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_218', assetPath: 'assets/avatars/emoji_218.tgs', isDuck: false),
    ShuichiAvatarOption(id: 'emoji_237', assetPath: 'assets/avatars/emoji_237.tgs', isDuck: false),
  ];

  static const List<ShuichiAvatarOption> ducks = [
    ShuichiAvatarOption(id: 'duck_2', assetPath: 'assets/avatars/duck_2.tgs', isDuck: true),
    ShuichiAvatarOption(id: 'duck_6', assetPath: 'assets/avatars/duck_6.tgs', isDuck: true),
    ShuichiAvatarOption(id: 'duck_8', assetPath: 'assets/avatars/duck_8.tgs', isDuck: true),
    ShuichiAvatarOption(id: 'duck_11', assetPath: 'assets/avatars/duck_11.tgs', isDuck: true),
    ShuichiAvatarOption(id: 'duck_12', assetPath: 'assets/avatars/duck_12.tgs', isDuck: true),
    ShuichiAvatarOption(id: 'duck_19', assetPath: 'assets/avatars/duck_19.tgs', isDuck: true),
    ShuichiAvatarOption(id: 'duck_20', assetPath: 'assets/avatars/duck_20.tgs', isDuck: true),
  ];

  static const List<ShuichiAvatarOption> all = [...emojis, ...ducks];

  static String normalizeId(String? raw) {
    final trimmed = (raw ?? '').trim();
    for (final item in all) {
      if (item.id == trimmed) return item.id;
    }
    return defaultId;
  }

  static String assetFor(String? id) {
    final norm = normalizeId(id);
    for (final item in all) {
      if (item.id == norm) return item.assetPath;
    }
    return all.first.assetPath;
  }
}
