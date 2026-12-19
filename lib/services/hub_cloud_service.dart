import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../models/hub_models.dart';

/// Lightweight, privacy-first client for Shuichi's Cloudflare Worker + D1
/// backend with automatic fallback to GitHub Releases API when no custom
/// Worker URL is configured.
class HubCloudService {
  static const _keyAnonInstallId = 'hub_anon_install_id_v1';
  static const _keyLastPingDay = 'hub_last_ping_day_v2';
  static const _keyDismissedUpdateVersion = 'hub_dismissed_update_ver_v1';
  static const _keySeenUpdateVersion = 'hub_seen_update_ver_v1';
  static const _keySeenAnnouncementId = 'hub_seen_announcement_id_v1';
  static const MethodChannel _launcherChannel =
      MethodChannel('cn.edu.hbwe.shuichi/launcher');

  final Dio _dio;
  final String _cloudApiBaseUrl;
  final String _githubLatestReleaseApiUrl;
  final String _defaultMirrorPrefix;
  final DateTime Function() _clock;
  Future<bool>? _inFlightPing;
  String? _inFlightPingSig;

  bool _lastWorkerReachable = false;
  bool get lastWorkerReachable => _lastWorkerReachable;

  HubCloudService({
    Dio? dio,
    String? cloudApiBaseUrl,
    String? githubLatestReleaseApiUrl,
    String? defaultMirrorPrefix,
    DateTime Function()? clock,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 4),
                receiveTimeout: const Duration(seconds: 5),
                sendTimeout: const Duration(seconds: 4),
                headers: const {
                  'Accept': 'application/json',
                  'User-Agent': 'ShuichiApp/${JwxtConstants.appVersion}',
                },
              ),
            ),
        _cloudApiBaseUrl = _trimTrailingSlash(
          cloudApiBaseUrl ?? JwxtConstants.cloudApiBaseUrl,
        ),
        _githubLatestReleaseApiUrl =
            githubLatestReleaseApiUrl ?? JwxtConstants.githubLatestReleaseApiUrl,
        _defaultMirrorPrefix =
            defaultMirrorPrefix ?? JwxtConstants.defaultDownloadMirrorPrefix,
        _clock = clock ?? DateTime.now;

  static String buildMirrorUrl(String downloadUrl, String mirrorPrefix) {
    final prefix = mirrorPrefix.trim();
    if (prefix.isEmpty || !downloadUrl.startsWith('https://github.com/')) {
      return '';
    }
    return prefix.endsWith('/') ? '$prefix$downloadUrl' : '$prefix/$downloadUrl';
  }

  /// Strips legacy verbose metadata (package size, SHA-256, mirror links,
  /// boilerplate headers) so the in-app update dialog displays crisp single-line
  /// update bullets.
  static String cleanReleaseNotes(String raw) {
    if (raw.trim().isEmpty) return '';
    final out = <String>[];
    final seen = <String>{};
    for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;
      if (RegExp(r'^#{1,4}\s*.*(安装包信息|下载|checksum|sha-?256)',
              caseSensitive: false)
          .hasMatch(trimmed)) {
        break;
      }
      if (RegExp(r'^对比上一版本').hasMatch(trimmed) ||
          RegExp(r'^本次\s*`?v?\d').hasMatch(trimmed) ||
          RegExp(r'^>\s*涉及模块').hasMatch(trimmed) ||
          RegExp(r'^#{1,4}\s+').hasMatch(trimmed)) {
        continue;
      }
      if (RegExp(
        r'(国内镜像|镜像加速|sha-?256|完整变更对比|文件名.*apk|ghfast\.top|gh-proxy)',
        caseSensitive: false,
      ).hasMatch(trimmed)) {
        continue;
      }
      var clean = trimmed
          .replaceFirst(RegExp(r'^[-*•·]\s+'), '')
          .replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (m) => m.group(1) ?? '')
          .replaceAllMapped(RegExp(r'`([^`]+)`'), (m) => m.group(1) ?? '')
          .replaceAllMapped(
              RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1) ?? '')
          .replaceAll(RegExp(r'\s{2,}'), ' ')
          .trim();
      if (clean.length < 2) continue;
      if (seen.add(clean.toLowerCase())) {
        out.add('- $clean');
        if (out.length >= 12) break;
      }
    }
    return out.join('\n');
  }

  bool get isCloudConfigured => _cloudApiBaseUrl.isNotEmpty;

  static String _trimTrailingSlash(String raw) {
    var s = raw.trim();
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  static String currentPlatformName() {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    return 'other';
  }

  /// Returns `YYYY-MM-DD` in Asia/Shanghai (UTC+8) for daily ping deduplication.
  static String beijingDayKey(DateTime now) {
    final bj = now.toUtc().add(const Duration(hours: 8));
    final y = bj.year.toString().padLeft(4, '0');
    final m = bj.month.toString().padLeft(2, '0');
    final d = bj.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Redacts student IDs, cookies, JWTs, and auth tokens from diagnostics text
  /// before copying to clipboard or submitting in-app feedback.
  static String sanitizeDiagnosticsText(String raw) {
    if (raw.isEmpty) return '';
    return raw
        .replaceAll(
          RegExp(r'JSESSIONID=[^;\s\r\n]+', caseSensitive: false),
          'JSESSIONID=[REDACTED]',
        )
        .replaceAll(
          RegExp(
            r'(route|token|cookie|authorization|password|mm)\s*[:=]\s*[^\s;,&\r\n]+',
            caseSensitive: false,
          ),
          r'$1=[REDACTED]',
        )
        .replaceAll(
          RegExp(r'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}'),
          '[JWT_REDACTED]',
        )
        .replaceAll(
          RegExp(r'\b20[1-3]\d{7,9}\b'),
          '[STUDENT_ID_REDACTED]',
        );
  }

  /// Returns true if an automatic in-app update dialog should be presented
  /// (always true for force updates; at most once per version for optional updates).
  Future<bool> shouldAutoPromptUpdate(AppReleaseInfo release) async {
    if (release.forceUpdate) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final dismissed = prefs.getString(_keyDismissedUpdateVersion);
      return dismissed != release.version;
    } catch (_) {
      return false;
    }
  }

  Future<void> markUpdatePromptDismissed(String version) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyDismissedUpdateVersion, version.trim());
    } catch (_) {}
  }

  Future<({String? updateVersion, String? announcementId})>
      loadHubSeenMarkers() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (
        updateVersion: prefs.getString(_keySeenUpdateVersion),
        announcementId: prefs.getString(_keySeenAnnouncementId),
      );
    } catch (_) {
      return (updateVersion: null, announcementId: null);
    }
  }

  Future<void> markHubItemsSeen({
    String? updateVersion,
    String? announcementId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (updateVersion != null && updateVersion.trim().isNotEmpty) {
        await prefs.setString(_keySeenUpdateVersion, updateVersion.trim());
      }
      if (announcementId != null && announcementId.trim().isNotEmpty) {
        await prefs.setString(_keySeenAnnouncementId, announcementId.trim());
      }
    } catch (_) {}
  }

  /// Obtains a privacy-preserving 32-char anonymous install ID.
  /// On Android, prefers a one-way SHA-256 hash of app-scoped ANDROID_ID so
  /// reinstalling the same signed app does not create duplicate phantom devices;
  /// falls back to a persisted random hex ID elsewhere.
  Future<String> getOrCreateAnonymousInstallId() async {
    final prefs = await SharedPreferences.getInstance();
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final nativeId = await _launcherChannel
            .invokeMethod<String>('getAnonymousDeviceId');
        if (nativeId != null && nativeId.length >= 16) {
          if (prefs.getString(_keyAnonInstallId) != nativeId) {
            await prefs.setString(_keyAnonInstallId, nativeId);
          }
          return nativeId;
        }
      } catch (_) {
        // Fall through to SharedPreferences random ID (e.g. unit tests).
      }
    }
    final existing = prefs.getString(_keyAnonInstallId);
    if (existing != null && existing.length >= 16) {
      return existing;
    }
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    final id = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await prefs.setString(_keyAnonInstallId, id);
    return id;
  }

  static String _sanitizeCohortLabel(String raw, int maxLen) {
    final clean = raw.replaceAll(RegExp(r'[\r\n\t]+'), ' ').replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    if (clean.isEmpty) return '';
    // Strictly prevent accidental student IDs or numeric IDs from being sent
    if (RegExp(r'\b20[1-3]\d{7,9}\b').hasMatch(clean) ||
        RegExp(r'^\d{7,}$').hasMatch(clean)) {
      return '';
    }
    return clean.length > maxLen ? clean.substring(0, maxLen) : clean;
  }

  static String _normalizeGradeYearLabel(String raw) {
    final m = RegExp(r'(20\d{2})').firstMatch(raw.trim());
    if (m == null) return '';
    final y = int.tryParse(m.group(1)!);
    if (y == null || y < 2015 || y > 2040) return '';
    return '$y级';
  }

  /// Sends at most one anonymous daily active ping per Beijing calendar day
  /// (and once immediately after an app version upgrade or when cohort info
  /// like grade/major/class becomes newly available so admin charts stay fresh).
  /// Privacy guarantee: NEVER transmits studentId, personal name, or cookies.
  Future<bool> sendDailyPingIfNeeded({
    String appVersion = JwxtConstants.appVersion,
    int buildNumber = JwxtConstants.appBuildNumber,
    String gradeYear = '',
    String college = '',
    String major = '',
    String className = '',
  }) {
    final cleanGrade = _normalizeGradeYearLabel(gradeYear);
    final cleanCollege = _sanitizeCohortLabel(college, 40);
    final cleanMajor = _sanitizeCohortLabel(major, 48);
    final cleanClass = _sanitizeCohortLabel(className, 48);
    final sig = '$appVersion|$buildNumber|$cleanGrade|$cleanCollege|$cleanMajor|$cleanClass';

    final active = _inFlightPing;
    if (active != null && _inFlightPingSig == sig) return active;

    final future = _sendDailyPingInternal(
      appVersion: appVersion,
      buildNumber: buildNumber,
      gradeYear: cleanGrade,
      college: cleanCollege,
      major: cleanMajor,
      className: cleanClass,
    );
    _inFlightPing = future;
    _inFlightPingSig = sig;
    future.whenComplete(() {
      if (identical(_inFlightPing, future)) {
        _inFlightPing = null;
        _inFlightPingSig = null;
      }
    });
    return future;
  }

  Future<bool> _sendDailyPingInternal({
    required String appVersion,
    required int buildNumber,
    required String gradeYear,
    required String college,
    required String major,
    required String className,
  }) async {
    if (!isCloudConfigured) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final today = beijingDayKey(_clock());
      final cohortSig = [gradeYear, college, major, className].join('|');
      final stamp = '${today}_${appVersion}_${buildNumber}_$cohortSig';
      if (prefs.getString(_keyLastPingDay) == stamp) {
        return false;
      }
      final installId = await getOrCreateAnonymousInstallId();
      final payload = <String, dynamic>{
        'installId': installId,
        'appVersion': appVersion,
        'buildNumber': buildNumber,
        'platform': currentPlatformName(),
        'osVersion': Platform.operatingSystemVersion.length > 48
            ? Platform.operatingSystemVersion.substring(0, 48)
            : Platform.operatingSystemVersion,
        if (gradeYear.isNotEmpty) 'gradeYear': gradeYear,
        if (college.isNotEmpty) 'college': college,
        if (major.isNotEmpty) 'major': major,
        if (className.isNotEmpty) 'className': className,
      };
      final res = await _dio.post<dynamic>(
        '$_cloudApiBaseUrl/api/v1/ping',
        data: payload,
        options: Options(contentType: Headers.jsonContentType),
      );
      if ((res.statusCode ?? 500) < 300) {
        _lastWorkerReachable = true;
        final respMap = _asJsonMap(res.data);
        final hasCohort = gradeYear.isNotEmpty ||
            college.isNotEmpty ||
            major.isNotEmpty ||
            className.isNotEmpty;
        // Only lock the daily dedup stamp once the backend acknowledges
        // `cohortSaved: true` (or when no cohort data was attached), so an
        // outdated Worker before migration never blocks a re-ping.
        if (!hasCohort || respMap?['cohortSaved'] == true) {
          await prefs.setString(_keyLastPingDay, stamp);
        }
        return true;
      }
    } catch (_) {
      _lastWorkerReachable = false;
      // Telemetry is strictly best-effort and must never surface errors.
    }
    return false;
  }

  /// Fetches latest release, announcement, and remote config.
  /// Uses Cloudflare Worker `/api/v1/bootstrap` when configured, with automatic
  /// fallback to GitHub Releases API (plus China download mirror) if unreachable.
  Future<HubBootstrapData?> fetchBootstrap({
    String appVersion = JwxtConstants.appVersion,
    int buildNumber = JwxtConstants.appBuildNumber,
  }) async {
    if (isCloudConfigured) {
      try {
        final res = await _dio.get<dynamic>(
          '$_cloudApiBaseUrl/api/v1/bootstrap',
          queryParameters: {
            'version': appVersion,
            'build': buildNumber,
            'platform': currentPlatformName(),
          },
        );
        final map = _asJsonMap(res.data);
        if (map != null) {
          _lastWorkerReachable = true;
          final parsed = parseWorkerBootstrap(map, fetchedAt: _clock());
          if (parsed.latestRelease != null) {
            final rel = parsed.latestRelease!;
            if (rel.notes.trim().isEmpty) {
              // Supplement missing release notes directly from GitHub so manual
              // Worker pushes are never required for changelog display.
              final ghRel = await fetchLatestGitHubRelease();
              if (ghRel != null &&
                  compareAppVersions(ghRel.version, rel.version) == 0 &&
                  ghRel.notes.isNotEmpty) {
                return HubBootstrapData(
                  latestRelease: AppReleaseInfo(
                    version: rel.version,
                    buildNumber: rel.buildNumber,
                    notes: ghRel.notes,
                    downloadUrl: rel.downloadUrl,
                    mirrorUrl: rel.mirrorUrl,
                    htmlUrl: rel.htmlUrl,
                    minSupportedBuild: rel.minSupportedBuild,
                    forceUpdate: rel.forceUpdate,
                    publishedAt: rel.publishedAt,
                    source: rel.source,
                  ),
                  announcement: parsed.announcement,
                  remoteConfig: parsed.remoteConfig,
                  fetchedAt: parsed.fetchedAt,
                );
              }
            }
            return parsed;
          }
          // Worker reachable but no release returned yet: supplement from GitHub API
          final ghRel = await fetchLatestGitHubRelease();
          if (ghRel != null) {
            return HubBootstrapData(
              latestRelease: ghRel,
              announcement: parsed.announcement,
              remoteConfig: parsed.remoteConfig,
              fetchedAt: parsed.fetchedAt,
            );
          }
          return parsed;
        }
      } catch (_) {
        _lastWorkerReachable = false;
        // Gracefully fall back to direct GitHub Releases API below.
      }
    }

    final ghRelease = await fetchLatestGitHubRelease();
    if (ghRelease == null) return null;
    return HubBootstrapData(
      latestRelease: ghRelease,
      fetchedAt: _clock(),
    );
  }

  Future<AppReleaseInfo?> fetchLatestGitHubRelease() async {
    if (_githubLatestReleaseApiUrl.trim().isEmpty) return null;
    try {
      final res = await _dio.get<dynamic>(
        _githubLatestReleaseApiUrl,
        options: Options(
          headers: const {
            'Accept': 'application/vnd.github+json',
            'User-Agent': 'ShuichiApp/${JwxtConstants.appVersion}',
          },
        ),
      );
      final map = _asJsonMap(res.data);
      if (map == null) return null;
      return parseGitHubLatestRelease(map, mirrorPrefix: _defaultMirrorPrefix);
    } catch (_) {
      return null;
    }
  }

  /// Submits anonymous in-app feedback to Cloudflare Worker + D1.
  Future<HubFeedbackResult> submitFeedback({
    required HubFeedbackCategory category,
    required String content,
    String contact = '',
    String diagnostics = '',
    String appVersion = JwxtConstants.appVersion,
    int buildNumber = JwxtConstants.appBuildNumber,
  }) async {
    if (!isCloudConfigured) {
      return const HubFeedbackResult(
        ok: false,
        message: '未配置云端反馈服务，请前往 GitHub Issues 提交',
      );
    }
    final trimmed = content.trim();
    if (trimmed.length < 4) {
      return const HubFeedbackResult(
        ok: false,
        message: '请至少输入 4 个字的反馈说明',
      );
    }

    try {
      final installId = await getOrCreateAnonymousInstallId();
      final res = await _dio.post<dynamic>(
        '$_cloudApiBaseUrl/api/v1/feedback',
        data: {
          'category': category.apiValue,
          'content': trimmed,
          'contact': contact.trim(),
          'appVersion': appVersion,
          'buildNumber': buildNumber,
          'platform': currentPlatformName(),
          'diagnostics': sanitizeDiagnosticsText(diagnostics),
          'installId': installId,
        },
        options: Options(
          contentType: Headers.jsonContentType,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      final map = _asJsonMap(res.data);
      if ((res.statusCode ?? 500) < 300 && map?['ok'] == true) {
        final id = map?['id'] is int
            ? map!['id'] as int
            : int.tryParse('${map?['id'] ?? ''}');
        return HubFeedbackResult(
          ok: true,
          feedbackId: id,
          message: '感谢反馈，水池会记住你的贡献',
        );
      }
      final errObj = map?['error'];
      final errMsg = errObj is Map ? (errObj['message'] ?? '').toString() : '';
      return HubFeedbackResult(
        ok: false,
        message: errMsg.isNotEmpty ? errMsg : '提交失败，请稍后重试',
      );
    } catch (_) {
      return const HubFeedbackResult(
        ok: false,
        message: '网络连接失败，请稍后重试或前往 GitHub 反馈',
      );
    }
  }

  static HubBootstrapData parseWorkerBootstrap(
    Map<String, dynamic> json, {
    DateTime? fetchedAt,
  }) {
    final rawRelease = json['latestRelease'];
    final rawAnn = json['announcement'];
    final rawCfg = json['remoteConfig'];

    AppReleaseInfo? release;
    if (rawRelease is Map) {
      final parsed = AppReleaseInfo.fromJson(Map<String, dynamic>.from(rawRelease));
      if (parsed.version.isNotEmpty) {
        final cleanedNotes = cleanReleaseNotes(parsed.notes);
        release = AppReleaseInfo(
          version: parsed.version,
          buildNumber: parsed.buildNumber,
          notes: cleanedNotes.isNotEmpty ? cleanedNotes : parsed.notes,
          downloadUrl: parsed.downloadUrl,
          mirrorUrl: parsed.mirrorUrl,
          htmlUrl: parsed.htmlUrl,
          minSupportedBuild: parsed.minSupportedBuild,
          forceUpdate: parsed.forceUpdate,
          publishedAt: parsed.publishedAt,
          source: parsed.source,
        );
      }
    }

    HubAnnouncement? announcement;
    if (rawAnn is Map) {
      final parsed = HubAnnouncement.fromJson(Map<String, dynamic>.from(rawAnn));
      if (parsed.title.isNotEmpty) announcement = parsed;
    }

    final config = <String, String>{};
    if (rawCfg is Map) {
      for (final entry in rawCfg.entries) {
        config[entry.key.toString()] = (entry.value ?? '').toString();
      }
    }

    return HubBootstrapData(
      latestRelease: release,
      announcement: announcement,
      remoteConfig: config,
      fetchedAt: fetchedAt ?? DateTime.now(),
    );
  }

  static AppReleaseInfo? parseGitHubLatestRelease(
    Map<String, dynamic> json, {
    String mirrorPrefix = JwxtConstants.defaultDownloadMirrorPrefix,
  }) {
    final tag = (json['tag_name'] ?? '').toString().trim();
    if (tag.isEmpty) return null;
    final cleanVersion = tag.replaceFirst(RegExp(r'^[vV]'), '');
    final htmlUrl =
        (json['html_url'] ?? '${JwxtConstants.releasesUrl}/tag/$tag').toString().trim();
    String downloadUrl = htmlUrl;
    final assets = json['assets'];
    if (assets is List) {
      for (final item in assets) {
        if (item is Map) {
          final name = (item['name'] ?? '').toString().toLowerCase();
          final url = (item['browser_download_url'] ?? '').toString().trim();
          if (name.endsWith('.apk') && url.isNotEmpty) {
            downloadUrl = url;
            break;
          }
        }
      }
    }
    final rawBody = (json['body'] ?? '').toString().trim();
    final cleanedNotes = cleanReleaseNotes(rawBody);
    return AppReleaseInfo(
      version: cleanVersion,
      notes: cleanedNotes.isNotEmpty ? cleanedNotes : rawBody,
      downloadUrl: downloadUrl,
      mirrorUrl: buildMirrorUrl(downloadUrl, mirrorPrefix),
      htmlUrl: htmlUrl,
      publishedAt: (json['published_at'] ?? '').toString().trim(),
      source: 'github',
    );
  }

  static Map<String, dynamic>? _asJsonMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return null;
  }
}
