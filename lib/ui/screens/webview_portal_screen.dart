import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/constants.dart';
import '../../models/models.dart';
import '../../services/native_cookie_helper.dart';
import '../../state/app_controller.dart';
import '../widgets/shuichi_web_helpers.dart';

/// Embedded Zhengfang web portal with:
/// 1) Automatic cookie sync + silent JS auto-login fallback (no manual password typing!)
/// 2) Full in-page back/forward navigation (`PopScope` intercepts system Back to
///    call `webView.goBack()` instead of kicking the user straight out of the portal!)
/// 3) `window.open` / `target="_blank"` interception so Zhengfang menu links work smoothly.
class WebViewPortalScreen extends StatefulWidget {
  final AppController controller;
  final bool loginMode;
  final String? initialUrl;

  const WebViewPortalScreen({
    super.key,
    required this.controller,
    this.loginMode = false,
    this.initialUrl,
  });

  @override
  State<WebViewPortalScreen> createState() => _WebViewPortalScreenState();
}

class _WebViewPortalScreenState extends State<WebViewPortalScreen> {
  WebViewController? _webController;
  final WebViewCookieManager _cookieManager = WebViewCookieManager();
  final ShuichiWebBackGuard _backGuard = ShuichiWebBackGuard();

  SavedCredentials? _cachedCreds;
  int _progress = 0;
  String _currentUrl = '';
  String _pageTitle = '';
  bool _canGoBack = false;
  bool _canGoForward = false;
  bool _capturedLoginMode = false;
  bool _autoSubmittedOnce = false;
  bool _preparingSession = true;
  String? _statusHint;

  String get _homeUrl =>
      '${widget.controller.baseUrl}${JwxtConstants.indexMenuPath}'
      '?jsdm=&_t=${DateTime.now().millisecondsSinceEpoch}&echarts=1';

  String get _directLoginUrl =>
      '${widget.controller.baseUrl}${JwxtConstants.loginPagePath}'
      '?language=zh_CN&_t=${DateTime.now().millisecondsSinceEpoch}';

  bool get _isOnCasPage {
    final baseHost =
        Uri.tryParse(widget.controller.baseUrl)?.host.toLowerCase() ?? '';
    final curUri = Uri.tryParse(_currentUrl);
    final curHost = curUri?.host.toLowerCase() ?? '';
    if (curHost.isNotEmpty && baseHost.isNotEmpty && curHost != baseHost) {
      return true;
    }
    if ((curUri?.path.toLowerCase().contains('/cas') ?? false) ||
        _pageTitle.contains('统一身份认证')) {
      return true;
    }
    return false;
  }

  bool _isJwxtHost(String url) {
    final baseHost =
        Uri.tryParse(widget.controller.baseUrl)?.host.toLowerCase() ?? '';
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return host.isNotEmpty && host == baseHost;
  }

  /// Breaks out of a CAS / 统一身份认证 redirect loop by clearing stale WebView
  /// cookies, HTTP cache, localStorage & Dio cookies, then navigating cleanly to
  /// Zhengfang's local login page.
  Future<void> _escapeCasToJwxt() async {
    final ctrl = _webController;
    if (ctrl == null) return;
    setState(() {
      _statusHint = '已重置会话，正在返回正方教务登录页...';
      _autoSubmittedOnce = true; // Auto-fill only; let user confirm submit once
    });
    try {
      final clearedNative = await NativeCookieHelper.clearAllCookies();
      if (!clearedNative) {
        await _cookieManager.clearCookies();
      }
      await ctrl.clearCache();
      await ctrl.clearLocalStorage();
      await widget.controller.client.clearCookies();
    } catch (_) {}
    await ctrl.loadRequest(
      Uri.parse(_directLoginUrl),
      headers: const {
        'Cache-Control': 'no-cache, no-store, must-revalidate',
        'Pragma': 'no-cache',
      },
    );
  }

  @override
  void initState() {
    super.initState();
    _initWebView();
  }

