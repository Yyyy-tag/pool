import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path_provider/path_provider.dart';

import '../core/constants.dart';
import '../models/school_calendar.dart';

class SchoolCalendarEntryLink {
  final String title;
  final String url;
  final String date;
  final String academicYear;
  final String semesterTag;

  const SchoolCalendarEntryLink({
    required this.title,
    required this.url,
    this.date = '',
    this.academicYear = '',
    this.semesterTag = '',
  });
}

class SchoolCalendarImageCandidate {
  /// Ordered list of URLs to attempt downloading (`src` first, then lazy/VSBS fallbacks).
  final List<String> candidateUrls;

  /// Optional semester tag inferred from caption/alt/surrounding text (`春季` / `秋季` / `''`).
  final String semesterTag;

  /// Optional caption text near the image.
  final String caption;

  const SchoolCalendarImageCandidate({
    required this.candidateUrls,
    this.semesterTag = '',
    this.caption = '',
  });

  String get primaryUrl => candidateUrls.isNotEmpty ? candidateUrls.first : '';
}

/// Native scraper & incremental disk cache for HBWE's official school calendar page
/// (`https://jiaowu.hbwe.edu.cn/xl.htm` -> per-year links -> Spring & Autumn calendar images).
///
/// Guarantees:
/// - Canonical academic-year normalization (all dash variants & `2025秋`/`2026春` -> `2025-2026学年`)
/// - Strict deduplication by byte-content fingerprint, normalized URL path, and per-year semester slot
///   (so the same academic year NEVER appears duplicated!)
/// - Image magic-byte & dimension/aspect-ratio filtering (skips tiny icons, QR codes, and header banners)
/// - VSBS `src` prioritized over `orisrc`/`vurl`, plus `*.hbwe.edu.cn` TLS tolerance & HTTP fallback.
class SchoolCalendarService {
  static final _ignoredImgPattern = RegExp(
    r'(logo|banner|icon|ewm|qrcode|qr_|foot|head|bg_|arrow|btn|bullet|dot|wechat|weibo|phone|mail|\.svg|\.gif|\.ico)',
    caseSensitive: false,
  );

  static final _ignoredHrefPattern = RegExp(
    r'^(#|javascript:|mailto:|tel:)',
    caseSensitive: false,
  );

  static String inferAcademicYear(String text, {String semesterHint = ''}) =>
      SchoolCalendarItem.normalizeAcademicYear(
        text,
        semesterHint: semesterHint,
      );

  static String inferSemesterTag(String text) =>
      SchoolCalendarItem.inferSemesterTag(text);

