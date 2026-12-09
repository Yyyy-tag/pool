import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/constants.dart';
import '../../services/school_calendar_service.dart';
import '../../state/app_controller.dart';

class _CrawlTask {
  final String url;
  final String title;
  final String academicYear;
  final String semesterTag;
  final String date;
  final bool isIndex;
  final bool allowSubLinks;

  const _CrawlTask({
    required this.url,
    required this.title,
    this.academicYear = '',
    this.semesterTag = '',
    this.date = '',
    this.isIndex = false,
    this.allowSubLinks = false,
  });
}

/// Invisible Chrome-engine WebView crawler that automatically visits
/// `https://jiaowu.hbwe.edu.cn/xl.htm` and each academic year's Spring/Autumn
/// calendar pages inside Android's real browser stack (bypassing Dio TLS/WAF/JS issues),
/// saving every valid calendar image straight into `AppController`.
class CalendarWebViewCrawler extends StatefulWidget {
  final AppController controller;
  final bool forceRefresh;
  final ValueChanged<String> onStatusChanged;
  final VoidCallback onFinished;

  const CalendarWebViewCrawler({
    super.key,
    required this.controller,
    required this.forceRefresh,
    required this.onStatusChanged,
    required this.onFinished,
  });

  @override
  State<CalendarWebViewCrawler> createState() => _CalendarWebViewCrawlerState();
}

class _CalendarWebViewCrawlerState extends State<CalendarWebViewCrawler> {
  WebViewController? _webCtrl;
  final List<_CrawlTask> _queue = [];
  final Set<String> _visited = {};
  final Set<String> _seenImageFps = {};
  _CrawlTask? _current;
  int _totalTasks = 1;
  int _doneTasks = 0;
  bool _finished = false;
  Timer? _stepWatchdog;
  Timer? _globalWatchdog;
  bool _stepCompleted = false;

  @override
  void initState() {
    super.initState();
    _startCrawl();
  }

  @override
  void dispose() {
    _stepWatchdog?.cancel();
    _globalWatchdog?.cancel();
    super.dispose();
  }

  String _normUrl(String raw) {
    final u = Uri.tryParse(raw.trim());
    if (u == null) return raw.trim().toLowerCase();
    return '${u.host.toLowerCase()}${u.path}${u.hasQuery ? '?${u.query}' : ''}';
  }

  void _finishCrawl() {
    if (_finished) return;
    _finished = true;
    _stepWatchdog?.cancel();
    _globalWatchdog?.cancel();
    if (mounted) {
      widget.onFinished();
    }
  }

  void _startCrawl() {
    try {
      final ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setUserAgent(JwxtConstants.defaultUserAgent)
        ..addJavaScriptChannel(
          'ShuichiAutoCalBridge',
          onMessageReceived: _onBridgeMessage,
        )
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (url) => _onPageFinished(url),
            onWebResourceError: (err) {
              if (err.isForMainFrame == true) {
                // If HTTPS failed on index page, retry over HTTP once!
                final cur = _current;
                if (cur != null &&
                    cur.isIndex &&
                    cur.url.startsWith('https://')) {
                  final httpUrl = cur.url.replaceFirst('https://', 'http://');
                  _current = _CrawlTask(
                    url: httpUrl,
                    title: cur.title,
                    isIndex: true,
                  );
                  _webCtrl?.loadRequest(Uri.parse(httpUrl));
                  return;
                }
                _advanceNext();
              }
            },
          ),
        );

      _webCtrl = ctrl;
      _globalWatchdog = Timer(const Duration(seconds: 38), _finishCrawl);

