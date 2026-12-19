class SelectOption {
  final String value;
  final String label;

  const SelectOption({required this.value, required this.label});

  Map<String, dynamic> toJson() => {'value': value, 'label': label};

  factory SelectOption.fromJson(Map<String, dynamic> json) => SelectOption(
        value: (json['value'] ?? '').toString(),
        label: (json['label'] ?? '').toString(),
      );
}

class RoomFilterOptions {
  final List<SelectOption> campuses;
  final List<SelectOption> buildings;
  final List<SelectOption> roomTypes;

  const RoomFilterOptions({
    this.campuses = const [],
    this.buildings = const [],
    this.roomTypes = const [],
  });

  bool get isEmpty => campuses.isEmpty && buildings.isEmpty && roomTypes.isEmpty;

  Map<String, dynamic> toJson() => {
        'campuses': campuses.map((e) => e.toJson()).toList(),
        'buildings': buildings.map((e) => e.toJson()).toList(),
        'roomTypes': roomTypes.map((e) => e.toJson()).toList(),
      };

  factory RoomFilterOptions.fromJson(Map<String, dynamic> json) =>
      RoomFilterOptions(
        campuses: (json['campuses'] as List? ?? const [])
            .map((e) => SelectOption.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        buildings: (json['buildings'] as List? ?? const [])
            .map((e) => SelectOption.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        roomTypes: (json['roomTypes'] as List? ?? const [])
            .map((e) => SelectOption.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

class EmptyRoomItem {
  final String roomId; // Zhengfang internal cd_id (used for 场地课表)
  final String roomCode; // cdbh
  final String roomName; // cdmc
  final String building; // jxlmc / lh
  final String campus; // xqmc
  final String roomType; // cdlbmc
  final int seats; // zws
  final int examSeats; // kszws1
  final String floor; // lc
  final String department; // glbm / sybm

  const EmptyRoomItem({
    this.roomId = '',
    required this.roomCode,
    required this.roomName,
    required this.building,
    this.campus = '',
    this.roomType = '',
    this.seats = 0,
    this.examSeats = 0,
    this.floor = '',
    this.department = '',
  });

  static final RegExp _excludedCampusRe = RegExp(
    r'(高新|沧州师院|师范学院|师院)',
  );
  static final RegExp _excludedRoomOrBuildingRe = RegExp(
    r'(第?[7七]号?教学楼|[7七]号楼|[7七]教|沧州师院|师范学院|师院|网络学习|网络教室|网络教学|线上|在线学习|虚拟教室|校内普通教室|校内机房|校内教室|校内实验室|校外)',
  );
  static final RegExp _excludedBuilding7CodeRe = RegExp(
    r'^(?:7[A-Za-z][-_\s]?\d{2,4}|7[-_\s][A-Za-z]?\d{2,4}|J7[-_\s]?\d{2,4})',
    caseSensitive: false,
  );
  static final RegExp _excludedCampusPlaceholderRe = RegExp(
    r'^校园(?:\d+|场地|区域)?$',
  );

  /// Returns `true` for virtual/placeholder entries (`网络学习`, `校内普通教室`,
  /// `校内机房`, `校园`), external campuses (`沧州师院`), and `高新区` / `7号楼`
  /// venues that should be excluded from empty-room lists and search.
  bool get isExcludedClassroom {
    final c = campus.trim();
    final b = building.trim();
    final n = roomName.trim();
    final code = roomCode.trim();
    final t = roomType.trim();

    if (_excludedCampusRe.hasMatch(c)) return true;
    if (_excludedRoomOrBuildingRe.hasMatch(b) ||
        _excludedRoomOrBuildingRe.hasMatch(n) ||
        _excludedRoomOrBuildingRe.hasMatch(code) ||
        _excludedRoomOrBuildingRe.hasMatch(t)) {
      return true;
    }
    if (_excludedBuilding7CodeRe.hasMatch(n) ||
        _excludedBuilding7CodeRe.hasMatch(code)) {
      return true;
    }
    if (b == '校园' ||
        n == '校园' ||
        _excludedCampusPlaceholderRe.hasMatch(n)) {
      return true;
    }
    return false;
  }

  /// Top-level building tab key: strictly '1', '2', '3', '4', or 'other'.
  String get buildingGroupKey {
    final b = building.trim();
    // Explicitly other numbered buildings (5-9号楼 / 五~九教) always go to 'other'
    if (RegExp(r'(第?[5-9五六七八九]号?教学楼|[5-9五六七八九]号楼|[5-9五六七八九]教)').hasMatch(b)) {
      return 'other';
    }
    final text = '$b $roomName $roomCode';
    if (RegExp(r'(第一教学楼|第1教学楼|1号教学楼|1号楼|1教|一教|(?<![0-9])1[A-Za-z][-_\s]?\d|J1)', caseSensitive: false).hasMatch(text)) {
      return '1';
    }
    if (RegExp(r'(第二教学楼|第2教学楼|2号教学楼|2号楼|2教|二教|(?<![0-9])2[A-Za-z][-_\s]?\d|J2)', caseSensitive: false).hasMatch(text)) {
      return '2';
    }
    if (RegExp(r'(第三教学楼|第3教学楼|3号教学楼|3号楼|3教|三教|(?<![0-9])3[A-Za-z][-_\s]?\d|J3)', caseSensitive: false).hasMatch(text)) {
      return '3';
    }
    if (RegExp(r'(第四教学楼|第4教学楼|4号教学楼|4号楼|4教|四教|(?<![0-9])4[A-Za-z][-_\s]?\d|J4)', caseSensitive: false).hasMatch(text)) {
      return '4';
    }
    return 'other';
  }

  /// Friendly building label for top tabs and headers.
  String get buildingGroupLabel => switch (buildingGroupKey) {
        '1' => '1号楼',
        '2' => '2号楼',
        '3' => '3号楼',
        '4' => '4号楼',
        _ => '其他',
      };

  /// Actual building sub-group name used inside the "其他" bucket (e.g. 实训楼 / 7号楼).
  String get actualBuildingName {
    final clean = building.trim();
    if (clean.isNotEmpty) return clean;
    return '其他场地';
  }

  /// Detects A/B/C/D wing (A栋 / B栋 / C栋) from roomName, roomCode, or building.
  String get wingLabel {
    final candidates = [roomName, roomCode, building];
    for (final src in candidates) {
      // Explicit "A栋" / "B座" / "C区"
      final explicit = RegExp(r'([A-Fa-f])\s*[栋座区]').firstMatch(src);
      if (explicit != null) {
        return '${explicit.group(1)!.toUpperCase()}栋';
      }
      // Patterns like "4A-101", "1B203", "A-204", "C105", "四教B302"
      final compact = RegExp(r'(?:^|[\d教楼号\-\s_])([A-Fa-f])(?=[-\s_]?\d{2,4})')
          .firstMatch(src);
      if (compact != null) {
        return '${compact.group(1)!.toUpperCase()}栋';
      }
    }
    return '';
  }

  /// Infers floor label (e.g. '1层', '2层', '3层') for sub-grouping within a wing.
  String get inferredFloor {
    final f = floor.trim();
    if (f.isNotEmpty) {
      return f.endsWith('层') ? f : '$f层';
    }
    final m = RegExp(r'(?:^|[^\d])(\d)\d{2}(?!\d)').firstMatch(shortRoomNumber) ??
        RegExp(r'(?:^|[^\d])(\d)\d{2}(?!\d)').firstMatch(roomCode);
    if (m != null) {
      return '${m.group(1)}层';
    }
    return '其他楼层';
  }

  /// Normalizes strings for flexible classroom search so typing "3a101"
  /// effortlessly matches "3-A101", "3号楼A栋101", "第三教学楼A101", "3教A-101", etc.
  static String normalizeForSearch(String raw) {
    var s = raw.toLowerCase().trim();
    const zhDigits = {
      '一': '1',
      '二': '2',
      '三': '3',
      '四': '4',
      '五': '5',
      '六': '6',
      '七': '7',
      '八': '8',
      '九': '9',
    };
    zhDigits.forEach((k, v) => s = s.replaceAll(k, v));
    s = s.replaceAll(
      RegExp(r'(教学楼|教室|第|号|楼|教|栋|座|区|室|[-_\s·/()（）])'),
      '',
    );
    return s;
  }

  /// Canonical sequential key for ordered prefix search (e.g. `4a106`, `4b401`, `3a101`, `实训204`).
  String get canonicalSearchKey {
    if (buildingGroupKey != 'other') {
      final normName = normalizeForSearch(roomName);
      if (normName.startsWith(buildingGroupKey)) {
        return normName;
      }
      final normCode = normalizeForSearch(roomCode);
      if (normCode.startsWith(buildingGroupKey)) {
        return normCode;
      }
      final wingLetter = wingLabel.isNotEmpty
          ? wingLabel.substring(0, 1).toLowerCase()
          : '';
      var numPart = normalizeForSearch(shortRoomNumber);
      if (wingLetter.isNotEmpty && numPart.startsWith(wingLetter)) {
        numPart = numPart.substring(wingLetter.length);
      }
      return '$buildingGroupKey$wingLetter$numPart';
    }
    final normName = normalizeForSearch(roomName);
    if (normName.isNotEmpty) return normName;
    return normalizeForSearch('$actualBuildingName$roomCode');
  }

  /// Sequential prefix-priority match rank (lower = higher priority, `-1` = no match):
  /// - `0`: Exact match (e.g. `4b401` == `4号楼B栋401`)
  /// - `1`: Canonical sequential prefix match (e.g. `4` -> 4号楼 A/B/C; `4b4` -> 4号楼B栋4层)
  /// - `2`: Raw or normalized name/code/building prefix match
  /// - `3`: Short room number prefix match (e.g. `b401` or `401`)
  /// - `4`: General substring match (fallback)
  int searchMatchRank(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return 0;

    final normQ = normalizeForSearch(q);
    final canon = canonicalSearchKey;
    final normName = normalizeForSearch(roomName);
    final normCode = normalizeForSearch(roomCode);
    final normShort = normalizeForSearch(shortRoomNumber);
    final normFull = normalizeForSearch('$building$roomName');
    final rawName = roomName.toLowerCase();
    final rawCode = roomCode.toLowerCase();
    final rawBuilding = building.toLowerCase();

    if (rawName == q ||
        rawCode == q ||
        (normQ.isNotEmpty &&
            (canon == normQ || normName == normQ || normCode == normQ))) {
      return 0;
    }

    if (normQ.isNotEmpty && canon.startsWith(normQ)) {
      return 1;
    }

    if (rawName.startsWith(q) ||
        rawCode.startsWith(q) ||
        rawBuilding.startsWith(q) ||
        (normQ.isNotEmpty &&
            (normName.startsWith(normQ) ||
                normCode.startsWith(normQ) ||
                normFull.startsWith(normQ)))) {
      return 2;
    }

    if (shortRoomNumber.toLowerCase().startsWith(q) ||
        (normQ.isNotEmpty && normShort.startsWith(normQ))) {
      return 3;
    }

    final rawHaystack = '$building $roomName $roomCode $wingLabel'.toLowerCase();
    if (rawHaystack.contains(q) ||
        (normQ.isNotEmpty &&
            (canon.contains(normQ) ||
                normName.contains(normQ) ||
                normCode.contains(normQ) ||
                normFull.contains(normQ)))) {
      return 4;
    }

    return -1;
  }

  /// Returns true if [rawQuery] matches this room via sequential prefix or fallback match.
  bool matchesSearch(String rawQuery) => searchMatchRank(rawQuery) >= 0;

  /// Extracts a concise, high-readability room number for card display
  /// (strips redundant building prefixes when already shown under a building header).
  String get shortRoomNumber {
    var s = roomName.trim();
    if (s.isEmpty) return roomCode;
    s = s
        .replaceFirst(RegExp(r'^(第?[一二三四五六1-6]号?教学楼|[1-6]号楼|[一二三四1-4]教)\s*[-_]?\s*'), '')
        .trim();
    return s.isNotEmpty ? s : roomName.trim();
  }

  /// Natural numeric sort key so 101 < 102 < 201 < 1001.
  static int compareByRoomNumber(EmptyRoomItem a, EmptyRoomItem b) {
    final wingCmp = a.wingLabel.compareTo(b.wingLabel);
    if (wingCmp != 0) {
      if (a.wingLabel.isEmpty) return 1;
      if (b.wingLabel.isEmpty) return -1;
      return wingCmp;
    }
    final numA = _extractFirstNumber(a.shortRoomNumber);
    final numB = _extractFirstNumber(b.shortRoomNumber);
    if (numA != null && numB != null && numA != numB) {
      return numA.compareTo(numB);
    }
    return a.shortRoomNumber.compareTo(b.shortRoomNumber);
  }

  static int? _extractFirstNumber(String s) {
    final m = RegExp(r'(\d+)').firstMatch(s);
    return m != null ? int.tryParse(m.group(1)!) : null;
  }

  Map<String, dynamic> toJson() => {
        'roomId': roomId,
        'roomCode': roomCode,
        'roomName': roomName,
        'building': building,
        'campus': campus,
        'roomType': roomType,
        'seats': seats,
        'examSeats': examSeats,
        'floor': floor,
        'department': department,
      };

  factory EmptyRoomItem.fromJson(Map<String, dynamic> json) => EmptyRoomItem(
        roomId: (json['roomId'] ?? '').toString(),
        roomCode: (json['roomCode'] ?? '').toString(),
        roomName: (json['roomName'] ?? '').toString(),
        building: (json['building'] ?? '').toString(),
        campus: (json['campus'] ?? '').toString(),
        roomType: (json['roomType'] ?? '').toString(),
        seats: int.tryParse('${json['seats']}') ?? 0,
        examSeats: int.tryParse('${json['examSeats']}') ?? 0,
        floor: (json['floor'] ?? '').toString(),
        department: (json['department'] ?? '').toString(),
      );
}

class EmptyRoomQuery {
  final String xnm;
  final String xqm;
  final int week;
  final int dayOfWeek; // 1..7
  final Set<int> periods; // e.g. {1, 2}
  final String campusId;
  final String buildingId;
  final String roomTypeId;
  final String keyword;

  const EmptyRoomQuery({
    required this.xnm,
    required this.xqm,
    required this.week,
    required this.dayOfWeek,
    required this.periods,
    this.campusId = '',
    this.buildingId = '',
    this.roomTypeId = '',
    this.keyword = '',
  });

  String get cacheKey {
    final pList = periods.toList()..sort();
    return '${xnm}_${xqm}_w${week}_d${dayOfWeek}_p${pList.join("-")}_c${campusId}_t$roomTypeId';
  }

  EmptyRoomQuery copyWith({
    String? xnm,
    String? xqm,
    int? week,
    int? dayOfWeek,
    Set<int>? periods,
    String? campusId,
    String? buildingId,
    String? roomTypeId,
    String? keyword,
  }) =>
      EmptyRoomQuery(
        xnm: xnm ?? this.xnm,
        xqm: xqm ?? this.xqm,
        week: week ?? this.week,
        dayOfWeek: dayOfWeek ?? this.dayOfWeek,
        periods: periods ?? this.periods,
        campusId: campusId ?? this.campusId,
        buildingId: buildingId ?? this.buildingId,
        roomTypeId: roomTypeId ?? this.roomTypeId,
        keyword: keyword ?? this.keyword,
      );
}

/// One occupied session in a Classroom's Venue Timetable (场地课表).
class RoomScheduleEntry {
  final int dayOfWeek; // 1..7
  final int startPeriod;
  final int endPeriod;
  final String courseName;
  final String teacher;
  final String classGroup;
  final String weeksText;
  final Set<int> weeks;
  final bool isStatusOnly; // true when derived via occupancy probe (no course name exposed)

  const RoomScheduleEntry({
    required this.dayOfWeek,
    required this.startPeriod,
    required this.endPeriod,
    required this.courseName,
    this.teacher = '',
    this.classGroup = '',
    this.weeksText = '',
    this.weeks = const {},
    this.isStatusOnly = false,
  });

  bool isInWeek(int week) => weeks.isEmpty || weeks.contains(week);

  Map<String, dynamic> toJson() => {
        'dayOfWeek': dayOfWeek,
        'startPeriod': startPeriod,
        'endPeriod': endPeriod,
        'courseName': courseName,
        'teacher': teacher,
        'classGroup': classGroup,
        'weeksText': weeksText,
        'weeks': weeks.toList()..sort(),
        'isStatusOnly': isStatusOnly,
      };

  factory RoomScheduleEntry.fromJson(Map<String, dynamic> json) =>
      RoomScheduleEntry(
        dayOfWeek: int.tryParse('${json['dayOfWeek']}') ?? 1,
        startPeriod: int.tryParse('${json['startPeriod']}') ?? 1,
        endPeriod: int.tryParse('${json['endPeriod']}') ?? 2,
        courseName: (json['courseName'] ?? '有课占用').toString(),
        teacher: (json['teacher'] ?? '').toString(),
        classGroup: (json['classGroup'] ?? '').toString(),
        weeksText: (json['weeksText'] ?? '').toString(),
        weeks: (json['weeks'] as List? ?? const [])
            .map((e) => int.tryParse('$e') ?? 0)
            .where((w) => w > 0)
            .toSet(),
        isStatusOnly: json['isStatusOnly'] as bool? ?? false,
      );
}

class RoomScheduleData {
  final String roomKey;
  final String roomName;
  final String xnm;
  final String xqm;
  final int week;
  final List<RoomScheduleEntry> entries;
  final bool isOccupancyProbe;
  final DateTime syncedAt;

  const RoomScheduleData({
    required this.roomKey,
    required this.roomName,
    required this.xnm,
    required this.xqm,
    required this.week,
    required this.entries,
    this.isOccupancyProbe = false,
    required this.syncedAt,
  });

  List<RoomScheduleEntry> entriesForDay(int day, int targetWeek) {
    final list = entries
        .where((e) => e.dayOfWeek == day && e.isInWeek(targetWeek))
        .toList();
    list.sort((a, b) => a.startPeriod.compareTo(b.startPeriod));
    return list;
  }

  Map<String, dynamic> toJson() => {
        'roomKey': roomKey,
        'roomName': roomName,
        'xnm': xnm,
        'xqm': xqm,
        'week': week,
        'entries': entries.map((e) => e.toJson()).toList(),
        'isOccupancyProbe': isOccupancyProbe,
        'syncedAt': syncedAt.toIso8601String(),
      };

  factory RoomScheduleData.fromJson(Map<String, dynamic> json) =>
      RoomScheduleData(
        roomKey: (json['roomKey'] ?? '').toString(),
        roomName: (json['roomName'] ?? '').toString(),
        xnm: (json['xnm'] ?? '').toString(),
        xqm: (json['xqm'] ?? '').toString(),
        week: int.tryParse('${json['week']}') ?? 1,
        entries: (json['entries'] as List? ?? const [])
            .map((e) =>
                RoomScheduleEntry.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        isOccupancyProbe: json['isOccupancyProbe'] as bool? ?? false,
        syncedAt: DateTime.tryParse('${json['syncedAt']}') ?? DateTime.now(),
      );
}