  /// Pure parser: extracts academic-year / spring / autumn calendar links from
  /// `xl.htm` (or from a year-level sub-page).
  static List<SchoolCalendarEntryLink> parseCalendarListHtml(
    String htmlText, {
    required Uri baseUri,
    bool insideYearPage = false,
  }) {
    final doc = html_parser.parse(htmlText);
    final results = <SchoolCalendarEntryLink>[];
    final seenUrls = <String>{};
    final baseNormalized = _normalizeUrl(baseUri.toString());

    void considerLink(String rawHref, String rawTitle, String contextText) {
      final href = rawHref.trim();
      if (href.isEmpty || _ignoredHrefPattern.hasMatch(href)) return;

      final Uri resolvedUri;
      try {
        resolvedUri = baseUri.resolve(href);
      } catch (_) {
        return;
      }
      if (!resolvedUri.host.toLowerCase().endsWith('hbwe.edu.cn')) return;
      final lowerPath = resolvedUri.path.toLowerCase();
      if (lowerPath.endsWith('/index.htm') ||
          lowerPath.endsWith('/index.html') ||
          lowerPath == '/' ||
          lowerPath.endsWith('.doc') ||
          lowerPath.endsWith('.docx') ||
          lowerPath.endsWith('.xls') ||
          lowerPath.endsWith('.xlsx') ||
          lowerPath.endsWith('.zip') ||
          lowerPath.endsWith('.rar') ||
          lowerPath.endsWith('.pdf')) {
        return;
      }

      final resolved = resolvedUri.toString();
      if (_normalizeUrl(resolved) == baseNormalized) return;

      final title = rawTitle.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (title.isEmpty) return;

      // Reject prev/next navigation noise inside article pages ("上一篇: ...", "下一篇: ...")
      if (insideYearPage &&
          (contextText.contains('上一篇') ||
              contextText.contains('下一篇') ||
              contextText.contains('上一条') ||
              contextText.contains('下一条'))) {
        return;
      }

      final isArticleOrSubCol = lowerPath.contains('/info/') ||
          lowerPath.contains('/xl') ||
          lowerPath.contains('content.jsp') ||
          lowerPath.contains('go.jsp') ||
          lowerPath.endsWith('.htm') ||
          lowerPath.endsWith('.html');

      final hasYearSpan =
          RegExp(r'20\d{2}\s*[-—–―－~至/]+\s*20\d{2}').hasMatch(title);
      final hasYearTitle = RegExp(r'^20\d{2}\s*(?:年|学年)?$').hasMatch(title) ||
          RegExp(r'20\d{2}\s*年?(?:春季|秋季|第一学期|第二学期|上学期|下学期|校历|学年)')
              .hasMatch(title);
      final hasSemesterWord = title.contains('春季') ||
          title.contains('秋季') ||
          title.contains('第一学期') ||
          title.contains('第二学期');
      final mentionsCalendar = title.contains('校历') ||
          title.contains('学年') ||
          hasYearSpan ||
          hasYearTitle ||
          (insideYearPage && hasSemesterWord);

      if (!mentionsCalendar || !isArticleOrSubCol) return;
      if (title == '校历' || title == '教学日历') return;
      if (!seenUrls.add(_normalizeUrl(resolved))) return;

      final dateMatch =
          RegExp(r'(20\d{2}[-/.]\d{1,2}[-/.]\d{1,2})').firstMatch(contextText);
      final sem = inferSemesterTag(title);
      final year = inferAcademicYear(title, semesterHint: sem);
      results.add(
        SchoolCalendarEntryLink(
          title: title,
          url: resolved,
          date: dateMatch?.group(1) ?? '',
          academicYear: year == '学校校历' ? '' : year,
          semesterTag: sem,
        ),
      );
    }

    // Inside a year page, restrict sub-link discovery strictly to the main article body
    // so sidebars listing ALL OTHER years are never re-crawled as children of this year!
    final linkRoots = insideYearPage
        ? <dom.Element>[
            ...doc.querySelectorAll('[id^="vsb_content"]'),
            ...doc.querySelectorAll('.v_news_content'),
            ...doc.querySelectorAll('form[name="_newscontent_fromname"]'),
            ...doc.querySelectorAll('.wp_articlecontent'),
            ...doc.querySelectorAll('.article_content'),
            ...doc.querySelectorAll('.news_content'),
          ]
        : <dom.Element>[if (doc.body != null) doc.body!];

    for (final root in linkRoots) {
      for (final a in root.querySelectorAll('a[href]')) {
        final href = a.attributes['href'] ?? '';
        final titleAttr = (a.attributes['title'] ?? '').trim();
        final text = a.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        final title = titleAttr.length >= text.length ? titleAttr : text;
        final parentText = a.parent?.text ?? '';
        considerLink(href, title, parentText);
      }

      for (final el in root.querySelectorAll('[onclick]')) {
        final oc = el.attributes['onclick'] ?? '';
        final m = RegExp(r'''['"]([^'"]+\.(?:htm|html|jsp)[^'"]*)['"]''')
            .firstMatch(oc);
        if (m != null) {
          final text = el.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          considerLink(m.group(1)!, text, el.parent?.text ?? text);
        }
      }
    }

    // Sort newest academic years first while preserving original order for ties
    final indexed = results.asMap().entries.toList()
      ..sort((a, b) {
        final ya = _linkSortKey(a.value);
        final yb = _linkSortKey(b.value);
        if (ya != yb) return yb.compareTo(ya);
        return a.key.compareTo(b.key);
      });
    return indexed.map((e) => e.value).toList();
  }

  static int _linkSortKey(SchoolCalendarEntryLink l) {
    final m = RegExp(r'(20\d{2})').firstMatch(
      l.academicYear.isNotEmpty ? l.academicYear : l.title,
    );
    final y = m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
    final sem = l.semesterTag == '秋季' ? 2 : (l.semesterTag == '春季' ? 1 : 0);
    return y * 10 + sem;
  }

