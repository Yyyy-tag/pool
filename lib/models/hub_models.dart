/// Compares two semantic version strings (e.g. `v2.1.17` vs `2.1.16`).
/// Returns `> 0` if [a] > [b], `< 0` if [a] < [b], `0` if equal.
int compareAppVersions(String a, String b) {
  List<int> parseParts(String raw) {
    final clean = raw
        .trim()
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split(RegExp(r'[-+]'))
        .first;
    final segments = clean.split('.');
    return List<int>.generate(3, (i) {
      if (i >= segments.length) return 0;
      return int.tryParse(segments[i].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    });
  }

  final pa = parseParts(a);
  final pb = parseParts(b);
  for (int i = 0; i < 3; i++) {
    if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
  }
  return 0;
}

class AppReleaseInfo {
  final String version;
  final int buildNumber;
  final String notes;
  final String downloadUrl;
  final String mirrorUrl;
  final String htmlUrl;
  final int minSupportedBuild;
  final bool forceUpdate;
  final String publishedAt;
  final String source;

  const AppReleaseInfo({
    required this.version,
    this.buildNumber = 0,
    this.notes = '',
    this.downloadUrl = '',
    this.mirrorUrl = '',
    this.htmlUrl = '',
    this.minSupportedBuild = 0,
    this.forceUpdate = false,
    this.publishedAt = '',
    this.source = 'github',
  });

  String get preferredDownloadUrl {
    if (mirrorUrl.trim().isNotEmpty) return mirrorUrl.trim();
    if (downloadUrl.trim().isNotEmpty) return downloadUrl.trim();
    return htmlUrl.trim();
  }

  bool isNewerThan({
    required String currentVersion,
    required int currentBuild,
  }) {
    final cmp = compareAppVersions(version, currentVersion);
    if (cmp != 0) return cmp > 0;
    if (buildNumber > 0 && currentBuild > 0) {
      return buildNumber > currentBuild;
    }
    return false;
  }

  factory AppReleaseInfo.fromJson(Map<String, dynamic> json) {
    int toInt(dynamic v) => v is int ? v : int.tryParse('${v ?? ''}') ?? 0;
    return AppReleaseInfo(
      version: (json['version'] ?? '').toString().replaceFirst(RegExp(r'^[vV]'), ''),
      buildNumber: toInt(json['buildNumber']),
      notes: (json['notes'] ?? '').toString().trim(),
      downloadUrl: (json['downloadUrl'] ?? '').toString().trim(),
      mirrorUrl: (json['mirrorUrl'] ?? '').toString().trim(),
      htmlUrl: (json['htmlUrl'] ?? '').toString().trim(),
      minSupportedBuild: toInt(json['minSupportedBuild']),
      forceUpdate: json['forceUpdate'] == true || json['forceUpdate'] == 1,
      publishedAt: (json['publishedAt'] ?? '').toString().trim(),
      source: (json['source'] ?? 'd1').toString().trim(),
    );
  }
}

class HubAnnouncement {
  final String id;
  final String title;
  final String body;
  final bool isWarn;
  final String linkUrl;
  final String createdAt;

  const HubAnnouncement({
    required this.id,
    required this.title,
    this.body = '',
    this.isWarn = false,
    this.linkUrl = '',
    this.createdAt = '',
  });

  factory HubAnnouncement.fromJson(Map<String, dynamic> json) {
    final level = (json['level'] ?? 'info').toString().toLowerCase();
    return HubAnnouncement(
      id: (json['id'] ?? '').toString().trim(),
      title: (json['title'] ?? '').toString().trim(),
      body: (json['body'] ?? '').toString().trim(),
      isWarn: level == 'warn',
      linkUrl: (json['linkUrl'] ?? '').toString().trim(),
      createdAt: (json['createdAt'] ?? '').toString().trim(),
    );
  }
}

class HubBootstrapData {
  final AppReleaseInfo? latestRelease;
  final HubAnnouncement? announcement;
  final Map<String, String> remoteConfig;
  final DateTime fetchedAt;

  const HubBootstrapData({
    this.latestRelease,
    this.announcement,
    this.remoteConfig = const {},
    required this.fetchedAt,
  });
}

enum HubFeedbackCategory {
  bug('bug', '问题反馈'),
  feature('feature', '功能建议'),
  adapt('adapt', '页面适配'),
  other('other', '其他');

  final String apiValue;
  final String label;
  const HubFeedbackCategory(this.apiValue, this.label);
}

class HubFeedbackResult {
  final bool ok;
  final int? feedbackId;
  final String message;

  const HubFeedbackResult({
    required this.ok,
    this.feedbackId,
    required this.message,
  });
}
