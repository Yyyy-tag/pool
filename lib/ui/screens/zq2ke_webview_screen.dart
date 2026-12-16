import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/constants.dart';
import '../../services/zq2ke_client.dart';
import '../../state/app_controller.dart';
import '../widgets/shuichi_web_helpers.dart';

class Zq2keWebLoginResult {
  final String token;
  final Map<String, dynamic> localStorage;

  const Zq2keWebLoginResult({
    required this.token,
    required this.localStorage,
  });
}

/// Embedded 中青二课 (`https://frant.zq2ke.com`) WebView with:
/// - Automatic localStorage Token extraction upon login
/// - Pre-injection of saved localStorage so 自主申报 / 活动报名 open already signed in
/// - Full in-page back navigation (`PopScope` calls `webView.goBack()` first!)
class Zq2keWebViewScreen extends StatefulWidget {
  final AppController controller;
  final bool loginMode;
  final String? initialUrl;
  final String title;

  const Zq2keWebViewScreen({
    super.key,
    required this.controller,
    this.loginMode = false,
    this.initialUrl,
    this.title = '中青二课',
  });

  @override
  State<Zq2keWebViewScreen> createState() => _Zq2keWebViewScreenState();
}

class _Zq2keWebViewScreenState extends State<Zq2keWebViewScreen> {
  WebViewController? _webController;
  final ShuichiWebBackGuard _backGuard = ShuichiWebBackGuard();
  int _progress = 0;
  String _currentUrl = '';
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _captured = false;
  Timer? _pollTimer;

  String get _homeUrl => widget.initialUrl ?? JwxtConstants.zq2keWebUrl;

  @override
  void initState() {
    super.initState();
    _initWebView();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _initWebView() async {
    final savedStorage = await widget.controller.vault.loadZq2keStorage();
    final targetUrl =
        widget.loginMode ? JwxtConstants.zq2keLoginUrl : _homeUrl;

    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(JwxtConstants.defaultUserAgent)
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
            if (_webController != null) {
              await ShuichiWebBackGuard.injectInPlaceLinkFix(_webController!);
            }
            await _updateNavState();
            if (!widget.loginMode &&
                savedStorage.isNotEmpty &&
                url.contains('frant.zq2ke.com')) {
              await _injectSavedStorage(savedStorage);
            }
            if (widget.loginMode) {
              _startTokenPolling();
            } else if (url.contains('frant.zq2ke.com') &&
                !url.contains('#/login')) {
              await _syncTokenSilently();
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(targetUrl));

    unawaited(ShuichiWebFilePicker.attachTo(ctrl));

    if (mounted) {
      setState(() => _webController = ctrl);
    }
  }

  bool _injectedOnce = false;

  Future<void> _injectSavedStorage(Map<String, dynamic> storage) async {
    if (_injectedOnce || _webController == null) return;
    _injectedOnce = true;
    try {
      final jsonStr = jsonEncode(storage);
      final changed = await _webController!.runJavaScriptReturningResult('''
        (function() {
          var map = $jsonStr;
          var updated = false;
          function hasToken(val) {
            if (!val) return false;
            try {
              var obj = JSON.parse(val);
              if (obj && typeof obj === 'object') {
                return Boolean(obj.token || obj.accessToken || obj.authorization);
              }
            } catch (e) {}
            return String(val).length > 8;
          }
          Object.keys(map).forEach(function(k) {
            if (map[k] == null) return;
            var cur = localStorage.getItem(k);
            var incoming = String(map[k]);
            var shouldWrite = !cur || (k === 'userInfo' && !hasToken(cur) && hasToken(incoming));
            if (shouldWrite) {
              localStorage.setItem(k, incoming);
              updated = true;
            }
          });
          return updated ? 'UPDATED' : 'UNCHANGED';
        })();
      ''');
      if (changed.toString().contains('UPDATED')) {
        await _webController!.loadRequest(Uri.parse(_homeUrl));
      }
    } catch (_) {}
  }

  void _startTokenPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 900), (_) async {
      if (_captured || !mounted || _webController == null) return;
      final url = await _webController!.currentUrl() ?? '';
      if (url.contains('#/login')) return;
      await _tryExtractTokenAndReturn(silent: true);
    });
  }

  Future<void> _tryExtractTokenAndReturn({bool silent = false}) async {
    final ctrl = _webController;
    if (ctrl == null || _captured) return;
    try {
      final raw = await ctrl.runJavaScriptReturningResult('''
        (function() {
          var out = {};
          for (var i = 0; i < localStorage.length; i++) {
            var k = localStorage.key(i);
            out[k] = localStorage.getItem(k);
          }
          return JSON.stringify(out);
        })();
      ''');
      var jsonText = raw.toString();
      if (jsonText.startsWith('"') && jsonText.endsWith('"')) {
        jsonText = jsonDecode(jsonText).toString();
      }
      final storage = Map<String, dynamic>.from(jsonDecode(jsonText) as Map);
      final token = Zq2keClient.extractTokenFromStorage(storage);
      if (token != null && token.isNotEmpty) {
        _captured = true;
        _pollTimer?.cancel();
        if (mounted) {
          Navigator.of(context).pop(
            Zq2keWebLoginResult(token: token, localStorage: storage),
          );
        }
      } else if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先完成中青二课登录')),
        );
      }
    } catch (_) {}
  }

  /// Silently captures a refreshed token if the user re-signed in while browsing the official portal.
  Future<void> _syncTokenSilently() async {
    final ctrl = _webController;
    if (ctrl == null) return;
    try {
      final raw = await ctrl.runJavaScriptReturningResult('''
        (function() {
          var out = {};
          for (var i = 0; i < localStorage.length; i++) {
            var k = localStorage.key(i);
            out[k] = localStorage.getItem(k);
          }
          return JSON.stringify(out);
        })();
      ''');
      var jsonText = raw.toString();
      if (jsonText.startsWith('"') && jsonText.endsWith('"')) {
        jsonText = jsonDecode(jsonText).toString();
      }
      final storage = Map<String, dynamic>.from(jsonDecode(jsonText) as Map);
      final token = Zq2keClient.extractTokenFromStorage(storage);
      if (token != null && token.isNotEmpty) {
        final existing = await widget.controller.vault.loadZq2keToken();
        if (existing != token) {
          await widget.controller.saveZq2keSession(
            token: token,
            localStorage: storage,
          );
        }
      }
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
          title: Text(widget.loginMode ? '登录中青二课' : widget.title),
          actions: [
            if (widget.loginMode)
              TextButton.icon(
                onPressed: () => _tryExtractTokenAndReturn(silent: false),
                icon: const Icon(Icons.check_rounded, size: 18),
                label: const Text('已登录'),
              ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => _webController?.reload(),
            ),
          ],
          bottom: _progress < 100
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  child: LinearProgressIndicator(value: _progress / 100),
                )
              : null,
        ),
        body: _webController == null
            ? const Center(child: CircularProgressIndicator())
            : WebViewWidget(controller: _webController!),
        bottomNavigationBar: ShuichiWebBottomBar(
          canGoBack: _canGoBack,
          canGoForward: _canGoForward,
          onBack: _handleBack,
          onForward: () async {
            await _webController?.goForward();
            await _updateNavState();
          },
          onHome: _webController == null
              ? null
              : () => _webController!.loadRequest(
                    Uri.parse(JwxtConstants.zq2keWebUrl),
                  ),
          onRefresh: () => _webController?.reload(),
        ),
      ),
    );
  }
}
