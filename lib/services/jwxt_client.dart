import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:path_provider/path_provider.dart';

import '../core/bitmask_utils.dart';
import '../core/constants.dart';
import '../core/rsa_encryptor.dart';
import '../models/models.dart';
import 'jwxt_parser.dart';

class JwxtException implements Exception {
  final String message;
  final String? detail;
  JwxtException(this.message, {this.detail});

  @override
  String toString() => detail != null ? '$message ($detail)' : message;
}

class InvalidCredentialsException extends JwxtException {
  InvalidCredentialsException(super.message);
}

class CaptchaRequiredException extends JwxtException {
  final Uint8List? captchaImage;
  final String csrfToken;
  CaptchaRequiredException(
    super.message, {
    required this.csrfToken,
    this.captchaImage,
  });
}

class SessionExpiredException extends JwxtException {
  SessionExpiredException([super.message = '教务登录会话已过期']);
}

class CasRedirectException extends JwxtException {
  CasRedirectException([
    super.message = '教务入口当前跳转至统一身份认证(CAS)，请稍后再试或在“教务原版网页”中切换回正方登录',
  ]);
}

/// CookieJar wrapper that guarantees the target JWXT host NEVER accumulates
/// duplicate `JSESSIONID` cookies across conflicting paths (`/`, `/jwglxt/`,
/// `/jwglxt/xtgl`) or `domainCookies` vs `hostCookies`, eliminating endless
/// silent re-login loops after Tomcat rotates or scopes session cookies.
class _DeduplicatingJwxtCookieJar implements CookieJar {
  final PersistCookieJar inner;
  final String Function() hostProvider;
  final String Function() canonicalPathProvider;

  _DeduplicatingJwxtCookieJar({
    required this.inner,
    required this.hostProvider,
    required this.canonicalPathProvider,
  });

  @override
  bool get ignoreExpires => inner.ignoreExpires;

  bool _isTargetHost(Uri uri) {
    final target = hostProvider().toLowerCase();
    return target.isNotEmpty && uri.host.toLowerCase() == target;
  }

  static bool _isRootCookie(String name) => name.toLowerCase() == 'route';

  @override
  Future<List<Cookie>> loadForRequest(Uri uri) async {
    final raw = await inner.loadForRequest(uri);
    if (!_isTargetHost(uri) || raw.length <= 1) return raw;
    final canonicalPath = canonicalPathProvider();
    final byLowerName = <String, Cookie>{};
    for (final c in raw) {
      final k = c.name.toLowerCase();
      final prev = byLowerName[k];
      if (prev == null || c.path == canonicalPath) {
        byLowerName[k] = c;
      }
    }
    return byLowerName.values.toList();
  }

  @override
  Future<void> saveFromResponse(Uri uri, List<Cookie> cookies) async {
    if (cookies.isEmpty) return;
    if (!_isTargetHost(uri)) {
      await inner.saveFromResponse(uri, cookies);
      return;
    }

    final canonicalPath = canonicalPathProvider();
    final appUri = Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null, path: '$canonicalPath/');
    final rootUri = Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null, path: '/');

    // Merge existing cookies with incoming cookies (latest wins per lowercase name)
    final merged = <String, Cookie>{};
    for (final existing in await inner.loadForRequest(appUri)) {
      merged[existing.name.toLowerCase()] = existing;
    }
    for (final incoming in cookies) {
      final key = incoming.name.toLowerCase();
      final isDeleted = incoming.value.isEmpty ||
          (incoming.maxAge != null && incoming.maxAge! <= 0) ||
          (incoming.expires != null && !incoming.expires!.isAfter(DateTime.now()));
      if (isDeleted) {
        merged.remove(key);
        continue;
      }
      final clean = Cookie(incoming.name, incoming.value)
        ..path = _isRootCookie(incoming.name) ? '/' : canonicalPath
        ..httpOnly = incoming.httpOnly
        ..secure = incoming.secure
        ..expires = incoming.expires
        ..maxAge = incoming.maxAge;
      merged[key] = clean;
    }

    // Rewrite host & domain storage cleanly so zero duplicate paths remain on disk
    await inner.delete(rootUri, true);
    await inner.delete(appUri, true);

    final rootList = <Cookie>[];
    final appList = <Cookie>[];
    for (final c in merged.values) {
      final normalized = Cookie(c.name, c.value)
        ..path = _isRootCookie(c.name) ? '/' : canonicalPath
        ..httpOnly = c.httpOnly
        ..secure = c.secure
        ..expires = c.expires
        ..maxAge = c.maxAge;
      if (_isRootCookie(c.name)) {
        rootList.add(normalized);
      } else {
        appList.add(normalized);
      }
    }
    if (rootList.isNotEmpty) {
      await inner.saveFromResponse(rootUri, rootList);
    }
    if (appList.isNotEmpty) {
      await inner.saveFromResponse(appUri, appList);
    }
  }

  /// One-time startup sanitization that collapses any legacy duplicate-path or
  /// domain-scoped cookies left on disk from earlier app versions.
  Future<void> sanitizeHost(Uri appUri) async {
    final existing = await inner.loadForRequest(appUri);
    if (existing.isEmpty) return;
    await saveFromResponse(appUri, existing);
  }

  @override
  Future<void> delete(Uri uri, [bool withDomainSharedCookie = false]) =>
      inner.delete(uri, withDomainSharedCookie);

  @override
  Future<void> deleteAll() => inner.deleteAll();
}

/// Real-time Zhengfang JWGLXT v9 client with persistent disk cookies,
/// single-flight daily silent re-login, and WebView cookie synchronization.
class JwxtClient {
  late Dio _dio;
  late _DeduplicatingJwxtCookieJar _cookieJar;
  String _baseUrl = JwxtConstants.defaultBaseUrl;
  bool _allowBadCert = false;
  bool _initialized = false;

  DiscoveredEndpoints _endpoints = const DiscoveredEndpoints();

  ({String college, String major, String className, String gradeYear})?
      _lastGradesProfileMeta;
  ({String college, String major, String className, String gradeYear})?
      get lastGradesProfileMeta => _lastGradesProfileMeta;

  ({String college, String major, String className, String gradeYear})?
      _lastExamsProfileMeta;
  ({String college, String major, String className, String gradeYear})?
      get lastExamsProfileMeta => _lastExamsProfileMeta;

  /// Session-scoped discovery cache for Zhengfang Tier-1 venue timetable APIs so
  /// classroom detail loads never waste 3–4 sequential 404 roundtrips per tap.
  String? _verifiedVenueSchedulePath;
  bool _tier1VenueApiUnsupported = false;

  /// Single-flight lock so concurrent API calls share one silent re-login.
  Completer<bool>? _reloginCompleter;

  /// Timestamp of the last authenticated API response confirmed live in this session.
  DateTime? _lastConfirmedAuthAt;

  /// In-memory mirror of today's silent auto-relogin counter (`YYYY-MM-DD:count`),
  /// allowing overnight & daytime Tomcat expiry recovery while preventing login loops.
  String? _lastAutoReloginDay;
  int _dailyAutoReloginCount = 0;
  DateTime? _lastSilentReloginSuccessAt;
  DateTime? _reloginBackoffUntil;

