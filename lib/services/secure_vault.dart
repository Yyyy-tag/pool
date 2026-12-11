import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../models/models.dart';

/// Stores student credentials securely via MainActivity's hardware-backed
/// Android Keystore AES-256-GCM MethodChannel (`cn.edu.hbwe.shuichi/vault`,
/// zero third-party Tink/JNI bloat) and lightweight non-sensitive preferences
/// in SharedPreferences.
class SecureVault {
  static const MethodChannel _vaultChannel =
      MethodChannel('cn.edu.hbwe.shuichi/vault');

  static const _keyStudentId = 'hbwe_student_id';
  static const _keyPassword = 'hbwe_password';
  static const _keyAutoLogin = 'hbwe_auto_login';
  static const _keyBaseUrl = 'hbwe_base_url';
  static const _keyAllowBadCert = 'hbwe_allow_bad_cert';
  static const _keyTermStartIso = 'hbwe_term_start_iso';
  static const _keyScheduleConfig = 'hbwe_schedule_config_v1';
  static const _keyUiPrefs = 'hbwe_ui_prefs_v1';
  static const _keyZq2keToken = 'hbwe_zq2ke_token';
  static const _keyZq2keStorage = 'hbwe_zq2ke_storage';
  static const _keyLastAutoReloginDate = 'hbwe_last_auto_relogin_date_v1';

  final MethodChannel _channel;

  const SecureVault({MethodChannel? channel})
      : _channel = channel ?? _vaultChannel;

  Future<void> _secureWrite(String key, String value) async {
    try {
      await _channel.invokeMethod<bool>('write', {'key': key, 'value': value});
    } catch (_) {}
  }

  Future<String?> _secureRead(String key) async {
    try {
      return await _channel.invokeMethod<String>('read', {'key': key});
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, String?>> _secureReadMany(List<String> keys) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>(
        'readMany',
        {'keys': keys},
      );
      if (raw is Map) {
        return {
          for (final entry in raw.entries)
            entry.key.toString(): entry.value?.toString(),
        };
      }
    } catch (_) {}
    return const {};
  }

  Future<void> _secureDelete(String key) async {
    try {
      await _channel.invokeMethod<bool>('delete', {'key': key});
    } catch (_) {}
  }

  Future<void> saveCredentials(SavedCredentials creds) async {
    await Future.wait<void>([
      _secureWrite(_keyStudentId, creds.studentId.trim()),
      _secureWrite(_keyPassword, creds.password),
      setAutoLogin(creds.autoLogin),
    ]);
  }

  Future<SavedCredentials?> loadCredentials() async {
    try {
      // Single batched Keystore IPC + SharedPreferences in parallel for fast cold start.
      final results = await Future.wait<dynamic>([
        _secureReadMany(const [_keyStudentId, _keyPassword]),
        SharedPreferences.getInstance(),
      ]);
      final map = results[0] as Map<String, String?>;
      final prefs = results[1] as SharedPreferences;
      final studentId = map[_keyStudentId];
      final password = map[_keyPassword];
      final autoLogin = prefs.getBool(_keyAutoLogin) ?? true;
      if (studentId == null ||
          studentId.trim().isEmpty ||
          password == null ||
          password.isEmpty) {
        return null;
      }
      return SavedCredentials(
        studentId: studentId.trim(),
        password: password,
        autoLogin: autoLogin,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clearCredentials() async {
    await Future.wait<void>([
      _secureDelete(_keyStudentId),
      _secureDelete(_keyPassword),
    ]);
  }

  Future<void> setAutoLogin(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAutoLogin, enabled);
  }

  Future<bool> getAutoLogin() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAutoLogin) ?? true;
  }

