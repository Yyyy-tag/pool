import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';

class CachedEmptyRooms {
  final List<EmptyRoomItem> rooms;
  final DateTime cachedAt;

  const CachedEmptyRooms({required this.rooms, required this.cachedAt});
}

/// Lightweight offline cache:
/// - Core small offline records (profile, timetable, grades, exams, CET, calendars,
///   second class, room filters) live in SharedPreferences for instant cold-start reads.
/// - Bulky ephemeral caches (empty-room snapshots, venue schedules, full classroom
///   catalog) live as LRU-capped JSON files inside `getTemporaryDirectory()/shuichi_cache/`
///   so `FlutterSharedPreferences.xml` stays tiny (<20 KB) and Android's system/in-app
///   "清理缓存" frees them cleanly without ever logging the user out.
class LocalCacheService {
  static const _keyProfile = 'cache_profile_v1';
  static const _keyEndpoints = 'cache_endpoints_v1';
  static const _keyTimetablePrefix = 'cache_timetable_v1_';
  static const _keyGradesPrefix = 'cache_grades_v1_';
  static const _keyExamsPrefix = 'cache_exams_v1_';
  static const _keyRoomFilters = 'cache_room_filters_v1';
  static const _keyAllRoomsCatalogLegacy = 'cache_all_rooms_catalog_v1';
  static const _keyEmptyRoomsPrefixLegacy = 'cache_empty_rooms_v2_';
  static const _keyRoomSchedulePrefixLegacy = 'cache_room_schedule_v1_';
  static const _keySecondClass = 'cache_second_class_v1';
  static const _keyCetData = 'cache_cet_data_v1';
  static const _keySchoolCalendars = 'cache_school_calendars_v2';
  static const _keyLastSyncPrefix = 'cache_last_sync_v1_';

  static const _maxRoomSnapshots = 24;
  static const _maxRoomSchedules = 16;
  static const _preservedTempFiles = {'oiia_loop.ogg', 'oiia_wu.wav'};

  /// Fast in-memory L1 caches so switching periods/buildings/rooms is 0ms.
  final Map<String, CachedEmptyRooms> _roomsMemCache = {};
  final Map<String, RoomScheduleData> _roomScheduleMemCache = {};
  List<EmptyRoomItem>? _catalogMemCache;

  Future<Directory?> _tryTempSubdir(String sub) async {
    try {
      final root = await getTemporaryDirectory();
      final dir = Directory('${root.path}/shuichi_cache/$sub');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    } catch (_) {
      return null;
    }
  }

  static String _safeKeyFile(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return cleaned.length > 90 ? cleaned.substring(0, 90) : cleaned;
  }

  Future<void> _pruneOldestFiles(Directory dir, int maxCount) async {
    try {
      final entries = <({File file, DateTime modified})>[];
      await for (final entity in dir.list()) {
        if (entity is File) {
          final stat = await entity.stat();
          entries.add((file: entity, modified: stat.modified));
        }
      }
      if (entries.length <= maxCount) return;
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      final toRemove = entries.length - maxCount;
      for (int i = 0; i < toRemove; i++) {
        try {
          await entries[i].file.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> saveProfile(StudentProfile profile) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyProfile, jsonEncode(profile.toJson()));
  }

  Future<StudentProfile?> loadProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyProfile);
    if (raw == null) return null;
    try {
      return StudentProfile.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveEndpoints(DiscoveredEndpoints endpoints) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyEndpoints, jsonEncode(endpoints.toJson()));
  }