  /// Pure parser: extracts ordered calendar image candidates (with Spring/Autumn
  /// semester hints from surrounding captions) from an article/year page.
  static List<SchoolCalendarImageCandidate> parseCalendarImagesHtml(
    String htmlText, {
    required Uri baseUri,
  }) {
    final doc = html_parser.parse(htmlText);

    final scopes = <dom.Element>[
      ...doc.querySelectorAll('[id^="vsb_content"]'),
      ...doc.querySelectorAll('.v_news_content'),
      ...doc.querySelectorAll('form[name="_newscontent_fromname"]'),
      ...doc.querySelectorAll('.wp_articlecontent'),
      ...doc.querySelectorAll('.article_content'),
      ...doc.querySelectorAll('.news_content'),
      ...doc.querySelectorAll('.content'),
      if (doc.body != null) doc.body!,
    ];

    final results = <SchoolCalendarImageCandidate>[];
    final seenPrimary = <String>{};

    bool looksLikeContentImage(String url, dom.Element? imgEl) {
      final lower = url.toLowerCase();
      if (lower.startsWith('data:')) return false;
      final isVsbsUpload = lower.contains('/__local/') ||
          lower.contains('/_mediafile/') ||
          lower.contains('/upload/');
      if (!isVsbsUpload && _ignoredImgPattern.hasMatch(lower)) return false;
      if (lower.endsWith('.gif') ||
          lower.endsWith('.svg') ||
          lower.endsWith('.ico')) {
        return false;
      }
      final wAttr = int.tryParse(imgEl?.attributes['width'] ?? '');
      final hAttr = int.tryParse(imgEl?.attributes['height'] ?? '');
      if ((wAttr != null && wAttr > 0 && wAttr < 200) ||
          (hAttr != null && hAttr > 0 && hAttr < 150)) {
        return false;
      }
      return isVsbsUpload ||
          lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.png') ||
          lower.endsWith('.webp') ||
          lower.contains('/_vsl/');
    }

    String extractNearbyCaption(dom.Element el) {
      final parts = <String>[
        (el.attributes['alt'] ?? '').trim(),
        (el.attributes['title'] ?? '').trim(),
      ];
      final parent = el.parent;
      if (parent != null) {
        final pt = parent.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (pt.isNotEmpty && pt.length <= 80) parts.add(pt);
        var prev = parent.previousElementSibling;
        for (int step = 0; step < 2 && prev != null; step++) {
          final st = prev.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          if (st.isNotEmpty && st.length <= 80) parts.add(st);
          prev = prev.previousElementSibling;
        }
      }
      return parts.where((p) => p.isNotEmpty).join(' ');
    }

    for (final scope in scopes) {
      final foundInScope = <SchoolCalendarImageCandidate>[];

      for (final img in scope.querySelectorAll('img')) {
        final orderedAttrs = [
          img.attributes['src'],
          img.attributes['data-original'],
          img.attributes['data-src'],
          img.attributes['orisrc'],
          img.attributes['vurl'],
        ];
        final candidates = <String>[];
        final seenCand = <String>{};
        for (final raw in orderedAttrs) {
          final trimmed = (raw ?? '').trim();
          if (trimmed.isEmpty || trimmed.startsWith('data:')) continue;
          try {
            final resolved = baseUri.resolve(trimmed).toString();
            if (looksLikeContentImage(resolved, img) &&
                seenCand.add(_normalizeUrl(resolved))) {
              candidates.add(resolved);
            }
          } catch (_) {}
        }
        if (candidates.isEmpty) continue;
        if (!seenPrimary.add(_normalizeUrl(candidates.first))) continue;

        final caption = extractNearbyCaption(img);
        foundInScope.add(
          SchoolCalendarImageCandidate(
            candidateUrls: candidates,
            semesterTag: inferSemesterTag('$caption ${candidates.first}'),
            caption: caption,
          ),
        );
      }

      for (final a in scope.querySelectorAll('a[href]')) {
        final href = (a.attributes['href'] ?? '').trim();
        if (href.isEmpty || _ignoredHrefPattern.hasMatch(href)) continue;
        final lowerHref = href.toLowerCase();
        if (!(lowerHref.endsWith('.jpg') ||
            lowerHref.endsWith('.jpeg') ||
            lowerHref.endsWith('.png') ||
            lowerHref.endsWith('.webp'))) {
          continue;
        }
        try {
          final resolved = baseUri.resolve(href).toString();
          if (!looksLikeContentImage(resolved, null)) continue;
          if (!seenPrimary.add(_normalizeUrl(resolved))) continue;
          final caption = '${a.attributes['title'] ?? ''} ${a.text}'
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          foundInScope.add(
            SchoolCalendarImageCandidate(
              candidateUrls: [resolved],
              semesterTag: inferSemesterTag('$caption $resolved'),
              caption: caption,
            ),
          );
        } catch (_) {}
      }

      if (foundInScope.isNotEmpty) {
        results.addAll(foundInScope);
        break;
      }
    }

    return results;
  }