      final indexTask = const _CrawlTask(
        url: JwxtConstants.schoolCalendarUrl,
        title: '学校校历',
        isIndex: true,
      );
      _queue.add(indexTask);
      _visited.add(_normUrl(indexTask.url));
      _advanceNext();
    } catch (_) {
      // Non-WebView platform (e.g. Flutter unit/widget tests) -> exit cleanly
      WidgetsBinding.instance.addPostFrameCallback((_) => _finishCrawl());
    }
  }

  void _advanceNext() {
    if (_finished || !mounted) return;
    _stepWatchdog?.cancel();
    if (_queue.isEmpty) {
      _finishCrawl();
      return;
    }
    final next = _queue.removeAt(0);
    _current = next;
    _stepCompleted = false;
    _doneTasks++;

    if (next.isIndex) {
      widget.onStatusChanged('正在连接校历官网...');
    } else {
      final label =
          next.academicYear.isNotEmpty ? next.academicYear : next.title;
      final idx = (_doneTasks - 1).clamp(1, _totalTasks);
      widget.onStatusChanged('正在抓取校历 ($idx/$_totalTasks · $label)...');
    }

    // Per-page safety timeout so a slow page never blocks remaining years
    _stepWatchdog = Timer(const Duration(seconds: 8), () {
      if (!_stepCompleted && !_finished) {
        _advanceNext();
      }
    });

    _webCtrl?.loadRequest(Uri.parse(next.url));
  }

  Future<void> _onPageFinished(String loadedUrl) async {
    final task = _current;
    final ctrl = _webCtrl;
    if (_finished || !mounted || task == null || ctrl == null) return;
    if (_stepCompleted) return;

    try {
      // Give images and dynamic VSBS scripts a moment to finish layout/loading
      await Future<void>.delayed(const Duration(milliseconds: 650));
      if (_finished || !mounted || _current != task) return;

      final rawHtmlObj = await ctrl.runJavaScriptReturningResult(
        'document.documentElement ? document.documentElement.outerHTML : ""',
      );
      var html = rawHtmlObj.toString();
      if (html.startsWith('"') && html.endsWith('"')) {
        html = jsonDecode(html).toString();
      }

      final baseUri =
          Uri.tryParse(loadedUrl) ?? Uri.parse(task.url);

      if (task.isIndex) {
        final links = SchoolCalendarService.parseCalendarListHtml(
          html,
          baseUri: baseUri,
        );

        // Compute years already having >= 2 cached semesters (skip unless forceRefresh)
        final cachedCountByYear = <String, int>{};
        for (final c in widget.controller.schoolCalendars) {
          cachedCountByYear[c.displayYear] =
              (cachedCountByYear[c.displayYear] ?? 0) + 1;
        }

        final selected = <_CrawlTask>[];
        for (final link in links.take(8)) {
          final norm = _normUrl(link.url);
          if (!_visited.add(norm)) continue;
          if (!widget.forceRefresh &&
              link.academicYear.isNotEmpty &&
              (cachedCountByYear[link.academicYear] ?? 0) >= 2) {
            continue;
          }
          selected.add(
            _CrawlTask(
              url: link.url,
              title: link.title,
              academicYear: link.academicYear,
              semesterTag: link.semesterTag,
              date: link.date,
              allowSubLinks: true,
            ),
          );
          if (selected.length >= 6) break;
        }

        if (selected.isNotEmpty) {
          _queue.addAll(selected);
          _totalTasks = selected.length;
        } else if (links.isEmpty) {
          // If xl.htm embeds images directly without year links, capture them directly
          await _captureRenderedImagesOnCurrentPage(task, loadedUrl);
        }
        _stepCompleted = true;
        _advanceNext();
        return;
      }

      // On a year page (or 春季/秋季 sub-page): capture rendered images inside Chrome
      final capturedOnPage =
          await _captureRenderedImagesOnCurrentPage(task, loadedUrl);

      // If this year page links to separate 春季/秋季 sub-articles inside the body, queue them!
      if (task.allowSubLinks && capturedOnPage == 0) {
        final subLinks = SchoolCalendarService.parseCalendarListHtml(
          html,
          baseUri: baseUri,
          insideYearPage: true,
        );
        for (final sub in subLinks.take(3)) {
          if (!_visited.add(_normUrl(sub.url))) continue;
          final effYear = task.academicYear.endsWith('学年')
              ? task.academicYear
              : (sub.academicYear.isNotEmpty
                  ? sub.academicYear
                  : task.academicYear);
          _queue.insert(
            0,
            _CrawlTask(
              url: sub.url,
              title: sub.title,
              academicYear: effYear,
              semesterTag: sub.semesterTag.isNotEmpty
                  ? sub.semesterTag
                  : task.semesterTag,
              date: sub.date.isNotEmpty ? sub.date : task.date,
              allowSubLinks: false,
            ),
          );
          _totalTasks++;
        }
      }

      _stepCompleted = true;
      _advanceNext();
    } catch (_) {
      _stepCompleted = true;
      _advanceNext();
    }
  }

  /// Waits briefly for images in Chrome to decode and sends all calendar-sized images
  /// via `ShuichiAutoCalBridge`. Returns how many candidate images were triggered.
  Future<int> _captureRenderedImagesOnCurrentPage(
    _CrawlTask task,
    String pageUrl,
  ) async {
    final ctrl = _webCtrl;
    if (ctrl == null) return 0;

    // Wait up to 1.8s for images in content containers to finish downloading inside Chrome
    for (int attempt = 0; attempt < 4; attempt++) {
      try {
        final ready = await ctrl.runJavaScriptReturningResult(r'''
          (function() {
            var scopes = document.querySelectorAll('[id^="vsb_content"], .v_news_content, .wp_articlecontent, .article_content, .content');
            var roots = scopes.length ? scopes : [document.body];
            var pending = 0;
            roots.forEach(function(sc) {
              if (!sc) return;
              sc.querySelectorAll('img').forEach(function(im) {
                if (!im.complete) pending++;
              });
            });
            return pending;
          })();
        ''');
        if (ready.toString() == '0') break;
      } catch (_) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (_finished || !mounted || _current != task) return 0;
    }

    try {
      final metaJson = jsonEncode({
        'taskTitle': task.title,
        'academicYear': task.academicYear,
        'semesterTag': task.semesterTag,
        'pageUrl': pageUrl,
      });
      final countRes = await ctrl.runJavaScriptReturningResult('''
        (function() {
          var meta = $metaJson;
          var pageHeading = (document.querySelector('h1, h2, .title, .arti_title, .news_title') || {}).innerText || document.title || '';
          pageHeading = pageHeading.replace(/\\s+/g, ' ').trim();
          var scopes = document.querySelectorAll('[id^="vsb_content"], .v_news_content, form[name="_newscontent_fromname"], .wp_articlecontent, .article_content, .news_content, .content');
          var roots = scopes.length ? scopes : [document.body];
          var imgs = [];
          var seenSrc = {};
          for (var r = 0; r < roots.length; r++) {
            var sc = roots[r];
            if (!sc) continue;
            var foundHere = [];
            sc.querySelectorAll('img').forEach(function(im) {
              var w = im.naturalWidth || im.width || 0;
              var h = im.naturalHeight || im.height || 0;
              if (w < 360 || h < 260) return;
              var ratio = w / h;
              if (ratio > 3.8 || ratio < 0.28) return;
              if (Math.abs(w - h) <= 16 && w <= 460) return;
              var src = (im.currentSrc || im.src || '').trim();
              var low = src.toLowerCase();
              if (!src || low.indexOf('logo') >= 0 || low.indexOf('banner') >= 0 ||
                  low.indexOf('icon') >= 0 || low.indexOf('ewm') >= 0 || low.indexOf('qr') >= 0) return;
              if (seenSrc[src]) return;
              seenSrc[src] = true;
              foundHere.push(im);
            });
            if (foundHere.length > 0) {
              imgs = foundHere;
              break;
            }
          }

          var triggered = 0;
          imgs.forEach(function(im, idx) {
            try {
              var w = im.naturalWidth || im.width || 0;
              var h = im.naturalHeight || im.height || 0;
              var src = (im.currentSrc || im.src || '').trim();
              var prevText = '';
              try {
                var p = im.parentElement;
                if (p) {
                  var pt = (p.innerText || '').replace(/\\s+/g, ' ').trim();
                  if (pt.length <= 40) prevText += ' ' + pt;
                  if (p.previousElementSibling) {
                    var st = (p.previousElementSibling.innerText || '').replace(/\\s+/g, ' ').trim();
                    if (st.length <= 40) prevText += ' ' + st;
                  }
                }
              } catch (e) {}
              var caption = ((im.alt || '') + ' ' + (im.title || '') + ' ' + prevText).replace(/\\s+/g, ' ').trim();
              var yearBase = (meta.academicYear || meta.taskTitle || pageHeading).replace(/\\s+/g, ' ').trim();
              var fullTitle = (yearBase + ' ' + meta.semesterTag + ' ' + caption).replace(/\\s+/g, ' ').trim();

              function send(dataUrl) {
                if (!dataUrl || dataUrl.length < 4000) return;
                try {
                  ShuichiAutoCalBridge.postMessage(JSON.stringify({
                    dataUrl: dataUrl,
                    title: fullTitle,
                    academicYear: yearBase,
                    semesterCaption: (meta.semesterTag + ' ' + caption).trim(),
                    domIndex: idx,
                    imgUrl: src,
                    pageUrl: meta.pageUrl
                  }));
                } catch (e) {}
              }

              triggered++;
              try {
                var c = document.createElement('canvas');
                c.width = Math.min(w, 1400);
                c.height = Math.round(h * (c.width / w));
                c.getContext('2d').drawImage(im, 0, 0, c.width, c.height);
                send(c.toDataURL('image/jpeg', 0.85));
              } catch (taintErr) {
                fetch(src, { credentials: 'include' })
                  .then(function(res) { return res.blob(); })
                  .then(function(blob) {
                    var fr = new FileReader();
                    fr.onloadend = function() {
                      if (typeof fr.result === 'string') send(fr.result);
                    };
                    fr.readAsDataURL(blob);
                  })
                  .catch(function() {});
              }
            } catch (e) {}
          });
          return triggered;
        })();
      ''');

      final count = int.tryParse(countRes.toString()) ?? 0;
      if (count > 0) {
        // Give async canvas/fetch bridge messages a brief window to flush before navigating
        await Future<void>.delayed(const Duration(milliseconds: 550));
      }
      return count;
    } catch (_) {
      return 0;
    }
  }

  Future<void> _onBridgeMessage(JavaScriptMessage msg) async {
    try {
      final map = Map<String, dynamic>.from(jsonDecode(msg.message) as Map);
      final dataUrl = (map['dataUrl'] ?? '').toString();
      final title = (map['title'] ?? '').toString();
      final academicYear = (map['academicYear'] ?? '').toString();
      final semCap = (map['semesterCaption'] ?? '').toString();
      final domIndex = int.tryParse('${map['domIndex']}') ?? 0;
      final imgUrl = (map['imgUrl'] ?? '').toString();
      final pageUrl = (map['pageUrl'] ?? '').toString();
      if (!dataUrl.startsWith('data:image/')) return;
      final comma = dataUrl.indexOf(',');
      if (comma < 0) return;
      final b64 = dataUrl.substring(comma + 1).trim();
      if (b64.length < 3000) return;

      final fp =
          '${b64.length}_${b64.substring(0, 48)}_${b64.substring(b64.length - 48)}';
      if (!_seenImageFps.add(fp)) return;

      final bytes = base64Decode(b64);
      await widget.controller.saveCapturedSchoolCalendarImage(
        bytes: bytes,
        title: title,
        articleUrl: pageUrl,
        imageUrl: imgUrl,
        academicYearHint: academicYear,
        semesterHint: SchoolCalendarService.inferSemesterTag(semCap),
        domIndex: domIndex,
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _webCtrl;
    if (ctrl == null || _finished) return const SizedBox.shrink();
    // Mount with real 360x640 viewport off-screen at 0 opacity so Chrome lays out & loads images cleanly
    return Positioned(
      left: -2000,
      top: 0,
      width: 360,
      height: 640,
      child: IgnorePointer(
        child: Opacity(
          opacity: 0.0,
          child: WebViewWidget(controller: ctrl),
        ),
      ),
    );
  }
}
