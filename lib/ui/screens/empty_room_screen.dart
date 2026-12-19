import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../models/models.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import '../widgets/interactive_page_view.dart';
import '../widgets/room_detail_sheet.dart';
import '../widgets/shuichi_hub_button.dart';
import '../widgets/shuichi_refresh_wrapper.dart';
import '../widgets/week_slider_sheet.dart';
import 'timetable_screen.dart';

sealed class _RoomListEntry {
  const _RoomListEntry();
}

class _BuildingHeaderEntry extends _RoomListEntry {
  final String key;
  final String title;
  final int count;
  final Color accent;
  const _BuildingHeaderEntry({
    required this.key,
    required this.title,
    required this.count,
    required this.accent,
  });
}

class _WingSectionEntry extends _RoomListEntry {
  final String wingId;
  final String label;
  final List<EmptyRoomItem> rooms;
  final Color accent;
  const _WingSectionEntry({
    required this.wingId,
    required this.label,
    required this.rooms,
    required this.accent,
  });
}

/// High-performance Empty Classroom screen:
/// - Header + Swipeable Weekday row + Wider Left Period Rail aligned with Timetable
/// - Swiping weeks updates the weekday bar & closest-day month WITHOUT mutating
///   empty classrooms until the user taps a specific date
/// - Smooth AnimatedSize + AnimatedRotation expand/collapse for wings & floors
/// - Sequential prefix-first search across ALL campus rooms (e.g. "4" -> 4号楼A/B/C first,
///   "4b4" -> 4号楼B栋4层 first).
class EmptyRoomScreen extends StatefulWidget {
  final AppController controller;
  final DateTime Function()? clock;

  const EmptyRoomScreen({
    super.key,
    required this.controller,
    this.clock,
  });

  @override
  State<EmptyRoomScreen> createState() => _EmptyRoomScreenState();
}

