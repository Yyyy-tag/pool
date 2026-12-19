import 'dart:convert';

import '../core/constants.dart';
import 'course_item.dart';

/// Active schedule preset mode:
/// - winter: built-in HBWE winter schedule (14:00 / 19:00)
/// - summer: built-in HBWE summer schedule (14:30 / 19:30)
/// - custom: one of the user's persistently saved [SchedulePreset]s
enum ScheduleSeason { winter, summer, custom }

/// Visual style for timetable course cards.
enum TimetableCardStyle { vibrant, pastel }

/// Bottom navigation tab identifiers (used for customizable NavBar & default start tab).
enum AppTabId {
  timetable('timetable', '课表'),
  emptyRoom('emptyRoom', '空教室'),
  academics('academics', '学业'),
  secondClass('secondClass', '二课'),
  profile('profile', '我的');

  final String key;
  final String label;
  const AppTabId(this.key, this.label);

  /// Returns `null` for removed legacy keys (such as `campusCard`) so saved
  /// user preferences migrate cleanly without introducing duplicates.
  static AppTabId? tryFromKey(String key) {
    if (key == 'grades' || key == 'exams') return AppTabId.academics;
    for (final tab in AppTabId.values) {
      if (tab.key == key) return tab;
    }
    return null;
  }

  static AppTabId fromKey(String key) =>
      tryFromKey(key) ?? AppTabId.timetable;
}

class ClassPeriodTime {
  final int index; // 1..11
  final String start; // HH:mm
  final String end; // HH:mm
  final String? customLabel; // e.g. '午5'

  const ClassPeriodTime(
    this.index,
    this.start,
    this.end, {
    this.customLabel,
  });

  int get startMinutes {
    final parts = start.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  int get endMinutes {
    final parts = end.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }

  String get shortLabel => customLabel ?? '$index';

  ClassPeriodTime copyWith({String? start, String? end, String? customLabel}) =>
      ClassPeriodTime(
        index,
        start ?? this.start,
        end ?? this.end,
        customLabel: customLabel ?? this.customLabel,
      );

  Map<String, dynamic> toJson() => {
        'index': index,
        'start': start,
        'end': end,
        if (customLabel != null) 'customLabel': customLabel,
      };

  factory ClassPeriodTime.fromJson(Map<String, dynamic> json) =>
      ClassPeriodTime(
        int.tryParse('${json['index']}') ?? 1,
        (json['start'] ?? '08:00').toString(),
        (json['end'] ?? '08:45').toString(),
        customLabel: json['customLabel']?.toString(),
      );
}

/// A user-saved custom schedule preset that persists even when switching to
/// Winter or Summer schedule!
class SchedulePreset {
  final String id;
  final String name;
  final List<ClassPeriodTime> periods;

  const SchedulePreset({
    required this.id,
    required this.name,
    required this.periods,
  });

  SchedulePreset copyWith({String? name, List<ClassPeriodTime>? periods}) =>
      SchedulePreset(
        id: id,
        name: name ?? this.name,
        periods: periods ?? this.periods,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'periods': periods.map((e) => e.toJson()).toList(),
      };

  factory SchedulePreset.fromJson(Map<String, dynamic> json) {
    final list = (json['periods'] as List? ?? const [])
        .map((e) => ClassPeriodTime.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    return SchedulePreset(
      id: (json['id'] ?? 'custom_1').toString(),
      name: (json['name'] ?? '自定义').toString(),
      periods: list.length >= 11
          ? list.take(11).toList()
          : ScheduleConfig.winterPeriods(),
    );
  }
}

/// Complete HBWE period time generator & persistent preset manager.
class ScheduleConfig {
  final ScheduleSeason season;
  final List<ClassPeriodTime> periods;
  final List<SchedulePreset> customPresets;
  final String? activePresetId;

  const ScheduleConfig({
    required this.season,
    required this.periods,
    this.customPresets = const [],
    this.activePresetId,
  });

  static ScheduleSeason defaultSeasonForDate(DateTime date) {
    return (date.month >= 5 && date.month <= 9)
        ? ScheduleSeason.summer
        : ScheduleSeason.winter;
  }