  static List<String> parseCalendarImageUrlsHtml(
    String htmlText, {
    required Uri baseUri,
  }) =>
      parseCalendarImagesHtml(htmlText, baseUri: baseUri)
          .map((c) => c.primaryUrl)
          .where((u) => u.isNotEmpty)
          .toList();

  /// Decodes pixel dimensions from raw PNG or JPEG headers without external packages.
  static ({int width, int height})? decodeImageDimensions(List<int> bytes) {
    // PNG IHDR
    if (bytes.length >= 24 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      final w = (bytes[16] << 24) |
          (bytes[17] << 16) |
          (bytes[18] << 8) |
          bytes[19];
      final h = (bytes[20] << 24) |
          (bytes[21] << 16) |
          (bytes[22] << 8) |
          bytes[23];
      if (w > 0 && h > 0) return (width: w, height: h);
    }
    // JPEG SOF0/SOF1/SOF2
    if (bytes.length >= 16 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      int i = 2;
      while (i + 9 < bytes.length) {
        if (bytes[i] != 0xFF) {
          i++;
          continue;
        }
        while (i < bytes.length && bytes[i] == 0xFF) {
          i++;
        }
        if (i >= bytes.length) break;
        final marker = bytes[i++];
        if (marker == 0xD8 || marker == 0xD9 || marker == 0x01) continue;
        if (i + 2 > bytes.length) break;
        final segLen = (bytes[i] << 8) | bytes[i + 1];
        if (segLen < 2 || i + segLen > bytes.length) break;
        if ((marker >= 0xC0 && marker <= 0xC3) ||
            (marker >= 0xC5 && marker <= 0xC7) ||
            (marker >= 0xC9 && marker <= 0xCB) ||
            (marker >= 0xCD && marker <= 0xCF)) {
          if (i + 7 < bytes.length) {
            final h = (bytes[i + 3] << 8) | bytes[i + 4];
            final w = (bytes[i + 5] << 8) | bytes[i + 6];
            if (w > 0 && h > 0) return (width: w, height: h);
          }
          break;
        }
        i += segLen;
      }
    }
    return null;
  }

  /// Validates that downloaded bytes are a genuine calendar-sized image (JPEG/PNG/WebP/BMP),
  /// rejecting HTML 404 pages, tiny icons, small square QR codes, and narrow header banners.
  static bool isValidImageBytes(List<int> bytes) {
    if (bytes.length < 3000) return false;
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
    final isBmp = bytes[0] == 0x42 && bytes[1] == 0x4D;
    if (!isJpg && !isPng && !isWebp && !isBmp) return false;

    final dims = decodeImageDimensions(bytes);
    if (dims != null) {
      if (dims.width < 360 || dims.height < 260) return false;
      final ratio = dims.width / dims.height;
      // Reject narrow horizontal header/footer banners or ultra-tall strips
      if (ratio > 3.8 || ratio < 0.28) return false;
      // Reject small square WeChat QR codes embedded inside articles
      if ((dims.width - dims.height).abs() <= 16 && dims.width <= 460) {
        return false;
      }
    }
    return true;
  }