class _EmptyRoomScreenState extends State<EmptyRoomScreen>
    with WidgetsBindingObserver {
  static const int _totalWeeks = 20;
  static const double _leftRailWidth = 64.0;
  static const Color _locatePurple = Color(0xFF7C3AED);

  // Selected date (controls queried empty classrooms) vs browsed week (weekday PageView)
  late int _selectedWeek;
  late int _selectedDayOfWeek;
  late int _browsedWeek;
  late InteractivePageController _weekdayPageController;
  late Set<int> _selectedPeriods;
  bool _isNowPresetActive = true;

  // Wings default COLLAPSED; floors inside expanded wings default EXPANDED
  final Set<String> _expandedWings = {};
  final Set<String> _collapsedFloors = {};
  final ScrollController _roomsScrollCtrl = ScrollController();
  List<EmptyRoomItem> _lastDisplayRooms = const [];
  double _savedRoomsScrollOffset = 0.0;
  bool _roomsListMounted = false;

  // Search state + keyboard auto-dismiss tracking
  bool _searchVisible = false;
  bool _keyboardWasVisible = false;
  bool _openingRoomSheet = false;
  EmptyRoomItem? _locatedRoomFallback;
  String? _lastLocateCourseKey;
  final _keywordCtrl = TextEditingController();
  final _searchFocusNode = FocusNode();
  Timer? _debounce;
  Timer? _prefetchTimer;
  Timer? _catalogTimer;
  Timer? _locateClockTimer;

  DateTime get _now => widget.clock?.call() ?? DateTime.now();

  static const _dayLabels = ['一', '二', '三', '四', '五', '六', '日'];
  static const _periodBlocks = [
    (periods: [1, 2], weight: 2.0),
    (periods: [3, 4], weight: 2.0),
    (periods: [5], weight: ScheduleGridMetrics.noonRowWeight),
    (periods: [6, 7], weight: 2.0),
    (periods: [8, 9], weight: 2.0),
    (periods: [10, 11], weight: 2.0),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final now = _now;
    _selectedWeek = widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
    _selectedDayOfWeek = now.weekday;
    _browsedWeek = _selectedWeek;
    _weekdayPageController =
        InteractivePageController(initialPage: _browsedWeek - 1);
    _roomsScrollCtrl.addListener(_onRoomsScroll);
    _selectedPeriods =
        widget.controller.scheduleConfig.currentPeriodBlock(now).toSet();

    _locateClockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      final cur = _activeLocateCourse(_now);
      final key = cur == null
          ? null
          : '${cur.courseId}|${cur.dayOfWeek}|${cur.startPeriod}|${cur.room}';
      if (key != _lastLocateCourseKey) {
        setState(() => _lastLocateCourseKey = key);
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.controller.prewarmEmptyRoomsCache());
      _runQuery(forceRefresh: false);
      // Defer full-campus catalog fetch so it never competes on JWXT with the
      // user's primary empty-room query.
      _catalogTimer = Timer(const Duration(milliseconds: 1500), () {
        if (mounted) widget.controller.ensureAllRoomsCatalogLoaded();
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounce?.cancel();
    _prefetchTimer?.cancel();
    _catalogTimer?.cancel();
    _locateClockTimer?.cancel();
    _roomsScrollCtrl.removeListener(_onRoomsScroll);
    _roomsScrollCtrl.dispose();
    _weekdayPageController.dispose();
    _keywordCtrl.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onRoomsScroll() {
    if (_roomsScrollCtrl.hasClients && _roomsScrollCtrl.position.hasPixels) {
      _savedRoomsScrollOffset = _roomsScrollCtrl.offset;
    }
  }

  void _scheduleScrollRestoreIfRemounted(bool showRoomsList) {
    if (!showRoomsList) {
      _roomsListMounted = false;
      return;
    }
    if (_roomsListMounted) return;
    _roomsListMounted = true;
    final target = _savedRoomsScrollOffset;
    if (target <= 1.0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_roomsScrollCtrl.hasClients) return;
      final clamped =
          target.clamp(0.0, _roomsScrollCtrl.position.maxScrollExtent);
      if ((_roomsScrollCtrl.offset - clamped).abs() > 1.0) {
        _roomsScrollCtrl.jumpTo(clamped);
      }
    });
  }

  CourseItem? _activeLocateCourse(DateTime now) {
    final curWeek = widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
    return widget.controller.scheduleConfig.findActiveOrRecentCourse(
      widget.controller.timetable,
      currentWeek: curWeek,
      now: now,
    );
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!_searchVisible || _openingRoomSheet) return;
    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    if (view == null) return;
    final bottomInset = view.viewInsets.bottom / view.devicePixelRatio;
    if (bottomInset > 60) {
      _keyboardWasVisible = true;
    } else if (_keyboardWasVisible && bottomInset == 0) {
      _keyboardWasVisible = false;
      // Only auto-dismiss search when the input is EMPTY!
      // When the user has typed a query (e.g. hit keyboard Search key or browsed a room),
      // hiding the keyboard MUST keep search results open so they can tap or edit freely.
      if (mounted && _keywordCtrl.text.trim().isEmpty) {
        setState(() {
          _searchVisible = false;
          _keywordCtrl.clear();
        });
      }
    }
  }

  void _openSearch() {
    setState(() {
      _searchVisible = true;
      _keyboardWasVisible = false;
    });
    widget.controller.ensureAllRoomsCatalogLoaded();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  void _closeSearch() {
    _searchFocusNode.unfocus();
    setState(() {
      _searchVisible = false;
      _keyboardWasVisible = false;
      _locatedRoomFallback = null;
      _keywordCtrl.clear();
    });
  }

  DateTime _dateFor(int week, int dayOfWeek) {
    final start = widget.controller.termStartMonday;
    return start.add(Duration(days: (week - 1) * 7 + (dayOfWeek - 1)));
  }

  void _jumpBrowsedWeek(int week, {bool animate = true}) {
    final clamped = week.clamp(1, _totalWeeks);
    if (_browsedWeek != clamped) {
      setState(() => _browsedWeek = clamped);
    }
    if (_weekdayPageController.hasClients) {
      if (animate) {
        _weekdayPageController.animateToPage(
          clamped - 1,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      } else {
        _weekdayPageController.jumpToPage(clamped - 1);
      }
    }
  }

  EmptyRoomQuery _currentQuery() {
    final term = widget.controller.selectedTerm;
    return EmptyRoomQuery(
      xnm: term.xnm,
      xqm: term.xqm,
      week: _selectedWeek,
      dayOfWeek: _selectedDayOfWeek,
      periods: Set<int>.from(_selectedPeriods),
    );
  }

  void _scheduleAutoQuery({bool forceRefresh = false}) {
    _debounce?.cancel();
    _prefetchTimer?.cancel();
    if (_selectedPeriods.isEmpty) {
      widget.controller.cancelPendingEmptyRoomsQuery();
      return;
    }
    // If the newly selected slot is ALREADY hot in L1 memory cache, switch
    // synchronously with 0ms debounce and zero spinner flash!
    if (!forceRefresh && widget.controller.peekEmptyRooms(_currentQuery()) != null) {
      unawaited(_runQuery(forceRefresh: false));
      return;
    }
    // Otherwise invalidate any stale in-flight request and debounce rapid taps.
    widget.controller.cancelPendingEmptyRoomsQuery();
    _debounce = Timer(const Duration(milliseconds: 90), () {
      if (mounted) _runQuery(forceRefresh: forceRefresh);
    });
  }

  Future<void> _runQuery({bool forceRefresh = false}) async {
    _debounce?.cancel();
    _prefetchTimer?.cancel();
    if (_selectedPeriods.isEmpty) {
      widget.controller.cancelPendingEmptyRoomsQuery();
      return;
    }
    final query = _currentQuery();
    await widget.controller.queryEmptyRooms(
      query,
      forceRefresh: forceRefresh,
    );
    if (mounted) {
      _scheduleAdjacentPeriodPrefetch(query);
    }
  }

  void _scheduleAdjacentPeriodPrefetch(EmptyRoomQuery current) {
    _prefetchTimer?.cancel();
    if (widget.controller.isDemoMode) return;
    // Gently pre-warm the single next period block after 550ms idle so tapping
    // the next class slot is instantaneous without overloading JWXT.
    int? currentBlockIdx;
    for (int i = 0; i < _periodBlocks.length; i++) {
      final blk = _periodBlocks[i].periods;
      if (blk.length == current.periods.length &&
          blk.every(current.periods.contains)) {
        currentBlockIdx = i;
        break;
      }
    }
    if (currentBlockIdx == null || currentBlockIdx + 1 >= _periodBlocks.length) {
      return;
    }
    final nextQuery = EmptyRoomQuery(
      xnm: current.xnm,
      xqm: current.xqm,
      week: current.week,
      dayOfWeek: current.dayOfWeek,
      periods: _periodBlocks[currentBlockIdx + 1].periods.toSet(),
    );
    if (widget.controller.peekEmptyRooms(nextQuery) != null) return;
    _prefetchTimer = Timer(const Duration(milliseconds: 550), () {
      if (!mounted) return;
      unawaited(widget.controller.prefetchEmptyRoomSlot(nextQuery));
    });
  }

  void _applyNowPreset() {
    _debounce?.cancel();
    final now = _now;
    final curWeek = widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
    setState(() {
      _isNowPresetActive = true;
      _selectedWeek = curWeek;
      _browsedWeek = curWeek;
      _selectedDayOfWeek = now.weekday;
      _selectedPeriods =
          widget.controller.scheduleConfig.currentPeriodBlock(now).toSet();
    });
    if (_weekdayPageController.hasClients) {
      _weekdayPageController.animateToPage(
        curWeek - 1,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    _runQuery(forceRefresh: false);
  }

  /// Locates the student's active (or just-ended <= 10 min) class room on
  /// screen and immediately opens its detail sheet for today's room usage.
  Future<void> _locateCourseClassroom(CourseItem course) async {
    _debounce?.cancel();
    final now = _now;
    final curWeek = widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
    final todayDay = now.weekday;

    if (_selectedWeek != curWeek ||
        _browsedWeek != curWeek ||
        _selectedDayOfWeek != todayDay) {
      setState(() {
        _selectedWeek = curWeek;
        _browsedWeek = curWeek;
        _selectedDayOfWeek = todayDay;
        _isNowPresetActive = true;
      });
      if (_weekdayPageController.hasClients) {
        _weekdayPageController.animateToPage(
          curWeek - 1,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
        );
      }
      unawaited(_runQuery(forceRefresh: false));
    }

    final room = await widget.controller.resolveRoomForCourse(course);
    if (!mounted) return;

    // Check if the classroom is currently visible in the free-rooms list
    final freeRooms = widget.controller.emptyRooms;
    final normTarget = EmptyRoomItem.normalizeForSearch(room.roomName);
    final inFreeList = freeRooms.any(
      (r) =>
          (room.roomId.isNotEmpty && r.roomId == room.roomId) ||
          (room.roomCode.isNotEmpty && r.roomCode == room.roomCode) ||
          r.roomName == room.roomName ||
          (normTarget.isNotEmpty &&
              EmptyRoomItem.normalizeForSearch(r.roomName) == normTarget),
    );

    if (inFreeList) {
      final bKey = room.buildingGroupKey;
      final wingName = bKey == 'other'
          ? room.actualBuildingName
          : (room.wingLabel.isNotEmpty ? room.wingLabel : '主楼');
      final wingId = '$bKey::$wingName';
      final floorId = '$wingId::${room.inferredFloor}';
      setState(() {
        _searchVisible = false;
        _keywordCtrl.clear();
        _locatedRoomFallback = null;
        _expandedWings.add(wingId);
        _collapsedFloors.remove(floorId);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_roomsScrollCtrl.hasClients) return;
        final entries = _buildSectionEntries(freeRooms);
        final idx = entries.indexWhere(
          (e) => e is _WingSectionEntry && e.wingId == wingId,
        );
        if (idx >= 0) {
          final targetOffset = (idx * 56.0).clamp(
            0.0,
            _roomsScrollCtrl.position.maxScrollExtent,
          );
          _roomsScrollCtrl.animateTo(
            targetOffset,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          );
        }
      });
    } else {
      // Room is currently occupied (in class!) — locate it cleanly via search
      // results without popping up the soft keyboard.
      _searchFocusNode.unfocus();
      setState(() {
        _locatedRoomFallback = room;
        _searchVisible = true;
        _keyboardWasVisible = false;
        _keywordCtrl.text = room.roomName;
      });
    }

    await _openRoomDetail(
      room,
      weekOverride: curWeek,
      dayOverride: todayDay,
    );
  }

  void _onSelectDate(int week, int day) {
    if (_selectedWeek == week && _selectedDayOfWeek == day) return;
    ShuichiHaptics.tick();
    setState(() {
      _isNowPresetActive = false;
      _selectedWeek = week;
      _selectedDayOfWeek = day;
      _browsedWeek = week;
    });
    // Date tap is a single discrete selection: run immediately without debounce
    // so switching back to a cached date renders instantly and cancels any slow
    // uncached request right away.
    _runQuery(forceRefresh: false);
  }

  void _onTogglePeriodBlock(List<int> block) {
    ShuichiHaptics.tick();
    setState(() {
      _isNowPresetActive = false;
      final isSelected = block.every(_selectedPeriods.contains);
      if (isSelected) {
        _selectedPeriods.removeAll(block);
      } else {
        _selectedPeriods.addAll(block);
      }
    });
    _scheduleAutoQuery();
  }

  void _toggleWing(String wingId) {
    ShuichiHaptics.tick();
    setState(() {
      if (!_expandedWings.add(wingId)) {
        _expandedWings.remove(wingId);
      }
    });
  }

  void _toggleFloor(String floorId) {
    setState(() {
      if (!_collapsedFloors.add(floorId)) {
        _collapsedFloors.remove(floorId);
      }
    });
  }

  Future<void> _openRoomDetail(
    EmptyRoomItem room, {
    int? weekOverride,
    int? dayOverride,
  }) async {
    if (_openingRoomSheet) return;
    _openingRoomSheet = true;
    _keyboardWasVisible = false;

    final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
    final keyboardOpen = _searchFocusNode.hasFocus ||
        (view != null && view.viewInsets.bottom > 0);
    if (keyboardOpen) {
      _searchFocusNode.unfocus();
      // Let Android's IME commit hide briefly before starting the bottom-sheet slide-up
      // so the IME collapse animation never collides with the sheet transition frames!
      await Future<void>.delayed(const Duration(milliseconds: 110));
      if (!mounted) {
        _openingRoomSheet = false;
        return;
      }
    }

    try {
      await showRoomDetailSheet(
        context,
        controller: widget.controller,
        room: room,
        initialWeek: weekOverride ?? _selectedWeek,
        initialDayOfWeek: dayOverride ?? _selectedDayOfWeek,
      );
    } finally {
      _keyboardWasVisible = false;
      _openingRoomSheet = false;
    }
  }

  Future<void> _pickWeek() async {
    final currentWeek =
        widget.controller.currentTeachingWeek.clamp(1, _totalWeeks);
    await showWeekSliderSheet(
      context,
      initialWeek: _browsedWeek,
      currentWeek: currentWeek,
      totalWeeks: _totalWeeks,
      termStartMonday: widget.controller.termStartMonday,
      // Only browse the chosen week on the weekday bar; keep empty rooms intact until a date is tapped!
      onWeekChanged: (week) => _jumpBrowsedWeek(week, animate: false),
    );
  }

  static Color _accentFor(String key) => switch (key) {
        '1' => const Color(0xFF1565C0),
        '2' => const Color(0xFF00897B),
        '3' => const Color(0xFF5E35B1),
        '4' => const Color(0xFFEF6C00),
        _ => const Color(0xFF455A64),
      };

  static String _buildingTitle(String key) => switch (key) {
        '1' => '1 号教学楼',
        '2' => '2 号教学楼',
        '3' => '3 号教学楼',
        '4' => '4 号教学楼',
        _ => '其他',
      };

  /// Groups rooms into compact top-level building headers + animated wing cards.
  List<_RoomListEntry> _buildSectionEntries(List<EmptyRoomItem> rooms) {
    final byBuilding = <String, List<EmptyRoomItem>>{};
    for (final r in rooms) {
      if (r.isExcludedClassroom) continue;
      byBuilding.putIfAbsent(r.buildingGroupKey, () => []).add(r);
    }

    final entries = <_RoomListEntry>[];
    for (final bKey in const ['1', '2', '3', '4', 'other']) {
      final bRooms = byBuilding[bKey];
      if (bRooms == null || bRooms.isEmpty) continue;

      final accent = _accentFor(bKey);
      entries.add(
        _BuildingHeaderEntry(
          key: bKey,
          title: _buildingTitle(bKey),
          count: bRooms.length,
          accent: accent,
        ),
      );

      final isOther = bKey == 'other';
      final byWing = <String, List<EmptyRoomItem>>{};
      for (final r in bRooms) {
        final wingName = isOther
            ? r.actualBuildingName
            : (r.wingLabel.isNotEmpty ? r.wingLabel : '主楼');
        byWing.putIfAbsent(wingName, () => []).add(r);
      }

      final wingKeys = byWing.keys.toList()
        ..sort((a, b) {
          if (a == '主楼' && b != '主楼') return 1;
          if (b == '主楼' && a != '主楼') return -1;
          return a.compareTo(b);
        });

      for (final wingLabel in wingKeys) {
        final wingRooms = byWing[wingLabel]!;
        entries.add(
          _WingSectionEntry(
            wingId: '$bKey::$wingLabel',
            label: wingLabel,
            rooms: wingRooms,
            accent: accent,
          ),
        );
      }
    }

    return entries;
  }

  /// Sequential prefix-first search across ALL campus rooms (catalog ∪ current free rooms):
  /// e.g. `4` shows 4号楼 A/B/C first; `4b4` shows 4号楼B栋4层 first!
  List<({EmptyRoomItem room, bool isFreeNow, int rank})> _searchAllRooms(
    String query,
    List<EmptyRoomItem> currentFreeRooms,
  ) {
    final freeKeys = currentFreeRooms
        .map((r) => '${r.roomId}|${r.roomCode}|${r.roomName}')
        .toSet();

    final combined = <String, EmptyRoomItem>{};
    for (final r in widget.controller.allRoomsCatalog) {
      if (r.isExcludedClassroom) continue;
      combined['${r.roomId}|${r.roomCode}|${r.roomName}'] = r;
    }
    for (final r in currentFreeRooms) {
      if (r.isExcludedClassroom) continue;
      combined['${r.roomId}|${r.roomCode}|${r.roomName}'] = r;
    }
    final fallback = _locatedRoomFallback;
    if (fallback != null && fallback.roomName.trim().isNotEmpty) {
      combined.putIfAbsent(
        '${fallback.roomId}|${fallback.roomCode}|${fallback.roomName}',
        () => fallback,
      );
    }

    final matches = <({EmptyRoomItem room, bool isFreeNow, int rank})>[];
    for (final e in combined.entries) {
      final rank = e.value.searchMatchRank(query);
      if (rank >= 0) {
        matches.add((
          room: e.value,
          isFreeNow: freeKeys.contains(e.key),
          rank: rank,
        ));
      }
    }

    matches.sort((a, b) {
      final rc = a.rank.compareTo(b.rank);
      if (rc != 0) return rc;
      final bk = a.room.buildingGroupKey.compareTo(b.room.buildingGroupKey);
      if (bk != 0) return bk;
      final numCmp = EmptyRoomItem.compareByRoomNumber(a.room, b.room);
      if (numCmp != 0) return numCmp;
      if (a.isFreeNow != b.isFreeNow) return a.isFreeNow ? -1 : 1;
      return 0;
    });
    return matches;
  }

  @override
  Widget build(BuildContext context) {
    final now = _now;
    final today = DateTime(now.year, now.month, now.day);
    final activeLocateCourse = _activeLocateCourse(now);
    _lastLocateCourseKey = activeLocateCourse == null
        ? null
        : '${activeLocateCourse.courseId}|${activeLocateCourse.dayOfWeek}|${activeLocateCourse.startPeriod}|${activeLocateCourse.room}';
    final hasPeriodSelected = _selectedPeriods.isNotEmpty;
    final term = widget.controller.selectedTerm;
    final expectedQueryKey = hasPeriodSelected
        ? EmptyRoomQuery(
            xnm: term.xnm,
            xqm: term.xqm,
            week: _selectedWeek,
            dayOfWeek: _selectedDayOfWeek,
            periods: _selectedPeriods,
          ).cacheKey
        : null;
    final matchesLoadedSlot = hasPeriodSelected &&
        widget.controller.loadedEmptyRoomsQueryKey == expectedQueryKey;
    final currentFreeRooms = matchesLoadedSlot
        ? widget.controller.emptyRooms
        : const <EmptyRoomItem>[];
    final error = hasPeriodSelected &&
            widget.controller.activeEmptyRoomsQueryKey == expectedQueryKey
        ? widget.controller.roomsError
        : null;
    final loading = hasPeriodSelected &&
        error == null &&
        (widget.controller.loadingRooms || !matchesLoadedSlot);
    if (matchesLoadedSlot && error == null) {
      _lastDisplayRooms = currentFreeRooms;
    }
    // Keep the previously loaded room list mounted during time-slot switches &
    // refreshes so `_roomsScrollCtrl` never detaches or jumps back to top!
    final displayRooms = matchesLoadedSlot
        ? currentFreeRooms
        : (loading ? _lastDisplayRooms : const <EmptyRoomItem>[]);
    final queryText = _keywordCtrl.text.trim();
    final showingSearchResults = _searchVisible && queryText.isNotEmpty;

    final selectedDate = _dateFor(_selectedWeek, _selectedDayOfWeek);
    final browsedMonday = _dateFor(_browsedWeek, 1);
    final displayMonth =
        JwxtConstants.monthClosestTo(selectedDate, browsedMonday);

    final sectionEntries = (!showingSearchResults && hasPeriodSelected)
        ? _buildSectionEntries(displayRooms)
        : const <_RoomListEntry>[];
    final showRoomsList =
        hasPeriodSelected && error == null && sectionEntries.isNotEmpty;
    _scheduleScrollRestoreIfRemounted(showRoomsList);

    final searchResults = showingSearchResults
        ? _searchAllRooms(queryText, currentFreeRooms)
        : const <({EmptyRoomItem room, bool isFreeNow, int rank})>[];

    // 1. Exact 44px Clean White Header Bar (painted LAST in Stack so dragged
    //    `此刻空闲` & `水池标` LiquidButtons float cleanly ON TOP of the weekday bar!)
    final headerBar = Container(
      height: ScheduleGridMetrics.headerHeight,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (currentChild, previousChildren) => Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            ...previousChildren,
            ?currentChild,
          ],
        ),
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.06, 0),
              end: Offset.zero,
            ).animate(anim),
            child: child,
          ),
        ),
        child: _searchVisible
                ? Row(
                    key: const ValueKey('search_bar'),
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 36,
                          child: TextField(
                            controller: _keywordCtrl,
                            focusNode: _searchFocusNode,
                            textInputAction: TextInputAction.search,
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) {
                              // Dismiss keyboard to show full results cleanly WITHOUT exiting search
                              _keyboardWasVisible = false;
                              _searchFocusNode.unfocus();
                            },
                            decoration: InputDecoration(
                              hintText: '搜索教室',
                              hintStyle: const TextStyle(fontSize: 13.5),
                              prefixIcon: const Icon(Icons.search, size: 18),
                              suffixIcon: _keywordCtrl.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 17),
                                      onPressed: () {
                                        _keywordCtrl.clear();
                                        setState(() {});
                                      },
                                    )
                                  : null,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 0),
                            ),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _closeSearch,
                        child: const Text('取消'),
                      ),
                    ],
                  )
                : Row(
                    key: const ValueKey('normal_bar'),
                    children: [
                      Expanded(
                        child: Row(
                          children: [
                            InkWell(
                              onTap: _pickWeek,
                              borderRadius: BorderRadius.circular(10),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 4,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '第$_browsedWeek周',
                                      maxLines: 1,
                                      softWrap: false,
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_browsedWeek != _selectedWeek)
                              Flexible(
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 2),
                                  child: InkWell(
                                    onTap: () =>
                                        _jumpBrowsedWeek(_selectedWeek),
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primaryContainer,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        '回$_selectedWeek周',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      SizedBox(
                        width: 34,
                        height: 34,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                          tooltip: '搜索教室',
                          icon: const Icon(Icons.search_rounded, size: 21),
                          onPressed: _openSearch,
                        ),
                      ),
                      const SizedBox(width: 4),
                      LiquidButton(
                        key: ValueKey(
                          activeLocateCourse != null
                              ? 'empty_room_locate_course_button'
                              : 'empty_room_now_preset_button',
                        ),
                        useBackdropShader: false,
                        borderRadius: BorderRadius.circular(999),
                        surfaceColor: activeLocateCourse != null
                            ? _locatePurple
                            : (_isNowPresetActive && hasPeriodSelected
                                ? const Color(0xFF00897B)
                                : const Color(0xFF00897B)
                                    .withValues(alpha: 0.12)),
                        elevationOpacity: activeLocateCourse != null
                            ? 0.24
                            : (_isNowPresetActive && hasPeriodSelected
                                ? 0.18
                                : 0.0),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5.5,
                        ),
                        onTap: activeLocateCourse != null
                            ? () => _locateCourseClassroom(activeLocateCourse)
                            : _applyNowPreset,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              activeLocateCourse != null
                                  ? Icons.my_location_rounded
                                  : Icons.bolt_rounded,
                              size: 14.5,
                              color: activeLocateCourse != null ||
                                      (_isNowPresetActive && hasPeriodSelected)
                                  ? Colors.white
                                  : const Color(0xFF00897B),
                            ),
                            const SizedBox(width: 2.5),
                            Text(
                              activeLocateCourse != null ? '定位教室' : '此刻空闲',
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: activeLocateCourse != null ||
                                        (_isNowPresetActive &&
                                            hasPeriodSelected)
                                    ? Colors.white
                                    : const Color(0xFF00897B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ShuichiHubButton(controller: widget.controller),
                    ],
                  ),
          ),
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // 2. Main content wrapped in Stack so search results glide smoothly OVER
        //    the grid without resizing or squishing the left period rail
        Positioned.fill(
          top: ScheduleGridMetrics.headerHeight,
          child: Stack(
            children: [
              Column(
                children: [
                  // Exact 42px Clean White Swipeable Weekday Row
                  Container(
                    height: ScheduleGridMetrics.weekdayHeight,
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border(
                        bottom: BorderSide(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.06),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: _leftRailWidth,
                          child: Text(
                            '$displayMonth月',
                            key: const ValueKey('empty_room_month_label'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Colors.black54,
                            ),
                          ),
                        ),
                        Expanded(
                          child: PageView.builder(
                            key: const ValueKey('empty_room_weekday_pager'),
                            controller: _weekdayPageController,
                            physics: InteractivePageScrollPhysics(
                              controller: _weekdayPageController,
                            ),
                            itemCount: _totalWeeks,
                            onPageChanged: (page) {
                              final nextWeek = page + 1;
                              if (nextWeek != _browsedWeek) {
                                // Only update browsed week & month label; keep empty rooms unchanged!
                                setState(() => _browsedWeek = nextWeek);
                              }
                            },
                            itemBuilder: (context, pageIdx) {
                              final pageWeek = pageIdx + 1;
                              return Row(
                                children: List.generate(7, (idx) {
                                  final dayNum = idx + 1;
                                  final date = _dateFor(pageWeek, dayNum);
                                  final isSelected = pageWeek == _selectedWeek &&
                                      dayNum == _selectedDayOfWeek;
                                  final isToday = date.year == today.year &&
                                      date.month == today.month &&
                                      date.day == today.day;

                                  return Expanded(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () =>
                                          _onSelectDate(pageWeek, dayNum),
                                      child: Container(
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? Theme.of(context)
                                                  .colorScheme
                                                  .primary
                                              : (isToday
                                                  ? Theme.of(context)
                                                      .colorScheme
                                                      .primaryContainer
                                                      .withValues(alpha: 0.65)
                                                  : Colors.transparent),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Text(
                                              _dayLabels[idx],
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w800,
                                                color: isSelected
                                                    ? Colors.white
                                                    : (isToday
                                                        ? Theme.of(context)
                                                            .colorScheme
                                                            .primary
                                                        : Colors.black87),
                                              ),
                                            ),
                                            Text(
                                              '${date.day}',
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: isSelected
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: isSelected
                                                    ? Colors.white70
                                                    : Colors.black45,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Split Main Area: Wider 64px Left Period Rail + Animated Wing/Floor Room List
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          key: const ValueKey('empty_room_period_rail'),
                          width: _leftRailWidth,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border(
                              right: BorderSide(
                                color: const Color(0xFF0F172A)
                                    .withValues(alpha: 0.06),
                              ),
                            ),
                          ),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              const totalWeight = 2.0 +
                                  2.0 +
                                  ScheduleGridMetrics.noonRowWeight +
                                  2.0 +
                                  2.0 +
                                  2.0;
                              final dockClearance =
                                  AppTheme.dockBottomClearance(
                                context,
                                extra: 6,
                              );
                              final usableH = (constraints.maxHeight -
                                      dockClearance)
                                  .clamp(280.0, constraints.maxHeight);
                              final unitH =
                                  (usableH / totalWeight).clamp(36.0, 68.0);
                              final primary =
                                  Theme.of(context).colorScheme.primary;

                              return SingleChildScrollView(
                                padding: EdgeInsets.only(bottom: dockClearance),
                                child: Column(
                                  children: _periodBlocks.map((b) {
                                    final blockH = b.weight * unitH;
                                    final selected = b.periods
                                        .every(_selectedPeriods.contains);

                                    return SizedBox(
                                      height: blockH,
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 3,
                                        ),
                                        child: AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 180),
                                          curve: Curves.easeOutCubic,
                                          decoration: BoxDecoration(
                                            color: selected
                                                ? primary
                                                : Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(13),
                                            border: Border.all(
                                              color: selected
                                                  ? Colors.white
                                                      .withValues(alpha: 0.35)
                                                  : const Color(0xFF0F172A)
                                                      .withValues(alpha: 0.075),
                                              width: selected ? 1.0 : 0.9,
                                            ),
                                            boxShadow: selected
                                                ? [
                                                    BoxShadow(
                                                      color: primary.withValues(
                                                          alpha: 0.36),
                                                      blurRadius: 11,
                                                      spreadRadius: -1,
                                                      offset:
                                                          const Offset(0, 3),
                                                    ),
                                                  ]
                                                : [
                                                    BoxShadow(
                                                      color: const Color(
                                                              0xFF0F172A)
                                                          .withValues(
                                                              alpha: 0.11),
                                                      blurRadius: 8,
                                                      spreadRadius: -1,
                                                      offset:
                                                          const Offset(0, 2.5),
                                                    ),
                                                    BoxShadow(
                                                      color: const Color(
                                                              0xFF0F172A)
                                                          .withValues(
                                                              alpha: 0.045),
                                                      blurRadius: 2,
                                                      offset:
                                                          const Offset(0, 1),
                                                    ),
                                                  ],
                                          ),
                                          clipBehavior: Clip.antiAlias,
                                          child: Material(
                                            color: Colors.transparent,
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(13),
                                              onTap: () =>
                                                  _onTogglePeriodBlock(
                                                      b.periods),
                                            child: Center(
                                              child: b.periods.length == 1
                                                  ? Text(
                                                      '${b.periods.first}',
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: selected
                                                            ? Colors.white
                                                            : Colors.black87,
                                                        fontFeatures: const [
                                                          FontFeature
                                                              .tabularFigures()
                                                        ],
                                                      ),
                                                    )
                                                  : Column(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Text(
                                                          '${b.periods.first}',
                                                          style: TextStyle(
                                                            fontSize: 14,
                                                            height: 1.15,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color: selected
                                                                ? Colors.white
                                                                : Colors
                                                                    .black87,
                                                            fontFeatures: const [
                                                              FontFeature
                                                                  .tabularFigures()
                                                            ],
                                                          ),
                                                        ),
                                                        Container(
                                                          width: 2,
                                                          height: 6,
                                                          margin:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            vertical: 2.5,
                                                          ),
                                                          decoration:
                                                              BoxDecoration(
                                                            color: selected
                                                                ? Colors.white
                                                                    .withValues(
                                                                        alpha:
                                                                            0.5)
                                                                : Colors.black
                                                                    .withValues(
                                                                        alpha:
                                                                            0.18),
                                                            borderRadius:
                                                                BorderRadius
                                                                    .circular(1),
                                                          ),
                                                        ),
                                                        Text(
                                                          '${b.periods.last}',
                                                          style: TextStyle(
                                                            fontSize: 14,
                                                            height: 1.15,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color: selected
                                                                ? Colors.white
                                                                : Colors
                                                                    .black87,
                                                            fontFeatures: const [
                                                              FontFeature
                                                                  .tabularFigures()
                                                            ],
                                                          ),
                                                        ),
                                                      ],
                                                          ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                  }).toList(),
                                ),
                              );
                            },
                          ),
                        ),
                        Expanded(
                          child: !hasPeriodSelected
                              ? _buildSelectPeriodPrompt(context)
                              : ShuichiRefreshWrapper(
                                  onRefresh: () =>
                                      _runQuery(forceRefresh: true),
                                  child: Stack(
                                    children: [
                                      AnimatedSwitcher(
                                        duration:
                                            const Duration(milliseconds: 140),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        child: loading && displayRooms.isEmpty
                                            ? const Center(
                                                key: ValueKey('rooms_loading'),
                                                child:
                                                    CircularProgressIndicator(),
                                              )
                                            : error != null
                                                ? ListView(
                                                    key: const ValueKey(
                                                        'rooms_error'),
                                                    padding:
                                                        const EdgeInsets.all(
                                                            24),
                                                    children: [
                                                      const SizedBox(
                                                          height: 44),
                                                      Icon(
                                                          Icons
                                                              .wifi_off_rounded,
                                                          size: 44,
                                                          color: Colors
                                                              .orange.shade400),
                                                      const SizedBox(
                                                          height: 10),
                                                      Text(
                                                        error,
                                                        textAlign:
                                                            TextAlign.center,
                                                        style: const TextStyle(
                                                            fontSize: 13.5),
                                                      ),
                                                      const SizedBox(
                                                          height: 12),
                                                      Center(
                                                        child:
                                                            FilledButton.tonal(
                                                          onPressed: () =>
                                                              _runQuery(
                                                                  forceRefresh:
                                                                      true),
                                                          child:
                                                              const Text('重试'),
                                                        ),
                                                      ),
                                                    ],
                                                  )
                                                : sectionEntries.isEmpty
                                                    ? ListView(
                                                        key: const ValueKey(
                                                            'rooms_empty'),
                                                        padding:
                                                            const EdgeInsets
                                                                .all(28),
                                                        children: [
                                                          const SizedBox(
                                                              height: 52),
                                                          Icon(
                                                            Icons
                                                                .meeting_room_outlined,
                                                            size: 46,
                                                            color: Colors
                                                                .grey.shade400,
                                                          ),
                                                          const SizedBox(
                                                              height: 10),
                                                          const Text(
                                                            '暂无空闲教室',
                                                            textAlign: TextAlign
                                                                .center,
                                                            style: TextStyle(
                                                              fontSize: 15,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                            ),
                                                          ),
                                                        ],
                                                      )
                                                    : ListView.builder(
                                                        key: const ValueKey(
                                                            'rooms_list'),
                                                        controller:
                                                            _roomsScrollCtrl,
                                                        padding:
                                                            EdgeInsets.fromLTRB(
                                                          10,
                                                          6,
                                                          12,
                                                          AppTheme
                                                              .dockBottomClearance(
                                                            context,
                                                          ),
                                                        ),
                                                        addAutomaticKeepAlives:
                                                            false,
                                                        itemCount:
                                                            sectionEntries
                                                                .length,
                                                        itemBuilder: (context,
                                                                idx) =>
                                                            _buildSectionItem(
                                                                sectionEntries[
                                                                    idx]),
                                                      ),
                                      ),
                                      if (loading && displayRooms.isNotEmpty)
                                        Positioned(
                                          top: 0,
                                          left: 0,
                                          right: 0,
                                          child: LinearProgressIndicator(
                                            minHeight: 2.5,
                                            backgroundColor: Colors.transparent,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .primary
                                                .withValues(alpha: 0.65),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Smooth Search Results Overlay
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !showingSearchResults,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    opacity: showingSearchResults ? 1.0 : 0.0,
                    child: Container(
                      color: const Color(0xF2EEF4FB),
                      child: !showingSearchResults
                          ? const SizedBox.shrink()
                          : searchResults.isEmpty
                              ? const Center(
                                  child: Text(
                                    '未找到匹配教室',
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: Colors.black45,
                                    ),
                                  ),
                                )
                              : Builder(
                                  // Isolate viewInsets listener strictly to the search ListView
                                  // so keyboard collapse animations NEVER rebuild EmptyRoomScreen
                                  // or re-sort all 400+ campus rooms on every frame!
                                  builder: (listCtx) {
                                    final bottomInset =
                                        MediaQuery.viewInsetsOf(listCtx).bottom;
                                    final dockBottom = bottomInset > 80
                                        ? bottomInset + 20
                                        : AppTheme.dockBottomClearance(listCtx);
                                    return ListView.separated(
                                      keyboardDismissBehavior:
                                          ScrollViewKeyboardDismissBehavior
                                              .onDrag,
                                      padding: EdgeInsets.fromLTRB(
                                        12,
                                        12,
                                        12,
                                        dockBottom,
                                      ),
                                      itemCount: searchResults.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 8),
                                      itemBuilder: (context, index) {
                                        final hit = searchResults[index];
                                        final r = hit.room;
                                        final accent =
                                            _accentFor(r.buildingGroupKey);
                                        return Material(
                                          color: Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            onTap: () => _openRoomDetail(r),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 12,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            border: Border.all(
                                              color: Colors.black
                                                  .withValues(alpha: 0.06),
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 4,
                                                height: 30,
                                                decoration: BoxDecoration(
                                                  color: accent,
                                                  borderRadius:
                                                      BorderRadius.circular(3),
                                                ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      r.roomName,
                                                      style: const TextStyle(
                                                        fontSize: 15,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      [
                                                        r.buildingGroupKey ==
                                                                'other'
                                                            ? r.actualBuildingName
                                                            : r.buildingGroupLabel,
                                                        if (r.seats > 0)
                                                          '${r.seats}座',
                                                        if (r.roomType
                                                            .isNotEmpty)
                                                          r.roomType,
                                                      ].join(' · '),
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                        color: Colors.black54,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              if (hasPeriodSelected)
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: hit.isFreeNow
                                                        ? const Color(
                                                            0xFFDCFCE7)
                                                        : const Color(
                                                            0xFFF1F5F9),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                  ),
                                                  child: Text(
                                                    hit.isFreeNow
                                                        ? '当前空闲'
                                                        : '占用',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: hit.isFreeNow
                                                          ? const Color(
                                                              0xFF15803D)
                                                          : Colors.black45,
                                                    ),
                                                  ),
                                                ),
                                              const SizedBox(width: 4),
                                              const Icon(
                                                Icons.chevron_right_rounded,
                                                size: 18,
                                                color: Colors.black38,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // Paint header bar LAST so dragged `此刻空闲` & `水池标` float above weekday bar
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: ScheduleGridMetrics.headerHeight,
          child: headerBar,
        ),
      ],
    );
  }

  Widget _buildSectionItem(_RoomListEntry entry) {
    return switch (entry) {
      _BuildingHeaderEntry() => Padding(
          key: ValueKey('bldg_${entry.key}'),
          padding: const EdgeInsets.only(top: 10, bottom: 6, left: 2, right: 2),
          child: Row(
            children: [
              Container(
                width: 4,
                height: 16,
                decoration: BoxDecoration(
                  color: entry.accent,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                entry.title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              const Spacer(),
              Text(
                '${entry.count} 间',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: entry.accent,
                ),
              ),
            ],
          ),
        ),
      _WingSectionEntry() => _AnimatedWingCard(
          key: ValueKey('wing_${entry.wingId}'),
          entry: entry,
          expanded: _expandedWings.contains(entry.wingId),
          collapsedFloors: _collapsedFloors,
          onToggleWing: () => _toggleWing(entry.wingId),
          onToggleFloor: _toggleFloor,
          onOpenRoom: _openRoomDetail,
        ),
    };
  }

  Widget _buildSelectPeriodPrompt(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.schedule_rounded,
            size: 36,
            color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 10),
          const Text(
            '请选择时间段',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.tonalIcon(
            onPressed: _applyNowPreset,
            icon: const Icon(Icons.bolt_rounded, size: 17),
            label: const Text('此刻空闲'),
          ),
        ],
      ),
    );
  }
}

/// Smoothly animated collapsible Wing card (`A栋`/`B栋`/`C栋`) with lazy-built
/// collapsible floor groups inside (`AnimatedSize` + `AnimatedRotation`).
class _AnimatedWingCard extends StatelessWidget {
  final _WingSectionEntry entry;
  final bool expanded;
  final Set<String> collapsedFloors;
  final VoidCallback onToggleWing;
  final ValueChanged<String> onToggleFloor;
  final ValueChanged<EmptyRoomItem> onOpenRoom;

  const _AnimatedWingCard({
    super.key,
    required this.entry,
    required this.expanded,
    required this.collapsedFloors,
    required this.onToggleWing,
    required this.onToggleFloor,
    required this.onOpenRoom,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LiquidGlassCard(
            borderRadius: BorderRadius.circular(15),
            borderAccent: expanded ? entry.accent : null,
            opacity: expanded ? 0.88 : 0.80,
            onTap: onToggleWing,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: expanded
                        ? entry.accent
                        : entry.accent.withValues(alpha: 0.13),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    entry.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: expanded ? Colors.white : entry.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${entry.rooms.length} 间',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.black54,
                  ),
                ),
                const Spacer(),
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: entry.accent,
                  ),
                ),
              ],
            ),
          ),
          ClipRect(
            child: AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: expanded
                  ? _buildExpandedFloors()
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedFloors() {
    final byFloor = <String, List<EmptyRoomItem>>{};
    for (final r in entry.rooms) {
      byFloor.putIfAbsent(r.inferredFloor, () => []).add(r);
    }
    final floorKeys = byFloor.keys.toList()..sort();

    return Padding(
      padding: const EdgeInsets.only(left: 8, top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: floorKeys.map((floorLabel) {
          final floorRooms = byFloor[floorLabel]!
            ..sort(EmptyRoomItem.compareByRoomNumber);
          final floorId = '${entry.wingId}::$floorLabel';
          final floorExpanded = !collapsedFloors.contains(floorId);

          return Column(
            key: ValueKey(floorId),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => onToggleFloor(floorId),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  child: Row(
                    children: [
                      Text(
                        floorLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${floorRooms.length}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black38,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      AnimatedRotation(
                        turns: floorExpanded ? 0.5 : 0.0,
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        child: const Icon(
                          Icons.expand_more_rounded,
                          size: 16,
                          color: Colors.black38,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ClipRect(
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 210),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: floorExpanded
                      ? Column(
                          children: [
                            for (int i = 0; i < floorRooms.length; i += 2)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 7),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: _RoomTile(
                                        room: floorRooms[i],
                                        accent: entry.accent,
                                        onTap: () => onOpenRoom(floorRooms[i]),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: i + 1 < floorRooms.length
                                          ? _RoomTile(
                                              room: floorRooms[i + 1],
                                              accent: entry.accent,
                                              onTap: () =>
                                                  onOpenRoom(floorRooms[i + 1]),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          );
        }).toList(),
      ),
    );
  }
}

class _RoomTile extends StatelessWidget {
  final EmptyRoomItem room;
  final Color accent;
  final VoidCallback onTap;

  const _RoomTile({
    required this.room,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return LiquidGlassCard(
      borderRadius: BorderRadius.circular(14),
      borderAccent: accent,
      opacity: 0.82,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  room.shortRoomNumber,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 15,
                color: accent.withValues(alpha: 0.45),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              if (room.seats > 0)
                Text(
                  '${room.seats}座',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              if (room.seats > 0 && room.roomType.isNotEmpty)
                const Text(
                  ' · ',
                  style: TextStyle(fontSize: 10, color: Colors.black26),
                ),
              if (room.roomType.isNotEmpty)
                Expanded(
                  child: Text(
                    room.roomType,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: Colors.black54,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
