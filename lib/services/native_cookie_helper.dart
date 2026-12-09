import 'package:flutter/services.dart';

/// Native Android `android.webkit.CookieManager` bridge so embedded WebViews
/// can read & write complete session cookies — including `HttpOnly` `JSESSIONID`
/// that JavaScript `document.cookie` cannot see — and cleanly clear & flush
/// stale cookies before SSO / CAS handshakes.
class NativeCookieHelper {
  static const MethodChannel _channel =
      MethodChannel('cn.edu.hbwe.shuichi/cookies');

  /// Reads the complete cookie header string for [url] (including `HttpOnly` cookies).
  /// Returns `null` on non-Android platforms or if the channel is unavailable.
  static Future<String?> getCookies(String url) async {
    try {
      final res = await _channel.invokeMethod<String>('getCookies', {
        'url': url,
      });
      return (res != null && res.trim().isNotEmpty) ? res : null;
    } catch (_) {
      return null;
    }
  }

  /// Injects raw `Set-Cookie` headers for [url] (optionally clearing stale WebView
  /// cookies first) and flushes Android's `CookieManager` to disk before returning.
  static Future<bool> setCookies({
    required String url,
    required List<String> cookieHeaders,
    bool clearFirst = false,
  }) async {
    try {
      final res = await _channel.invokeMethod<bool>('setCookies', {
        'url': url,
        'cookies': cookieHeaders,
        'clearFirst': clearFirst,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Removes all WebView cookies and flushes immediately (awaited via native callback).
  static Future<bool> clearAllCookies() async {
    try {
      final res = await _channel.invokeMethod<bool>('clearAllCookies');
      return res == true;
    } catch (_) {
      return false;
    }
  }
}
