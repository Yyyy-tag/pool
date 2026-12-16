import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/constants.dart';
import '../../models/cet_data.dart';
import '../../services/cet_parser.dart';
import '../../services/native_file_helper.dart';
import '../../state/app_controller.dart';
import '../widgets/shuichi_web_helpers.dart';

enum CetPortalMode { scores, history, exams }

/// Embedded official NEEA CET WebView (`cjcx.neea.edu.cn` & `cet-bm.neea.edu.cn`):
/// - User completes login & verification natively on the official portal
/// - Passively observes XHR/fetch JSON, DOM tables (header-mapped & KV detail),
///   mobile cards, iframes, AND downloads official 电子成绩报告单 (both PDF and image)
/// - Automatically renders downloaded PDF reports to high-res preview images via Android
///   `PdfRenderer` and auto-persists captured data to `AppController` so pressing back
///   never loses synced scores or downloaded reports.
class CetWebViewScreen extends StatefulWidget {
  final AppController controller;
  final CetPortalMode initialMode;

  /// Optional score record when opened from a specific detail sheet to download
  /// its 电子成绩报告单 — pre-seeds matching hints so the downloaded file binds accurately.
  final CetScoreRecord? targetRecord;

  const CetWebViewScreen({
    super.key,
    required this.controller,
    this.initialMode = CetPortalMode.history,
    this.targetRecord,
  });

  @override
  State<CetWebViewScreen> createState() => _CetWebViewScreenState();
}

class _CetWebViewScreenState extends State<CetWebViewScreen> {
  WebViewController? _webController;
  final ShuichiWebBackGuard _backGuard = ShuichiWebBackGuard();
  late CetPortalMode _mode;
  int _progress = 0;
  String _currentUrl = '';
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _downloadingReport = false;
  bool _hasNewCapture = false;
  Timer? _domScanTimer;

  CetData _captured = const CetData();
  final Set<String> _savedAssetFingerprints = {};
  final Set<String> _downloadedPdfUrls = {};

  // Separate the row actually clicked inside the WebView from the optional detail-sheet target,
  // so downloading CET-6 while opened from CET-4 NEVER cross-binds onto CET-4!
  CetContextHint? _webClickedHint;
  CetContextHint? _targetHint;

  CetContextHint? get _activeHint => _webClickedHint ?? _targetHint;

