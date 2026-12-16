import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/constants.dart';
import '../models/models.dart';

class Zq2keAuthExpiredException implements Exception {
  final String message;
  Zq2keAuthExpiredException([this.message = '中青二课登录已过期，请重新登录']);
  @override
  String toString() => message;
}

/// Real-time API client for 中青二课 (`https://api.zq2ke.com`).
/// Verified directly against `frant.zq2ke.com` H5 production bundles:
/// - Auth token stored inside `localStorage["userInfo"]` -> `{ token, user }`
/// - Header: `Authorization: <raw_token>` (NO "Bearer " prefix!)
/// - Core endpoints:
///   - `GET /app/h5/info` -> `user.userName` (姓名), `user.userNo` (学号)
///   - `GET /app/h5/dict/type/list` + `/app/h5/dict/data/list/{id}` -> 单位管理 (`学分`/`学时`)
///   - `GET /app/h5/student/creditDetails` -> `oneScore`, `twoScore`, `invalidScore`,
///     `creditCategoryDetailsList` (`categoryId`, `categoryName`, `actualCreditScore`,
///     `actualCredit`, `requiredCreditScore`, `invalidCredit`, `qualified`, `childList`)
///   - `GET /app/h5/studentTranscript/type/grades` -> per-category score sources
///     (`categoryId`, `bizType`, `historyMarkSource`, `typeFullName`, `bizName`,
///     `remark`, `obtainingTime`, `type`, `credit`, `invalidCredit`)
///   - `GET /app/h5/creditRecord/page` -> global credit records fallback
///   - `GET /app/h5/projectApplication/declarationRecords?studentNo=...`
class Zq2keClient {
  late final Dio _dio;