  Future<DiscoveredEndpoints> loadEndpoints() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyEndpoints);
    if (raw == null) return const DiscoveredEndpoints();
    try {
      return DiscoveredEndpoints.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return const DiscoveredEndpoints();
    }
  }

  Future<void> saveTimetable(TimetableData data) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_keyTimetablePrefix${data.xnm}_${data.xqm}';
    await prefs.setString(key, jsonEncode(data.toJson()));
    await prefs.setString(
      '${_keyLastSyncPrefix}timetable',
      DateTime.now().toIso8601String(),
    );
  }

  Future<TimetableData?> loadTimetable(String xnm, String xqm) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_keyTimetablePrefix${xnm}_$xqm');
    if (raw == null) return null;
    try {
      return TimetableData.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveGrades(String xnm, String xqm, List<GradeItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_keyGradesPrefix${xnm}_$xqm';
    await prefs.setString(
      key,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      '${_keyLastSyncPrefix}grades',
      DateTime.now().toIso8601String(),
    );
  }

  Future<List<GradeItem>?> loadGrades(String xnm, String xqm) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_keyGradesPrefix${xnm}_$xqm');
    if (raw == null) return null;
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => GradeItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> saveExams(String xnm, String xqm, List<ExamItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_keyExamsPrefix${xnm}_$xqm';
    await prefs.setString(
      key,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      '${_keyLastSyncPrefix}exams',
      DateTime.now().toIso8601String(),
    );
  }

  Future<List<ExamItem>?> loadExams(String xnm, String xqm) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_keyExamsPrefix${xnm}_$xqm');
    if (raw == null) return null;
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) => ExamItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> saveRoomFilters(RoomFilterOptions options) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyRoomFilters, jsonEncode(options.toJson()));
  }

  Future<RoomFilterOptions?> loadRoomFilters() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyRoomFilters);
    if (raw == null) return null;
    try {
      return RoomFilterOptions.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  /// Saves/merges the campus-wide classroom catalog into temp file cache (out of SharedPreferences).
  Future<List<EmptyRoomItem>> mergeAllRoomsCatalog(
    List<EmptyRoomItem> incoming,
  ) async {
    final existing = await loadAllRoomsCatalog();
    final map = <String, EmptyRoomItem>{};
    for (final r in existing) {
      if (r.isExcludedClassroom) continue;
      map['${r.roomId}|${r.roomCode}|${r.roomName}'] = r;
    }
    for (final r in incoming) {
      if (r.isExcludedClassroom) continue;
      map['${r.roomId}|${r.roomCode}|${r.roomName}'] = r;
    }
    final merged = map.values.toList();
    _catalogMemCache = merged;
    final dir = await _tryTempSubdir('catalog');
    if (dir != null) {
      try {
        final f = File('${dir.path}/all_rooms.json');
        await f.writeAsString(
          jsonEncode({
            'updatedAt': DateTime.now().toIso8601String(),
            'rooms': merged.map((e) => e.toJson()).toList(),
          }),
          flush: true,
        );
      } catch (_) {}
    }
    return merged;
  }

  Future<List<EmptyRoomItem>> loadAllRoomsCatalog() async {
    if (_catalogMemCache != null) return _catalogMemCache!;
    final dir = await _tryTempSubdir('catalog');
    if (dir != null) {
      try {
        final f = File('${dir.path}/all_rooms.json');
        if (await f.exists()) {
          final map = Map<String, dynamic>.from(
            jsonDecode(await f.readAsString()) as Map,
          );
          final rooms = (map['rooms'] as List? ?? const [])
              .map((e) =>
                  EmptyRoomItem.fromJson(Map<String, dynamic>.from(e as Map)))
              .where((r) => !r.isExcludedClassroom)
              .toList();
          _catalogMemCache = rooms;
          return rooms;
        }
      } catch (_) {}
    }
    // One-time read fallback from legacy SharedPreferences key if present
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyAllRoomsCatalogLegacy);
    if (raw == null) return const [];
    try {
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final rooms = (map['rooms'] as List? ?? const [])
          .map((e) => EmptyRoomItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((r) => !r.isExcludedClassroom)
          .toList();
      _catalogMemCache = rooms;
      return rooms;
    } catch (_) {
      return const [];
    }
  }

  /// Synchronous L1 memory-cache peek so switching back to a previously viewed
  /// date or period renders on the EXACT same frame with zero spinner flash.
  CachedEmptyRooms? peekEmptyRoomsCache(
    String queryKey, {
    Duration maxAge = const Duration(hours: 12),
  }) {
    final mem = _roomsMemCache[queryKey];
    if (mem == null) return null;
    if (DateTime.now().difference(mem.cachedAt) > maxAge) {
      _roomsMemCache.remove(queryKey);
      return null;
    }
    return mem;
  }

  /// Gently warms recently saved disk empty-room snapshots into L1 RAM so even
  /// after an app restart, switching across cached dates/periods has 0ms flash.
  Future<void> prewarmEmptyRoomsMemCache({
    Duration maxAge = const Duration(hours: 12),
    int maxEntries = 10,
  }) async {
    final dir = await _tryTempSubdir('rooms');
    if (dir == null) return;
    try {
      final files = <({File file, DateTime modified})>[];
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File || !entity.path.endsWith('.json')) continue;
        try {
          final stat = await entity.stat();
          files.add((file: entity, modified: stat.modified));
        } catch (_) {}
      }
      files.sort((a, b) => b.modified.compareTo(a.modified));
      int loaded = 0;
      for (final item in files) {
        if (loaded >= maxEntries) break;
        final name = item.file.uri.pathSegments.last;
        final key = name.endsWith('.json')
            ? name.substring(0, name.length - 5)
            : name;
        if (_roomsMemCache.containsKey(key)) continue;
        try {
          final map = Map<String, dynamic>.from(
            jsonDecode(await item.file.readAsString()) as Map,
          );
          final cachedAt = DateTime.tryParse('${map['cachedAt']}') ??
              DateTime.fromMillisecondsSinceEpoch(0);
          if (DateTime.now().difference(cachedAt) > maxAge) continue;
          final savedKey = (map['queryKey'] ?? '').toString().trim();
          final effectiveKey = savedKey.isNotEmpty ? savedKey : key;
          final rooms = (map['rooms'] as List? ?? const [])
              .map((e) =>
                  EmptyRoomItem.fromJson(Map<String, dynamic>.from(e as Map)))
              .where((r) => !r.isExcludedClassroom)
              .toList();
          _roomsMemCache[effectiveKey] =
              CachedEmptyRooms(rooms: rooms, cachedAt: cachedAt);
          loaded++;
          // Yield a frame between files so prewarm never causes UI jank.
          await Future<void>.delayed(Duration.zero);
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Caches empty-room query snapshots in LRU-bounded temp files (max 24 recent slots).
  Future<void> saveEmptyRoomsCache(
    String queryKey,
    List<EmptyRoomItem> rooms,
  ) async {
    final filtered = rooms.where((r) => !r.isExcludedClassroom).toList();
    final entry = CachedEmptyRooms(rooms: filtered, cachedAt: DateTime.now());
    _roomsMemCache.remove(queryKey);
    _roomsMemCache[queryKey] = entry;
    while (_roomsMemCache.length > _maxRoomSnapshots) {
      _roomsMemCache.remove(_roomsMemCache.keys.first);
    }
    final dir = await _tryTempSubdir('rooms');
    if (dir != null) {
      try {
        final f = File('${dir.path}/${_safeKeyFile(queryKey)}.json');
        await f.writeAsString(
          jsonEncode({
            'queryKey': queryKey,
            'cachedAt': entry.cachedAt.toIso8601String(),
            'rooms': filtered.map((e) => e.toJson()).toList(),
          }),
          flush: true,
        );
        await _pruneOldestFiles(dir, _maxRoomSnapshots);
      } catch (_) {}
    }
  }

  Future<CachedEmptyRooms?> loadEmptyRoomsCache(
    String queryKey, {
    Duration maxAge = const Duration(hours: 12),
  }) async {
    final mem = _roomsMemCache[queryKey];
    if (mem != null && DateTime.now().difference(mem.cachedAt) <= maxAge) {
      return mem;
    }
    final dir = await _tryTempSubdir('rooms');
    if (dir == null) return null;
    try {
      final f = File('${dir.path}/${_safeKeyFile(queryKey)}.json');
      if (!await f.exists()) return null;
      final map = Map<String, dynamic>.from(
        jsonDecode(await f.readAsString()) as Map,
      );
      final cachedAt = DateTime.tryParse('${map['cachedAt']}') ??
          DateTime.fromMillisecondsSinceEpoch(0);
      if (DateTime.now().difference(cachedAt) > maxAge) {
        try {
          await f.delete();
        } catch (_) {}
        return null;
      }
      final rooms = (map['rooms'] as List? ?? const [])
          .map((e) => EmptyRoomItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .where((r) => !r.isExcludedClassroom)
          .toList();
      final res = CachedEmptyRooms(rooms: rooms, cachedAt: cachedAt);
      _roomsMemCache[queryKey] = res;
      return res;
    } catch (_) {
      return null;
    }
  }

  /// Caches classroom venue timetable (场地课表) in LRU-bounded temp files (max 12).
  Future<void> saveRoomSchedule(String cacheKey, RoomScheduleData data) async {
    _roomScheduleMemCache[cacheKey] = data;
    if (_roomScheduleMemCache.length > _maxRoomSchedules) {
      _roomScheduleMemCache.remove(_roomScheduleMemCache.keys.first);
    }
    final dir = await _tryTempSubdir('schedules');
    if (dir != null) {
      try {
        final f = File('${dir.path}/${_safeKeyFile(cacheKey)}.json');
        await f.writeAsString(jsonEncode(data.toJson()), flush: true);
        await _pruneOldestFiles(dir, _maxRoomSchedules);
      } catch (_) {}
    }
  }

  /// Synchronous L1 memory cache peek so opening a cached room detail sheet
  /// renders immediately on Frame 1 with zero loading spinner or jank.
  RoomScheduleData? peekRoomSchedule(
    String cacheKey, {
    Duration maxAge = const Duration(days: 3),
  }) {
    final mem = _roomScheduleMemCache[cacheKey];
    if (mem != null && DateTime.now().difference(mem.syncedAt) <= maxAge) {
      return mem;
    }
    return null;
  }

  Future<RoomScheduleData?> loadRoomSchedule(
    String cacheKey, {
    Duration maxAge = const Duration(days: 3),
  }) async {
    final mem = _roomScheduleMemCache[cacheKey];
    if (mem != null && DateTime.now().difference(mem.syncedAt) <= maxAge) {
      return mem;
    }
    final dir = await _tryTempSubdir('schedules');
    if (dir == null) return null;
    try {
      final f = File('${dir.path}/${_safeKeyFile(cacheKey)}.json');
      if (!await f.exists()) return null;
      final data = RoomScheduleData.fromJson(
        Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map),
      );
      if (DateTime.now().difference(data.syncedAt) > maxAge) {
        try {
          await f.delete();
        } catch (_) {}
        return null;
      }
      _roomScheduleMemCache[cacheKey] = data;
      return data;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSecondClass(SecondClassData data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keySecondClass, jsonEncode(data.toJson()));
  }

  Future<SecondClassData?> loadSecondClass() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keySecondClass);
    if (raw == null) return null;
    try {
      return SecondClassData.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCetData(CetData data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyCetData, jsonEncode(data.toJson()));
  }

  Future<CetData?> loadCetData() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyCetData);
    if (raw == null) return null;
    try {
      return CetData.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> saveSchoolCalendars(List<SchoolCalendarItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keySchoolCalendars,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  Future<List<SchoolCalendarItem>> loadSchoolCalendars() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keySchoolCalendars);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .map((e) =>
              SchoolCalendarItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<DateTime?> loadLastSync(String module) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_keyLastSyncPrefix$module');
    if (raw == null) return null;
    return DateTime.tryParse(raw);
  }

  /// Removes bloated legacy room/schedule snapshots from SharedPreferences so
  /// Android cold-start XML loading stays tiny and fast.
  Future<void> pruneLegacySharedPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyKeys = prefs
          .getKeys()
          .where((k) =>
              k.startsWith(_keyEmptyRoomsPrefixLegacy) ||
              k.startsWith(_keyRoomSchedulePrefixLegacy) ||
              k == _keyAllRoomsCatalogLegacy)
          .toList();
      for (final k in legacyKeys) {
        await prefs.remove(k);
      }
    } catch (_) {}
  }

  /// Deletes unreferenced orphan files inside `<appSupport>/<subdirName>`
  /// (e.g. replaced `school_calendars/` or `cet_reports/` files).
  Future<void> pruneOrphanFiles({
    required String subdirName,
    required Set<String> activePaths,
  }) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final target = Directory('${dir.path}/$subdirName');
      if (!await target.exists()) return;
      final normalizedActive =
          activePaths.where((p) => p.isNotEmpty).map((p) => File(p).path).toSet();
      await for (final entity in target.list()) {
        if (entity is File && !normalizedActive.contains(entity.path)) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<int> _dirBytes(
    Directory dir, {
    Set<String> excludeNames = const {},
    Set<String> excludePaths = const {},
  }) async {
    int total = 0;
    try {
      if (!await dir.exists()) return 0;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          final name = entity.uri.pathSegments.isNotEmpty
              ? entity.uri.pathSegments.last
              : '';
          if (excludeNames.contains(name)) continue;
          if (excludePaths.contains(entity.path)) continue;
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  /// Estimates total clearable cache bytes (temp room/schedule caches, WebView cache,
  /// and orphaned image/PDF files), excluding active user data.
  Future<int> computeClearableCacheBytes({
    Set<String> activeCalendarPaths = const {},
    Set<String> activeCetPaths = const {},
  }) async {
    int total = 0;
    try {
      final tempDir = await getTemporaryDirectory();
      total += await _dirBytes(tempDir, excludeNames: _preservedTempFiles);
    } catch (_) {}
    try {
      final appDir = await getApplicationSupportDirectory();
      final calKeep = activeCalendarPaths
          .where((p) => p.isNotEmpty)
          .map((p) => File(p).path)
          .toSet();
      final cetKeep = activeCetPaths
          .where((p) => p.isNotEmpty)
          .map((p) => File(p).path)
          .toSet();
      total += await _dirBytes(
        Directory('${appDir.path}/school_calendars'),
        excludePaths: calKeep,
      );
      total += await _dirBytes(
        Directory('${appDir.path}/cet_reports'),
        excludePaths: cetKeep,
      );
    } catch (_) {}
    return total;
  }

  /// Safely clears temporary caches (room snapshots, venue schedules, WebView HTTP
  /// cache, and orphaned files) WITHOUT erasing login session, timetable, grades,
  /// CET reports, or cached school calendars.
  Future<void> clearTemporaryCache({
    Set<String> activeCalendarPaths = const {},
    Set<String> activeCetPaths = const {},
  }) async {
    _roomsMemCache.clear();
    _roomScheduleMemCache.clear();
    _catalogMemCache = null;
    await pruneLegacySharedPreferences();

    try {
      final tempDir = await getTemporaryDirectory();
      if (await tempDir.exists()) {
        await for (final entity in tempDir.list(followLinks: false)) {
          final name = entity.uri.pathSegments.isNotEmpty
              ? entity.uri.pathSegments.last
              : '';
          if (_preservedTempFiles.contains(name)) continue;
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    } catch (_) {}

    await pruneOrphanFiles(
      subdirName: 'school_calendars',
      activePaths: activeCalendarPaths,
    );
    await pruneOrphanFiles(
      subdirName: 'cet_reports',
      activePaths: activeCetPaths,
    );
  }

  Future<void> clearAllCache() async {
    _roomsMemCache.clear();
    _roomScheduleMemCache.clear();
    _catalogMemCache = null;
    final prefs = await SharedPreferences.getInstance();
    final keys = prefs.getKeys().where((k) => k.startsWith('cache_')).toList();
    for (final key in keys) {
      await prefs.remove(key);
    }
    try {
      final tempDir = await getTemporaryDirectory();
      final cacheSub = Directory('${tempDir.path}/shuichi_cache');
      if (await cacheSub.exists()) {
        await cacheSub.delete(recursive: true);
      }
    } catch (_) {}
  }
}