  Future<void> _initWebView() async {
    final baseUrl = widget.controller.baseUrl;
    final uri = Uri.parse(baseUrl);
    final canonicalPath =
        uri.path.isNotEmpty && uri.path != '/' ? uri.path : '/jwglxt';

    if (!widget.loginMode) {
      // Step 1: Verify / refresh expired overnight session BEFORE launching WebView
      // so we inject a fresh valid JSESSIONID instead of bouncing to CAS!
      _cachedCreds = await widget.controller.prepareSessionForWebView();

      // Step 2: Clear stale WebView cookies FIRST (prevents `/jwglxt/` vs `/jwglxt`
      // JSESSIONID & stale CASTGC collisions that cause CAS login loops!), then inject
      // deduplicated host-only cookies via native Android CookieManager + flush().
      final rawHeaders =
          await widget.controller.client.exportRawSetCookieHeaders();
      final syncedNative = await NativeCookieHelper.setCookies(
        url: '$baseUrl/',
        cookieHeaders: rawHeaders,
        clearFirst: true,
      );
      if (!syncedNative) {
        try {
          await _cookieManager.clearCookies();
        } catch (_) {}
        final cookies = await widget.controller.client.exportCookies();
        for (final c in cookies) {
          final domain = c.domain ?? uri.host;
          await _cookieManager.setCookie(
            WebViewCookie(
              name: c.name,
              value: c.value,
              domain: domain,
              path: c.path ?? canonicalPath,
            ),
          );
        }
      }
    } else {
      _cachedCreds = await widget.controller.vault.loadCredentials();
      try {
        final clearedNative = await NativeCookieHelper.clearAllCookies();
        if (!clearedNative) {
          await _cookieManager.clearCookies();
        }
      } catch (_) {}
    }

    final targetUrl = widget.initialUrl ??
        (widget.loginMode ? _directLoginUrl : _homeUrl);

    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(JwxtConstants.defaultUserAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (url) {
            if (mounted) {
              setState(() {
                _currentUrl = url;
                _statusHint = null;
              });
            }
          },
          onPageFinished: (url) async {
            await _onPageLoaded(url);
          },
          onNavigationRequest: (request) => NavigationDecision.navigate,
        ),
      );

    // Clear WebView HTTP cache so a stale 302 -> CAS redirect is never replayed
    try {
      await ctrl.clearCache();
    } catch (_) {}

    unawaited(ShuichiWebFilePicker.attachTo(ctrl));

    await ctrl.loadRequest(
      Uri.parse(targetUrl),
      headers: const {
        'Cache-Control': 'no-cache, no-store, must-revalidate',
        'Pragma': 'no-cache',
      },
    );