  static List<ClassPeriodTime> winterPeriods() => const [
        ClassPeriodTime(1, '08:00', '08:45'),
        ClassPeriodTime(2, '08:50', '09:35'),
        ClassPeriodTime(3, '09:50', '10:35'),
        ClassPeriodTime(4, '10:40', '11:25'),
        ClassPeriodTime(5, '11:30', '12:15'),
        ClassPeriodTime(6, '14:00', '14:45'),
        ClassPeriodTime(7, '14:50', '15:35'),
        ClassPeriodTime(8, '15:50', '16:35'),
        ClassPeriodTime(9, '16:40', '17:25'),
        ClassPeriodTime(10, '19:00', '19:45'),
        ClassPeriodTime(11, '19:50', '20:35'),
      ];

  static List<ClassPeriodTime> summerPeriods() => const [
        ClassPeriodTime(1, '08:00', '08:45'),
        ClassPeriodTime(2, '08:50', '09:35'),
        ClassPeriodTime(3, '09:50', '10:35'),
        ClassPeriodTime(4, '10:40', '11:25'),
        ClassPeriodTime(5, '11:30', '12:15'),
        ClassPeriodTime(6, '14:30', '15:15'),
        ClassPeriodTime(7, '15:20', '16:05'),
        ClassPeriodTime(8, '16:20', '17:05'),
        ClassPeriodTime(9, '17:10', '17:55'),
        ClassPeriodTime(10, '19:30', '20:15'),
        ClassPeriodTime(11, '20:20', '21:05'),
      ];

  factory ScheduleConfig.forSeason(
    ScheduleSeason season, {
    List<SchedulePreset> customPresets = const [],
  }) {
    if (season == ScheduleSeason.custom && customPresets.isNotEmpty) {
      final first = customPresets.first;
      return ScheduleConfig(
        season: ScheduleSeason.custom,
        periods: first.periods,
        customPresets: customPresets,
        activePresetId: first.id,
      );
    }
    return ScheduleConfig(
      season: season == ScheduleSeason.summer
          ? ScheduleSeason.summer
          : ScheduleSeason.winter,
      periods: season == ScheduleSeason.summer
          ? summerPeriods()
          : winterPeriods(),
      customPresets: customPresets,
      activePresetId: null,
    );
  }

  /// Switches to winter/summer while preserving ALL saved custom presets!
  ScheduleConfig switchToBuiltIn(ScheduleSeason target) {
    final s = target == ScheduleSeason.summer
        ? ScheduleSeason.summer
        : ScheduleSeason.winter;
    return ScheduleConfig(
      season: s,
      periods: s == ScheduleSeason.summer ? summerPeriods() : winterPeriods(),
      customPresets: customPresets,
      activePresetId: null,
    );
  }

  /// Activates a saved custom preset by [presetId].
  ScheduleConfig activateCustomPreset(String presetId) {
    final match = customPresets.where((p) => p.id == presetId).firstOrNull;
    if (match == null) return this;
    return ScheduleConfig(
      season: ScheduleSeason.custom,
      periods: List<ClassPeriodTime>.from(match.periods),
      customPresets: customPresets,
      activePresetId: match.id,
    );
  }

  /// Saves (updates or creates) a named custom preset and activates it.
  ScheduleConfig upsertCustomPreset({
    String? id,
    required String name,
    required List<ClassPeriodTime> periods,
  }) {
    final presetId =
        id ?? 'custom_${DateTime.now().millisecondsSinceEpoch}';
    final cleanName = name.trim().isEmpty ? '自定义作息' : name.trim();
    final updated = List<SchedulePreset>.from(customPresets);
    final idx = updated.indexWhere((p) => p.id == presetId);
    final nextPreset = SchedulePreset(
      id: presetId,
      name: cleanName,
      periods: List<ClassPeriodTime>.from(periods),
    );
    if (idx >= 0) {
      updated[idx] = nextPreset;
    } else {
      updated.add(nextPreset);
    }
    return ScheduleConfig(
      season: ScheduleSeason.custom,
      periods: nextPreset.periods,
      customPresets: updated,
      activePresetId: presetId,
    );
  }

  ScheduleConfig deleteCustomPreset(String presetId) {
    final remaining = customPresets.where((p) => p.id != presetId).toList();
    if (activePresetId == presetId) {
      if (remaining.isNotEmpty) {
        return ScheduleConfig(
          season: ScheduleSeason.custom,
          periods: remaining.first.periods,
          customPresets: remaining,
          activePresetId: remaining.first.id,
        );
      }
      return ScheduleConfig.forSeason(
        defaultSeasonForDate(DateTime.now()),
        customPresets: remaining,
      );
    }
    return ScheduleConfig(
      season: season,
      periods: periods,
      customPresets: remaining,
      activePresetId: activePresetId,
    );
  }