  Future<String> getBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_keyBaseUrl);
    if (saved == null || saved.trim().isEmpty) {
      return JwxtConstants.defaultBaseUrl;
    }
    return _normalizeBaseUrl(saved);
  }

  Future<void> setBaseUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyBaseUrl, _normalizeBaseUrl(url));
  }

  static String _normalizeBaseUrl(String raw) {
    var s = raw.trim();
    if (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      s = 'https://$s';
    }
    // Guard against accidentally persisting a CAS / SSO redirect URL as the JWXT base URL.
    final parsed = Uri.tryParse(s);
    final host = parsed?.host.toLowerCase() ?? '';
    if (host.startsWith('cas.') ||
        host.contains('.cas.') ||
        host.startsWith('authserver.') ||
        host.startsWith('ids.') ||
        (parsed?.path.toLowerCase().contains('/cas/') ?? false)) {
      return JwxtConstants.defaultBaseUrl;
    }
    // If user pasted a deep link like .../jwglxt/xtgl/index_initMenu.html?...
    final idx = s.indexOf('/jwglxt');
    if (idx != -1) {
      return s.substring(0, idx + '/jwglxt'.length);
    }
    return s;
  }

  /// Persists the calendar date (`YYYY-MM-DD`) of the last silent auto-relogin
  /// so automatic re-login executes at most once per day (prevents CAS rate-limiting).
  Future<String?> getLastAutoReloginDate() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_keyLastAutoReloginDate);
  }

  Future<void> setLastAutoReloginDate(String yyyyMmDd) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLastAutoReloginDate, yyyyMmDd);
  }

  Future<void> clearLastAutoReloginDate() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyLastAutoReloginDate);
  }

  Future<bool> getAllowBadCert() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAllowBadCert) ?? false;
  }

  Future<void> setAllowBadCert(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAllowBadCert, value);
  }

  Future<DateTime> getTermStartMonday() async {
    final prefs = await SharedPreferences.getInstance();
    final iso = prefs.getString(_keyTermStartIso);
    if (iso != null) {
      final parsed = DateTime.tryParse(iso);
      if (parsed != null) return parsed;
    }
    // Sensible default: Monday of first week of current semester
    final now = DateTime.now();
    final approxStart = now.month >= 8
        ? DateTime(now.year, 9, 1)
        : (now.month >= 2 ? DateTime(now.year, 3, 1) : DateTime(now.year - 1, 9, 1));
    final diffToMon = (approxStart.weekday - DateTime.monday) % 7;
    return approxStart.subtract(Duration(days: diffToMon));
  }

  Future<void> setTermStartMonday(DateTime date) async {
    final prefs = await SharedPreferences.getInstance();
    // Snap to Monday of the selected week
    final diffToMon = (date.weekday - DateTime.monday) % 7;
    final monday = DateTime(date.year, date.month, date.day)
        .subtract(Duration(days: diffToMon));
    await prefs.setString(_keyTermStartIso, monday.toIso8601String());
  }

  Future<ScheduleConfig> getScheduleConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyScheduleConfig);
    if (raw != null && raw.isNotEmpty) {
      try {
        return ScheduleConfig.fromJsonString(raw);
      } catch (_) {}
    }
    return ScheduleConfig.forSeason(
      ScheduleConfig.defaultSeasonForDate(DateTime.now()),
    );
  }

  Future<void> setScheduleConfig(ScheduleConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyScheduleConfig, config.toJsonString());
  }

  Future<UiPreferences> getUiPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyUiPrefs);
    if (raw != null && raw.isNotEmpty) {
      try {
        return UiPreferences.fromJsonString(raw);
      } catch (_) {}
    }
    return const UiPreferences();
  }

  Future<void> setUiPreferences(UiPreferences uiPrefs) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUiPrefs, uiPrefs.toJsonString());
  }

  Future<void> saveZq2keSession({
    required String token,
    required Map<String, dynamic> localStorage,
  }) async {
    await Future.wait<void>([
      _secureWrite(_keyZq2keToken, token),
      _secureWrite(_keyZq2keStorage, jsonEncode(localStorage)),
    ]);
  }

  Future<String?> loadZq2keToken() async {
    try {
      final t = await _secureRead(_keyZq2keToken);
      return (t != null && t.trim().isNotEmpty) ? t.trim() : null;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> loadZq2keStorage() async {
    try {
      final raw = await _secureRead(_keyZq2keStorage);
      if (raw == null || raw.isEmpty) return const {};
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return const {};
    }
  }

  Future<void> clearZq2keSession() async {
    await Future.wait<void>([
      _secureDelete(_keyZq2keToken),
      _secureDelete(_keyZq2keStorage),
    ]);
  }
}
