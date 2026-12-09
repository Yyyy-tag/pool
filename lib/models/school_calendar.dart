/// One official HBWE school calendar image scraped from `https://jiaowu.hbwe.edu.cn/xl.htm`
/// (per-year Spring & Autumn semester calendars) and cached locally on disk
/// for instant offline pinch-zoom viewing.
class SchoolCalendarItem {
  final String id;
  final String title;
  final String articleUrl;
  final String imageUrl;
  final String localImagePath;
  final String publishedDate;
  final DateTime fetchedAt;

  /// Canonical year label (e.g. `2025-2026学年` or `2025年`), inferred & normalized if empty.
  final String academicYear;

  /// Canonical semester tag (`春季` / `秋季` / `''`), inferred from [title] if empty.
  final String semesterTag;

  /// Lightweight byte-content fingerprint used to guarantee duplicate images are never stored twice.
  final String contentHash;

  /// Top-to-bottom DOM order on the source year page (0 = first/Spring, 1 = second/Autumn).
  final int domIndex;

  const SchoolCalendarItem({
    required this.id,
    required this.title,
    required this.articleUrl,
    required this.imageUrl,
    required this.localImagePath,
    this.publishedDate = '',
    required this.fetchedAt,
    this.academicYear = '',
    this.semesterTag = '',
    this.contentHash = '',
    this.domIndex = 0,
  });

  static final _dashSpanRegex =
      RegExp(r'(20\d{2})\s*[-—–―－~至/]+\s*(20\d{2})');

  /// Canonicalizes any academic-year span (`2025–2026` -> `2025-2026学年`) or
  /// calendar-year label (`2025年` / `2025年春季` / `2025年秋季` -> `2025年`) so
  /// Spring and Autumn calendars from the same year stay grouped inside ONE card.
  static String normalizeAcademicYear(
    String text, {
    String semesterHint = '',
    String publishedDate = '',
  }) {
    final span = _dashSpanRegex.firstMatch(text);
    if (span != null) {
      final y1 = int.tryParse(span.group(1)!) ?? 0;
      final y2 = int.tryParse(span.group(2)!) ?? 0;
      if (y1 >= 2010 && y2 == y1 + 1) {
        return '$y1-${y1 + 1}学年';
      }
      if (y1 >= 2010 && y2 >= y1) {
        return '$y1-$y2学年';
      }
    }

    final singleXuenian = RegExp(r'(20\d{2})\s*学年').firstMatch(text);
    if (singleXuenian != null) {
      final y = int.tryParse(singleXuenian.group(1)!) ?? 0;
      if (y >= 2010 && y <= 2045) return '$y-${y + 1}学年';
    }

    final singleYear = RegExp(r'(20\d{2})').firstMatch(text);
    if (singleYear != null) {
      final y = int.tryParse(singleYear.group(1)!) ?? 0;
      if (y >= 2010 && y <= 2045) {
        return '$y年';
      }
    }

    final fromDate = RegExp(r'(20\d{2})').firstMatch(publishedDate);
    if (fromDate != null) {
      return '${fromDate.group(1)}年';
    }
    return '学校校历';
  }

  static String inferSemesterTag(String text) {
    final hasSpring = text.contains('春季') ||
        text.contains('春学期') ||
        text.contains('第二学期') ||
        text.contains('第2学期') ||
        text.contains('下学期');
    final hasAutumn = text.contains('秋季') ||
        text.contains('秋学期') ||
        text.contains('第一学期') ||
        text.contains('第1学期') ||
        text.contains('上学期');
    // If a combined title mentions BOTH Spring and Autumn, return empty so DOM order decides!
    if (hasSpring && hasAutumn) return '';
    if (hasSpring) return '春季';
    if (hasAutumn) return '秋季';
    return '';
  }

  /// Normalized semester label (`春季` / `秋季` / `''`).
  String get displaySemester {
    if (semesterTag.trim().isNotEmpty) return semesterTag.trim();
    return inferSemesterTag(title);
  }

  /// Canonical year label (e.g. `2025-2026学年` or `2025年`).
  String get displayYear {
    final source = academicYear.trim().isNotEmpty ? academicYear : title;
    final primary = normalizeAcademicYear(
      source,
      semesterHint: displaySemester,
      publishedDate: publishedDate,
    );
    if (primary.endsWith('学年')) return primary;
    final fromTitle = normalizeAcademicYear(
      title,
      semesterHint: displaySemester,
      publishedDate: publishedDate,
    );
    return fromTitle.endsWith('学年') ? fromTitle : primary;
  }

  /// Numeric start year (e.g. `2025` for `2025-2026学年` or `2025年`).
  int get academicYearStart {
    final m = RegExp(r'(20\d{2})').firstMatch(displayYear);
    return m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
  }

  /// Sorts newest year first; within the same year preserves top-to-bottom DOM order.
  int get sortKey {
    final baseYear = academicYearStart;
    if (baseYear > 0) {
      return baseYear * 100 + (50 - domIndex.clamp(0, 49));
    }
    final mDate =
        RegExp(r'(20\d{2})\D(\d{1,2})\D(\d{1,2})').firstMatch(publishedDate);
    if (mDate != null) {
      final y = int.tryParse(mDate.group(1)!) ?? 0;
      final mo = int.tryParse(mDate.group(2)!) ?? 0;
      return y * 100 + mo;
    }
    return fetchedAt.millisecondsSinceEpoch ~/ 100000;
  }

  SchoolCalendarItem copyWith({
    String? id,
    String? title,
    String? articleUrl,
    String? imageUrl,
    String? localImagePath,
    String? publishedDate,
    DateTime? fetchedAt,
    String? academicYear,
    String? semesterTag,
    String? contentHash,
    int? domIndex,
  }) =>
      SchoolCalendarItem(
        id: id ?? this.id,
        title: title ?? this.title,
        articleUrl: articleUrl ?? this.articleUrl,
        imageUrl: imageUrl ?? this.imageUrl,
        localImagePath: localImagePath ?? this.localImagePath,
        publishedDate: publishedDate ?? this.publishedDate,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        academicYear: academicYear ?? this.academicYear,
        semesterTag: semesterTag ?? this.semesterTag,
        contentHash: contentHash ?? this.contentHash,
        domIndex: domIndex ?? this.domIndex,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'articleUrl': articleUrl,
        'imageUrl': imageUrl,
        'localImagePath': localImagePath,
        'publishedDate': publishedDate,
        'fetchedAt': fetchedAt.toIso8601String(),
        'academicYear': academicYear,
        'semesterTag': semesterTag,
        'contentHash': contentHash,
        'domIndex': domIndex,
      };

  factory SchoolCalendarItem.fromJson(Map<String, dynamic> json) =>
      SchoolCalendarItem(
        id: (json['id'] ?? '').toString(),
        title: (json['title'] ?? '学校校历').toString(),
        articleUrl: (json['articleUrl'] ?? '').toString(),
        imageUrl: (json['imageUrl'] ?? '').toString(),
        localImagePath: (json['localImagePath'] ?? '').toString(),
        publishedDate: (json['publishedDate'] ?? '').toString(),
        fetchedAt:
            DateTime.tryParse('${json['fetchedAt']}') ?? DateTime.now(),
        academicYear: (json['academicYear'] ?? '').toString(),
        semesterTag: (json['semesterTag'] ?? '').toString(),
        contentHash: (json['contentHash'] ?? '').toString(),
        domIndex: int.tryParse('${json['domIndex']}') ?? 0,
      );
}