  SchedulePreset? get activeCustomPreset {
    if (season != ScheduleSeason.custom || activePresetId == null) return null;
    return customPresets.where((p) => p.id == activePresetId).firstOrNull;
  }

  static List<ClassPeriodTime> buildFromStarts({
    required int morningStartMin,
    required int noonStartMin,
    required int afternoonStartMin,
    required int eveningStartMin,
    int classMinutes = 45,
    int shortBreak = 5,
    int bigBreak = 15,
  }) {
    String fmt(int m) {
      final h = (m ~/ 60) % 24;
      final min = m % 60;
      return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
    }

    ClassPeriodTime mk(int idx, int start, {String? label}) =>
        ClassPeriodTime(idx, fmt(start), fmt(start + classMinutes),
            customLabel: label);

    final p1 = morningStartMin;
    final p2 = p1 + classMinutes + shortBreak;
    final p3 = p2 + classMinutes + bigBreak;
    final p4 = p3 + classMinutes + shortBreak;

    final p5 = noonStartMin;

    final p6 = afternoonStartMin;
    final p7 = p6 + classMinutes + shortBreak;
    final p8 = p7 + classMinutes + bigBreak;
    final p9 = p8 + classMinutes + shortBreak;

    final p10 = eveningStartMin;
    final p11 = p10 + classMinutes + shortBreak;

    return [
      mk(1, p1),
      mk(2, p2),
      mk(3, p3),
      mk(4, p4),
      mk(5, p5),
      mk(6, p6),
      mk(7, p7),
      mk(8, p8),
      mk(9, p9),
      mk(10, p10),
      mk(11, p11),
    ];
  }

  String get seasonLabel => switch (season) {
        ScheduleSeason.winter => '冬季作息',
        ScheduleSeason.summer => '夏季作息',
        ScheduleSeason.custom => activeCustomPreset?.name ?? '自定义',
      };

  String get shortTag => switch (season) {
        ScheduleSeason.winter => '冬令',
        ScheduleSeason.summer => '夏令',
        ScheduleSeason.custom => activeCustomPreset?.name ?? '自定',
      };

  ClassPeriodTime periodAt(int index) {
    final i = (index - 1).clamp(0, periods.length - 1);
    return periods[i];
  }

  List<int> currentPeriodBlock(DateTime now) {
    final minutes = now.hour * 60 + now.minute;
    const blocks = [
      [1, 2],
      [3, 4],
      [5],
      [6, 7],
      [8, 9],
      [10, 11],
    ];
    for (final block in blocks) {
      final endSlot = periodAt(block.last);
      if (minutes <= endSlot.endMinutes) {
        return block;
      }
    }
    return [10, 11];
  }

  List<int> nextPeriodBlock(DateTime now) {
    const blocks = [
      [1, 2],
      [3, 4],
      [6, 7],
      [8, 9],
      [10, 11],
    ];
    final minutes = now.hour * 60 + now.minute;
    for (int i = 0; i < blocks.length; i++) {
      final endSlot = periodAt(blocks[i].last);
      if (minutes <= endSlot.endMinutes) {
        return blocks[(i + 1).clamp(0, blocks.length - 1)];
      }
    }
    return [10, 11];
  }

  /// Finds the student's class that is currently in session OR ended within
  /// [graceMinutesAfterEnd] minutes (default 10 min) and has a non-empty room.
  /// Prefers an actively ongoing class over a recently ended one if both exist.
  CourseItem? findActiveOrRecentCourse(
    TimetableData? timetable, {
    required int currentWeek,
    DateTime? now,
    int graceMinutesAfterEnd = 10,
  }) {
    if (timetable == null || timetable.courses.isEmpty) return null;
    final ts = now ?? DateTime.now();
    final todayCourses = timetable
        .coursesForDay(currentWeek, ts.weekday)
        .where((c) => c.room.trim().isNotEmpty)
        .toList();
    if (todayCourses.isEmpty) return null;

    final nowSec = ts.hour * 3600 + ts.minute * 60 + ts.second;
    final graceSec = graceMinutesAfterEnd * 60;

    CourseItem? recentlyEnded;
    for (final c in todayCourses) {
      final startSec = periodAt(c.startPeriod).startMinutes * 60;
      final endSec = periodAt(c.endPeriod).endMinutes * 60;
      if (nowSec >= startSec && nowSec <= endSec) {
        return c;
      }
      if (nowSec > endSec && nowSec <= endSec + graceSec) {
        recentlyEnded = c;
      }
    }
    return recentlyEnded;
  }