  static const int maxDailyAutoRelogins = 6;
  static const Duration silentReloginCooldown = Duration(seconds: 90);
  static const Duration silentReloginFailureBackoff = Duration(minutes: 30);

  /// Callback provided by AppController to retrieve encrypted credentials
  /// for transparent silent auto-login.
  Future<SavedCredentials?> Function()? credentialsProvider;

  /// Persisted daily auto-relogin marker (`YYYY-MM-DD:count`) backed by SecureVault.
  Future<String?> Function()? lastAutoReloginDateProvider;
  Future<void> Function(String marker)? onAutoReloginDateSaved;

  /// Injectable clock for deterministic unit testing of cooldown & daily cap.
  DateTime Function() clock = DateTime.now;

  /// Optional test hook overriding the network login inside silent re-login.
  Future<void> Function(SavedCredentials creds)? reloginOverrideForTest;

  /// Public wrapper enabling deterministic unit testing of auto-relogin guard.
  Future<T> runWithAutoRelogin<T>(
    Future<T> Function() action, {
    bool allowAutoRelogin = true,
  }) =>
      _withAutoRelogin(action, allowAutoRelogin: allowAutoRelogin);

  /// Callback notified when silent re-login starts/finishes.
  void Function(bool inProgress)? onSilentReloginChanged;

  static String formatDayKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  Future<int> _loadTodayReloginCount(String today) async {
    if (_lastAutoReloginDay == today) return _dailyAutoReloginCount;
    final persisted = await lastAutoReloginDateProvider?.call();
    if (persisted != null && persisted.isNotEmpty) {
      if (persisted == today) {
        _lastAutoReloginDay = today;
        _dailyAutoReloginCount = 1;
        return 1;
      }
      if (persisted.startsWith('$today:')) {
        final cnt = int.tryParse(persisted.substring(today.length + 1)) ?? 1;
        _lastAutoReloginDay = today;
        _dailyAutoReloginCount = cnt;
        return cnt;
      }
    }
    _lastAutoReloginDay = today;
    _dailyAutoReloginCount = 0;
    return 0;
  }

  /// Returns true if silent auto-relogin is allowed right now (respecting cooldown,
  /// failure backoff, and daily anti-spam cap).
  Future<bool> canAttemptAutoReloginToday() async {
    final now = clock();
    if (_reloginBackoffUntil != null && now.isBefore(_reloginBackoffUntil!)) {
      return false;
    }
    if (_lastSilentReloginSuccessAt != null &&
        now.difference(_lastSilentReloginSuccessAt!) < silentReloginCooldown) {
      return false;
    }
    final today = formatDayKey(now);
    final count = await _loadTodayReloginCount(today);
    return count < maxDailyAutoRelogins;
  }

  /// Resets in-memory silent re-login counters/backoff (after explicit manual or WebView login).
  void resetDailyAutoReloginMemory() {
    _lastAutoReloginDay = null;
    _dailyAutoReloginCount = 0;
    _lastSilentReloginSuccessAt = null;
    _reloginBackoffUntil = null;
  }

  String get _canonicalCookiePath {
    final p = Uri.tryParse(_baseUrl)?.path ?? '';
    if (p.isEmpty || p == '/') return '/';
    return p.endsWith('/') ? p.substring(0, p.length - 1) : p;
  }

  final List<DiagnosticEntry> _diagnostics = [];
  List<DiagnosticEntry> get diagnostics => List.unmodifiable(_diagnostics);

  String get baseUrl => _baseUrl;
  DiscoveredEndpoints get endpoints => _endpoints;

  void setEndpoints(DiscoveredEndpoints ep) {
    _endpoints = ep;
  }

  Future<void> init({
    required String baseUrl,
    required bool allowBadCert,
  }) async {
    _baseUrl = baseUrl;
    _allowBadCert = allowBadCert;

    if (!_initialized) {
      final dir = await getApplicationSupportDirectory();
      final cookiePath = '${dir.path}/jwxt_cookies';
      final persist = PersistCookieJar(
        ignoreExpires: false,
        storage: FileStorage(cookiePath),
      );
      _cookieJar = _DeduplicatingJwxtCookieJar(
        inner: persist,
        hostProvider: () => Uri.tryParse(_baseUrl)?.host ?? '',
        canonicalPathProvider: () => _canonicalCookiePath,
      );
      _initialized = true;
    }

    // Collapse any legacy duplicate-path or domain-scoped JSESSIONID left on disk
    try {
      await _cookieJar.sanitizeHost(Uri.parse('$_baseUrl/'));
    } catch (_) {}

    _rebuildDio();
    _log('INIT', '客户端已初始化: $_baseUrl');
  }

  Future<void> updateConfig({
    required String baseUrl,
    required bool allowBadCert,
  }) async {
    _baseUrl = baseUrl;
    _allowBadCert = allowBadCert;
    _rebuildDio();
    _log('CONFIG', '已更新教务地址: $_baseUrl (忽略TLS证书: $_allowBadCert)');
  }