  Zq2keClient() {
    _dio = Dio(
      BaseOptions(
        baseUrl: JwxtConstants.zq2keApiBaseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 15),
        headers: {
          'User-Agent': JwxtConstants.defaultUserAgent,
          'Accept': 'application/json, text/plain, */*',
          'Content-Type': 'application/json',
          'Origin': 'https://frant.zq2ke.com',
          'Referer': 'https://frant.zq2ke.com/',
        },
      ),
    );
  }

  /// Official `commonMaps.creditType` + `points-type` source dropdown mapping.
  static const Map<int, String> bizTypeLabels = {
    0: '历史成绩',
    1: '报名活动',
    2: '项目申报',
    3: '奖惩记录',
    4: '志愿时数',
    5: '主题活动',
    6: '签到活动',
    7: '在线考试',
    8: '社会实践',
  };

  /// Formats the human-readable credit source label matching `points-type` H5.
  static String formatSourceLabel(int? bizType, int? historyMarkSource) {
    if (bizType == null) return '';
    final base = bizTypeLabels[bizType] ?? '其他来源';
    if (bizType == 0) {
      if (historyMarkSource == 0) return '$base(活动参与)';
      if (historyMarkSource == 1) return '$base(项目申报)';
    }
    return base;
  }

  /// Extracts raw auth token from `localStorage` snapshot captured from `frant.zq2ke.com`.
  /// Primary location is Pinia store `localStorage["userInfo"]` -> `{"token": "..."}`.
  static String? extractTokenFromStorage(Map<String, dynamic> storage) {
    final userInfoTok = _unwrapTokenValue(storage['userInfo']);
    if (userInfoTok != null && userInfoTok.length >= 12) return userInfoTok;

    const preferredKeys = [
      'token',
      'Token',
      'Admin-Token',
      'Authorization',
      'access_token',
      'accessToken',
      'satoken',
    ];
    for (final k in preferredKeys) {
      final v = _unwrapTokenValue(storage[k]);
      if (v != null && v.length >= 12) return v;
    }
    for (final entry in storage.entries) {
      final k = entry.key.toLowerCase();
      if (k.contains('token') || k.contains('auth') || k.contains('user')) {
        final v = _unwrapTokenValue(entry.value);
        if (v != null && v.length >= 12) return v;
      }
    }
    return null;
  }

  /// Extracts student ID (`userNo` / `studentNo`) from Pinia `userInfo`.
  static String extractStudentNoFromStorage(Map<String, dynamic> storage) {
    final raw = storage['userInfo'];
    if (raw == null) return '';
    try {
      final map = raw is Map
          ? Map<String, dynamic>.from(raw)
          : Map<String, dynamic>.from(jsonDecode(raw.toString()) as Map);
      final user = map['user'] is Map
          ? Map<String, dynamic>.from(map['user'] as Map)
          : map;
      for (final k in ['userNo', 'studentNo', 'sno', 'account', 'code']) {
        final v = (user[k] ?? '').toString().trim();
        if (v.isNotEmpty) return v;
      }
      // Some older responses put student number in userName if all digits
      final maybeNo = (user['userName'] ?? '').toString().trim();
      if (RegExp(r'^\d{6,}$').hasMatch(maybeNo)) return maybeNo;
    } catch (_) {}
    return '';
  }

  static String? _unwrapTokenValue(dynamic raw) {
    if (raw == null) return null;
    if (raw is Map) {
      for (final key in ['token', 'access_token', 'accessToken', 'value']) {
        final nested = _unwrapTokenValue(raw[key]);
        if (nested != null) return nested;
      }
      return null;
    }
    var s = raw.toString().trim();
    if (s.isEmpty) return null;
    if (s.startsWith('{') && s.endsWith('}')) {
      try {
        final decoded = jsonDecode(s);
        if (decoded is Map) return _unwrapTokenValue(decoded);
      } catch (_) {}
    }
    if (s.startsWith('"') && s.endsWith('"') && s.length > 2) {
      s = s.substring(1, s.length - 1);
    }
    if (s.startsWith('Bearer ')) {
      s = s.substring(7).trim();
    }
    return s.isEmpty ? null : s;
  }

  /// Exact header required by `https://api.zq2ke.com` (`Authorization: <rawToken>`).
  Map<String, String> _authHeaders(String token) => {
        'Authorization': token,
      };

  Future<Map<String, dynamic>?> _safeGet(
    String path,
    String token, {
    Map<String, dynamic>? queryParameters,
  }) async {
    try {
      final res = await _dio.get<dynamic>(
        path,
        queryParameters: queryParameters,
        options: Options(
          headers: _authHeaders(token),
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if (res.statusCode == 401) {
        throw Zq2keAuthExpiredException();
      }
      if (res.statusCode != 200) return null;
      final data = res.data;
      Map<String, dynamic>? map;
      if (data is Map) {
        map = Map<String, dynamic>.from(data);
      } else if (data is String && data.trimLeft().startsWith('{')) {
        map = Map<String, dynamic>.from(jsonDecode(data) as Map);
      }
      if (map != null) {
        final code = int.tryParse('${map['code'] ?? 200}');
        if (code == 401) throw Zq2keAuthExpiredException();
      }
      return map;
    } on Zq2keAuthExpiredException {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  /// Resolves the school's configured credit unit (`学分` vs `学时`+`学分`).
  Future<({String unitLabel, bool isDualUnit})> _fetchUnitConfig(
    String token,
  ) async {
    try {
      final typesJson = await _safeGet('/app/h5/dict/type/list', token);
      final types = typesJson?['data'];
      if (types is List) {
        dynamic unitDictId;
        for (final item in types) {
          if (item is Map && '${item['name'] ?? ''}'.trim() == '单位管理') {
            unitDictId = item['id'];
            break;
          }
        }
        if (unitDictId != null) {
          final dataJson =
              await _safeGet('/app/h5/dict/data/list/$unitDictId', token);
          final vals = dataJson?['data'];
          if (vals is List && vals.isNotEmpty) {
            final u1 = '${(vals[0] as Map)['dictValue'] ?? ''}'.trim();
            final u2 = vals.length > 1
                ? '${(vals[1] as Map)['dictValue'] ?? ''}'.trim()
                : u1;
            final effective = u2.isNotEmpty ? u2 : (u1.isNotEmpty ? u1 : '学分');
            final isDual = u1.isNotEmpty && u2.isNotEmpty && u1 != u2;
            return (unitLabel: effective, isDualUnit: isDual);
          }
        }
      }
    } on Zq2keAuthExpiredException {
      rethrow;
    } catch (_) {}
    return (unitLabel: '学分', isDualUnit: false);
  }

  /// Fetches live Second Class credits (`必修`/`选修` + sub-categories),
  /// per-category score source records (`studentTranscript/type/grades` + fallback `creditRecord/page`),
  /// and submitted project declarations.
  Future<SecondClassData> fetchDashboard(
    String token, {
    String studentNoHint = '',
  }) async {
    final infoFuture = _safeGet('/app/h5/info', token);
    final detailsFuture = _safeGet('/app/h5/student/creditDetails', token);
    final recordFuture = _safeGet(
      '/app/h5/creditRecord/page',
      token,
      queryParameters: {'pageNum': 1, 'pageSize': 100},
    );
    final unitFuture = _fetchUnitConfig(token);

    final infoJson = await infoFuture;
    final creditDetailsJson = await detailsFuture;
    final creditRecordJson = await recordFuture;
    final unitCfg = await unitFuture;

    String studentName = '';
    String studentNo = studentNoHint;
    double infoFallbackScore = 0;
    if (infoJson != null) {
      final d = infoJson['data'] is Map
          ? Map<String, dynamic>.from(infoJson['data'] as Map)
          : infoJson;
      final user = d['user'] is Map
          ? Map<String, dynamic>.from(d['user'] as Map)
          : d;
      studentName =
          (user['realName'] ?? user['nickName'] ?? user['userName'] ?? user['name'] ?? '')
              .toString()
              .trim();
      final fetchedNo =
          (user['userNo'] ?? user['studentNo'] ?? user['sno'] ?? '')
              .toString()
              .trim();
      if (fetchedNo.isNotEmpty) studentNo = fetchedNo;
      infoFallbackScore = _firstDouble(d, const ['score', 'credit']);
      if (infoFallbackScore <= 0) {
        infoFallbackScore = _firstDouble(user, const ['score', 'credit']);
      }
    }

    final parsedCredits = parseCreditDetails(
      creditDetailsJson ?? const {},
      preferSecondUnit: unitCfg.isDualUnit,
    );

    // Parallel stage 2: fetch detailed category score sources for each group + declarations
    final groupIds = parsedCredits.groups
        .map((g) => g.categoryId)
        .where((id) => id.isNotEmpty)
        .toList();

    final groupRecordsFuture = Future.wait<List<SecondClassRecord>>(
      groupIds.map(
        (catId) => fetchCategoryRecords(token, categoryId: catId),
      ),
    );

    final declFuture = studentNo.isNotEmpty
        ? _safeGet(
            '/app/h5/projectApplication/declarationRecords',
            token,
            queryParameters: {
              'studentNo': studentNo,
              'pageNum': 1,
              'pageSize': 50,
            },
          )
        : Future<Map<String, dynamic>?>.value(null);

    final groupRecordLists = await groupRecordsFuture;
    final declJson = await declFuture;

    final declarations = declJson != null
        ? parseDeclarations(declJson)
        : const <SecondClassDeclaration>[];

    final globalRecords = parseRecords(creditRecordJson ?? const {});
    final mergedRecords = mergeRecords([
      for (final list in groupRecordLists) ...list,
    ], globalRecords);

    double total = parsedCredits.totalScore;
    if (total <= 0 && parsedCredits.groups.isNotEmpty) {
      total = parsedCredits.groups.fold<double>(0, (sum, g) => sum + g.score);
    }
    if (total <= 0 && infoFallbackScore > 0) {
      total = infoFallbackScore;
    }
    if (total <= 0 && mergedRecords.isNotEmpty) {
      total = mergedRecords.fold<double>(
        0,
        (sum, r) => sum + (r.isAddition ? r.score : -r.score),
      );
    }

    double target = parsedCredits.targetScore;
    if (target <= 0 && parsedCredits.groups.isNotEmpty) {
      target = parsedCredits.groups
          .fold<double>(0, (sum, g) => sum + g.requiredScore);
    }
    if (target <= 0) target = 5.0;

    return SecondClassData(
      studentName: studentName,
      studentNo: studentNo,
      totalScore: double.parse(total.toStringAsFixed(2)),
      targetScore: double.parse(target.toStringAsFixed(2)),
      invalidScore: double.parse(parsedCredits.invalidScore.toStringAsFixed(2)),
      unitLabel: unitCfg.unitLabel,
      groups: parsedCredits.groups,
      records: mergedRecords,
      declarations: declarations,
      syncedAt: DateTime.now(),
    );
  }

  /// Fetches live per-category credit source records from
  /// `GET /app/h5/studentTranscript/type/grades` (automatically paginates).
  Future<List<SecondClassRecord>> fetchCategoryRecords(
    String token, {
    required String categoryId,
    int? bizType,
    int maxPages = 5,
  }) async {
    if (categoryId.trim().isEmpty) return const [];
    const pageSize = 100;
    final all = <SecondClassRecord>[];

    for (int page = 1; page <= maxPages; page++) {
      final res = await _safeGet(
        '/app/h5/studentTranscript/type/grades',
        token,
        queryParameters: {
          'categoryId': categoryId,
          'bizType': bizType?.toString() ?? '',
          'pageNum': page,
          'pageSize': pageSize,
        },
      );
      if (res == null) break;
      final pageItems = parseRecords(res, fallbackCategoryId: categoryId);
      if (pageItems.isEmpty) break;
      all.addAll(pageItems);
      if (pageItems.length < pageSize) break;
    }

    all.sort((a, b) => b.date.compareTo(a.date));
    return all;
  }

  /// Merges per-category records (preferred, always carry `typeFullName` like `必修-美育实践`)
  /// with global `creditRecord/page` fallback records, deduplicating cleanly.
  static List<SecondClassRecord> mergeRecords(
    List<SecondClassRecord> primary,
    List<SecondClassRecord> fallback,
  ) {
    final seenIds = <String>{};
    final seenSignatures = <String>{};
    final merged = <SecondClassRecord>[];

    void addIfNew(SecondClassRecord rec) {
      final hasRealId = rec.id.isNotEmpty &&
          rec.id != rec.title &&
          !rec.id.contains('|');
      final sig =
          '${rec.date}|${rec.score.toStringAsFixed(2)}|${rec.isAddition}|${rec.title}|${rec.source}';
      if (hasRealId) {
        if (seenIds.contains(rec.id)) return;
        seenIds.add(rec.id);
        seenSignatures.add(sig);
        merged.add(rec);
      } else {
        if (seenSignatures.contains(sig)) return;
        seenSignatures.add(sig);
        merged.add(rec);
      }
    }

    for (final r in primary) {
      addIfNew(r);
    }
    for (final r in fallback) {
      addIfNew(r);
    }

    merged.sort((a, b) => b.date.compareTo(a.date));
    return merged;
  }

  /// Parses `/app/h5/student/creditDetails` JSON (`oneScore`, `twoScore`, `invalidScore`,
  /// `creditCategoryDetailsList` -> `必修`/`选修` + `childList`).
  static ({
    double totalScore,
    double targetScore,
    double invalidScore,
    List<SecondClassGroup> groups,
  }) parseCreditDetails(
    Map<String, dynamic> json, {
    bool preferSecondUnit = false,
  }) {
    final root = json['data'] is Map
        ? Map<String, dynamic>.from(json['data'] as Map)
        : json;

    final totalKeys = preferSecondUnit
        ? const ['twoScore', 'oneScore', 'totalScore', 'totalCredit', 'allScore', 'score']
        : const ['oneScore', 'twoScore', 'totalScore', 'totalCredit', 'allScore', 'score'];

    double total = _firstPositiveOrPresentDouble(root, totalKeys);
    final invalidScore = _firstDouble(root, const ['invalidScore', 'invalidCredit']);

    final rawGroups = (root['creditCategoryDetailsList'] as List?) ??
        (root['categoryDetailsList'] as List?) ??
        (root['list'] as List?) ??
        const <dynamic>[];

    final scoreKeys = preferSecondUnit
        ? const [
            'actualCreditScore',
            'score',
            'hasScore',
            'getScore',
            'credit',
            'hasCredit',
            'actualCredit',
            'oneScore',
            'totalScore',
            'value',
          ]
        : const [
            'actualCreditScore',
            'actualCredit',
            'score',
            'hasScore',
            'getScore',
            'credit',
            'hasCredit',
            'oneScore',
            'totalScore',
            'value',
          ];

    const reqKeys = [
      'requiredCreditScore',
      'requiredCredit',
      'minScore',
      'lowestScore',
      'requireScore',
      'requiredScore',
      'minCredit',
      'needScore',
      'targetScore',
      'demandCredit',
      'schoolMinScore',
    ];

    final groups = <SecondClassGroup>[];
    double targetSum = 0;

    for (final item in rawGroups) {
      if (item is! Map) continue;
      final g = Map<String, dynamic>.from(item);
      final name = (g['categoryName'] ??
              g['name'] ??
              g['typeName'] ??
              g['classifyName'] ??
              '')
          .toString()
          .trim();
      if (name.isEmpty) continue;

      final gId = (g['categoryId'] ?? g['id'] ?? '').toString().trim();
      final gScore = preferSecondUnit
          ? _firstDouble(g, scoreKeys)
          : _firstPositiveOrPresentDouble(g, scoreKeys);
      final hasExplicitGReq = _hasAnyNumericKey(g, reqKeys);
      final gReq = _firstDouble(g, reqKeys);
      final gInvalid = _firstDouble(g, const ['invalidCredit', 'invalidScore']);
      final gQualified = g['qualified'] is bool ? g['qualified'] as bool : null;

      final isRequiredGroup = name.contains('必修');
      final isElectiveGroup = name.contains('选修');

      final rawChildren = (g['childList'] as List?) ??
          (g['children'] as List?) ??
          (g['detailList'] as List?) ??
          const <dynamic>[];

      final children = <SecondClassCategory>[];
      for (final child in rawChildren) {
        if (child is! Map) continue;
        final c = Map<String, dynamic>.from(child);
        final cName = (c['categoryName'] ??
                c['name'] ??
                c['typeName'] ??
                c['classifyName'] ??
                '')
            .toString()
            .trim();
        if (cName.isEmpty) continue;

        final cId = (c['categoryId'] ?? c['id'] ?? '').toString().trim();
        final cScore = preferSecondUnit
            ? _firstDouble(c, scoreKeys)
            : _firstPositiveOrPresentDouble(c, scoreKeys);
        final cReq = isRequiredGroup
            ? 1.0
            : (isElectiveGroup ? 0.0 : _firstDouble(c, reqKeys));
        final cInvalid = _firstDouble(c, const ['invalidCredit', 'invalidScore']);
        final cQualified = isRequiredGroup
            ? cScore >= 1.0
            : (isElectiveGroup
                ? null
                : (c['qualified'] is bool ? c['qualified'] as bool : null));

        children.add(
          SecondClassCategory(
            categoryId: cId,
            name: cName,
            score: double.parse(cScore.toStringAsFixed(2)),
            targetScore: double.parse(cReq.toStringAsFixed(2)),
            invalidCredit: double.parse(cInvalid.toStringAsFixed(2)),
            qualified: cQualified,
          ),
        );
      }

      final resolvedScore = gScore > 0
          ? gScore
          : children.fold<double>(0, (s, e) => s + e.score);
      final resolvedReq = isRequiredGroup
          ? (children.isNotEmpty
              ? children.length.toDouble()
              : (hasExplicitGReq && gReq > 0 ? gReq : 4.0))
          : (isElectiveGroup
              ? 1.0
              : (hasExplicitGReq
                  ? gReq
                  : children.fold<double>(0, (s, e) => s + e.targetScore)));
      final resolvedQualified = isRequiredGroup
          ? (children.isNotEmpty
              ? children.every((e) => e.score >= 1.0)
              : resolvedScore >= resolvedReq)
          : (isElectiveGroup ? resolvedScore >= 1.0 : gQualified);

      targetSum += resolvedReq;
      groups.add(
        SecondClassGroup(
          categoryId: gId,
          name: name,
          score: double.parse(resolvedScore.toStringAsFixed(2)),
          requiredScore: double.parse(resolvedReq.toStringAsFixed(2)),
          invalidCredit: double.parse(gInvalid.toStringAsFixed(2)),
          qualified: resolvedQualified,
          children: children,
        ),
      );
    }

    if (total <= 0 && groups.isNotEmpty) {
      total = groups.fold<double>(0, (sum, g) => sum + g.score);
    }

    return (
      totalScore: double.parse(total.toStringAsFixed(2)),
      targetScore: double.parse(targetSum.toStringAsFixed(2)),
      invalidScore: double.parse(invalidScore.toStringAsFixed(2)),
      groups: groups,
    );
  }

  static bool _hasAnyNumericKey(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final raw = map[k];
      if (raw != null && double.tryParse('$raw') != null) return true;
    }
    return false;
  }

  static double _firstDouble(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final raw = map[k];
      if (raw == null) continue;
      final v = double.tryParse('$raw');
      if (v != null) return v;
    }
    return 0.0;
  }

  static double _firstPositiveOrPresentDouble(
    Map<String, dynamic> map,
    List<String> keys,
  ) {
    double? firstNumeric;
    for (final k in keys) {
      final raw = map[k];
      if (raw == null) continue;
      final v = double.tryParse('$raw');
      if (v != null) {
        firstNumeric ??= v;
        if (v > 0) return v;
      }
    }
    return firstNumeric ?? 0.0;
  }

  static String _formatDate(dynamic raw) {
    if (raw == null) return '';
    if (raw is num) {
      final ms = raw > 100000000000 ? raw.toInt() : (raw.toInt() * 1000);
      final dt = DateTime.fromMillisecondsSinceEpoch(ms);
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }
    final s = raw.toString().trim();
    if (s.isEmpty) return '';
    final asInt = int.tryParse(s);
    if (asInt != null && s.length >= 10) {
      final ms = asInt > 100000000000 ? asInt : asInt * 1000;
      final dt = DateTime.fromMillisecondsSinceEpoch(ms);
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
    }
    if (s.length >= 10 && RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(s)) {
      return s.substring(0, 10);
    }
    return s;
  }

  /// Parses `/app/h5/studentTranscript/type/grades` AND `/app/h5/creditRecord/page` records.
  static List<SecondClassRecord> parseRecords(
    Map<String, dynamic> json, {
    String fallbackCategoryId = '',
  }) {
    final dynamic payload = json['data'] ?? json['rows'] ?? json['list'] ?? json;
    List<dynamic>? rawList;
    if (payload is List) {
      rawList = payload;
    } else if (payload is Map) {
      for (final k in ['rows', 'records', 'list', 'items']) {
        if (payload[k] is List) {
          rawList = payload[k] as List;
          break;
        }
      }
    }
    if (rawList == null) return const [];

    final out = <SecondClassRecord>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);

      final bizType = int.tryParse('${m['bizType'] ?? ''}');
      final historySource = int.tryParse('${m['historyMarkSource'] ?? ''}');
      final source = formatSourceLabel(bizType, historySource);

      final category = (m['typeFullName'] ??
              m['categoryName'] ??
              m['typeName'] ??
              m['classifyName'] ??
              m['secondTypeName'] ??
              '')
          .toString()
          .trim();

      final bizName = (m['bizName'] ??
              m['activityName'] ??
              m['projectName'] ??
              m['title'] ??
              m['name'] ??
              '')
          .toString()
          .trim();
      final rewardName = (m['rewardName'] ?? '').toString().trim();
      final remarkRaw = (m['remark'] ?? m['reason'] ?? '').toString().trim();

      final title = bizName.isNotEmpty
          ? bizName
          : (rewardName.isNotEmpty
              ? rewardName
              : (remarkRaw.isNotEmpty
                  ? remarkRaw
                  : (source.isNotEmpty ? source : category)));
      if (title.isEmpty) continue;

      final extraParts = <String>[
        if (rewardName.isNotEmpty && rewardName != title) rewardName,
        if (remarkRaw.isNotEmpty &&
            remarkRaw != title &&
            remarkRaw != rewardName)
          remarkRaw,
      ];
      final remark = extraParts.join(' · ');

      final rawScore = _firstDouble(m, const [
        'credit',
        'score',
        'actualCreditScore',
        'changeScore',
        'getScore',
        'hours',
      ]);
      final invalidCredit = _firstDouble(m, const ['invalidCredit', 'invalidScore']);

      final rawType = int.tryParse('${m['type'] ?? ''}');
      final isAddition = rawType != null ? rawType == 1 : rawScore >= 0;

      final date = _formatDate(
        m['obtainingTime'] ??
            m['createTime'] ??
            m['finishTime'] ??
            m['awardTime'] ??
            m['time'],
      );

      final recCatId = (m['categoryId'] ?? fallbackCategoryId).toString().trim();

      out.add(
        SecondClassRecord(
          id: (m['id'] ?? '').toString().trim().isNotEmpty
              ? m['id'].toString().trim()
              : '$date|$title|$rawScore',
          title: title,
          category: category.isNotEmpty ? category : '二课',
          source: source,
          bizType: bizType,
          categoryId: recCatId,
          remark: remark,
          score: rawScore.abs(),
          isAddition: isAddition,
          invalidCredit: invalidCredit.abs(),
          date: date,
        ),
      );
    }
    return out;
  }

  /// Parses `/app/h5/projectApplication/declarationRecords` list.
  static List<SecondClassDeclaration> parseDeclarations(
    Map<String, dynamic> json,
  ) {
    final dynamic payload = json['data'] ?? json['rows'] ?? json['list'] ?? json;
    List<dynamic>? rawList;
    if (payload is List) {
      rawList = payload;
    } else if (payload is Map) {
      for (final k in ['rows', 'records', 'list', 'items']) {
        if (payload[k] is List) {
          rawList = payload[k] as List;
          break;
        }
      }
    }
    if (rawList == null) return const [];

    final out = <SecondClassDeclaration>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final m = Map<String, dynamic>.from(item);
      final name =
          (m['projectName'] ?? m['title'] ?? m['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;

      final rawStatus = '${m['status'] ?? ''}';
      final statusName = (m['statusName'] ?? '').toString().trim();
      final resolvedStatus = statusName.isNotEmpty
          ? statusName
          : switch (rawStatus) {
              '0' => '待审核',
              '1' => '已通过',
              '2' => '已驳回',
              '3' => '已撤回',
              _ => '处理中',
            };
      final date = _formatDate(m['applicationDate'] ?? m['createTime']);

      out.add(
        SecondClassDeclaration(
          id: (m['id'] ?? name).toString(),
          projectName: name,
          rewardName: (m['rewardName'] ?? '').toString().trim(),
          category: (m['typeFullName'] ??
                  m['typeName'] ??
                  m['categoryName'] ??
                  '')
              .toString()
              .trim(),
          score: _firstDouble(m, const ['score', 'credit', 'rewardScore']),
          status: resolvedStatus,
          date: date,
        ),
      );
    }
    return out;
  }
}