  double? currentTimePosition(DateTime now) {
    final m = now.hour * 60 + now.minute;
    if (m < periods.first.startMinutes - 15 ||
        m > periods.last.endMinutes + 15) {
      return null;
    }
    for (int i = 0; i < periods.length; i++) {
      final p = periods[i];
      if (m <= p.startMinutes) {
        if (i == 0) return 0.0;
        final prevEnd = periods[i - 1].endMinutes;
        final gap = (p.startMinutes - prevEnd).clamp(1, 600);
        return i - 1 + 0.85 + 0.15 * ((m - prevEnd) / gap).clamp(0.0, 1.0);
      }
      if (m <= p.endMinutes) {
        final dur = (p.endMinutes - p.startMinutes).clamp(1, 180);
        return i + ((m - p.startMinutes) / dur).clamp(0.0, 1.0);
      }
    }
    return periods.length.toDouble();
  }

  String toJsonString() => jsonEncode({
        'season': season.name,
        'periods': periods.map((e) => e.toJson()).toList(),
        'customPresets': customPresets.map((e) => e.toJson()).toList(),
        'activePresetId': activePresetId,
      });

  factory ScheduleConfig.fromJsonString(String raw) {
    final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final season = ScheduleSeason.values.firstWhere(
      (e) => e.name == map['season'],
      orElse: () => defaultSeasonForDate(DateTime.now()),
    );
    final list = (map['periods'] as List? ?? const [])
        .map((e) => ClassPeriodTime.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final presets = (map['customPresets'] as List? ?? const [])
        .map((e) => SchedulePreset.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    var activeId = map['activePresetId']?.toString();

    // Migrate legacy v1.1/v1.2 custom schedules into a saved preset automatically!
    if (season == ScheduleSeason.custom && presets.isEmpty && list.length >= 11) {
      final migrated = SchedulePreset(
        id: 'custom_migrated',
        name: '自定义作息',
        periods: list.take(11).toList(),
      );
      presets.add(migrated);
      activeId = migrated.id;
    }

    // Always resolve canonical built-in bell times for winter/summer so
    // schedule corrections apply automatically on upgrade; preserve custom edits.
    final resolvedPeriods = season == ScheduleSeason.winter
        ? winterPeriods()
        : (season == ScheduleSeason.summer
            ? summerPeriods()
            : (list.length >= 11 ? list.take(11).toList() : winterPeriods()));

    return ScheduleConfig(
      season: season,
      periods: resolvedPeriods,
      customPresets: presets,
      activePresetId: activeId,
    );
  }
}

/// User UI preferences: default launch tab, custom NavBar order/visibility
/// (with `profile` permanently anchored on the far right!), and timetable look.
class UiPreferences {
  final AppTabId defaultTab;
  final List<AppTabId> navTabs; // ordered visible tabs; profile ALWAYS last (far right)
  final List<AppTabId> allCustomizableOrder; // preserves user drag order even when a tab is hidden
  final bool showWeekends;
  final bool showPeriodTimes;
  final bool showNonCurrentWeek;
  final bool timetableAgendaMode;
  final TimetableCardStyle cardStyle;
  final String avatarId;

  static const List<AppTabId> defaultCustomizableOrder = [
    AppTabId.timetable,
    AppTabId.emptyRoom,
    AppTabId.academics,
    AppTabId.secondClass,
  ];

  const UiPreferences({
    this.defaultTab = AppTabId.timetable,
    this.navTabs = const [
      AppTabId.timetable,
      AppTabId.emptyRoom,
      AppTabId.academics,
      AppTabId.secondClass,
      AppTabId.profile,
    ],
    this.allCustomizableOrder = defaultCustomizableOrder,
    this.showWeekends = true,
    this.showPeriodTimes = true,
    this.showNonCurrentWeek = false,
    this.timetableAgendaMode = false,
    this.cardStyle = TimetableCardStyle.pastel,
    this.avatarId = ShuichiAvatars.defaultId,
  });

  UiPreferences copyWith({
    AppTabId? defaultTab,
    List<AppTabId>? navTabs,
    List<AppTabId>? allCustomizableOrder,
    bool? showWeekends,
    bool? showPeriodTimes,
    bool? showNonCurrentWeek,
    bool? timetableAgendaMode,
    TimetableCardStyle? cardStyle,
    String? avatarId,
  }) {
    final resolvedOrder =
        _sanitizeCustomizableOrder(allCustomizableOrder ?? this.allCustomizableOrder);
    final resolvedTabs = _sanitizeTabs(navTabs ?? this.navTabs);
    final resolvedDefault = resolvedTabs.contains(defaultTab ?? this.defaultTab)
        ? (defaultTab ?? this.defaultTab)
        : resolvedTabs.first;
    return UiPreferences(
      defaultTab: resolvedDefault,
      navTabs: resolvedTabs,
      allCustomizableOrder: resolvedOrder,
      showWeekends: showWeekends ?? this.showWeekends,
      showPeriodTimes: showPeriodTimes ?? this.showPeriodTimes,
      showNonCurrentWeek: showNonCurrentWeek ?? this.showNonCurrentWeek,
      timetableAgendaMode: timetableAgendaMode ?? this.timetableAgendaMode,
      cardStyle: cardStyle ?? this.cardStyle,
      avatarId: ShuichiAvatars.normalizeId(avatarId ?? this.avatarId),
    );
  }

  /// Ensures `profile` is ALWAYS pinned at the far right, with >= 2 total tabs.
  static List<AppTabId> _sanitizeTabs(List<AppTabId> raw) {
    final seen = <AppTabId>{};
    final out = <AppTabId>[];
    for (final t in raw) {
      if (t == AppTabId.profile) continue;
      if (seen.add(t)) out.add(t);
    }
    if (out.isEmpty) {
      out.add(AppTabId.timetable);
    }
    out.add(AppTabId.profile);
    return out;
  }

  static List<AppTabId> _sanitizeCustomizableOrder(List<AppTabId> raw) {
    final seen = <AppTabId>{};
    final out = <AppTabId>[];
    for (final t in raw) {
      if (t == AppTabId.profile) continue;
      if (seen.add(t)) out.add(t);
    }
    for (final t in defaultCustomizableOrder) {
      if (seen.add(t)) out.add(t);
    }
    return out;
  }

  String toJsonString() => jsonEncode({
        'defaultTab': defaultTab.key,
        'navTabs': navTabs.map((e) => e.key).toList(),
        'allCustomizableOrder':
            allCustomizableOrder.map((e) => e.key).toList(),
        'showWeekends': showWeekends,
        'showPeriodTimes': showPeriodTimes,
        'showNonCurrentWeek': showNonCurrentWeek,
        'timetableAgendaMode': timetableAgendaMode,
        'cardStyle': cardStyle.name,
        'cardStyleSchema': 2,
        'avatarId': avatarId,
      });

  factory UiPreferences.fromJsonString(String raw) {
    final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    final tabs = (map['navTabs'] as List? ?? const [])
        .map((e) => AppTabId.tryFromKey('$e'))
        .whereType<AppTabId>()
        .toList();
    final order = (map['allCustomizableOrder'] as List? ?? const [])
        .map((e) => AppTabId.tryFromKey('$e'))
        .whereType<AppTabId>()
        .toList();
    final sanitizedTabs =
        tabs.isEmpty ? const UiPreferences().navTabs : _sanitizeTabs(tabs);
    final sanitizedOrder = order.isEmpty
        ? _sanitizeCustomizableOrder(sanitizedTabs)
        : _sanitizeCustomizableOrder(order);
    final def =
        AppTabId.tryFromKey((map['defaultTab'] ?? 'timetable').toString());
    final schema = (map['cardStyleSchema'] as num?)?.toInt() ?? 1;
    final style = schema >= 2
        ? TimetableCardStyle.values.firstWhere(
            (e) => e.name == map['cardStyle'],
            orElse: () => TimetableCardStyle.pastel,
          )
        : TimetableCardStyle.pastel;
    return UiPreferences(
      defaultTab:
          (def != null && sanitizedTabs.contains(def)) ? def : sanitizedTabs.first,
      navTabs: sanitizedTabs,
      allCustomizableOrder: sanitizedOrder,
      showWeekends: map['showWeekends'] as bool? ?? true,
      showPeriodTimes: map['showPeriodTimes'] as bool? ?? true,
      showNonCurrentWeek: map['showNonCurrentWeek'] as bool? ?? false,
      timetableAgendaMode: map['timetableAgendaMode'] as bool? ?? false,
      cardStyle: style,
      avatarId: ShuichiAvatars.normalizeId(map['avatarId']?.toString()),
    );
  }
}