  void _rebuildDio() {
    _dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl,
        connectTimeout: const Duration(seconds: 12),
        receiveTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 12),
        headers: {
          HttpHeaders.userAgentHeader: JwxtConstants.defaultUserAgent,
          HttpHeaders.acceptLanguageHeader: 'zh-CN,zh;q=0.9,en;q=0.8',
          'X-Requested-With': 'XMLHttpRequest',
        },
        followRedirects: true,
        maxRedirects: 5,
      ),
    );

    _dio.interceptors.add(CookieManager(_cookieJar));

    _dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        if (_allowBadCert) {
          client.badCertificateCallback = (cert, host, port) => true;
        }
        return client;
      },
    );
  }

  void _log(String category, String message, {bool isError = false}) {
    _diagnostics.insert(
      0,
      DiagnosticEntry(
        timestamp: DateTime.now(),
        category: category,
        message: message,
        isError: isError,
      ),
    );
    if (_diagnostics.length > 60) {
      _diagnostics.removeLast();
    }
  }

  void clearDiagnostics() => _diagnostics.clear();

  /// Checks whether we currently have persisted cookies for the target host.
  Future<bool> hasStoredCookies() async {
    if (!_initialized) return false;
    final cookies = await _cookieJar.loadForRequest(Uri.parse('$_baseUrl/'));
    return cookies.isNotEmpty;
  }

  Future<void> clearCookies() async {
    _lastConfirmedAuthAt = null;
    if (!_initialized) return;
    await _cookieJar.deleteAll();
    _log('AUTH', '已清除本地会话 Cookie');
  }

  /// Exports deduplicated cookies for the in-app WebView so it opens already logged in
  /// without ever sending colliding duplicate `JSESSIONID` paths (`/` vs `/jwglxt`).
  Future<List<Cookie>> exportCookies() async {
    if (!_initialized) return const [];
    final raw = await _cookieJar.loadForRequest(Uri.parse('$_baseUrl/'));
    final canonicalPath = _canonicalCookiePath;
    final byName = <String, Cookie>{};
    for (final c in raw) {
      final existing = byName[c.name];
      if (existing == null || c.path == canonicalPath) {
        byName[c.name] = c;
      }
    }
    return byName.values.toList();
  }

  /// Exports deduplicated raw `Set-Cookie` header strings (host-only, no URL-encoding
  /// corruption) for Android's native `CookieManager`.
  Future<List<String>> exportRawSetCookieHeaders() async {
    final cookies = await exportCookies();
    final canonicalPath = _canonicalCookiePath;
    return cookies.map((c) {
      final path = (c.path != null && c.path!.isNotEmpty)
          ? c.path!
          : (c.name.toLowerCase() == 'route' ? '/' : canonicalPath);
      return '${c.name}=${c.value}; Path=$path';
    }).toList();
  }

  static bool hasSessionCookieInHeader(String rawCookieHeader) {
    for (final part in rawCookieHeader.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final lower = part.substring(0, idx).trim().toLowerCase();
      final val = part.substring(idx + 1).trim();
      if (val.isEmpty) continue;
      if (lower == 'jsessionid' ||
          lower.contains('session') ||
          lower.contains('shiro') ||
          lower.contains('token')) {
        return true;
      }
    }
    return false;
  }

  /// Imports a raw `Cookie` header captured from Android native `CookieManager` (preferred,
  /// includes `HttpOnly` `JSESSIONID`) or `document.cookie` into Dio's persistent CookieJar.
  ///
  /// Guards against wiping a working `JSESSIONID` if a JS fallback (`document.cookie`) only
  /// exposed non-session cookies such as `route=...`.
  Future<bool> importCookiesFromHeader(String rawCookieHeader) async {
    if (!_initialized || rawCookieHeader.trim().isEmpty) return false;
    final uri = Uri.parse('$_baseUrl/');
    final canonicalPath = _canonicalCookiePath;
    final dedup = <String, String>{};
    for (final part in rawCookieHeader.split(';')) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final name = part.substring(0, idx).trim();
      final value = part.substring(idx + 1).trim();
      if (name.isEmpty) continue;
      dedup[name] = value;
    }
    if (dedup.isEmpty) return false;

    final hasSession = hasSessionCookieInHeader(rawCookieHeader);
    if (!hasSession && await hasStoredCookies()) {
      _log('AUTH', '跳过缺少 JSESSIONID 的网页 Cookie 同步，保留现有会话');
      return false;
    }

    // Clear stale cookies on this host first so old `/` JSESSIONID never collides with `/jwglxt`.
    await _cookieJar.delete(Uri.parse('${uri.origin}/'), true);
    await _cookieJar.delete(uri, true);

    final rootCookies = <Cookie>[];
    final appCookies = <Cookie>[];
    for (final e in dedup.entries) {
      final isRootRoute = e.key.toLowerCase() == 'route';
      final cookie = Cookie(e.key, e.value)
        ..path = isRootRoute ? '/' : canonicalPath;
      if (isRootRoute) {
        rootCookies.add(cookie);
      } else {
        appCookies.add(cookie);
      }
    }
    if (rootCookies.isNotEmpty) {
      await _cookieJar.saveFromResponse(Uri.parse('${uri.origin}/'), rootCookies);
    }
    if (appCookies.isNotEmpty) {
      await _cookieJar.saveFromResponse(uri, appCookies);
    }
    _log('AUTH', '已从内置网页同步 ${dedup.length} 条去重 Cookie ($canonicalPath)');
    return true;
  }

  /// Detects whether a response was redirected to an external CAS / SSO portal
  /// (e.g. `cas.hbwe.edu.cn`) due to campus rate-limiting or SSO enforcement.
  bool _isCasRedirect(Uri? realUri, String body) {
    final baseHost = Uri.tryParse(_baseUrl)?.host.toLowerCase() ?? '';
    final actualHost = realUri?.host.toLowerCase() ?? '';
    if (actualHost.isNotEmpty && baseHost.isNotEmpty && actualHost != baseHost) {
      if (actualHost.contains('cas') ||
          actualHost.contains('auth') ||
          actualHost.contains('sso') ||
          actualHost.contains('ids') ||
          (realUri?.path.toLowerCase().contains('/cas') ?? false)) {
        return true;
      }
    }
    final trimmed = body.trimLeft();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) {
      final looksCas = body.contains('统一身份认证') ||
          body.contains('cas.hbwe.edu.cn') ||
          body.contains('/cas/login');
      final looksDirectJwxt =
          body.contains('login_slogin') || body.contains('id="csrftoken"');
      if (looksCas && !looksDirectJwxt) return true;
    }
    return false;
  }

  void _checkResponseAuth(Response<String> res) {
    final body = res.data ?? '';
    if (_isCasRedirect(res.realUri, body)) {
      // On protected endpoints, an expired JSESSIONID normally redirects to CAS/SSO:
      // signal SessionExpiredException so `_withAutoRelogin` transparently refreshes
      // via `/xtgl/login_slogin.html` instead of abandoning the session!
      _log('AUTH', '受保护接口跳转至 CAS (${res.realUri})，判定登录会话已过期');
      throw SessionExpiredException('教务登录会话已过期');
    }
    if (JwxtParser.isSessionExpiredBody(body)) {
      throw SessionExpiredException();
    }
  }

  /// Fetches a fresh CAPTCHA image (`/kaptcha`) using the current session cookies.
  Future<Uint8List?> fetchCaptchaImage() async {
    try {
      final ts = DateTime.now().millisecondsSinceEpoch;
      final res = await _dio.get<List<int>>(
        '${JwxtConstants.captchaPath}?time=$ts',
        options: Options(
          responseType: ResponseType.bytes,
          headers: {'Referer': '$_baseUrl${JwxtConstants.loginPagePath}'},
        ),
      );
      if (res.data != null && res.data!.isNotEmpty) {
        return Uint8List.fromList(res.data!);
      }
    } catch (e) {
      _log('CAPTCHA', '获取验证码图片失败: $e', isError: true);
    }
    return null;
  }

  /// Performs standard Zhengfang JWGLXT v9 login:
  /// 1) GET login_slogin.html -> csrftoken (+ detect captcha)
  /// 2) GET login_getPublicKey.html -> modulus & exponent
  /// 3) RSA PKCS#1 v1.5 encrypt password
  /// 4) POST login_slogin.html (duplicate `mm` form field for Zhengfang compatibility)
  /// 5) Follow redirect to index_initMenu.html & discover module gnmkdm codes.
  Future<StudentProfile> login({
    required String studentId,
    required String password,
    String? captchaCode,
    String? reuseCsrfToken,
  }) async {
    final trimmedId = studentId.trim();
    if (trimmedId.isEmpty || password.isEmpty) {
      throw InvalidCredentialsException('请输入学号和密码');
    }

    final ts = DateTime.now().millisecondsSinceEpoch;

    try {
      String csrfToken = reuseCsrfToken ?? '';
      if (csrfToken.isEmpty) {
        // Clear any stale/duplicate host cookies before initiating a fresh login so
        // an old `/` JSESSIONID never collides with the new `/jwglxt` session cookie.
        await clearCookies();
        _log('AUTH', '正在获取正方登录页与 CSRF Token...');
        final pageRes = await _dio.get<String>(
          '${JwxtConstants.loginPagePath}?_t=$ts',
          options: Options(
            responseType: ResponseType.plain,
            headers: {'X-Requested-With': null},
          ),
        );
        final pageBody = pageRes.data ?? '';
        if (_isCasRedirect(pageRes.realUri, pageBody)) {
          _log('AUTH', '登录页被跳转至 CAS (${pageRes.realUri})', isError: true);
          throw CasRedirectException();
        }
        final pageInfo = JwxtParser.parseLoginPage(pageBody);
        csrfToken = pageInfo.csrfToken;

        if (pageInfo.hasVisibleCaptcha &&
            (captchaCode == null || captchaCode.trim().isEmpty)) {
          _log('AUTH', '服务器要求输入图形验证码');
          final img = await fetchCaptchaImage();
          throw CaptchaRequiredException(
            '教务系统本次需要图形验证码',
            csrfToken: csrfToken,
            captchaImage: img,
          );
        }
      }

      _log('AUTH', '正在获取 RSA 公钥...');
      final keyRes = await _dio.get<String>(
        '${JwxtConstants.publicKeyPath}?time=$ts',
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Referer': '$_baseUrl${JwxtConstants.loginPagePath}'},
        ),
      );
      if (_isCasRedirect(keyRes.realUri, keyRes.data ?? '')) {
        throw CasRedirectException();
      }
      final keyJson = _decodeJsonMap(keyRes.data);
      final modulus = (keyJson['modulus'] ?? '').toString();
      final exponent = (keyJson['exponent'] ?? '').toString();
      if (modulus.isEmpty || exponent.isEmpty) {
        throw JwxtException('未能获取教务系统 RSA 公钥，请检查教务网址是否正确');
      }

      final encryptedMm = ZhengfangRsaEncryptor.encryptPassword(
        plaintext: password,
        modulusBase64: modulus,
        exponentBase64: exponent,
      );

      // Build x-www-form-urlencoded payload manually so duplicate `mm` keys
      // match Zhengfang JWGLXT v9's native login form.
      final formPairs = <String>[
        'csrftoken=${Uri.encodeQueryComponent(csrfToken)}',
        'language=zh_CN',
        'yhm=${Uri.encodeQueryComponent(trimmedId)}',
        'mm=${Uri.encodeQueryComponent(encryptedMm)}',
        'mm=${Uri.encodeQueryComponent(encryptedMm)}',
      ];
      if (captchaCode != null && captchaCode.trim().isNotEmpty) {
        formPairs.add('yzm=${Uri.encodeQueryComponent(captchaCode.trim())}');
      }

      _log('AUTH', '正在提交加密登录请求...');
      final loginRes = await _dio.post<String>(
        '${JwxtConstants.loginPagePath}?time=$ts',
        data: formPairs.join('&'),
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (status) => status != null && status < 400,
          headers: {
            'Referer': '$_baseUrl${JwxtConstants.loginPagePath}',
            'Origin': Uri.parse(_baseUrl).origin,
            'X-Requested-With': null,
          },
        ),
      );

      if (loginRes.statusCode == 302) {
        final loc = loginRes.headers.value('location') ?? '';
        final locUri = loc.isNotEmpty
            ? Uri.parse('$_baseUrl${JwxtConstants.loginPagePath}').resolve(loc)
            : null;
        if (locUri != null && _isCasRedirect(locUri, '')) {
          throw CasRedirectException();
        }
        if (locUri != null &&
            locUri.host.toLowerCase() ==
                Uri.parse(_baseUrl).host.toLowerCase() &&
            !locUri.path.contains('index_initMenu')) {
          try {
            await _dio.get<String>(
              locUri.toString(),
              options: Options(
                responseType: ResponseType.plain,
                headers: {'X-Requested-With': null},
              ),
            );
          } catch (_) {}
        }
        _log('AUTH', '登录成功 (302 跳转教务首页)，正在同步菜单权限...');
        return await verifySessionAndDiscover(studentId: trimmedId);
      }

      // HTTP 200 on login_slogin usually means login error or captcha challenge
      final body = loginRes.data ?? '';
      final parsed = JwxtParser.parseLoginPage(body);
      final tips = parsed.errorTips ?? '';

      if (tips.contains('验证码') || parsed.hasVisibleCaptcha) {
        final img = await fetchCaptchaImage();
        throw CaptchaRequiredException(
          tips.isNotEmpty ? tips : '请输入验证码后继续登录',
          csrfToken: parsed.csrfToken.isNotEmpty ? parsed.csrfToken : csrfToken,
          captchaImage: img,
        );
      }

      if (tips.contains('密码') || tips.contains('用户名') || tips.contains('账号')) {
        throw InvalidCredentialsException(tips);
      }

      // Some schools return 200 directly with index_initMenu content
      if (body.contains('index_initMenu') || body.contains('clickMenu(')) {
        return await verifySessionAndDiscover(studentId: trimmedId);
      }

      throw JwxtException(
        tips.isNotEmpty ? tips : '登录未通过，请确认账号密码或尝试“内置网页登录”',
      );
    } on JwxtException {
      rethrow;
    } on DioException catch (e) {
      final msg = _friendlyDioError(e);
      _log('AUTH', msg, isError: true);
      throw JwxtException(msg, detail: e.message);
    }
  }

  /// Verifies the active session by fetching `/xtgl/index_initMenu.html`,
  /// discovers HBWE's real `gnmkdm` menu codes, and returns student profile.
  Future<StudentProfile> verifySessionAndDiscover({
    required String studentId,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch;
    final res = await _dio.get<String>(
      '${JwxtConstants.indexMenuPath}?jsdm=&_t=$ts&echarts=1',
      options: Options(
        responseType: ResponseType.plain,
        headers: {'X-Requested-With': null},
      ),
    );

    _checkResponseAuth(res);
    _lastConfirmedAuthAt = clock();
    final body = res.data ?? '';

    final parsed = JwxtParser.parseInitMenu(body);
    _endpoints = parsed.endpoints;
    _log(
      'MENU',
      '已发现菜单模块代码: 课表=${_endpoints.timetableGnmkdm}, 空教室=${_endpoints.emptyRoomGnmkdm}, 成绩=${_endpoints.gradesGnmkdm}, 考试=${_endpoints.examsGnmkdm}',
    );

    return StudentProfile(
      studentId: studentId,
      name: parsed.studentName,
    );
  }

  /// Executes an authenticated request; if the session has expired (including HTTP 302
  /// redirects to CAS or `login_slogin.html` returned by Zhengfang endpoints when cookies
  /// expire overnight), transparently runs single-flight silent re-login and retries once.
  ///
  /// When [allowAutoRelogin] is `false` (used for secondary modules right after a
  /// confirmed timetable sync), a module-level redirect NEVER triggers bogus re-login
  /// or wipes the active session.
  Future<T> _withAutoRelogin<T>(
    Future<T> Function() action, {
    bool allowAutoRelogin = true,
  }) async {
    Future<T> runConverted() async {
      try {
        final result = await action();
        _lastConfirmedAuthAt = clock();
        return result;
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
          final loc = e.response?.headers.value('location') ?? '';
          _log('AUTH', '请求返回 $code 重定向 ($loc)，判定会话已过期');
          throw SessionExpiredException();
        }
        final msg = _friendlyDioError(e);
        _log('HTTP', msg, isError: true);
        throw JwxtException(msg);
      }
    }

    try {
      return await runConverted();
    } on SessionExpiredException {
      if (!allowAutoRelogin) rethrow;

      // Guard: if another authenticated endpoint JUST succeeded within 15 seconds,
      // verify session health first so a single closed/unavailable module returning 302
      // NEVER falsely wipes our valid JSESSIONID and triggers silent re-login!
      if (_initialized &&
          _lastConfirmedAuthAt != null &&
          clock().difference(_lastConfirmedAuthAt!) <
              const Duration(seconds: 15)) {
        try {
          await verifySessionAndDiscover(studentId: '');
          _log('AUTH', '会话实际有效，跳过误判续登（单模块跳转）');
          throw JwxtException('该教务模块当前暂不可用，请稍后重试');
        } on SessionExpiredException {
          // Confirmed truly expired -> proceed to silent re-login below
        } on JwxtException {
          rethrow;
        } catch (_) {
          // Ignore verification network error and fall through
        }
      }

      final ok = await _ensureSilentRelogin();
      if (!ok) {
        throw SessionExpiredException('登录状态已过期，请手动重新登录或通过“教务原版网页”恢复');
      }
      return await runConverted();
    }
  }

  Future<bool> _ensureSilentRelogin() async {
    if (_reloginCompleter != null) {
      return _reloginCompleter!.future;
    }
    final provider = credentialsProvider;
    if (provider == null) return false;
    final creds = await provider();
    if (creds == null || !creds.autoLogin || !creds.isComplete) {
      return false;
    }

    // Anti-spam guard: respects cooldown, auth-failure backoff, and daily cap
    if (!await canAttemptAutoReloginToday()) {
      _log('AUTH', '自动续登冷却中或已达今日上限，跳过重复续登');
      return false;
    }

    final completer = Completer<bool>();
    _reloginCompleter = completer;
    onSilentReloginChanged?.call(true);
    _log('AUTH', '检测到会话已过期，正在静默自动续登...');

    try {
      if (reloginOverrideForTest != null) {
        await reloginOverrideForTest!(creds);
      } else {
        await login(studentId: creds.studentId, password: creds.password);
      }
      final now = clock();
      final todayKey = formatDayKey(now);
      final prevCount = await _loadTodayReloginCount(todayKey);
      _lastAutoReloginDay = todayKey;
      _dailyAutoReloginCount = prevCount + 1;
      _lastSilentReloginSuccessAt = now;
      _reloginBackoffUntil = null;
      try {
        await onAutoReloginDateSaved?.call('$todayKey:$_dailyAutoReloginCount');
      } catch (_) {}

      _log('AUTH', '静默自动续登成功（今日第 $_dailyAutoReloginCount 次），已恢复实时同步');
      completer.complete(true);
      return true;
    } on InvalidCredentialsException catch (e) {
      _reloginBackoffUntil = clock().add(silentReloginFailureBackoff);
      _log('AUTH', '静默续登密码校验未通过: $e', isError: true);
      completer.completeError(e);
      rethrow;
    } on CaptchaRequiredException catch (e) {
      _reloginBackoffUntil = clock().add(silentReloginFailureBackoff);
      _log('AUTH', '静默续登需要验证码: $e', isError: true);
      completer.completeError(e);
      rethrow;
    } on CasRedirectException catch (e) {
      _reloginBackoffUntil = clock().add(silentReloginFailureBackoff);
      _log('AUTH', '直连登录页被跳转 CAS，暂停自动续登: $e', isError: true);
      completer.completeError(e);
      rethrow;
    } catch (e) {
      // Transient network error (offline/timeout): do NOT burn daily quota or lock out!
      _log('AUTH', '静默续登网络异常（不消耗续登次数）: $e', isError: true);
      completer.completeError(e);
      rethrow;
    } finally {
      _reloginCompleter = null;
      onSilentReloginChanged?.call(false);
    }
  }

  /// Verifies or silently refreshes the session so opening the embedded
  /// WebView portal injects valid, fresh login cookies without re-typing.
  Future<bool> ensureFreshSession({required String studentId}) async {
    try {
      await _withAutoRelogin(() => verifySessionAndDiscover(studentId: studentId));
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Fetches live student timetable for [xnm] / [xqm].
  Future<TimetableData> fetchTimetable({
    required String xnm,
    required String xqm,
  }) {
    return _withAutoRelogin(() async {
      final gnmkdm = _endpoints.timetableGnmkdm;
      final paths = [
        '${JwxtConstants.timetableApiPath}?gnmkdm=$gnmkdm',
        '${JwxtConstants.timetableFallbackApiPath}?gnmkdm=$gnmkdm',
      ];

      DioException? lastErr;
      for (final path in paths) {
        try {
          _log('TIMETABLE', '正在同步课表 ($xnm-$xqm): $path');
          final res = await _dio.post<String>(
            path,
            data: {'xnm': xnm, 'xqm': xqm, 'kzlx': 'ck'},
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
              responseType: ResponseType.plain,
              headers: {
                'Referer':
                    '$_baseUrl${JwxtConstants.timetableIndexPath}?gnmkdm=$gnmkdm&layout=default',
              },
            ),
          );
          _checkResponseAuth(res);
          final body = res.data ?? '';
          final map = _decodeJsonMap(body);
          final data = JwxtParser.parseTimetableJson(map, xnm: xnm, xqm: xqm);
          final xsxxMap = map['xsxx'] is Map ? map['xsxx'] as Map : null;
          final cohortFlags = [
            if (data.gradeYear.isNotEmpty) 'grade',
            if (data.major.isNotEmpty) 'major',
            if (data.className.isNotEmpty) 'class',
          ].join(',');
          final keysHint = data.className.isEmpty && xsxxMap != null
              ? ' xsxxKeys=${xsxxMap.keys.take(12).join(",")}'
              : '';
          _log(
            'TIMETABLE',
            '课表同步完成: 共 ${data.courses.length} 门时段 (cohort=${cohortFlags.isEmpty ? "none" : cohortFlags}$keysHint)',
          );
          return data;
        } on SessionExpiredException {
          rethrow;
        } on DioException catch (e) {
          lastErr = e;
          if (e.response?.statusCode == 404) continue;
          rethrow;
        }
      }
      throw JwxtException(_friendlyDioError(lastErr));
    });
  }

  /// Fetches HBWE's real campus/building/room-type filter options from the HTML page.
  Future<RoomFilterOptions> fetchRoomFilterOptions({
    bool allowAutoRelogin = true,
  }) {
    return _withAutoRelogin(() async {
      final gnmkdm = _endpoints.emptyRoomGnmkdm;
      _log('ROOMS', '正在拉取校区与教学楼列表...');
      final res = await _dio.get<String>(
        '${JwxtConstants.emptyRoomIndexPath}?gnmkdm=$gnmkdm&layout=default',
        options: Options(
          responseType: ResponseType.plain,
          headers: {'X-Requested-With': null},
        ),
      );
      _checkResponseAuth(res);
      final body = res.data ?? '';
      final opts = JwxtParser.parseRoomFilterOptions(body);
      _log(
        'ROOMS',
        '筛选条件同步完成: ${opts.campuses.length} 校区, ${opts.buildings.length} 教学楼',
      );
      return opts;
    }, allowAutoRelogin: allowAutoRelogin);
  }

  /// Queries ALL live empty classrooms matching [query] across ALL pages so
  /// buildings later in sort order (like 4号楼 / 实验楼) are never truncated!
  Future<List<EmptyRoomItem>> fetchEmptyRooms(EmptyRoomQuery query) {
    return _withAutoRelogin(() async {
      final gnmkdm = _endpoints.emptyRoomGnmkdm;
      final zcdMask = ZhengfangBitmask.weeksToBitmask([query.week]);
      final jcdMask = ZhengfangBitmask.periodsToBitmask(query.periods);

      _log(
        'ROOMS',
        '查询空教室: 第${query.week}周 周${query.dayOfWeek} 节次=${query.periods.toList()..sort()} (zcd=$zcdMask, jcd=$jcdMask)',
      );

      final allRooms = <EmptyRoomItem>[];
      final seenKeys = <String>{};
      const int pageSize = 1000;
      const int maxPages = 5;

      Future<EmptyRoomsPageResult> fetchPage(int pageNum) async {
        final res = await _dio.post<String>(
          '${JwxtConstants.emptyRoomApiPath}?doType=query&gnmkdm=$gnmkdm',
          data: {
            'fwzt': 'cx',
            'xqh_id': query.campusId,
            'xnm': query.xnm,
            'xqm': query.xqm,
            'cdlb_id': query.roomTypeId,
            'cdejlb_id': '',
            'qszws': '',
            'jszws': '',
            'cdmc': query.keyword,
            'lh': query.buildingId,
            'jyfs': '0',
            'cdjylx': '',
            'zcd': '$zcdMask',
            'xqj': '${query.dayOfWeek}',
            'jcd': '$jcdMask',
            '_search': 'false',
            'nd': '${DateTime.now().millisecondsSinceEpoch}',
            'queryModel.showCount': '$pageSize',
            'queryModel.currentPage': '$pageNum',
            'queryModel.sortName': 'cdbh',
            'queryModel.sortOrder': 'asc',
            'time': '1',
          },
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            responseType: ResponseType.plain,
            headers: {
              'Referer':
                  '$_baseUrl${JwxtConstants.emptyRoomIndexPath}?gnmkdm=$gnmkdm&layout=default',
            },
          ),
        );
        _checkResponseAuth(res);
        final body = res.data ?? '';
        final map = _decodeJsonMap(body);
        return JwxtParser.parseEmptyRoomsPage(map);
      }

      int appendRooms(List<EmptyRoomItem> rooms) {
        int added = 0;
        for (final room in rooms) {
          final dedupeKey = '${room.roomId}|${room.roomCode}|${room.roomName}';
          if (seenKeys.add(dedupeKey)) {
            allRooms.add(room);
            added++;
          }
        }
        return added;
      }

      final first = await fetchPage(1);
      final firstAdded = appendRooms(first.rooms);
      int fetchedPages = 1;

      final firstReachedEnd = first.rooms.isEmpty ||
          firstAdded == 0 ||
          (first.totalCount > 0 && allRooms.length >= first.totalCount) ||
          (first.totalPage > 0 && first.totalPage <= 1) ||
          (first.totalPage <= 0 &&
              first.totalCount <= 0 &&
              first.rooms.length < pageSize);

      if (!firstReachedEnd) {
        // When server reports totalPage or totalCount, fetch remaining pages
        // in parallel to cut multi-page latency dramatically.
        final inferredTotalPages = first.totalPage > 1
            ? first.totalPage
            : (first.totalCount > pageSize
                ? (first.totalCount / pageSize).ceil()
                : 0);
        if (inferredTotalPages > 1) {
          final lastPage = inferredTotalPages.clamp(2, maxPages);
          final rest = await Future.wait(
            List.generate(lastPage - 1, (i) => fetchPage(i + 2)),
          );
          fetchedPages += rest.length;
          for (final p in rest) {
            appendRooms(p.rooms);
          }
        } else {
          int page = 2;
          while (page <= maxPages) {
            final next = await fetchPage(page);
            fetchedPages++;
            final added = appendRooms(next.rooms);
            if (next.rooms.isEmpty ||
                added == 0 ||
                next.rooms.length < pageSize) {
              break;
            }
            page++;
          }
        }
      }

      _log('ROOMS', '空教室查询完成: 共 ${allRooms.length} 间可用 (拉取 $fetchedPages 页)');
      return allRooms;
    });
  }

  /// Fetches the full campus classroom catalog (ALL classrooms regardless of
  /// current period occupancy) so search finds any room like "3a101" even if busy.
  Future<List<EmptyRoomItem>> fetchAllRoomsCatalog({
    required String xnm,
    required String xqm,
  }) {
    return _withAutoRelogin(() async {
      final gnmkdm = _endpoints.emptyRoomGnmkdm;

      Future<List<EmptyRoomItem>> queryWithParams({
        required String zcd,
        required String xqj,
        required String jcd,
      }) async {
        final collected = <EmptyRoomItem>[];
        final seen = <String>{};
        int page = 1;
        const int pageSize = 500;
        const int maxPages = 6;

        while (page <= maxPages) {
          final res = await _dio.post<String>(
            '${JwxtConstants.emptyRoomApiPath}?doType=query&gnmkdm=$gnmkdm',
            data: {
              'fwzt': 'cx',
              'xqh_id': '',
              'xnm': xnm,
              'xqm': xqm,
              'cdlb_id': '',
              'cdejlb_id': '',
              'qszws': '',
              'jszws': '',
              'cdmc': '',
              'lh': '',
              'jyfs': '0',
              'cdjylx': '',
              'zcd': zcd,
              'xqj': xqj,
              'jcd': jcd,
              '_search': 'false',
              'nd': '${DateTime.now().millisecondsSinceEpoch}',
              'queryModel.showCount': '$pageSize',
              'queryModel.currentPage': '$page',
              'queryModel.sortName': 'cdbh',
              'queryModel.sortOrder': 'asc',
              'time': '1',
            },
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
              responseType: ResponseType.plain,
              headers: {
                'Referer':
                    '$_baseUrl${JwxtConstants.emptyRoomIndexPath}?gnmkdm=$gnmkdm&layout=default',
              },
            ),
          );
          _checkResponseAuth(res);
          final body = res.data ?? '';
          if (!body.trimLeft().startsWith('{')) break;
          final parsed = JwxtParser.parseEmptyRoomsPage(_decodeJsonMap(body));
          int added = 0;
          for (final r in parsed.rooms) {
            final k = '${r.roomId}|${r.roomCode}|${r.roomName}';
            if (seen.add(k)) {
              collected.add(r);
              added++;
            }
          }
          if (parsed.rooms.isEmpty ||
              added == 0 ||
              (parsed.totalCount > 0 && collected.length >= parsed.totalCount) ||
              (parsed.totalPage > 0 && page >= parsed.totalPage) ||
              parsed.rooms.length < pageSize) {
            break;
          }
          page++;
        }
        return collected;
      }

      // Try unfiltered query first (returns ALL campus rooms on most Zhengfang v9 deployments)
      var all = await queryWithParams(zcd: '', xqj: '', jcd: '');
      // Fallback: Sunday period 1 (week 18/20) where virtually every classroom is free
      if (all.isEmpty) {
        all = await queryWithParams(
          zcd: '${ZhengfangBitmask.weeksToBitmask([20])}',
          xqj: '7',
          jcd: '${ZhengfangBitmask.periodsToBitmask([1])}',
        );
      }
      _log('ROOMS', '全校教室目录已同步: 共 ${all.length} 间');
      return all;
    });
  }

  /// Fetches a specific classroom's Venue Timetable (场地课表):
  /// - Tier 1: Tries Zhengfang's venue timetable JSON endpoints (returns full
  ///   course names, teachers, and class groups when permitted for students).
  /// - Tier 2: Guaranteed fallback via `cdjy_cxKxcdlb.html` filtered to this
  ///   exact room across the 6 HBWE period blocks (`1-2`, `3-4`, `5`, `6-7`,
  ///   `8-9`, `10-11`) for [dayOfWeek] (or all 7 days when [fullWeek] = true).
  /// Fetches a classroom's Venue Timetable (场地课表) for [week].
  /// Fast-path strategy:
  /// - Caches Tier-1 API support per session so unsupported HBWE endpoints are
  ///   NEVER probed sequentially on every classroom tap (saves 2–4s per tap!).
  /// - Reuses [knownBlockFree] from already-cached empty-room queries (0ms!) and
  ///   only probes missing period blocks in parallel with compact payloads.
  Future<RoomScheduleData> fetchRoomSchedule({
    required EmptyRoomItem room,
    required String xnm,
    required String xqm,
    required int week,
    required int dayOfWeek,
    bool fullWeek = false,
    Map<String, bool>? knownBlockFree,
  }) {
    return _withAutoRelogin(() async {
      const blocks = [
        [1, 2],
        [3, 4],
        [5],
        [6, 7],
        [8, 9],
        [10, 11],
      ];

      Future<RoomScheduleData?> tryTier1Path(String path) async {
        try {
          final res = await _dio.post<String>(
            path,
            data: {
              'xnm': xnm,
              'xqm': xqm,
              'cd_id': room.roomId,
              'cdbh': room.roomCode,
              'cdmc': room.roomName,
              'zc': '$week',
            },
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
              responseType: ResponseType.plain,
              receiveTimeout: const Duration(milliseconds: 2500),
              validateStatus: (s) => s != null && s < 500,
            ),
          );
          if (res.statusCode != 200) return null;
          _checkResponseAuth(res);
          final body = res.data ?? '';
          if (!body.trimLeft().startsWith('{')) return null;
          final map = _decodeJsonMap(body);
          final entries = JwxtParser.parseRoomScheduleJson(map);
          if (entries.isEmpty) return null;
          _verifiedVenueSchedulePath = path;
          _log('VENUE', '已抓取场地课表 (${room.roomName}): ${entries.length} 条排课');
          return RoomScheduleData(
            roomKey: room.roomId.isNotEmpty ? room.roomId : room.roomCode,
            roomName: room.roomName,
            xnm: xnm,
            xqm: xqm,
            week: week,
            entries: entries,
            isOccupancyProbe: false,
            syncedAt: DateTime.now(),
          );
        } on SessionExpiredException {
          rethrow;
        } on CasRedirectException {
          rethrow;
        } catch (_) {
          return null;
        }
      }

      // Fast path if Tier-1 venue timetable API was already confirmed working
      if (_verifiedVenueSchedulePath != null) {
        final direct = await tryTier1Path(_verifiedVenueSchedulePath!);
        if (direct != null) return direct;
      }

      Future<RoomScheduleData> runTier2Probe() async {
        final gnmkdm = _endpoints.emptyRoomGnmkdm;
        final zcdMask = ZhengfangBitmask.weeksToBitmask([week]);
        final targetDays = fullWeek ? [1, 2, 3, 4, 5, 6, 7] : [dayOfWeek];

        _log(
          'VENUE',
          '极速探测场地占用表 (${room.roomName}, 第$week周, ${fullWeek ? "全周" : "周$dayOfWeek"})...',
        );

        final occupied = <RoomScheduleEntry>[];
        for (final d in targetDays) {
          final checks = await Future.wait(blocks.map((block) async {
            final slotTag = '${d}_${block.join(',')}';
            final known = knownBlockFree?[slotTag];
            if (known != null) {
              return (block: block, isFree: known);
            }
            final jcdMask = ZhengfangBitmask.periodsToBitmask(block);
            final res = await _dio.post<String>(
              '${JwxtConstants.emptyRoomApiPath}?doType=query&gnmkdm=$gnmkdm',
              data: {
                'fwzt': 'cx',
                'xqh_id': '',
                'xnm': xnm,
                'xqm': xqm,
                'cdlb_id': '',
                'cdejlb_id': '',
                'qszws': '',
                'jszws': '',
                'cdmc': room.roomName,
                'lh': '',
                'jyfs': '0',
                'cdjylx': '',
                'zcd': '$zcdMask',
                'xqj': '$d',
                'jcd': '$jcdMask',
                '_search': 'false',
                'nd': '${DateTime.now().millisecondsSinceEpoch}',
                'queryModel.showCount': '12',
                'queryModel.currentPage': '1',
                'queryModel.sortName': 'cdbh',
                'queryModel.sortOrder': 'asc',
                'time': '1',
              },
              options: Options(
                contentType: Headers.formUrlEncodedContentType,
                responseType: ResponseType.plain,
                headers: {
                  'Referer':
                      '$_baseUrl${JwxtConstants.emptyRoomIndexPath}?gnmkdm=$gnmkdm&layout=default',
                },
              ),
            );
            _checkResponseAuth(res);
            final body = res.data ?? '';
            final map = _decodeJsonMap(body);
            final found = JwxtParser.parseEmptyRoomsJson(map);
            final normTarget = EmptyRoomItem.normalizeForSearch(room.roomName);
            final isFree = found.any((r) =>
                (room.roomId.isNotEmpty && r.roomId == room.roomId) ||
                (room.roomCode.isNotEmpty && r.roomCode == room.roomCode) ||
                r.roomName == room.roomName ||
                (normTarget.isNotEmpty &&
                    EmptyRoomItem.normalizeForSearch(r.roomName) == normTarget));
            return (block: block, isFree: isFree);
          }));

          for (final check in checks) {
            if (!check.isFree) {
              occupied.add(
                RoomScheduleEntry(
                  dayOfWeek: d,
                  startPeriod: check.block.first,
                  endPeriod: check.block.last,
                  courseName: '有课 / 已占用',
                  weeksText: '第$week周',
                  weeks: {week},
                  isStatusOnly: true,
                ),
              );
            }
          }
        }

        _log('VENUE', '场地占用表探测完成 (${room.roomName}): 发现 ${occupied.length} 个占用时段');
        return RoomScheduleData(
          roomKey: room.roomId.isNotEmpty ? room.roomId : room.roomCode,
          roomName: room.roomName,
          xnm: xnm,
          xqm: xqm,
          week: week,
          entries: occupied,
          isOccupancyProbe: true,
          syncedAt: DateTime.now(),
        );
      }

      // First session call: race Tier-1 discovery IN PARALLEL with Tier-2 so
      // unsupported Tier-1 routes add ZERO sequential delay!
      if (!_tier1VenueApiUnsupported && _verifiedVenueSchedulePath == null) {
        final scheduleGnmkdm = _endpoints.roomScheduleGnmkdm;
        final candidatePaths = <String>[
          if (_endpoints.roomSchedulePath.isNotEmpty)
            '${_endpoints.roomSchedulePath}?doType=query&gnmkdm=$scheduleGnmkdm',
          '/cdjy/cdjy_cxCdkb.html?gnmkdm=$scheduleGnmkdm',
          '/kbcx/cdkb_cxCdKb.html?gnmkdm=$scheduleGnmkdm',
          '/kbcx/jxcdkb_cxJxcdkb.html?gnmkdm=$scheduleGnmkdm',
        ];

        final tier1Future = Future.wait(candidatePaths.map(tryTier1Path));
        final tier2Future = runTier2Probe();

        final tier1Results = await tier1Future;
        for (final hit in tier1Results) {
          if (hit != null) return hit;
        }
        _tier1VenueApiUnsupported = true;
        return await tier2Future;
      }

      return runTier2Probe();
    });
  }

  /// Fetches live grades for [xnm] / [xqm] (pass empty strings for all terms).
  Future<List<GradeItem>> fetchGrades({
    required String xnm,
    required String xqm,
    bool allowAutoRelogin = true,
  }) {
    return _withAutoRelogin(() async {
      final gnmkdm = _endpoints.gradesGnmkdm;
      final paths = [
        '${JwxtConstants.gradesApiPath}?doType=query&gnmkdm=$gnmkdm',
        '${JwxtConstants.gradesFallbackApiPath}?doType=query&gnmkdm=$gnmkdm',
      ];

      DioException? lastErr;
      for (final path in paths) {
        try {
          _log('GRADES', '正在同步成绩 (${xnm.isEmpty ? "全部" : "$xnm-$xqm"}): $path');
          final res = await _dio.post<String>(
            path,
            data: {
              'xnm': xnm,
              'xqm': xqm,
              '_search': 'false',
              'nd': '${DateTime.now().millisecondsSinceEpoch}',
              'queryModel.showCount': '150',
              'queryModel.currentPage': '1',
              'queryModel.sortName': '',
              'queryModel.sortOrder': 'asc',
              'time': '0',
            },
            options: Options(
              contentType: Headers.formUrlEncodedContentType,
              responseType: ResponseType.plain,
              headers: {
                'Referer':
                    '$_baseUrl${JwxtConstants.gradesIndexPath}?gnmkdm=$gnmkdm&layout=default',
              },
            ),
          );
          _checkResponseAuth(res);
          final body = res.data ?? '';
          final map = _decodeJsonMap(body);
          final meta = JwxtParser.extractProfileMetaFromGradesJson(map);
          if (meta.college.isNotEmpty ||
              meta.major.isNotEmpty ||
              meta.className.isNotEmpty ||
              meta.gradeYear.isNotEmpty) {
            _lastGradesProfileMeta = meta;
          }
          final list = JwxtParser.parseGradesJson(map);
          _log('GRADES', '成绩同步完成: 共 ${list.length} 门课程');
          return list;
        } on SessionExpiredException {
          rethrow;
        } on DioException catch (e) {
          lastErr = e;
          if (e.response?.statusCode == 404) continue;
          rethrow;
        }
      }
      throw JwxtException(_friendlyDioError(lastErr));
    }, allowAutoRelogin: allowAutoRelogin);
  }

  /// Fetches live exam schedule for [xnm] / [xqm].
  Future<List<ExamItem>> fetchExams({
    required String xnm,
    required String xqm,
    bool allowAutoRelogin = true,
  }) {
    return _withAutoRelogin(() async {
      final gnmkdm = _endpoints.examsGnmkdm;
      _log('EXAMS', '正在同步考试安排 ($xnm-$xqm)...');
      final res = await _dio.post<String>(
        '${JwxtConstants.examsApiPath}?doType=query&gnmkdm=$gnmkdm',
        data: {
          'xnm': xnm,
          'xqm': xqm,
          'ksmcdmb_id': '',
          'kch': '',
          'kc': '',
          'ksrq': '',
          'kkbm_id': '',
          '_search': 'false',
          'nd': '${DateTime.now().millisecondsSinceEpoch}',
          'queryModel.showCount': '100',
          'queryModel.currentPage': '1',
          'queryModel.sortName': '',
          'queryModel.sortOrder': 'asc',
          'time': '0',
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.plain,
          headers: {
            'Referer':
                '$_baseUrl${JwxtConstants.examsIndexPath}?gnmkdm=$gnmkdm&layout=default',
          },
        ),
      );
      _checkResponseAuth(res);
      final body = res.data ?? '';
      final map = _decodeJsonMap(body);
      final meta = JwxtParser.extractProfileMetaFromExamsJson(map);
      if (meta.college.isNotEmpty ||
          meta.major.isNotEmpty ||
          meta.className.isNotEmpty ||
          meta.gradeYear.isNotEmpty) {
        _lastExamsProfileMeta = meta;
      }
      final exams = JwxtParser.parseExamsJson(map);
      _log('EXAMS', '考试信息同步完成: 共 ${exams.length} 场');
      return exams;
    }, allowAutoRelogin: allowAutoRelogin);
  }

  Map<String, dynamic> _decodeJsonMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    throw JwxtException('教务系统返回的数据格式异常，可能登录状态已失效');
  }

  String _friendlyDioError(DioException? e) {
    if (e == null) return '请求教务系统失败';
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return '连接教务系统超时，请检查是否已连接校园网或 VPN';
      case DioExceptionType.connectionError:
        return '无法连接教务服务器（可能仅限校园网内访问或服务器维护中）';
      case DioExceptionType.badCertificate:
        return '校园网 HTTPS 证书校验未通过，可在“我的 -> 教务连接设置”中开启兼容证书';
      case DioExceptionType.badResponse:
        return '教务服务器返回状态异常 (HTTP ${e.response?.statusCode ?? "?"})';
      default:
        return '网络异常：${e.message ?? "请检查网络连接"}';
    }
  }
}