  /// Computes a fast deterministic content fingerprint for downloaded image bytes.
  static String fingerprintBytes(List<int> bytes) {
    var h = 2166136261;
    final step = bytes.length > 4096 ? (bytes.length ~/ 1024) : 1;
    for (int i = 0; i < bytes.length; i += step) {
      h ^= bytes[i];
      h = (h * 16777619) & 0x7fffffff;
    }
    return '${bytes.length}_${h.toRadixString(16)}';
  }

  /// Strictly deduplicates & canonicalizes calendar items so:
  /// 1. Identical image files (by contentHash or normalized URL) never appear twice.
  /// 2. Every academic year (`2025-2026学年`, `2025年`, etc.) is unified — never split or duplicated.
  /// 3. Within one year, keeps up to 2 distinct calendar images in top-to-bottom DOM order
  ///    without attaching Spring/Autumn (`春季`/`秋季`) labels.
  static List<SchoolCalendarItem> deduplicateCalendars(
    List<SchoolCalendarItem> rawItems,
  ) {
    if (rawItems.isEmpty) return const [];

    // 1. Canonicalize academicYear & dedupe exact URL / byte-content duplicates
    final uniqueByAsset = <SchoolCalendarItem>[];
    final seenUrls = <String>{};
    final seenHashes = <String>{};

    for (final raw in rawItems) {
      final normUrl = _normalizeUrl(raw.imageUrl);
      if (normUrl.isNotEmpty && !seenUrls.add(normUrl)) continue;

      String hash = raw.contentHash;
      if (hash.isEmpty && raw.localImagePath.isNotEmpty) {
        try {
          final f = File(raw.localImagePath);
          if (f.existsSync()) {
            hash = fingerprintBytes(f.readAsBytesSync());
          }
        } catch (_) {}
      }
      if (hash.isNotEmpty && !seenHashes.add(hash)) continue;

      final canonYear = raw.displayYear;
      final canonSem = raw.displaySemester;
      uniqueByAsset.add(
        raw.copyWith(
          academicYear: canonYear,
          semesterTag: canonSem,
          contentHash: hash,
        ),
      );
    }

    // 2. Group strictly by canonical academicYear (`2025-2026学年`, `2025年`, etc.)
    final byYear = <String, List<SchoolCalendarItem>>{};
    for (final item in uniqueByAsset) {
      byYear.putIfAbsent(item.displayYear, () => []).add(item);
    }

    final cleaned = <SchoolCalendarItem>[];
    for (final entry in byYear.entries) {
      final yearLabel = entry.key;
      final items = entry.value;

      // Sort newest article first, preserving DOM top-to-bottom order (`domIndex`)
      items.sort((a, b) {
        final da = b.publishedDate.compareTo(a.publishedDate);
        if (da != 0) return da;
        final domCmp = a.domIndex.compareTo(b.domIndex);
        if (domCmp != 0) return domCmp;
        return a.fetchedAt.compareTo(b.fetchedAt);
      });

      final primaryArticle = _normalizeUrl(items.first.articleUrl);
      final sameArticle = items
          .where((i) => _normalizeUrl(i.articleUrl) == primaryArticle)
          .toList()
        ..sort((a, b) => a.domIndex.compareTo(b.domIndex));

      final selected = sameArticle.take(2).toList();
      if (selected.length == 1) {
        // If a year page linked to two separate semester sub-articles, keep both images
        final primarySem = selected.first.displaySemester;
        if (primarySem.isNotEmpty) {
          final companion = items.where(
            (i) =>
                _normalizeUrl(i.articleUrl) != primaryArticle &&
                i.displaySemester.isNotEmpty &&
                i.displaySemester != primarySem,
          );
          if (companion.isNotEmpty) {
            selected.add(companion.first);
          }
        }
      }

      final cleanTitle =
          yearLabel.endsWith('校历') ? yearLabel : '$yearLabel校历';
      for (int idx = 0; idx < selected.length; idx++) {
        cleaned.add(
          selected[idx].copyWith(
            title: cleanTitle,
            academicYear: yearLabel,
            semesterTag: '',
            domIndex: idx,
          ),
        );
      }
    }

    cleaned.sort((a, b) => b.sortKey.compareTo(a.sortKey));
    return cleaned;
  }

