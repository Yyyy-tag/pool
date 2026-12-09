import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/constants.dart';
import '../../state/app_controller.dart';
import '../widgets/shuichi_web_helpers.dart';

/// Optional WebView fallback for `https://jiaowu.hbwe.edu.cn/xl.htm`:
/// automatically captures rendered Spring/Autumn school calendar images as the
/// user opens any academic year page, saving them directly into the app's native gallery.
class SchoolCalendarWebViewScreen extends StatefulWidget {
  final AppController controller;

  const SchoolCalendarWebViewScreen({super.key, required this.controller});

  @override
  State<SchoolCalendarWebViewScreen> createState() =>
      _SchoolCalendarWebViewScreenState();
}

class _SchoolCalendarWebViewScreenState
    extends State<SchoolCalendarWebViewScreen> {
  WebViewController? _webController;
  final ShuichiWebBackGuard _backGuard = ShuichiWebBackGuard();
  int _progress = 0;
  String _currentUrl = JwxtConstants.schoolCalendarUrl;
  bool _canGoBack = false;
  bool _canGoForward = false;
  int _capturedCount = 0;
  final Set<String> _seenFingerprints = {};
  Timer? _scanTimer;

  @override
  void initState() {
    super.initState();
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..enableZoom(true)
      ..setUserAgent(JwxtConstants.defaultUserAgent)
      ..addJavaScriptChannel(
        'ShuichiCalendarBridge',
        onMessageReceived: _onBridgeMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (url) {
            if (mounted) setState(() => _currentUrl = url);
          },
          onPageFinished: (url) async {
            if (mounted) setState(() => _currentUrl = url);
            await ShuichiWebBackGuard.injectInPlaceLinkFix(_webController!);
            await _updateNavState();
            await _scanPageImages();
          },
        ),
      )
      ..loadRequest(Uri.parse(JwxtConstants.schoolCalendarUrl));
    _webController = ctrl;
    _scanTimer = Timer.periodic(const Duration(milliseconds: 2000), (_) {
      if (mounted) _scanPageImages();
    });
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    super.dispose();
  }

  Future<void> _onBridgeMessage(JavaScriptMessage msg) async {
    try {
      final map = Map<String, dynamic>.from(jsonDecode(msg.message) as Map);
      final dataUrl = (map['dataUrl'] ?? '').toString();
      final title = (map['title'] ?? '').toString();
      final domIndex = int.tryParse('${map['domIndex']}') ?? 0;
      final imgUrl = (map['imgUrl'] ?? '').toString();
      final pageUrl = (map['pageUrl'] ?? _currentUrl).toString();
      if (!dataUrl.startsWith('data:image/')) return;
      final comma = dataUrl.indexOf(',');
      if (comma < 0) return;
      final b64 = dataUrl.substring(comma + 1).trim();
      if (b64.length < 2500) return;

      final fp =
          '${b64.length}_${b64.substring(0, 48)}_${b64.substring(b64.length - 48)}';
      if (!_seenFingerprints.add(fp)) return;

      final bytes = base64Decode(b64);
      final saved = await widget.controller.saveCapturedSchoolCalendarImage(
        bytes: bytes,
        title: title,
        articleUrl: pageUrl,
        imageUrl: imgUrl,
        domIndex: domIndex,
      );
      if (saved && mounted) {
        setState(() => _capturedCount++);
      }
    } catch (_) {}
  }

  Future<void> _scanPageImages() async {
    final ctrl = _webController;
    if (ctrl == null) return;
    try {
      await ctrl.runJavaScript(r'''
        (function() {
          var pageTitle = (document.querySelector('h1, h2, .title, .arti_title, .news_title') || {}).innerText || document.title || '';
          pageTitle = pageTitle.replace(/\s+/g, ' ').trim();
          var scopes = document.querySelectorAll('[id^="vsb_content"], .v_news_content, .wp_articlecontent, .article_content, .content');
          var root = scopes.length ? scopes : [document.body];
          var imgs = [];
          root.forEach(function(sc) {
            if (!sc) return;
            sc.querySelectorAll('img').forEach(function(im) { imgs.push(im); });
          });
          imgs.forEach(function(im, idx) {
            try {
              var w = im.naturalWidth || im.width || 0;
              var h = im.naturalHeight || im.height || 0;
              if (w < 300 || h < 220) return;
              var src = (im.currentSrc || im.src || '').trim();
              var low = src.toLowerCase();
              if (!src || low.indexOf('logo') >= 0 || low.indexOf('banner') >= 0 ||
                  low.indexOf('icon') >= 0 || low.indexOf('ewm') >= 0 || low.indexOf('qr') >= 0) return;
              if (im.__shuichiCalSent) return;
              im.__shuichiCalSent = true;
              var nearby = ((im.alt || '') + ' ' + (im.title || '') + ' ' + ((im.parentElement && im.parentElement.innerText) || '')).slice(0, 40);
              var fullTitle = (pageTitle + ' ' + nearby).replace(/\s+/g, ' ').trim();
              function send(dataUrl) {
                try {
                  ShuichiCalendarBridge.postMessage(JSON.stringify({
                    dataUrl: dataUrl,
                    title: fullTitle,
                    domIndex: idx,
                    imgUrl: src,
                    pageUrl: location.href
                  }));
                } catch (e) {}
              }
              try {
                var c = document.createElement('canvas');
                c.width = Math.min(w, 1400);
                c.height = Math.round(h * (c.width / w));
                c.getContext('2d').drawImage(im, 0, 0, c.width, c.height);
                send(c.toDataURL('image/jpeg', 0.85));
              } catch (err) {
                fetch(src, { credentials: 'include' })
                  .then(function(r) { return r.blob(); })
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
        })();
      ''');
    } catch (_) {}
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
            onClose: () => Navigator.of(context).pop(),
          ),
          title: const Text('校历官网抓取', style: TextStyle(fontSize: 16.5)),
          actions: [
            TextButton(
              onPressed: _scanPageImages,
              child: const Text('抓取当前页'),
            ),
          ],
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(value: _progress / 100),
                )
              : null,
        ),
        body: Column(
          children: [
            if (_capturedCount > 0)
              Container(
                width: double.infinity,
                color: const Color(0xFFECFDF5),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 17,
                      color: Color(0xFF15803D),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '已保存 $_capturedCount 张校历到水池',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF15803D),
                        ),
                      ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF15803D),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => Navigator.of(context).pop(true),
                      child: const Text('返回查看', style: TextStyle(fontSize: 12)),
                    ),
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
          onHome: () => _webController
              ?.loadRequest(Uri.parse(JwxtConstants.schoolCalendarUrl)),
          onRefresh: () => _webController?.reload(),
        ),
      ),
    );
  }
}