    if (mounted) {
      setState(() {
        _webController = ctrl;
        _currentUrl = targetUrl;
        _preparingSession = false;
      });
    }
  }

  Future<void> _onPageLoaded(String url) async {
    final ctrl = _webController;
    if (ctrl == null || !mounted) return;

    await _updateNavState();

    // Rewrite window.open & target="_blank" so Zhengfang menu items open in-place
    await ShuichiWebBackGuard.injectInPlaceLinkFix(ctrl);

    final onJwxtHost = _isJwxtHost(url);
    final isLoginPage = onJwxtHost && url.contains('login_slogin');
    final isHomePage = onJwxtHost &&
        (url.contains('index_initMenu') || url.contains('index_initXsMain'));

    if (isLoginPage && _cachedCreds != null && _cachedCreds!.isComplete) {
      await _tryAutoFillLogin(ctrl, _cachedCreds!);
    }

    if (isHomePage) {
      // Sync WebView cookies back to native Dio client seamlessly (JWXT host ONLY!)
      await _syncWebViewCookiesSilently(ctrl);

      if (widget.loginMode && !_capturedLoginMode) {
        await _captureCookiesAndReturn();
      }
    }
  }

  /// Auto-fills username & password on Zhengfang's login_slogin.html if cookie
  /// injection wasn't accepted; submits automatically if no visible CAPTCHA!
  Future<void> _tryAutoFillLogin(
    WebViewController ctrl,
    SavedCredentials creds,
  ) async {
    final idJson = jsonEncode(creds.studentId);
    final pwdJson = jsonEncode(creds.password);
    final shouldSubmit = !widget.loginMode && !_autoSubmittedOnce;

    try {
      final res = await ctrl.runJavaScriptReturningResult('''
        (function() {
          var yhm = document.querySelector('#yhm') || document.querySelector('input[name="yhm"]');
          var mm = document.querySelector('#mm') || document.querySelector('input[name="mm"]');
          if (!yhm || !mm) return 'NO_FORM';
          yhm.value = $idJson;
          mm.value = $pwdJson;
          yhm.dispatchEvent(new Event('input', { bubbles: true }));
          mm.dispatchEvent(new Event('input', { bubbles: true }));
          var yzm = document.querySelector('#yzm') || document.querySelector('input[name="yzm"]');
          var yzmDiv = document.querySelector('#yzmDiv');
          var hasCaptcha = false;
          if (yzm) {
            var style = yzmDiv ? window.getComputedStyle(yzmDiv).display : window.getComputedStyle(yzm).display;
            hasCaptcha = (style !== 'none');
          }
          if (hasCaptcha) {
            yzm.focus();
            return 'CAPTCHA';
          }
          var btn = document.querySelector('#dl') || document.querySelector('button[type="submit"]');
          if ($shouldSubmit && btn) {
            btn.click();
            return 'SUBMITTED';
          }
          return 'FILLED';
        })();
      ''');

      final status = res.toString().replaceAll('"', '');
      if (!mounted) return;
      if (status == 'SUBMITTED') {
        _autoSubmittedOnce = true;
        setState(() => _statusHint = '正在自动登录原版教务网页...');
      } else if (status == 'CAPTCHA') {
        setState(() => _statusHint = '已自动填入账号密码，请输入验证码登录');
      }
    } catch (_) {}
  }

  /// Reads ALL cookies for the JWXT host including `HttpOnly` `JSESSIONID` via
  /// Android's native `CookieManager`, merging root-path cookies (e.g. `route`)
  /// and falling back to `document.cookie` only on non-Android platforms.
  Future<String> _readCompleteWebViewCookies(WebViewController ctrl) async {
    final baseUrl = widget.controller.baseUrl;
    final uri = Uri.tryParse(baseUrl);
    final merged = <String, String>{};

    void absorb(String? raw) {
      if (raw == null || raw.trim().isEmpty) return;
      for (final part in raw.split(';')) {
        final idx = part.indexOf('=');
        if (idx <= 0) continue;
        final k = part.substring(0, idx).trim();
        final v = part.substring(idx + 1).trim();
        if (k.isNotEmpty) merged[k] = v;
      }
    }

    if (uri != null) {
      absorb(await NativeCookieHelper.getCookies('${uri.origin}/'));
      absorb(await NativeCookieHelper.getCookies('$baseUrl/'));
    }

    if (merged.isEmpty) {
      try {
        final raw = await ctrl.runJavaScriptReturningResult('document.cookie');
        var cookieStr = raw.toString();
        if (cookieStr.startsWith('"') && cookieStr.endsWith('"')) {
          cookieStr = jsonDecode(cookieStr).toString();
        }
        absorb(cookieStr);
      } catch (_) {}
    }

    return merged.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Future<void> _syncWebViewCookiesSilently(WebViewController ctrl) async {
    try {
      final cookieStr = await _readCompleteWebViewCookies(ctrl);
      if (cookieStr.trim().isNotEmpty) {
        final imported =
            await widget.controller.client.importCookiesFromHeader(cookieStr);
        if (imported) {
          await widget.controller.onWebViewSessionRestored();
        }
      }
    } catch (_) {}
  }

  Future<void> _updateNavState() async {
    final ctrl = _webController;
    if (ctrl == null || !mounted) return;
    final back = await ctrl.canGoBack();
    final forward = await ctrl.canGoForward();
    final title = await ctrl.getTitle();
    final url = await ctrl.currentUrl();
    if (!mounted) return;
    setState(() {
      _canGoBack = back;
      _canGoForward = forward;
      if (title != null && title.trim().isNotEmpty) {
        _pageTitle = title.trim();
      }
      if (url != null && url.isNotEmpty) {
        _currentUrl = url;
      }
    });
  }

  Future<void> _handleSystemBack() async {
    final ctrl = _webController;
    await _backGuard.handleBack(
      context: context,
      controller: ctrl,
      currentUrl: _currentUrl,
      forceExit: _isOnCasPage,
      onNavUpdated: _updateNavState,
      tryCloseInnerModal: (ctrl == null || widget.loginMode)
          ? null
          : () async {
              final closedInner = await ctrl.runJavaScriptReturningResult('''
                (function() {
                  var activeClose = document.querySelector('.nav-tabs li.active .close, .tabs-selected .tabs-close');
                  if (activeClose) { activeClose.click(); return 'CLOSED'; }
                  return 'NONE';
                })();
              ''');
              return closedInner.toString().contains('CLOSED');
            },
    );
  }

  Future<void> _captureCookiesAndReturn() async {
    final ctrl = _webController;
    if (ctrl == null) return;
    try {
      final cookieStr = await _readCompleteWebViewCookies(ctrl);
      if (cookieStr.trim().isNotEmpty) {
        _capturedLoginMode = true;
        if (mounted) {
          Navigator.of(context).pop(cookieStr);
        }
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未检测到有效 Cookie，请先完成登录')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('读取网页 Cookie 失败：$e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final titleText = widget.loginMode
        ? '内置网页登录'
        : (_pageTitle.isNotEmpty ? _pageTitle : '教务原版网页');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleSystemBack();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leadingWidth: ShuichiWebLeading.widthFor(showClose: _canGoBack),
          leading: ShuichiWebLeading(
            showClose: _canGoBack,
            onBack: _handleSystemBack,
            onClose: () => Navigator.of(context).pop(),
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              if (_currentUrl.isNotEmpty)
                Text(
                  Uri.tryParse(_currentUrl)?.host ?? _currentUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Colors.black45),
                ),
            ],
          ),
          actions: [
            if (_isOnCasPage)
              TextButton.icon(
                onPressed: _escapeCasToJwxt,
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: const Text('回正方'),
              )
            else if (widget.loginMode)
              TextButton.icon(
                onPressed: _captureCookiesAndReturn,
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: const Text('同步登录'),
              ),
            IconButton(
              tooltip: '刷新网页',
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
        body: _preparingSession || _webController == null
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 14),
                    Text(
                      '正在自动同步登录状态...',
                      style: TextStyle(fontSize: 13.5, color: Colors.black54),
                    ),
                  ],
                ),
              )
            : Column(
                children: [
                  if (_isOnCasPage)
                    Container(
                      width: double.infinity,
                      color: const Color(0xFFFFF7ED),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 17,
                            color: Color(0xFFC2410C),
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              '当前已跳转统一身份认证(CAS)',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFC2410C),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                            ),
                            onPressed: _escapeCasToJwxt,
                            child: const Text(
                              '回到正方教务',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (_statusHint != null)
                    Container(
                      width: double.infinity,
                      color: const Color(0xFFE3F2FD),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      child: Text(
                        _statusHint!,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF1565C0),
                        ),
                      ),
                    ),
                  Expanded(child: WebViewWidget(controller: _webController!)),
                ],
              ),
        bottomNavigationBar: ShuichiWebBottomBar(
          canGoBack: _canGoBack,
          canGoForward: _canGoForward,
          onBack: _handleSystemBack,
          onForward: () async {
            await _webController?.goForward();
            await _updateNavState();
          },
          homeTooltip: _isOnCasPage ? '回到正方教务' : '教务首页',
          onHome: _webController == null
              ? null
              : () {
                  if (_isOnCasPage) {
                    _escapeCasToJwxt();
                  } else {
                    _webController!.loadRequest(Uri.parse(_homeUrl));
                  }
                },
          onRefresh: _webController == null ? null : () => _webController!.reload(),
        ),
      ),
    );
  }
}