  /// Incrementally syncs school calendars from `https://jiaowu.hbwe.edu.cn/xl.htm`:
  /// - Tries HTTPS -> relaxed TLS cert for `*.hbwe.edu.cn` -> HTTP fallback
  /// - Crawls per-year pages AND nested 春季/秋季 sub-pages (up to 2 levels)
  /// - Deduplicates strictly by byte content, URL path, and canonical `(academicYear, semester)`.
  Future<({List<SchoolCalendarItem> items, int newlyAdded})> syncCalendars({
    required List<SchoolCalendarItem> existing,
    bool allowBadCert = false,
    int maxArticlesToInspect = 12,
  }) async {
    final indexFetch = await _fetchIndexWithFallbacks(
      JwxtConstants.schoolCalendarUrl,
      allowBadCert: allowBadCert,
    );
    final dio = indexFetch.dio;
    final indexUri = indexFetch.effectiveUri;
    final indexHtml = indexFetch.html;

    final dir = await getApplicationSupportDirectory();
    final calDir = Directory('${dir.path}/school_calendars');
    if (!await calDir.exists()) {
      await calDir.create(recursive: true);
    }

    final merged = <SchoolCalendarItem>[];
    final existingByImageUrl = <String, SchoolCalendarItem>{};
    final existingHashes = <String>{};
    for (final item in existing) {
      if (item.localImagePath.isNotEmpty &&
          File(item.localImagePath).existsSync()) {
        var h = item.contentHash;
        if (h.isEmpty) {
          try {
            h = fingerprintBytes(File(item.localImagePath).readAsBytesSync());
          } catch (_) {}
        }
        final enriched = item.copyWith(contentHash: h);
        merged.add(enriched);
        existingByImageUrl[_normalizeUrl(item.imageUrl)] = enriched;
        if (h.isNotEmpty) existingHashes.add(h);
      }
    }

    int newlyAdded = 0;
    final visitedPages = <String>{_normalizeUrl(indexUri.toString())};

    Future<void> downloadCandidates({
      required String baseTitle,
      required String academicYear,
      required String defaultSemester,
      required String articleUrl,
      required String publishedDate,
      required List<SchoolCalendarImageCandidate> candidates,
    }) async {
      for (int i = 0; i < candidates.length; i++) {
        final cand = candidates[i];
        if (cand.candidateUrls
            .any((u) => existingByImageUrl.containsKey(_normalizeUrl(u)))) {
          continue;
        }

        String? winningUrl;
        List<int>? winningBytes;
        for (final candidateUrl in cand.candidateUrls) {
          final tryUrl = _matchScheme(candidateUrl, indexUri.scheme);
          try {
            final imgRes = await dio.get<List<int>>(
              tryUrl,
              options: Options(
                responseType: ResponseType.bytes,
                headers: {'Referer': articleUrl},
              ),
            );
            final bytes = imgRes.data;
            if (bytes != null && isValidImageBytes(bytes)) {
              winningUrl = tryUrl;
              winningBytes = bytes;
              break;
            }
          } catch (_) {}
        }

        if (winningUrl == null || winningBytes == null) continue;

        final hash = fingerprintBytes(winningBytes);
        if (!existingHashes.add(hash)) continue;

        final ext = _extensionForBytes(winningBytes, winningUrl);
        final id = _stableId('$winningUrl#$i');
        final file = File('${calDir.path}/cal_$id.$ext');
        await file.writeAsBytes(winningBytes, flush: true);

        final sem = cand.semesterTag.isNotEmpty
            ? cand.semesterTag
            : defaultSemester;
        final year = academicYear.isNotEmpty
            ? academicYear
            : inferAcademicYear(baseTitle, semesterHint: sem);
        final displayTitle = _composeDisplayTitle(
          baseTitle: baseTitle,
          academicYear: year,
          semesterTag: sem,
          index: i,
          totalCount: candidates.length,
        );

        final created = SchoolCalendarItem(
          id: id,
          title: displayTitle,
          articleUrl: articleUrl,
          imageUrl: winningUrl,
          localImagePath: file.path,
          publishedDate: publishedDate,
          fetchedAt: DateTime.now(),
          academicYear: year,
          semesterTag: sem,
          contentHash: hash,
          domIndex: i,
        );
        merged.add(created);
        existingByImageUrl[_normalizeUrl(winningUrl)] = created;
        newlyAdded++;
      }
    }

    // 1. Follow year/calendar links discovered on xl.htm
    final yearLinks = parseCalendarListHtml(indexHtml, baseUri: indexUri);
    for (final link in yearLinks.take(maxArticlesToInspect)) {
      final pageUrl = _matchScheme(link.url, indexUri.scheme);
      if (!visitedPages.add(_normalizeUrl(pageUrl))) continue;

      try {
        final pageUri = Uri.parse(pageUrl);
        final pageHtml = await _getHtml(
          dio,
          pageUrl,
          referer: indexUri.toString(),
        );
        if (pageHtml.isEmpty) continue;

        final pageImages =
            parseCalendarImagesHtml(pageHtml, baseUri: pageUri);
        if (pageImages.isNotEmpty) {
          await downloadCandidates(
            baseTitle: link.title,
            academicYear: link.academicYear,
            defaultSemester: link.semesterTag,
            articleUrl: pageUrl,
            publishedDate: link.date,
            candidates: pageImages,
          );
        }

        // Level 2 -> Level 3: follow 春季/秋季 sub-links strictly inside the article body
        final subLinks = parseCalendarListHtml(
          pageHtml,
          baseUri: pageUri,
          insideYearPage: true,
        );
        for (final sub in subLinks.take(4)) {
          final subUrl = _matchScheme(sub.url, indexUri.scheme);
          if (!visitedPages.add(_normalizeUrl(subUrl))) continue;
          try {
            final subUri = Uri.parse(subUrl);
            final subHtml = await _getHtml(dio, subUrl, referer: pageUrl);
            if (subHtml.isEmpty) continue;
            final subImages =
                parseCalendarImagesHtml(subHtml, baseUri: subUri);
            if (subImages.isNotEmpty) {
              // Prefer canonical academic-year span (`YYYY-(YYYY+1)学年`) over single-year sub-title
              final effYear = link.academicYear.endsWith('学年')
                  ? link.academicYear
                  : (sub.academicYear.isNotEmpty
                      ? sub.academicYear
                      : link.academicYear);
              final effSem = sub.semesterTag.isNotEmpty
                  ? sub.semesterTag
                  : link.semesterTag;
              await downloadCandidates(
                baseTitle: sub.title,
                academicYear: effYear,
                defaultSemester: effSem,
                articleUrl: subUrl,
                publishedDate: sub.date.isNotEmpty ? sub.date : link.date,
                candidates: subImages,
              );
            }
          } catch (_) {}
        }
      } catch (_) {}
    }

    // 2. Fallback: inline images directly embedded on xl.htm only if no year links yielded images
    if (merged.isEmpty) {
      final directImgs = parseCalendarImagesHtml(indexHtml, baseUri: indexUri);
      if (directImgs.isNotEmpty) {
        await downloadCandidates(
          baseTitle: '河北水利电力学院校历',
          academicYear: '',
          defaultSemester: '',
          articleUrl: indexUri.toString(),
          publishedDate: '',
          candidates: directImgs,
        );
      }
    }

    final deduped = deduplicateCalendars(merged);
    return (items: deduped, newlyAdded: newlyAdded);
  }