  String _urlForMode(CetPortalMode m) => switch (m) {
        CetPortalMode.scores => JwxtConstants.cetScoreQueryUrl,
        CetPortalMode.history => JwxtConstants.cetScoreHistoryUrl,
        CetPortalMode.exams => JwxtConstants.cetExamRegisterUrl,
      };

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _captured = widget.controller.cetData;
    final target = widget.targetRecord;
    if (target != null) {
      _targetHint = CetContextHint(
        level: target.level,
        score: target.totalScore,
        session: target.hasConcreteSession ? target.examSession : '',
        reportNo: target.reportNumber,
        ticketNo: target.ticketNumber,
      );
    }
    _initWebView();
  }

  @override
  void dispose() {
    _domScanTimer?.cancel();
    super.dispose();
  }

  bool _looksLikePdfOrReportDownloadUrl(String rawUrl) {
    final lower = rawUrl.toLowerCase();
    if (lower.endsWith('.pdf') || lower.contains('.pdf?')) return true;
    return lower.contains('downloadpdf') ||
        lower.contains('getpdf') ||
        lower.contains('downpdf') ||
        lower.contains('downloadreport') ||
        lower.contains('reportpdf') ||
        lower.contains('cjddownload') ||
        lower.contains('downcert') ||
        lower.contains('exportpdf') ||
        (lower.contains('neea.') &&
            (lower.contains('download') || lower.contains('down')) &&
            (lower.contains('pdf') ||
                lower.contains('cert') ||
                lower.contains('report') ||
                lower.contains('cjd')));
  }

  void _initWebView() {
    final startUrl = _urlForMode(_mode);
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..enableZoom(true)
      ..setUserAgent(JwxtConstants.defaultUserAgent)
      ..addJavaScriptChannel(
        'ShuichiCetBridge',
        onMessageReceived: _onBridgeMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onNavigationRequest: (req) {
            if (_looksLikePdfOrReportDownloadUrl(req.url)) {
              _downloadReportFromUrl(req.url);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            if (mounted) setState(() => _currentUrl = url);
            _injectPassiveObserver();
          },
          onPageFinished: (url) async {
            if (mounted) setState(() => _currentUrl = url);
            await ShuichiWebBackGuard.injectInPlaceLinkFix(_webController!);
            await _updateNavState();
            await _injectPassiveObserver();
            await _scanCurrentDom(silent: true);
          },
        ),
      )
      ..loadRequest(Uri.parse(startUrl));

    unawaited(ShuichiWebFilePicker.attachTo(ctrl));
    _webController = ctrl;
    _currentUrl = startUrl;

    _domScanTimer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
      if (mounted) _scanCurrentDom(silent: true);
    });
  }

  void _onBridgeMessage(JavaScriptMessage msg) {
    try {
      final decoded = jsonDecode(msg.message);
      if (decoded is! Map) return;
      final type = (decoded['type'] ?? '').toString();
      if (type == 'xhr') {
        final body = (decoded['body'] ?? '').toString();
        final url = (decoded['url'] ?? _currentUrl).toString();
        final parsed = CetParser.parseJsonPayload(
          body,
          sourceUrl: url,
          hint: _activeHint,
        );
        _absorbParsed(parsed);
      } else if (type == 'clickHint') {
        final text = (decoded['text'] ?? '').toString();
        final hint = CetParser.extractHintsFromText(text);
        if (!hint.isEmpty) {
          _webClickedHint = hint;
        }
      } else if (type == 'reportImage') {
        final dataUrl = (decoded['dataUrl'] ?? '').toString();
        final ctxText = (decoded['contextText'] ?? '').toString();
        _handleCapturedReportImage(dataUrl, contextText: ctxText);
      } else if (type == 'reportPdf') {
        final dataUrl = (decoded['dataUrl'] ?? '').toString();
        final ctxText = (decoded['contextText'] ?? '').toString();
        _handleCapturedReportPdfDataUrl(dataUrl, contextText: ctxText);
      } else if (type == 'downloadUrl') {
        final url = (decoded['url'] ?? '').toString();
        final cookie = (decoded['cookie'] ?? '').toString();
        final ctxText = (decoded['contextText'] ?? '').toString();
        if (url.startsWith('http')) {
          _downloadReportFromUrl(
            url,
            cookieHeader: cookie,
            contextText: ctxText,
          );
        }
      }
    } catch (_) {}
  }

  void _absorbParsed(CetParseResult parsed) {
    if (parsed.isEmpty || !mounted) return;
    final next = _captured.mergeWith(
      incomingScores: parsed.scores,
      incomingExams: parsed.exams,
    );
    if (_cetDataChanged(_captured, next)) {
      setState(() {
        _captured = next;
        _hasNewCapture = true;
      });
      _persistCapturedSilently(next);
    }
    for (final img in parsed.images) {
      _handleCapturedReportImage(
        img.dataUrl,
        levelHint: img.levelHint,
        scoreHint: img.totalScoreHint,
        sessionHint: img.sessionHint,
        reportNoHint: img.reportNoHint,
      );
    }
    for (final pdf in parsed.pdfs) {
      if (pdf.isDataUrl) {
        _handleCapturedReportPdfDataUrl(
          pdf.source,
          levelHint: pdf.levelHint,
          scoreHint: pdf.totalScoreHint,
          sessionHint: pdf.sessionHint,
          reportNoHint: pdf.reportNoHint,
        );
      } else {
        _downloadReportFromUrl(
          pdf.source,
          levelHint: pdf.levelHint,
          scoreHint: pdf.totalScoreHint,
          sessionHint: pdf.sessionHint,
          reportNoHint: pdf.reportNoHint,
        );
      }
    }
  }

  void _persistCapturedSilently(CetData data) {
    if (data.isEmpty) return;
    unawaited(
      widget.controller.mergeCetData(
        scores: data.scores,
        exams: data.exams,
      ),
    );
  }

  bool _cetDataChanged(CetData a, CetData b) {
    if (a.scores.length != b.scores.length ||
        a.exams.length != b.exams.length) {
      return true;
    }
    for (int i = 0; i < a.scores.length; i++) {
      final sa = a.scores[i];
      final sb = b.scores[i];
      if (sa.id != sb.id ||
          sa.level != sb.level ||
          sa.examSession != sb.examSession ||
          sa.totalScore != sb.totalScore ||
          sa.listeningScore != sb.listeningScore ||
          sa.readingScore != sb.readingScore ||
          sa.writingScore != sb.writingScore ||
          sa.ticketNumber != sb.ticketNumber ||
          sa.reportNumber != sb.reportNumber ||
          sa.spokenGrade != sb.spokenGrade ||
          sa.school != sb.school ||
          sa.reportImagePath != sb.reportImagePath ||
          sa.reportPdfPath != sb.reportPdfPath) {
        return true;
      }
    }
    for (int i = 0; i < a.exams.length; i++) {
      if (a.exams[i].id != b.exams[i].id ||
          a.exams[i].room != b.exams[i].room ||
          a.exams[i].seatNumber != b.exams[i].seatNumber) {
        return true;
      }
    }
    return false;
  }

  Future<Directory> _ensureReportsDir() async {
    final dir = await getApplicationSupportDirectory();
    final reportsDir = Directory('${dir.path}/cet_reports');
    if (!await reportsDir.exists()) {
      await reportsDir.create(recursive: true);
    }
    return reportsDir;
  }

  void _attachAndPersistReport({
    String? imagePath,
    String? pdfPath,
    required String contextText,
    CetContextHint? fileHint,
    CetLevel? levelHint,
    int? scoreHint,
    String sessionHint = '',
    String reportNoHint = '',
    String ticketHint = '',
    bool notifyToast = false,
  }) {
    if (!mounted) return;
    final ctxHint = contextText.isNotEmpty
        ? CetParser.extractHintsFromText(contextText)
        : null;

    // Priority: 1. Explicit/file/PDF identity -> 2. Unambiguous detail page -> 3. Clicked row -> 4. Detail target fallback
    final resolvedFromWeb = (fileHint != null && !fileHint.isEmpty)
        ? fileHint
        : ((ctxHint != null && ctxHint.level != null) ? ctxHint : _webClickedHint);

    final effLevel =
        levelHint ?? fileHint?.level ?? ctxHint?.level ?? _webClickedHint?.level ?? _targetHint?.level;
    final effReport = reportNoHint.isNotEmpty
        ? reportNoHint
        : (fileHint?.reportNo.isNotEmpty == true
            ? fileHint!.reportNo
            : (ctxHint?.reportNo.isNotEmpty == true
                ? ctxHint!.reportNo
                : (_webClickedHint?.reportNo.isNotEmpty == true
                    ? _webClickedHint!.reportNo
                    : (resolvedFromWeb == null ? (_targetHint?.reportNo ?? '') : ''))));
    final effTicket = ticketHint.isNotEmpty
        ? ticketHint
        : (fileHint?.ticketNo.isNotEmpty == true
            ? fileHint!.ticketNo
            : (ctxHint?.ticketNo.isNotEmpty == true
                ? ctxHint!.ticketNo
                : (_webClickedHint?.ticketNo.isNotEmpty == true
                    ? _webClickedHint!.ticketNo
                    : (resolvedFromWeb == null ? (_targetHint?.ticketNo ?? '') : ''))));

    // Only reuse target score/session when the resolved level does NOT contradict targetRecord!
    final sameAsTargetLevel =
        _targetHint?.level == null || effLevel == null || effLevel == _targetHint!.level;
    final effScore = scoreHint ??
        ctxHint?.score ??
        _webClickedHint?.score ??
        (sameAsTargetLevel ? _targetHint?.score : null);
    final effSession = sessionHint.isNotEmpty
        ? sessionHint
        : (fileHint?.session.isNotEmpty == true
            ? fileHint!.session
            : (ctxHint?.session.isNotEmpty == true
                ? ctxHint!.session
                : (_webClickedHint?.session.isNotEmpty == true
                    ? _webClickedHint!.session
                    : (sameAsTargetLevel ? (_targetHint?.session ?? '') : ''))));

    CetScoreRecord? attachedTo;
    setState(() {
      var next = _captured;
      if (next.scores.isEmpty && effLevel != null && effScore != null) {
        final created = CetScoreRecord(
          id: '${effLevel.storageKey}_${effSession}_$effScore',
          level: effLevel,
          examSession: effSession.isNotEmpty ? effSession : 'CET成绩',
          totalScore: effScore,
          ticketNumber: effTicket,
          reportNumber: effReport,
          reportImagePath: imagePath ?? '',
          reportPdfPath: pdfPath ?? '',
        );
        next = next.mergeWith(incomingScores: [created]);
        attachedTo = created;
      } else if (next.scores.isNotEmpty) {
        final res = next.attachReportFilesWithMatch(
          imagePath: imagePath,
          pdfPath: pdfPath,
          levelHint: effLevel,
          totalScoreHint: effScore,
          sessionHint: effSession,
          reportNoHint: effReport,
          ticketHint: effTicket,
        );
        next = res.data;
        attachedTo = res.attachedTo;
      }
      if (attachedTo != null) {
        _captured = next;
        _hasNewCapture = true;
      }
    });

    if (attachedTo != null) {
      _persistCapturedSilently(_captured);
    }

    if (notifyToast && mounted) {
      final target = widget.targetRecord;
      final String toastMsg;
      if (attachedTo == null) {
        toastMsg = '未能识别该报告单所属科目，请先打开对应成绩详情后再下载';
      } else if (target != null && attachedTo!.level != target.level) {
        toastMsg = '该报告单属于 ${attachedTo!.level.code}，已自动归档到对应记录';
      } else {
        toastMsg = '已保存 ${attachedTo!.level.code} 电子成绩报告单';
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(toastMsg)),
      );
    }
  }

  Future<void> _handleCapturedReportImage(
    String dataUrl, {
    String contextText = '',
    CetLevel? levelHint,
    int? scoreHint,
    String sessionHint = '',
    String reportNoHint = '',
  }) async {
    if (!dataUrl.startsWith('data:image/') || dataUrl.length < 4000) return;
    final comma = dataUrl.indexOf(',');
    if (comma < 0) return;
    final b64 = dataUrl.substring(comma + 1).trim();
    if (b64.length < 3000) return;

    final fp =
        'img_${b64.length}_${b64.substring(0, 64)}_${b64.substring(b64.length - 64)}';
    if (!_savedAssetFingerprints.add(fp)) return;

    try {
      final bytes = base64Decode(b64);
      // Strictly reject website header banners (like 中国教育考试网 wide logo), icons & QR codes!
      if (!CetParser.isValidReportImageBytes(bytes)) return;

      final reportsDir = await _ensureReportsDir();
      final ext = dataUrl.contains('image/png') ? 'png' : 'jpg';
      final file = File(
        '${reportsDir.path}/cet_${DateTime.now().millisecondsSinceEpoch}_${bytes.length}.$ext',
      );
      await file.writeAsBytes(bytes, flush: true);

      _attachAndPersistReport(
        imagePath: file.path,
        contextText: contextText,
        levelHint: levelHint,
        scoreHint: scoreHint,
        sessionHint: sessionHint,
        reportNoHint: reportNoHint,
      );
    } catch (_) {}
  }

  Future<void> _handleCapturedReportPdfDataUrl(
    String dataUrl, {
    String contextText = '',
    CetLevel? levelHint,
    int? scoreHint,
    String sessionHint = '',
    String reportNoHint = '',
  }) async {
    final comma = dataUrl.indexOf(',');
    final b64 = (comma >= 0 ? dataUrl.substring(comma + 1) : dataUrl).trim();
    if (b64.length < 1000) return;

    final fp =
        'pdf_${b64.length}_${b64.substring(0, 48)}_${b64.substring(b64.length - 48)}';
    if (!_savedAssetFingerprints.add(fp)) return;

    try {
      final bytes = base64Decode(b64);
      await _savePdfBytesAndRender(
        bytes,
        contextText: contextText,
        levelHint: levelHint,
        scoreHint: scoreHint,
        sessionHint: sessionHint,
        reportNoHint: reportNoHint,
      );
    } catch (_) {}
  }

  Future<void> _savePdfBytesAndRender(
    List<int> bytes, {
    String? sourceUrl,
    String contextText = '',
    CetLevel? levelHint,
    int? scoreHint,
    String sessionHint = '',
    String reportNoHint = '',
  }) async {
    // Verify PDF magic header `%PDF-`
    if (bytes.length < 800 ||
        bytes[0] != 0x25 ||
        bytes[1] != 0x50 ||
        bytes[2] != 0x44 ||
        bytes[3] != 0x46) {
      return;
    }

    final fileHint = CetParser.extractHintsFromPdfOrUrl(
      pdfBytes: bytes,
      url: sourceUrl,
    );

    final reportsDir = await _ensureReportsDir();
    final stamp = '${DateTime.now().millisecondsSinceEpoch}_${bytes.length}';
    final pdfFile = File('${reportsDir.path}/cet_report_$stamp.pdf');
    await pdfFile.writeAsBytes(bytes, flush: true);

    final jpgPath = '${reportsDir.path}/cet_report_$stamp.jpg';
    final rendered = await NativeFileHelper.renderPdfToImage(
      pdfPath: pdfFile.path,
      outputImagePath: jpgPath,
      maxWidth: 1280,
    );

    _attachAndPersistReport(
      pdfPath: pdfFile.path,
      imagePath: rendered ? jpgPath : null,
      contextText: contextText,
      fileHint: fileHint,
      levelHint: levelHint,
      scoreHint: scoreHint,
      sessionHint: sessionHint,
      reportNoHint: reportNoHint,
      notifyToast: true,
    );
  }

  Future<void> _downloadReportFromUrl(
    String url, {
    String? cookieHeader,
    String contextText = '',
    CetLevel? levelHint,
    int? scoreHint,
    String sessionHint = '',
    String reportNoHint = '',
  }) async {
    if (!_downloadedPdfUrls.add(url)) return;
    if (mounted) setState(() => _downloadingReport = true);

    try {
      String cookies = (cookieHeader ?? '').trim();
      if (cookies.isEmpty && _webController != null) {
        try {
          final rawCookie =
              await _webController!.runJavaScriptReturningResult('document.cookie');
          cookies = rawCookie.toString().replaceAll('"', '').trim();
        } catch (_) {}
      }

      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 12),
          receiveTimeout: const Duration(seconds: 25),
          headers: {
            HttpHeaders.userAgentHeader: JwxtConstants.defaultUserAgent,
            if (cookies.isNotEmpty) HttpHeaders.cookieHeader: cookies,
            if (_currentUrl.startsWith('http')) 'Referer': _currentUrl,
          },
          followRedirects: true,
          maxRedirects: 5,
        ),
      );

      final res = await dio.get<List<int>>(
        url,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = res.data;
      if (bytes == null || bytes.length < 800) {
        _downloadedPdfUrls.remove(url);
        return;
      }

      // Check PDF magic `%PDF-`
      if (bytes[0] == 0x25 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x44 &&
          bytes[3] == 0x46) {
        await _savePdfBytesAndRender(
          bytes,
          sourceUrl: url,
          contextText: contextText,
          levelHint: levelHint,
          scoreHint: scoreHint,
          sessionHint: sessionHint,
          reportNoHint: reportNoHint,
        );
        return;
      }

      // Accept downloaded image ONLY if it matches portrait/A4 report card proportions!
      if (CetParser.isValidReportImageBytes(bytes)) {
        final isPng = bytes[0] == 0x89 && bytes[1] == 0x50;
        final reportsDir = await _ensureReportsDir();
        final ext = isPng ? 'png' : 'jpg';
        final imgFile = File(
          '${reportsDir.path}/cet_report_${DateTime.now().millisecondsSinceEpoch}_${bytes.length}.$ext',
        );
        await imgFile.writeAsBytes(bytes, flush: true);
        _attachAndPersistReport(
          imagePath: imgFile.path,
          contextText: contextText,
          fileHint: CetParser.extractHintsFromPdfOrUrl(url: url),
          levelHint: levelHint,
          scoreHint: scoreHint,
          sessionHint: sessionHint,
          reportNoHint: reportNoHint,
          notifyToast: true,
        );
      } else {
        _downloadedPdfUrls.remove(url);
      }
    } catch (_) {
      _downloadedPdfUrls.remove(url);
    } finally {
      if (mounted) setState(() => _downloadingReport = false);
    }
  }

  /// Installs read-only XHR/fetch + Blob PDF + click-context + `<a download>` observers
  /// on top window and same-origin iframes.
  Future<void> _injectPassiveObserver() async {
    final ctrl = _webController;
    if (ctrl == null) return;
    try {
      await ctrl.runJavaScript(r'''
        (function() {
          function installOn(win) {
            if (!win || win.__shuichiCetHooked) return;
            win.__shuichiCetHooked = true;
            function postMsg(obj) {
              try { ShuichiCetBridge.postMessage(JSON.stringify(obj)); } catch (e) {}
            }
            function pageCtx() {
              try { return (win.document && win.document.body) ? win.document.body.innerText.slice(0, 1500) : ''; } catch (e) { return ''; }
            }
            function postXhr(url, body) {
              if (!body || body.length < 12 || body.length > 1500000) return;
              postMsg({ type: 'xhr', url: String(url || win.location.href), body: String(body) });
            }
            function emitBlob(blob, fallbackType) {
              if (!blob || blob.size < 800 || blob.size > 15000000) return;
              var t = (blob.type || fallbackType || '').toLowerCase();
              // Only forward PDF / octet-stream blobs (skip random site header/logo images!)
              if (t.indexOf('pdf') < 0 && t.indexOf('octet-stream') < 0) return;
              var fr = new FileReader();
              fr.onloadend = function() {
                if (typeof fr.result !== 'string') return;
                var res = fr.result;
                if (t.indexOf('pdf') >= 0 || res.indexOf('data:application/pdf') === 0 || (res.indexOf('JVBERi0') > 0 && res.indexOf('JVBERi0') < 64)) {
                  postMsg({ type: 'reportPdf', dataUrl: res, contextText: pageCtx() });
                }
              };
              fr.readAsDataURL(blob);
            }

            // 1. Hook URL.createObjectURL (catches Blob PDFs created for <a download> or pdf.js!)
            if (win.URL && win.URL.createObjectURL) {
              var origCreateUrl = win.URL.createObjectURL;
              win.URL.createObjectURL = function(obj) {
                try {
                  if (obj && obj instanceof win.Blob) {
                    var bt = (obj.type || '').toLowerCase();
                    if (bt.indexOf('pdf') >= 0 || bt.indexOf('octet-stream') >= 0) {
                      emitBlob(obj, bt);
                    }
                  }
                } catch (e) {}
                return origCreateUrl.apply(this, arguments);
              };
            }

            // 2. Hook fetch (JSON and PDF streams only — never grab site logo/header images!)
            var origFetch = win.fetch;
            if (origFetch) {
              win.fetch = function() {
                var reqUrl = arguments[0] && arguments[0].url ? arguments[0].url : String(arguments[0] || '');
                return origFetch.apply(this, arguments).then(function(resp) {
                  try {
                    var ct = ((resp.headers && resp.headers.get('content-type')) || '').toLowerCase();
                    var cd = ((resp.headers && resp.headers.get('content-disposition')) || '').toLowerCase();
                    if (ct.indexOf('pdf') >= 0 || cd.indexOf('.pdf') >= 0) {
                      resp.clone().blob().then(function(b) { emitBlob(b, 'application/pdf'); });
                    } else if (ct.indexOf('octet-stream') >= 0) {
                      resp.clone().blob().then(function(b) { emitBlob(b, 'application/octet-stream'); });
                    } else if (ct.indexOf('image/') !== 0) {
                      resp.clone().text().then(function(txt) { postXhr(reqUrl, txt); });
                    }
                  } catch (e) {}
                  return resp;
                });
              };
            }

            // 3. Hook XMLHttpRequest (text, json, blob, and arraybuffer!)
            var origOpen = win.XMLHttpRequest.prototype.open;
            var origSend = win.XMLHttpRequest.prototype.send;
            win.XMLHttpRequest.prototype.open = function(method, url) {
              this.__shuichiUrl = url;
              return origOpen.apply(this, arguments);
            };
            win.XMLHttpRequest.prototype.send = function() {
              this.addEventListener('load', function() {
                try {
                  var ct = (this.getResponseHeader && this.getResponseHeader('content-type') || '').toLowerCase();
                  if (this.responseType === '' || this.responseType === 'text') {
                    postXhr(this.__shuichiUrl, this.responseText);
                  } else if (this.responseType === 'json' && this.response) {
                    postXhr(this.__shuichiUrl, JSON.stringify(this.response));
                  } else if (this.responseType === 'blob' && this.response) {
                    emitBlob(this.response, ct);
                  } else if (this.responseType === 'arraybuffer' && this.response) {
                    emitBlob(new win.Blob([this.response], { type: ct || 'application/octet-stream' }), ct);
                  }
                } catch (e) {}
              });
              return origSend.apply(this, arguments);
            };

            // 4. Capture click context (score row / card) & intercept direct PDF <a download> clicks
            if (win.document) {
              win.document.addEventListener('click', function(e) {
                try {
                  var el = e.target;
                  var anchor = null;
                  for (var depth = 0; depth < 7 && el; depth++) {
                    if (!anchor && el.tagName === 'A' && el.href) anchor = el;
                    var t = (el.innerText || '').replace(/\s+/g, ' ').trim();
                    if (t.length >= 8 && t.length <= 360 && /(四级|六级|CET)/i.test(t) && /\d{3}/.test(t)) {
                      postMsg({ type: 'clickHint', text: t });
                      break;
                    }
                    el = el.parentElement;
                  }
                  if (anchor && anchor.href) {
                    var href = anchor.href;
                    var low = href.toLowerCase();
                    if (href.indexOf('http') === 0 && (anchor.hasAttribute('download') || low.indexOf('.pdf') >= 0 || low.indexOf('downloadpdf') >= 0 || low.indexOf('getpdf') >= 0 || low.indexOf('reportpdf') >= 0)) {
                      postMsg({
                        type: 'downloadUrl',
                        url: href,
                        cookie: win.document.cookie || '',
                        contextText: pageCtx()
                      });
                    }
                  }
                } catch (ex) {}
              }, true);
            }
          }
          installOn(window);
          document.querySelectorAll('iframe').forEach(function(f) {
            try { installOn(f.contentWindow); } catch (e) {}
          });
        })();
      ''');
    } catch (_) {}
  }

  /// Scans top document + accessible iframes for grouped tables, mobile score cards,
  /// PDF.js text layers, embedded PDF links, and rendered 电子成绩报告单 canvases/images.
  Future<void> _scanCurrentDom({required bool silent}) async {
    final ctrl = _webController;
    if (ctrl == null) return;
    try {
      final raw = await ctrl.runJavaScriptReturningResult(r'''
        (function() {
          var docs = [document];
          document.querySelectorAll('iframe').forEach(function(f) {
            try {
              if (f.src && f.src.toLowerCase().indexOf('.pdf') >= 0) {
                ShuichiCetBridge.postMessage(JSON.stringify({
                  type: 'downloadUrl',
                  url: f.src,
                  cookie: document.cookie || '',
                  contextText: (document.body && document.body.innerText || '').slice(0, 1200)
                }));
              }
              if (f.contentDocument) docs.push(f.contentDocument);
            } catch (e) {}
          });

          var tables = [];
          var flatRows = [];
          var cards = [];
          var textParts = [];
          var seenCard = {};

          docs.forEach(function(doc) {
            if (!doc || !doc.body) return;

            doc.querySelectorAll('table').forEach(function(tbl) {
              var tRows = [];
              tbl.querySelectorAll('tr').forEach(function(tr) {
                var cells = [];
                tr.querySelectorAll('th,td').forEach(function(td) {
                  var t = (td.innerText || td.textContent || '').replace(/\s+/g, ' ').trim();
                  if (t) cells.push(t);
                });
                if (cells.length >= 2) {
                  tRows.push(cells);
                  flatRows.push(cells);
                }
              });
              if (tRows.length > 0) tables.push(tRows);
            });

            var cardSel = 'li, dl, [class*="item"], [class*="card"], [class*="score"], [class*="grade"], [class*="result"], [class*="cj"], [class*="row"], [class*="detail"], [class*="report"]';
            doc.querySelectorAll(cardSel).forEach(function(el) {
              if (el.tagName === 'TR') return;
              var t = (el.innerText || '').replace(/\s+/g, ' ').trim();
              if (t.length >= 10 && t.length <= 520 && /(四级|六级|CET)/i.test(t) && /\d{3}/.test(t)) {
                if (!seenCard[t]) {
                  seenCard[t] = true;
                  cards.push(t);
                }
              }
            });

            textParts.push((doc.body.innerText || '').slice(0, 26000));

            function emitImg(dataUrl) {
              if (!dataUrl || dataUrl.length < 3000) return;
              try {
                ShuichiCetBridge.postMessage(JSON.stringify({
                  type: 'reportImage',
                  dataUrl: dataUrl,
                  contextText: (doc.body.innerText || '').slice(0, 1400)
                }));
              } catch (e) {}
            }

            // Detect embedded PDF <embed>/<object>
            doc.querySelectorAll('embed[src], object[data]').forEach(function(el) {
              var u = el.src || el.data || '';
              if (u && u.indexOf('http') === 0 && u.toLowerCase().indexOf('pdf') >= 0) {
                try {
                  ShuichiCetBridge.postMessage(JSON.stringify({
                    type: 'downloadUrl',
                    url: u,
                    cookie: doc.cookie || '',
                    contextText: (doc.body.innerText || '').slice(0, 1400)
                  }));
                } catch (e) {}
              }
            });

            // Capture rendered report card <canvas> ONLY if portrait A4 document proportions (never wide headers!)
            doc.querySelectorAll('canvas').forEach(function(cv) {
              try {
                var w = cv.width || 0;
                var h = cv.height || 0;
                if (w >= 420 && h >= 480 && (h / w) >= 0.95 && (h / w) <= 1.95) {
                  emitImg(cv.toDataURL('image/jpeg', 0.9));
                }
              } catch (e) {}
            });

            // Capture rendered report card <img> ONLY if portrait A4 document proportions (skips 中国教育考试网 wide logo!)
            doc.querySelectorAll('img').forEach(function(im) {
              try {
                var w = im.naturalWidth || im.width || 0;
                var h = im.naturalHeight || im.height || 0;
                if (w < 420 || h < 480) return;
                var ratio = h / w;
                if (ratio < 0.95 || ratio > 1.95) return;
                var src = (im.src || '').toLowerCase();
                if (src.indexOf('logo') >= 0 || src.indexOf('banner') >= 0 ||
                    src.indexOf('head') >= 0 || src.indexOf('title') >= 0 ||
                    src.indexOf('icon') >= 0 || src.indexOf('qr') >= 0 ||
                    src.indexOf('captcha') >= 0 || src.indexOf('verify') >= 0) {
                  return;
                }
                if (im.src && im.src.indexOf('data:image/') === 0) {
                  emitImg(im.src);
                  return;
                }
                try {
                  var c = doc.createElement('canvas');
                  c.width = Math.min(w, 1500);
                  c.height = Math.round(h * (c.width / w));
                  var ctx = c.getContext('2d');
                  ctx.drawImage(im, 0, 0, c.width, c.height);
                  emitImg(c.toDataURL('image/jpeg', 0.9));
                } catch (taintErr) {
                  if (im.src && (im.src.indexOf('http') === 0 || im.src.indexOf('blob:') === 0)) {
                    fetch(im.src, { credentials: 'include' })
                      .then(function(r) { return r.blob(); })
                      .then(function(blob) {
                        if (blob.size > 4000) {
                          var fr = new FileReader();
                          fr.onloadend = function() {
                            if (typeof fr.result === 'string') emitImg(fr.result);
                          };
                          fr.readAsDataURL(blob);
                        }
                      })
                      .catch(function() {});
                  }
                }
              } catch (e) {}
            });
          });

          return JSON.stringify({
            tables: tables,
            rows: flatRows,
            cards: cards.slice(0, 60),
            text: textParts.join('\n').slice(0, 32000)
          });
        })();
      ''');

      var jsonText = raw.toString();
      if (jsonText.startsWith('"') && jsonText.endsWith('"')) {
        jsonText = jsonDecode(jsonText).toString();
      }
      final map = Map<String, dynamic>.from(jsonDecode(jsonText) as Map);
      final tables = (map['tables'] as List? ?? const [])
          .map((t) => (t as List? ?? const [])
              .map((r) => (r as List? ?? const []).map((c) => '$c').toList())
              .toList())
          .toList();
      final rows = (map['rows'] as List? ?? const [])
          .map((r) => (r as List? ?? const []).map((c) => '$c').toList())
          .toList();
      final cards =
          (map['cards'] as List? ?? const []).map((c) => '$c').toList();
      final text = (map['text'] ?? '').toString();

      final parsed = CetParser.parseDomSnapshot(
        pageText: text,
        tableRows: rows,
        tables: tables,
        cardBlocks: cards,
        url: _currentUrl,
        hint: _activeHint,
      );
      _absorbParsed(parsed);

      if (!silent && mounted) {
        final totalCount = _captured.scores.length + _captured.exams.length;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              totalCount > 0
                  ? '已识别 ${_captured.scores.length} 条成绩、${_captured.reportCount} 份报告单、${_captured.exams.length} 场考试'
                  : '暂未检测到成绩或准考证，请先完成查询',
            ),
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _saveAndClose() async {
    await _scanCurrentDom(silent: true);
    if (!_captured.isEmpty) {
      await widget.controller.mergeCetData(
        scores: _captured.scores,
        exams: _captured.exams,
      );
    }
    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  void _switchMode(CetPortalMode next) {
    setState(() => _mode = next);
    _webController?.loadRequest(Uri.parse(_urlForMode(next)));
  }

  Future<void> _updateNavState() async {
    final ctrl = _webController;
    if (ctrl == null || !mounted) return;
    final back = await ctrl.canGoBack();
    final forward = await ctrl.canGoForward();
    final url = await ctrl.currentUrl();
    if (mounted) {
      setState(() {
        _canGoBack = back;
        _canGoForward = forward;
        if (url != null && url.isNotEmpty) _currentUrl = url;
      });
    }
  }

  Future<void> _handleBack() async {
    await _backGuard.handleBack(
      context: context,
      controller: _webController,
      currentUrl: _currentUrl,
      onNavUpdated: _updateNavState,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isExamFlow = widget.initialMode == CetPortalMode.exams;
    final target = widget.targetRecord;
    final repCount = _captured.reportCount;

    final String appBarTitle;
    if (isExamFlow) {
      appBarTitle = '四六级准考证';
    } else if (target != null) {
      appBarTitle = '下载成绩报告单';
    } else {
      appBarTitle = '导入四六级';
    }

    final String guideText;
    if (_downloadingReport) {
      guideText = '正在保存成绩报告单...';
    } else if (_hasNewCapture) {
      guideText = [
        if (_captured.scores.isNotEmpty) '已同步 ${_captured.scores.length} 条成绩',
        if (repCount > 0) '$repCount 份报告单',
        if (_captured.exams.isNotEmpty && isExamFlow)
          '${_captured.exams.length} 场考试',
      ].join(' · ');
    } else if (target != null) {
      final tag = target.hasConcreteSession
          ? '${target.level.code} ${target.examSession}'
          : target.level.code;
      guideText = '登录后打开 $tag 详情或下载报告单，自动保存';
    } else if (isExamFlow) {
      guideText = '登录后打开准考证页，自动同步考场信息';
    } else {
      guideText = '登录后点开详情或下载报告单，自动导入';
    }

    final highlightBar = _hasNewCapture || _downloadingReport;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
        appBar: AppBar(
          leadingWidth: ShuichiWebLeading.widthFor(showClose: _canGoBack),
          leading: ShuichiWebLeading(
            showClose: _canGoBack,
            onBack: _handleBack,
            onClose: _saveAndClose,
          ),
          title: Text(appBarTitle, style: const TextStyle(fontSize: 16.5)),
          bottom: (_progress < 100 || _downloadingReport)
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(
                    value: _downloadingReport ? null : _progress / 100,
                  ),
                )
              : null,
        ),
        body: Column(
          children: [
            if (!isExamFlow)
              Container(
                width: double.infinity,
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                child: SegmentedButton<CetPortalMode>(
                  segments: const [
                    ButtonSegment(
                      value: CetPortalMode.history,
                      label: Text('历史成绩（含报告单）',
                          style: TextStyle(fontSize: 12)),
                    ),
                    ButtonSegment(
                      value: CetPortalMode.scores,
                      label: Text('当次查询', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                  selected: {
                    _mode == CetPortalMode.scores
                        ? CetPortalMode.scores
                        : CetPortalMode.history
                  },
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onSelectionChanged: (s) => _switchMode(s.first),
                ),
              ),

            // Single unified 1-line guide / live sync confirmation strip
            Container(
              width: double.infinity,
              color: highlightBar
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFF1F5F9),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Row(
                children: [
                  Icon(
                    _downloadingReport
                        ? Icons.downloading_rounded
                        : (_hasNewCapture
                            ? Icons.check_circle_rounded
                            : Icons.info_outline_rounded),
                    size: 16,
                    color: highlightBar
                        ? const Color(0xFF15803D)
                        : Colors.black54,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      guideText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            highlightBar ? FontWeight.w700 : FontWeight.w600,
                        color: highlightBar
                            ? const Color(0xFF15803D)
                            : Colors.black54,
                      ),
                    ),
                  ),
                  if (_hasNewCapture && !_downloadingReport) ...[
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF15803D),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                      ),
                      onPressed: _saveAndClose,
                      child: const Text(
                        '完成',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            Expanded(
              child: _webController == null
                  ? const Center(child: CircularProgressIndicator())
                  : WebViewWidget(controller: _webController!),
            ),
          ],
        ),
        bottomNavigationBar: ShuichiWebBottomBar(
          canGoBack: _canGoBack,
          canGoForward: _canGoForward,
          onBack: _handleBack,
          onForward: () async {
            await _webController?.goForward();
            await _updateNavState();
          },
          onHome: () =>
              _webController?.loadRequest(Uri.parse(_urlForMode(_mode))),
          onRefresh: () async {
            await _webController?.reload();
            await _scanCurrentDom(silent: true);
          },
        ),
      ),
    );
  }
}