  /// Saves an image captured from the in-app calendar WebView crawler/fallback into the
  /// native `school_calendars/` cache, preserving its exact top-to-bottom [domIndex].
  Future<SchoolCalendarItem?> saveCapturedImageBytes({
    required List<int> bytes,
    required String title,
    required String articleUrl,
    required String imageUrl,
    String academicYearHint = '',
    String semesterHint = '',
    int domIndex = 0,
  }) async {
    if (!isValidImageBytes(bytes)) return null;
    final dir = await getApplicationSupportDirectory();
    final calDir = Directory('${dir.path}/school_calendars');
    if (!await calDir.exists()) {
      await calDir.create(recursive: true);
    }
    final hash = fingerprintBytes(bytes);
    final ext = _extensionForBytes(bytes, imageUrl);
    final id = _stableId('${imageUrl.isNotEmpty ? imageUrl : title}_$hash');
    final file = File('${calDir.path}/cal_$id.$ext');
    await file.writeAsBytes(bytes, flush: true);

    final sem = semesterHint.trim().isNotEmpty
        ? semesterHint.trim()
        : inferSemesterTag(title);
    final year = academicYearHint.trim().isNotEmpty
        ? inferAcademicYear(academicYearHint)
        : inferAcademicYear(title, semesterHint: sem);
    return SchoolCalendarItem(
      id: id,
      title: title.trim().isNotEmpty ? title.trim() : '学校校历',
      articleUrl: articleUrl,
      imageUrl: imageUrl.isNotEmpty ? imageUrl : 'webview://$id',
      localImagePath: file.path,
      fetchedAt: DateTime.now(),
      academicYear: year,
      semesterTag: sem,
      contentHash: hash,
      domIndex: domIndex,
    );
  }

  static String _composeDisplayTitle({
    required String baseTitle,
    required String academicYear,
    required String semesterTag,
    required int index,
    required int totalCount,
  }) {
    final cleanYear = academicYear.trim();
    if (cleanYear.isNotEmpty) {
      return cleanYear.endsWith('校历') ? cleanYear : '$cleanYear校历';
    }
    final clean = baseTitle.trim();
    return clean.isNotEmpty ? clean : '学校校历';
  }

  static Future<({Dio dio, Uri effectiveUri, String html})>
      _fetchIndexWithFallbacks(
    String rawUrl, {
    required bool allowBadCert,
  }) async {
    final httpsUri = Uri.parse(rawUrl);
    final httpUri = httpsUri.scheme == 'https'
        ? httpsUri.replace(scheme: 'http')
        : httpsUri;

    final attempts = <({Uri uri, bool relaxHbweCert})>[
      (uri: httpsUri, relaxHbweCert: allowBadCert),
      if (!allowBadCert) (uri: httpsUri, relaxHbweCert: true),
      if (httpUri != httpsUri) (uri: httpUri, relaxHbweCert: true),
    ];

    Object? lastErr;
    for (final attempt in attempts) {
      final dio = _createDio(relaxHbweCert: attempt.relaxHbweCert);
      try {
        final html = await _getHtml(dio, attempt.uri.toString());
        if (html.trim().length > 80) {
          return (dio: dio, effectiveUri: attempt.uri, html: html);
        }
      } catch (e) {
        lastErr = e;
      }
    }
    throw lastErr ?? StateError('无法连接校历网站');
  }

  static Future<String> _getHtml(
    Dio dio,
    String url, {
    String? referer,
  }) async {
    final res = await dio.get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        headers: {
          if (referer != null && referer.isNotEmpty) 'Referer': referer,
        },
      ),
    );
    final bytes = res.data;
    if (bytes == null || bytes.isEmpty) return '';
    return utf8.decode(bytes, allowMalformed: true);
  }

  static Dio _createDio({required bool relaxHbweCert}) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 18),
        headers: {
          HttpHeaders.userAgentHeader: JwxtConstants.defaultUserAgent,
          HttpHeaders.acceptLanguageHeader: 'zh-CN,zh;q=0.9',
          HttpHeaders.acceptHeader:
              'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8',
        },
        followRedirects: true,
        maxRedirects: 5,
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        if (relaxHbweCert) {
          client.badCertificateCallback = (cert, host, port) =>
              host.toLowerCase().endsWith('hbwe.edu.cn');
        }
        return client;
      },
    );
    return dio;
  }

  static String _matchScheme(String url, String preferredScheme) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    if (preferredScheme == 'http' &&
        uri.scheme == 'https' &&
        uri.host.toLowerCase().endsWith('hbwe.edu.cn')) {
      return uri.replace(scheme: 'http').toString();
    }
    return url;
  }

  static String _normalizeUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return raw.trim().toLowerCase();
    return '${uri.host.toLowerCase()}${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
  }

  static String _extensionForBytes(List<int> bytes, String url) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45) {
      return 'webp';
    }
    final lower = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    if (lower.endsWith('.png')) return 'png';
    if (lower.endsWith('.webp')) return 'webp';
    return 'jpg';
  }

  static String _stableId(String input) {
    var h = 2166136261;
    for (final c in input.codeUnits) {
      h ^= c;
      h = (h * 16777619) & 0x7fffffff;
    }
    return h.toRadixString(16);
  }
}
