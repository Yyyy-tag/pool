import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import '../core/bitmask_utils.dart';
import '../core/constants.dart';
import '../models/models.dart';
import '../services/cet_parser.dart';
import '../services/demo_data.dart';
import '../services/app_update_service.dart';
import '../services/hub_cloud_service.dart';
import '../services/jwxt_client.dart';
import '../services/local_cache.dart';
import '../services/school_calendar_service.dart';
import '../services/secure_vault.dart';
import '../services/zq2ke_client.dart';

class PendingCaptchaChallenge {
  final String message;
  final String csrfToken;
  final Uint8List? imageBytes;
  final String studentId;
  final String password;
  final bool rememberCredentials;

  const PendingCaptchaChallenge({
    required this.message,
    required this.csrfToken,
    required this.imageBytes,
    required this.studentId,
    required this.password,
    required this.rememberCredentials,
  });
}

class AppController extends ChangeNotifier {
  final SecureVault vault;
  final LocalCacheService cache;
  final JwxtClient client;
  final Zq2keClient zq2keClient;
  final SchoolCalendarService calendarService;
  final HubCloudService hubService;

  AppController({
    SecureVault? vault,
    LocalCacheService? cache,
    JwxtClient? client,
    Zq2keClient? zq2keClient,
    SchoolCalendarService? calendarService,
    HubCloudService? hubService,
  })  : vault = vault ?? SecureVault(),
        cache = cache ?? LocalCacheService(),
        client = client ?? JwxtClient(),
        zq2keClient = zq2keClient ?? Zq2keClient(),
        calendarService = calendarService ?? SchoolCalendarService(),
        hubService = hubService ?? HubCloudService() {
    final def = JwxtConstants.defaultTermForDate(DateTime.now());
    _selectedTerm = AcademicTerm(xnm: def.xnm, xqm: def.xqm);
    _gradesTerm = AcademicTerm(xnm: def.xnm, xqm: def.xqm);
    _scheduleConfig = ScheduleConfig.forSeason(
      ScheduleConfig.defaultSeasonForDate(DateTime.now()),
    );
  }

  bool _initializing = true;
  bool get initializing => _initializing;

  bool _isAuthenticated = false;
  bool get isAuthenticated => _isAuthenticated;

  bool _isDemoMode = false;
  bool get isDemoMode => _isDemoMode;

  bool _isBusy = false;
  bool get isBusy => _isBusy;

  bool _isSilentRelogin = false;
  bool get isSilentRelogin => _isSilentRelogin;

  bool _autoLoginEnabled = true;
  bool get autoLoginEnabled => _autoLoginEnabled;

  String _baseUrl = JwxtConstants.defaultBaseUrl;
  String get baseUrl => _baseUrl;

  bool _allowBadCert = false;
  bool get allowBadCert => _allowBadCert;

  DateTime _termStartMonday = DateTime.now();
  DateTime get termStartMonday => _termStartMonday;

  late ScheduleConfig _scheduleConfig;
  ScheduleConfig get scheduleConfig => _scheduleConfig;

  UiPreferences _uiPrefs = const UiPreferences();
  UiPreferences get uiPrefs => _uiPrefs;

  int get currentTeachingWeek =>
      ZhengfangBitmask.computeCurrentWeek(_termStartMonday);

  StudentProfile? _profile;
  StudentProfile? get profile => _profile;

  SavedCredentials? _savedCredentials;
  SavedCredentials? get savedCredentials => _savedCredentials;

  /// Inferred 4-digit enrollment year (e.g. `2024`) used to format academic
  /// terms as `大一上学期`..`大四下学期` and bound picker options to enrollment..graduation.
  int? get enrollmentYear => JwxtConstants.inferEnrollmentYear(
        gradeYear: _profile?.gradeYear,
        studentId: _profile?.studentId.isNotEmpty == true
            ? _profile!.studentId
            : _savedCredentials?.studentId,
        className: _profile?.className.isNotEmpty == true
            ? _profile!.className
            : _timetable?.className,
      );

  String formatTerm(AcademicTerm term) =>
      term.gradeDisplayName(enrollmentYear: enrollmentYear);

  String formatRawTerm(String xnm, String xqm) =>
      AcademicTerm(xnm: xnm, xqm: xqm)
          .gradeDisplayName(enrollmentYear: enrollmentYear);

  late AcademicTerm _selectedTerm;
  AcademicTerm get selectedTerm => _selectedTerm;

  late AcademicTerm _gradesTerm;
  AcademicTerm get gradesTerm => _gradesTerm;

  SyncPhase _syncPhase = SyncPhase.idle;
  SyncPhase get syncPhase => _syncPhase;
  SyncPhase _phaseBeforeRelogin = SyncPhase.idle;

  String? _syncMessage;
  String? get syncMessage => _syncMessage;

  int _syncPulseId = 0;
  int get syncPulseId => _syncPulseId;

  DateTime? _lastSyncedAt;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  /// Timestamp of the last live verified JWXT session in this app process.
  DateTime? _lastLiveVerifiedAt;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  // Module data
  TimetableData? _timetable;
  TimetableData? get timetable => _timetable;

  RoomFilterOptions _roomFilters = const RoomFilterOptions();
  RoomFilterOptions get roomFilters => _roomFilters;

  List<EmptyRoomItem> _emptyRooms = const [];
  List<EmptyRoomItem> get emptyRooms => _emptyRooms;

  List<EmptyRoomItem> _allRoomsCatalog = const [];
  List<EmptyRoomItem> get allRoomsCatalog => _allRoomsCatalog;

  bool _catalogFetchedThisSession = false;

  bool _loadingRooms = false;
  bool get loadingRooms => _loadingRooms;

  int _emptyRoomsRequestSeq = 0;
  String? _activeEmptyRoomsQueryKey;
  String? get activeEmptyRoomsQueryKey => _activeEmptyRoomsQueryKey;
  String? _loadedEmptyRoomsQueryKey;
  String? get loadedEmptyRoomsQueryKey => _loadedEmptyRoomsQueryKey;

  bool _roomsFromCache = false;
  bool get roomsFromCache => _roomsFromCache;

  DateTime? _roomsCachedAt;
  DateTime? get roomsCachedAt => _roomsCachedAt;

  String? _roomsError;
  String? get roomsError => _roomsError;

  List<GradeItem> _grades = const [];
  List<GradeItem> get grades => _grades;

  List<ExamItem> _exams = const [];
  List<ExamItem> get exams => _exams;

  // CET-4 / CET-6 (中国教育考试网)
  CetData _cetData = const CetData();
  CetData get cetData => _cetData;

  // School Calendar images (https://jiaowu.hbwe.edu.cn/xl.htm)
  List<SchoolCalendarItem> _schoolCalendars = const [];
  List<SchoolCalendarItem> get schoolCalendars => _schoolCalendars;

  bool _loadingCalendars = false;
  bool get loadingCalendars => _loadingCalendars;

  String? _calendarsError;
  String? get calendarsError => _calendarsError;

  // Second Class (中青二课)
  String? _zq2keToken;
  bool get isZq2keLinked => _zq2keToken != null && _zq2keToken!.isNotEmpty;

  SecondClassData? _secondClass;
  SecondClassData? get secondClass => _secondClass;

  bool _loadingSecondClass = false;
  bool get loadingSecondClass => _loadingSecondClass;

  String? _secondClassError;
  String? get secondClassError => _secondClassError;

  PendingCaptchaChallenge? _pendingCaptcha;
  PendingCaptchaChallenge? get pendingCaptcha => _pendingCaptcha;

  // 水池中心 (Hub) cloud state: update check, announcements, anonymous daily ping
  HubBootstrapData? _hubBootstrap;
  HubBootstrapData? get hubBootstrap => _hubBootstrap;

  bool _checkingUpdate = false;
  bool get checkingUpdate => _checkingUpdate;

  bool _hubBackgroundStarted = false;
  DateTime? _lastHubRefreshAt;
  bool _hubSheetOpen = false;
  String? _seenUpdateVersion;
  String? _seenAnnouncementId;

  AppReleaseInfo? get availableUpdate {
    final rel = _hubBootstrap?.latestRelease;
    if (rel == null) return null;
    return rel.isNewerThan(
      currentVersion: JwxtConstants.appVersion,
      currentBuild: JwxtConstants.appBuildNumber,
    )
        ? rel
        : null;
  }

  HubAnnouncement? get activeAnnouncement => _hubBootstrap?.announcement;

  bool get hasUnreadUpdate {
    final upd = availableUpdate;
    return upd != null && upd.version.isNotEmpty && upd.version != _seenUpdateVersion;
  }

  bool get hasUnreadAnnouncement {
    final ann = activeAnnouncement;
    return ann != null && ann.id.isNotEmpty && ann.id != _seenAnnouncementId;
  }

  /// Controls the red dot on the top-right 「池」 button: lights up when either
  /// a newer app version or a new campus announcement arrives, and clears once
  /// the user opens 水池中心.
  bool get hasHubRedDot => hasUnreadUpdate || hasUnreadAnnouncement;

  void setHubSheetOpen(bool open) {
    _hubSheetOpen = open;
    if (open) {
      unawaited(markHubViewed());
    }
  }

  Future<void> markHubViewed() async {
    final updVer = availableUpdate?.version;
    final annId = activeAnnouncement?.id;
    bool changed = false;
    if (updVer != null && updVer.isNotEmpty && _seenUpdateVersion != updVer) {
      _seenUpdateVersion = updVer;
      changed = true;
    }
    if (annId != null && annId.isNotEmpty && _seenAnnouncementId != annId) {
      _seenAnnouncementId = annId;
      changed = true;
    }
    if (changed) {
      _safeNotify();
      await hubService.markHubItemsSeen(
        updateVersion: updVer,
        announcementId: annId,
      );
    }
  }

  Future<void> bootstrap() async {
    _initializing = true;
    _safeNotify();

    final def = JwxtConstants.defaultTermForDate(DateTime.now());
    _selectedTerm = AcademicTerm(xnm: def.xnm, xqm: def.xqm);
    _gradesTerm = AcademicTerm(xnm: def.xnm, xqm: def.xqm);

    // Phase 1: Load ONLY core startup preferences needed for Frame 1 in parallel
    // (deferring secondary Keystore reads like zq2ke token until after Frame 1).
    final initResults = await Future.wait<dynamic>([
      vault.getBaseUrl(),
      vault.getAllowBadCert(),
      vault.getTermStartMonday(),
      vault.getAutoLogin(),
      vault.loadCredentials(),
      vault.getScheduleConfig(),
      vault.getUiPreferences(),
      cache.loadEndpoints(),
      cache.loadProfile(),
      cache.loadTimetable(_selectedTerm.xnm, _selectedTerm.xqm),
      cache.loadLastSync('timetable'),
      hubService.loadHubSeenMarkers(),
    ]);
    if (_disposed) return;

    _baseUrl = initResults[0] as String;
    _allowBadCert = initResults[1] as bool;
    _termStartMonday = initResults[2] as DateTime;
    _autoLoginEnabled = initResults[3] as bool;
    _savedCredentials = initResults[4] as SavedCredentials?;
    _scheduleConfig = initResults[5] as ScheduleConfig;
    _uiPrefs = initResults[6] as UiPreferences;
    final endpoints = initResults[7] as DiscoveredEndpoints;
    final cachedProfile = initResults[8] as StudentProfile?;
    _timetable = initResults[9] as TimetableData?;
    _lastSyncedAt = initResults[10] as DateTime?;
    final hubSeen = initResults[11] as ({String? updateVersion, String? announcementId});
    _seenUpdateVersion = hubSeen.updateVersion;
    _seenAnnouncementId = hubSeen.announcementId;

    await client.init(baseUrl: _baseUrl, allowBadCert: _allowBadCert);
    if (_disposed) return;
    client.setEndpoints(endpoints);
    client.credentialsProvider = () => vault.loadCredentials();
    client.lastAutoReloginDateProvider = () => vault.getLastAutoReloginDate();
    client.onAutoReloginDateSaved = (dateKey) => vault.setLastAutoReloginDate(dateKey);
    client.onSilentReloginChanged = (inProgress) {
      _isSilentRelogin = inProgress;
      if (inProgress) {
        if (_syncPhase != SyncPhase.silentRelogin) {
          _phaseBeforeRelogin = _syncPhase;
        }
        _syncPhase = SyncPhase.silentRelogin;
        _syncMessage = '正在自动续登...';
      } else if (_syncPhase == SyncPhase.silentRelogin) {
        _syncPhase = _phaseBeforeRelogin == SyncPhase.syncing
            ? SyncPhase.syncing
            : SyncPhase.idle;
        _syncMessage = _syncPhase == SyncPhase.syncing ? '正在同步...' : null;
      }
      _safeNotify();
    };

    final hasCookies = await client.hasStoredCookies();
    if (_disposed) return;

    if ((_savedCredentials != null && _autoLoginEnabled) || hasCookies) {
      _profile = cachedProfile ??
          StudentProfile(
            studentId: _savedCredentials?.studentId ?? '',
            name: _savedCredentials?.studentId ?? '同学',
          );
      _isAuthenticated = true;

      // If user chose Academics or SecondClass as default tab, pre-load that single tab before frame 1
      if (_uiPrefs.defaultTab == AppTabId.academics) {
        final acad = await Future.wait<dynamic>([
          cache.loadGrades(_gradesTerm.xnm, _gradesTerm.xqm),
          cache.loadExams(_selectedTerm.xnm, _selectedTerm.xqm),
          cache.loadCetData(),
        ]);
        if (_disposed) return;
        _grades = (acad[0] as List<GradeItem>?) ?? const [];
        _exams = (acad[1] as List<ExamItem>?) ?? const [];
        _cetData = (acad[2] as CetData?) ?? const CetData();
      } else if (_uiPrefs.defaultTab == AppTabId.secondClass) {
        final secRes = await Future.wait<dynamic>([
          vault.loadZq2keToken(),
          cache.loadSecondClass(),
        ]);
        if (_disposed) return;
        _zq2keToken = secRes[0] as String?;
        _secondClass = secRes[1] as SecondClassData?;
      }

      // Render Frame 1 immediately with zero blocking disk I/O!
      _initializing = false;
      _safeNotify();

      // Phase 2: Hydrate secondary offline modules smoothly after first frame settles
      unawaited(_hydrateSecondaryModulesDeferred());
    } else {
      _initializing = false;
      _safeNotify();
    }
  }

  Future<void> _hydrateSecondaryModulesDeferred() async {
    // Wait until the first frame is fully painted and Android's app-open window
    // animation settles so cold start stays locked at 60/120fps without jank.
    try {
      await SchedulerBinding.instance.endOfFrame;
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (_disposed || !_isAuthenticated || _isDemoMode) return;

    // Paced micro-chunks (16ms yield between groups) so multiple JSON decodes
    // never pile up on a single UI frame.
    if (_zq2keToken == null) {
      _zq2keToken = await vault.loadZq2keToken();
      if (_disposed || _isDemoMode) return;
    }

    final acadChunk = await Future.wait<dynamic>([
      cache.loadGrades(_gradesTerm.xnm, _gradesTerm.xqm),
      cache.loadExams(_selectedTerm.xnm, _selectedTerm.xqm),
    ]);
    if (_disposed || _isDemoMode) return;
    _grades = (acadChunk[0] as List<GradeItem>?) ?? const [];
    _exams = (acadChunk[1] as List<ExamItem>?) ?? const [];

    await Future<void>.delayed(const Duration(milliseconds: 16));
    if (_disposed || _isDemoMode) return;

    final roomChunk = await Future.wait<dynamic>([
      cache.loadRoomFilters(),
      cache.loadAllRoomsCatalog(),
      cache.loadSecondClass(),
    ]);
    if (_disposed || _isDemoMode) return;
    _roomFilters =
        (roomChunk[0] as RoomFilterOptions?) ?? const RoomFilterOptions();
    _allRoomsCatalog = (roomChunk[1] as List<EmptyRoomItem>?) ?? const [];
    _secondClass = roomChunk[2] as SecondClassData?;

    await Future<void>.delayed(const Duration(milliseconds: 16));
    if (_disposed || _isDemoMode) return;

    final extraChunk = await Future.wait<dynamic>([
      cache.loadCetData(),
      cache.loadSchoolCalendars(),
    ]);
    if (_disposed || _isDemoMode) return;

    final rawCet = (extraChunk[0] as CetData?) ?? const CetData();
    final validity = <String, bool>{};
    for (final rec in rawCet.scores) {
      final p = rec.reportImagePath.trim();
      if (p.isNotEmpty && !validity.containsKey(p)) {
        validity[p] = await CetParser.isValidReportImageFileAsync(p);
      }
    }
    if (_disposed || _isDemoMode) return;
    _cetData = rawCet.sanitizeReportImages((path) => validity[path] ?? false);
    if (!identical(_cetData, rawCet)) {
      unawaited(cache.saveCetData(_cetData));
    }

    _schoolCalendars = SchoolCalendarService.deduplicateCalendars(
      (extraChunk[1] as List<SchoolCalendarItem>?) ?? const [],
    );

    // Only notify active UI if the user started on a secondary module; when on
    // Timetable, avoid an unnecessary full timetable repaint right after launch.
    if (_uiPrefs.defaultTab != AppTabId.timetable) {
      _safeNotify();
    }

    // Warm recent empty-room snapshots into L1 RAM & prune legacy cache silently
    unawaited(cache.prewarmEmptyRoomsMemCache(maxEntries: 8));
    unawaited(cache.pruneLegacySharedPreferences());

    // Phase 3: Kick off network sync gently once launch animations & hydration settle
    await Future<void>.delayed(const Duration(milliseconds: 420));
    if (_disposed || !_isAuthenticated || _isDemoMode) return;
    unawaitedSyncAll();
    if (_zq2keToken != null && _zq2keToken!.isNotEmpty) {
      unawaited(syncSecondClass());
    }
    unawaited(_runBackgroundHubTasks());
  }

  static String _inferMajorFallbackFromClass(String rawClassName) {
    final s = rawClassName.trim();
    if (s.isEmpty) return '';
    // Handles both suffix-year ("土木工程2401班", "计算机24-1班", "水工241班")
    // and prefix-year ("24级软件工程1班", "2024软件工程2班", "24软工1班").
    final stripped = s
        .replaceFirst(RegExp(r'^(?:20)?[1-3]\d级?[-_\s·]*'), '')
        .replaceFirst(RegExp(r'(?:20)?\d{1,4}(?:[-_.(（]?\d{1,3}[)）]?)?班?$'), '')
        .replaceFirst(RegExp(r'[-_\s·]+$'), '')
        .trim();
    if (stripped.length >= 2 && RegExp(r'[\u4e00-\u9fa5]').hasMatch(stripped)) {
      return stripped;
    }
    return '';
  }

  Future<bool> _sendHubPingWithDemographics() {
    if (_disposed || _isDemoMode) return Future.value(false);
    final prof = _profile;
    final year = enrollmentYear;
    final gradeYear = year != null
        ? '$year级'
        : (prof?.gradeYear.trim().isNotEmpty == true
            ? prof!.gradeYear.trim()
            : (_timetable?.gradeYear.trim() ?? ''));
    final college = prof?.college.trim().isNotEmpty == true
        ? prof!.college.trim()
        : (_timetable?.college.trim() ?? '');
    final className = prof?.className.trim().isNotEmpty == true
        ? prof!.className.trim()
        : (_timetable?.className.trim() ?? '');
    final rawMajor = prof?.major.trim().isNotEmpty == true
        ? prof!.major.trim()
        : (_timetable?.major.trim() ?? '');
    final major = rawMajor.isNotEmpty
        ? rawMajor
        : _inferMajorFallbackFromClass(className);
    return hubService.sendDailyPingIfNeeded(
      gradeYear: gradeYear,
      college: college,
      major: major,
      className: className,
    );
  }

  Future<void> _runBackgroundHubTasks({bool force = false}) async {
    if ((!force && _hubBackgroundStarted) || _disposed || _isDemoMode) return;
    _hubBackgroundStarted = true;
    await Future<void>.delayed(Duration(milliseconds: force ? 300 : 1200));
    if (_disposed || _isDemoMode) return;
    unawaited(AppUpdateService().cleanupOutdatedApks());
    unawaited(_sendHubPingWithDemographics());
    await checkForUpdates(silent: true);
  }

  /// Refreshes announcements/updates and retries daily ping when the user opens
  /// 水池中心 (throttled to once every 10s so announcements appear immediately).
  Future<void> refreshHubOnSheetOpen() async {
    if (_disposed || _isDemoMode) return;
    final now = DateTime.now();
    if (_lastHubRefreshAt != null &&
        now.difference(_lastHubRefreshAt!) < const Duration(seconds: 10)) {
      return;
    }
    _lastHubRefreshAt = now;
    unawaited(_sendHubPingWithDemographics());
    await checkForUpdates(silent: true);
  }

  /// Checks Cloudflare Worker `/api/v1/bootstrap` (or falls back to GitHub
  /// Releases API) for a newer app version and optional announcements.
  Future<HubBootstrapData?> checkForUpdates({bool silent = false}) async {
    if (_checkingUpdate) return _hubBootstrap;
    _checkingUpdate = true;
    if (!silent) _safeNotify();
    try {
      final data = await hubService.fetchBootstrap();
      if (_disposed) return data;
      if (data != null) {
        _hubBootstrap = data;
        if (_hubSheetOpen) {
          unawaited(markHubViewed());
        }
      }
      return data;
    } finally {
      _checkingUpdate = false;
      _safeNotify();
    }
  }

  /// Builds a sanitized diagnostic report safe to copy or attach to feedback.
  String buildSanitizedDiagnostics({int maxEntries = 25}) {
    final logs = client.diagnostics.take(maxEntries).toList();
    final buf = StringBuffer()
      ..writeln(
        '${JwxtConstants.appName} v${JwxtConstants.appVersion}+${JwxtConstants.appBuildNumber}',
      )
      ..writeln('Platform: ${HubCloudService.currentPlatformName()}')
      ..writeln(
        'CloudAPI: ${JwxtConstants.cloudApiBaseUrl} (${hubService.lastWorkerReachable ? 'online' : 'unreachable/fallback'})',
      )
      ..writeln('Recent diagnostics (${logs.length}):');
    for (final item in logs) {
      final ts = item.timestamp.toIso8601String();
      final tag = item.isError ? 'ERR' : 'INF';
      buf.writeln('[$ts][$tag][${item.category}] ${item.message}');
    }
    return HubCloudService.sanitizeDiagnosticsText(buf.toString());
  }

  Future<HubFeedbackResult> submitHubFeedback({
    required HubFeedbackCategory category,
    required String content,
    String contact = '',
    bool attachDiagnostics = true,
  }) {
    return hubService.submitFeedback(
      category: category,
      content: content,
      contact: contact,
      diagnostics: attachDiagnostics ? buildSanitizedDiagnostics() : '',
    );
  }

  void unawaitedSyncAll() {
    syncAllRealtime();
  }

  void _markSynced() {
    _lastSyncedAt = DateTime.now();
    _syncPhase = SyncPhase.synced;
    _syncMessage = '已同步';
    _syncPulseId++;
  }

  /// Standard login with student ID and password (RSA encrypted).
  Future<String?> loginWithCredentials({
    required String studentId,
    required String password,
    required bool rememberAndAutoLogin,
    String? captchaCode,
    String? reuseCsrfToken,
  }) async {
    _isBusy = true;
    _isDemoMode = false;
    notifyListeners();

    try {
      final prof = await client.login(
        studentId: studentId,
        password: password,
        captchaCode: captchaCode,
        reuseCsrfToken: reuseCsrfToken,
      );

      _pendingCaptcha = null;
      _profile = prof;
      _isAuthenticated = true;
      _autoLoginEnabled = rememberAndAutoLogin;

      if (rememberAndAutoLogin) {
        final creds = SavedCredentials(
          studentId: studentId.trim(),
          password: password,
          autoLogin: true,
        );
        await vault.saveCredentials(creds);
        _savedCredentials = creds;
      } else {
        await vault.clearCredentials();
        await vault.setAutoLogin(false);
        _savedCredentials = null;
      }

      await cache.saveProfile(prof);
      await cache.saveEndpoints(client.endpoints);
      await vault.clearLastAutoReloginDate();
      client.resetDailyAutoReloginMemory();
      _lastLiveVerifiedAt = DateTime.now();

      _isBusy = false;
      _safeNotify();

      await syncAllRealtime();
      unawaited(_runBackgroundHubTasks(force: true));
      return null;
    } on CaptchaRequiredException catch (e) {
      _pendingCaptcha = PendingCaptchaChallenge(
        message: e.message,
        csrfToken: e.csrfToken,
        imageBytes: e.captchaImage,
        studentId: studentId,
        password: password,
        rememberCredentials: rememberAndAutoLogin,
      );
      _isBusy = false;
      notifyListeners();
      return e.message;
    } on JwxtException catch (e) {
      _isBusy = false;
      notifyListeners();
      return e.message;
    } catch (e) {
      _isBusy = false;
      notifyListeners();
      return '登录失败：$e';
    }
  }

  Future<void> refreshPendingCaptchaImage() async {
    final current = _pendingCaptcha;
    if (current == null) return;
    final bytes = await client.fetchCaptchaImage();
    _pendingCaptcha = PendingCaptchaChallenge(
      message: current.message,
      csrfToken: current.csrfToken,
      imageBytes: bytes,
      studentId: current.studentId,
      password: current.password,
      rememberCredentials: current.rememberCredentials,
    );
    notifyListeners();
  }

  Future<String?> submitPendingCaptcha(String code) async {
    final current = _pendingCaptcha;
    if (current == null) return null;
    return loginWithCredentials(
      studentId: current.studentId,
      password: current.password,
      rememberAndAutoLogin: current.rememberCredentials,
      captchaCode: code,
      reuseCsrfToken: current.csrfToken,
    );
  }

  void dismissPendingCaptcha() {
    _pendingCaptcha = null;
    notifyListeners();
  }

  /// Ensures the JWXT session is verified and fresh before launching the embedded
  /// WebView portal so opening the official site the next day injects a valid
  /// `JSESSIONID` instead of an expired cookie that redirects to CAS.
  Future<SavedCredentials?> prepareSessionForWebView() async {
    final creds = await vault.loadCredentials();
    if (!_isDemoMode && _isAuthenticated) {
      final hasCookies = await client.hasStoredCookies();
      final recentlyVerified = _lastLiveVerifiedAt != null &&
          DateTime.now().difference(_lastLiveVerifiedAt!) <
              const Duration(minutes: 5);
      if (!hasCookies || !recentlyVerified) {
        final ok = await client.ensureFreshSession(
          studentId: creds?.studentId ?? _profile?.studentId ?? '',
        );
        if (ok) {
          _lastLiveVerifiedAt = DateTime.now();
        }
      }
    }
    return creds;
  }

  /// Called when the embedded WebView successfully reaches Zhengfang's logged-in
  /// homepage (either via direct login or CAS SSO) and syncs full `HttpOnly` cookies.
  Future<void> onWebViewSessionRestored() async {
    _lastLiveVerifiedAt = DateTime.now();
    await vault.clearLastAutoReloginDate();
    client.resetDailyAutoReloginMemory();
    if (!_isDemoMode &&
        _isAuthenticated &&
        (_syncPhase == SyncPhase.error ||
            _syncPhase == SyncPhase.cachedOffline)) {
      unawaited(syncAllRealtime());
    }
  }

  /// Called after the user logs in via the in-app WebView fallback.
  Future<String?> completeWebViewLogin({
    required String rawCookieHeader,
    String? studentIdHint,
  }) async {
    _isBusy = true;
    _isDemoMode = false;
    notifyListeners();
    try {
      await client.importCookiesFromHeader(rawCookieHeader);
      final prof = await client.verifySessionAndDiscover(
        studentId: studentIdHint?.trim().isNotEmpty == true
            ? studentIdHint!.trim()
            : (_savedCredentials?.studentId ?? '教务用户'),
      );
      _profile = prof;
      _isAuthenticated = true;
      await cache.saveProfile(prof);
      await cache.saveEndpoints(client.endpoints);
      await vault.clearLastAutoReloginDate();
      client.resetDailyAutoReloginMemory();
      _lastLiveVerifiedAt = DateTime.now();
      _isBusy = false;
      _safeNotify();

      await syncAllRealtime();
      unawaited(_runBackgroundHubTasks(force: true));
      return null;
    } catch (e) {
      _isBusy = false;
      notifyListeners();
      return '网页登录状态同步失败：$e';
    }
  }

  /// Enters offline demo mode with authentic HBWE sample data.
  Future<void> enterDemoMode() async {
    _isDemoMode = true;
    _isAuthenticated = true;
    _profile = DemoDataFactory.profile();
    _timetable = DemoDataFactory.timetable(_selectedTerm.xnm, _selectedTerm.xqm);
    _roomFilters = DemoDataFactory.roomFilters();
    _grades = DemoDataFactory.grades(_gradesTerm.xnm, _gradesTerm.xqm);
    _exams = DemoDataFactory.exams(_selectedTerm.xnm, _selectedTerm.xqm);
    _secondClass = DemoDataFactory.secondClass();
    _cetData = DemoDataFactory.cetData();
    final nowBlock = _scheduleConfig.currentPeriodBlock(DateTime.now()).toSet();
    final demoQuery = EmptyRoomQuery(
      xnm: _selectedTerm.xnm,
      xqm: _selectedTerm.xqm,
      week: currentTeachingWeek,
      dayOfWeek: DateTime.now().weekday,
      periods: nowBlock,
    );
    final demoRooms = DemoDataFactory.emptyRooms(demoQuery);
    _emptyRooms = demoRooms;
    _activeEmptyRoomsQueryKey = demoQuery.cacheKey;
    _loadedEmptyRoomsQueryKey = demoQuery.cacheKey;
    // Include extra currently-occupied demo rooms in the full catalog so search finds ALL rooms
    _allRoomsCatalog = [
      ...demoRooms,
      const EmptyRoomItem(
        roomId: '3A101',
        roomCode: '3-A101',
        roomName: '3号楼A栋101',
        building: '3号教学楼',
        campus: '主校区',
        roomType: '多媒体',
        seats: 90,
        examSeats: 45,
      ),
      const EmptyRoomItem(
        roomId: '1A302',
        roomCode: '1-A302',
        roomName: '1号楼A栋302',
        building: '1号教学楼',
        campus: '主校区',
        roomType: '多媒体',
        seats: 80,
        examSeats: 40,
      ),
    ];
    _catalogFetchedThisSession = true;
    _lastSyncedAt = DateTime.now();
    _syncPhase = SyncPhase.demo;
    _syncMessage = '演示模式';
    notifyListeners();
  }

  /// Synchronizes timetable, exams, grades, and empty-room filters in real time.
  Future<void> syncAllRealtime() async {
    if (_isDemoMode) {
      _markSynced();
      notifyListeners();
      return;
    }

    _syncPhase = SyncPhase.syncing;
    _syncMessage = '正在同步...';
    notifyListeners();

    try {
      // Run timetable first as the SOLE session probe (with auto-relogin enabled).
      // Once timetable succeeds, the session is verified live — run secondary modules
      // with allowAutoRelogin: false & isolated catches so a closed exam/grades page
      // NEVER triggers bogus re-login or wipes the valid session!
      await _syncTimetableInternal(_selectedTerm);
      _lastLiveVerifiedAt = DateTime.now();
      await Future.wait<void>([
        _syncExamsInternal(_selectedTerm, allowAutoRelogin: false)
            .catchError((_) {}),
        _syncGradesInternal(_gradesTerm, allowAutoRelogin: false)
            .catchError((_) {}),
        if (_roomFilters.isEmpty)
          _syncRoomFiltersInternal(allowAutoRelogin: false).catchError((_) {}),
      ]);
      _markSynced();
    } on CaptchaRequiredException catch (e) {
      final creds = await vault.loadCredentials();
      if (creds != null) {
        _pendingCaptcha = PendingCaptchaChallenge(
          message: '静默自动续登需要输入一次验证码',
          csrfToken: e.csrfToken,
          imageBytes: e.captchaImage,
          studentId: creds.studentId,
          password: creds.password,
          rememberCredentials: creds.autoLogin,
        );
      }
      _syncPhase = SyncPhase.cachedOffline;
      _syncMessage = '需要输入一次验证码完成续登';
    } catch (e) {
      _syncPhase = (_timetable != null || _grades.isNotEmpty || _exams.isNotEmpty)
          ? SyncPhase.cachedOffline
          : SyncPhase.error;
      _syncMessage = e is JwxtException ? e.message : '离线缓存 · 下拉重试';
    } finally {
      notifyListeners();
    }
  }

  Future<void> _syncTimetableInternal(AcademicTerm term) async {
    final data = await client.fetchTimetable(xnm: term.xnm, xqm: term.xqm);
    _timetable = data;
    final hasProfileMeta = data.studentId.isNotEmpty ||
        data.studentName.isNotEmpty ||
        data.className.isNotEmpty ||
        data.college.isNotEmpty ||
        data.major.isNotEmpty ||
        data.gradeYear.isNotEmpty;
    if (hasProfileMeta) {
      String pick(String incoming, String? existing) =>
          incoming.trim().isNotEmpty ? incoming.trim() : (existing ?? '');
      _profile = StudentProfile(
        studentId: pick(
          data.studentId,
          _profile?.studentId.isNotEmpty == true
              ? _profile!.studentId
              : (_savedCredentials?.studentId ?? ''),
        ),
        name: pick(data.studentName, _profile?.name),
        className: pick(data.className, _profile?.className),
        college: pick(data.college, _profile?.college),
        major: pick(data.major, _profile?.major),
        gradeYear: pick(data.gradeYear, _profile?.gradeYear),
      );
      await cache.saveProfile(_profile!);
    }
    await cache.saveTimetable(data);
    unawaited(_sendHubPingWithDemographics());
  }

  Future<void> _mergeProfileCohortMeta(
    ({String college, String major, String className, String gradeYear})? meta,
  ) async {
    if (meta == null || _profile == null) return;
    final p = _profile!;
    final nextCollege =
        p.college.trim().isNotEmpty ? p.college : meta.college;
    final nextMajor = p.major.trim().isNotEmpty ? p.major : meta.major;
    final nextClass =
        p.className.trim().isNotEmpty ? p.className : meta.className;
    final nextGrade =
        p.gradeYear.trim().isNotEmpty ? p.gradeYear : meta.gradeYear;
    if (nextCollege != p.college ||
        nextMajor != p.major ||
        nextClass != p.className ||
        nextGrade != p.gradeYear) {
      _profile = StudentProfile(
        studentId: p.studentId,
        name: p.name,
        college: nextCollege,
        major: nextMajor,
        className: nextClass,
        gradeYear: nextGrade,
      );
      await cache.saveProfile(_profile!);
      unawaited(_sendHubPingWithDemographics());
    }
  }

  Future<void> _syncExamsInternal(
    AcademicTerm term, {
    bool allowAutoRelogin = true,
  }) async {
    final list = await client.fetchExams(
      xnm: term.xnm,
      xqm: term.xqm,
      allowAutoRelogin: allowAutoRelogin,
    );
    _exams = list;
    await cache.saveExams(term.xnm, term.xqm, list);
    await _mergeProfileCohortMeta(client.lastExamsProfileMeta);
  }

  Future<void> _syncGradesInternal(
    AcademicTerm term, {
    bool allowAutoRelogin = true,
  }) async {
    final list = await client.fetchGrades(
      xnm: term.xnm,
      xqm: term.xqm,
      allowAutoRelogin: allowAutoRelogin,
    );
    _grades = list;
    await cache.saveGrades(term.xnm, term.xqm, list);
    await _mergeProfileCohortMeta(client.lastGradesProfileMeta);
  }

  Future<void> _syncRoomFiltersInternal({bool allowAutoRelogin = true}) async {
    try {
      final opts = await client.fetchRoomFilterOptions(
        allowAutoRelogin: allowAutoRelogin,
      );
      if (!opts.isEmpty) {
        _roomFilters = opts;
        await cache.saveRoomFilters(opts);
      }
    } catch (_) {}
  }

  Future<void> changeTimetableAndExamTerm(AcademicTerm term) async {
    _selectedTerm = term;
    notifyListeners();

    if (_isDemoMode) {
      _timetable = DemoDataFactory.timetable(term.xnm, term.xqm);
      _exams = DemoDataFactory.exams(term.xnm, term.xqm);
      _markSynced();
      notifyListeners();
      return;
    }

    _timetable = await cache.loadTimetable(term.xnm, term.xqm) ?? _timetable;
    _exams = await cache.loadExams(term.xnm, term.xqm) ?? _exams;
    notifyListeners();

    _syncPhase = SyncPhase.syncing;
    _syncMessage = '正在同步...';
    notifyListeners();

    try {
      await Future.wait([
        _syncTimetableInternal(term),
        _syncExamsInternal(term),
      ]);
      _markSynced();
    } catch (e) {
      _syncPhase = SyncPhase.cachedOffline;
      _syncMessage = e is JwxtException ? e.message : '切换学期同步失败';
    }
    notifyListeners();
  }

  Future<void> changeGradesTerm(AcademicTerm term) async {
    _gradesTerm = term;
    notifyListeners();

    if (_isDemoMode) {
      _grades = DemoDataFactory.grades(term.xnm, term.xqm);
      _markSynced();
      notifyListeners();
      return;
    }

    final cached = await cache.loadGrades(term.xnm, term.xqm);
    if (cached != null) {
      _grades = cached;
      notifyListeners();
    }

    _syncPhase = SyncPhase.syncing;
    _syncMessage = '正在同步...';
    notifyListeners();

    try {
      await _syncGradesInternal(term);
      _markSynced();
    } catch (e) {
      _syncPhase = SyncPhase.cachedOffline;
      _syncMessage = e is JwxtException ? e.message : '成绩同步失败';
    }
    notifyListeners();
  }

  /// Synchronous L1 cache peek for instant zero-flash date/period switches.
  CachedEmptyRooms? peekEmptyRooms(EmptyRoomQuery query) {
    if (_isDemoMode || query.keyword.trim().isNotEmpty) return null;
    return cache.peekEmptyRoomsCache(query.cacheKey);
  }

  /// Gently warms disk empty-room snapshots into RAM without blocking UI.
  Future<void> prewarmEmptyRoomsCache() => cache.prewarmEmptyRoomsMemCache();

  /// Invalidates any in-flight empty-room query immediately (e.g. when the user
  /// switches date/period or clears all selected periods) so stale responses
  /// can never overwrite the currently selected view.
  void cancelPendingEmptyRoomsQuery() {
    _emptyRoomsRequestSeq++;
    _activeEmptyRoomsQueryKey = null;
    if (_loadingRooms || _roomsError != null) {
      _loadingRooms = false;
      _roomsError = null;
      _safeNotify();
    }
  }

  Future<void> queryEmptyRooms(
    EmptyRoomQuery query, {
    bool forceRefresh = false,
  }) async {
    final int seq = ++_emptyRoomsRequestSeq;
    _activeEmptyRoomsQueryKey = query.cacheKey;
    _roomsError = null;

    if (_isDemoMode) {
      _emptyRooms = DemoDataFactory.emptyRooms(query);
      _loadedEmptyRoomsQueryKey = query.cacheKey;
      _roomsFromCache = false;
      _roomsCachedAt = DateTime.now();
      _loadingRooms = false;
      if (forceRefresh) _markSynced();
      _safeNotify();
      return;
    }

    // Fast synchronous L1 RAM cache hit BEFORE any await: eliminates spinner
    // flash completely when switching back to any cached date or period!
    if (!forceRefresh && query.keyword.trim().isEmpty) {
      final memHit = cache.peekEmptyRoomsCache(query.cacheKey);
      if (memHit != null) {
        _emptyRooms = memHit.rooms;
        _loadedEmptyRoomsQueryKey = query.cacheKey;
        _roomsFromCache = true;
        _roomsCachedAt = memHit.cachedAt;
        _roomsError = null;
        _loadingRooms = false;
        _safeNotify();
        return;
      }

      // L2 disk cache check
      final cached = await cache.loadEmptyRoomsCache(query.cacheKey);
      if (seq != _emptyRoomsRequestSeq) return;
      if (cached != null) {
        _emptyRooms = cached.rooms;
        _loadedEmptyRoomsQueryKey = query.cacheKey;
        _roomsFromCache = true;
        _roomsCachedAt = cached.cachedAt;
        _roomsError = null;
        _loadingRooms = false;
        _safeNotify();
        return;
      }
    }

    if (seq != _emptyRoomsRequestSeq) return;
    _loadingRooms = true;
    _safeNotify();

    // Never let room filter metadata block the live empty-room request.
    if (_roomFilters.isEmpty) {
      unawaited(_syncRoomFiltersInternal().catchError((_) {}));
    }

    try {
      final fetched = await client.fetchEmptyRooms(query);
      // Always persist fetched result to local cache for future instant switches,
      // even if the user has already switched to another date/period.
      if (query.keyword.trim().isEmpty) {
        await cache.saveEmptyRoomsCache(query.cacheKey, fetched);
      }
      final mergedCatalog = await cache.mergeAllRoomsCatalog(fetched);
      if (!_disposed) {
        _allRoomsCatalog = mergedCatalog;
      }
      if (seq != _emptyRoomsRequestSeq) return;

      _emptyRooms = fetched;
      _loadedEmptyRoomsQueryKey = query.cacheKey;
      _roomsFromCache = false;
      _roomsCachedAt = DateTime.now();
      _roomsError = null;
      _markSynced();
    } on CaptchaRequiredException catch (e) {
      if (seq != _emptyRoomsRequestSeq) return;
      final creds = await vault.loadCredentials();
      if (seq != _emptyRoomsRequestSeq) return;
      if (creds != null) {
        _pendingCaptcha = PendingCaptchaChallenge(
          message: '查询空教室触发续登验证码',
          csrfToken: e.csrfToken,
          imageBytes: e.captchaImage,
          studentId: creds.studentId,
          password: creds.password,
          rememberCredentials: creds.autoLogin,
        );
      }
      _roomsError = '需要输入一次验证码完成续登';
    } catch (e) {
      if (seq != _emptyRoomsRequestSeq) return;
      _roomsError = e is JwxtException ? e.message : '查询空教室失败：$e';
    } finally {
      if (seq == _emptyRoomsRequestSeq) {
        _loadingRooms = false;
        _safeNotify();
      }
    }
  }

  /// Silently prefetches a single adjacent uncached empty-room slot into local
  /// cache without mutating UI state, so tapping the next period is instant.
  Future<void> prefetchEmptyRoomSlot(EmptyRoomQuery query) async {
    if (_disposed || _isDemoMode || _loadingRooms) return;
    if (query.keyword.trim().isNotEmpty) return;
    if (cache.peekEmptyRoomsCache(query.cacheKey) != null) return;
    final diskHit = await cache.loadEmptyRoomsCache(query.cacheKey);
    if (diskHit != null || _disposed || _loadingRooms) return;
    final startSeq = _emptyRoomsRequestSeq;
    try {
      final fetched = await client.fetchEmptyRooms(query);
      if (_disposed) return;
      // Save regardless so switching there later is instant.
      await cache.saveEmptyRoomsCache(query.cacheKey, fetched);
      if (startSeq == _emptyRoomsRequestSeq && !_disposed) {
        _allRoomsCatalog = await cache.mergeAllRoomsCatalog(fetched);
      }
    } catch (_) {}
  }

  static const List<List<int>> _roomProbeBlocks = [
    [1, 2],
    [3, 4],
    [5],
    [6, 7],
    [8, 9],
    [10, 11],
  ];

  final Map<String, Future<RoomScheduleData>> _inFlightRoomSchedules = {};

  bool _matchesRoom(EmptyRoomItem a, EmptyRoomItem b) {
    if (a.roomId.isNotEmpty && a.roomId == b.roomId) return true;
    if (a.roomCode.isNotEmpty && a.roomCode == b.roomCode) return true;
    if (a.roomName == b.roomName) return true;
    final normA = EmptyRoomItem.normalizeForSearch(a.roomName);
    final normB = EmptyRoomItem.normalizeForSearch(b.roomName);
    return normA.isNotEmpty && normA == normB;
  }

  /// Resolves a classroom name (e.g. from a [CourseItem]) against cached
  /// campus rooms (`allRoomsCatalog` ∪ `emptyRooms`), falling back to a clean
  /// synthetic [EmptyRoomItem] so venue schedule queries always succeed.
  EmptyRoomItem resolveRoomByName(
    String rawRoomName, {
    String campus = '',
  }) {
    final trimmed = rawRoomName.trim();
    if (trimmed.isEmpty) {
      return EmptyRoomItem(
        roomCode: '',
        roomName: '',
        building: '',
        campus: campus,
      );
    }

    final candidates = <EmptyRoomItem>[
      ..._allRoomsCatalog,
      ..._emptyRooms,
    ];
    final lower = trimmed.toLowerCase();
    final norm = EmptyRoomItem.normalizeForSearch(trimmed);

    // Pass 1: exact name/code match
    for (final r in candidates) {
      if (r.roomName.trim().toLowerCase() == lower ||
          (r.roomCode.isNotEmpty && r.roomCode.trim().toLowerCase() == lower)) {
        return r;
      }
    }

    // Pass 2: normalized exact / canonical key match (handles e.g. "1号楼 302" vs "1号楼302")
    if (norm.isNotEmpty) {
      for (final r in candidates) {
        if (EmptyRoomItem.normalizeForSearch(r.roomName) == norm ||
            r.canonicalSearchKey == norm ||
            (r.roomCode.isNotEmpty &&
                EmptyRoomItem.normalizeForSearch(r.roomCode) == norm)) {
          return r;
        }
      }
    }

    // Pass 3: high-confidence searchMatchRank == 0 or unique prefix rank == 1
    EmptyRoomItem? best;
    int bestRank = 99;
    for (final r in candidates) {
      final rank = r.searchMatchRank(trimmed);
      if (rank >= 0 && rank < bestRank) {
        bestRank = rank;
        best = r;
        if (rank == 0) break;
      }
    }
    if (best != null && bestRank <= 1) {
      return best;
    }

    // Fallback synthetic item preserving full roomName for live JWXT probe
    final synth = EmptyRoomItem(
      roomCode: trimmed,
      roomName: trimmed,
      building: '',
      campus: campus,
    );
    final inferredBldg = synth.buildingGroupKey == 'other'
        ? ''
        : '${synth.buildingGroupKey}号教学楼';
    return EmptyRoomItem(
      roomCode: trimmed,
      roomName: trimmed,
      building: inferredBldg,
      campus: campus,
    );
  }

  /// Resolves a [CourseItem]'s room, optionally loading the full campus catalog
  /// once if it isn't hydrated yet so seat counts & internal `cd_id` populate.
  Future<EmptyRoomItem> resolveRoomForCourse(CourseItem course) async {
    final initial = resolveRoomByName(course.room, campus: course.campus);
    if (initial.roomId.isNotEmpty || _isDemoMode || course.room.trim().isEmpty) {
      return initial;
    }
    if (_allRoomsCatalog.isEmpty && !_catalogFetchedThisSession) {
      await ensureAllRoomsCatalogLoaded();
      return resolveRoomByName(course.room, campus: course.campus);
    }
    return initial;
  }

  /// Synthesizes a room's day occupancy synchronously (0ms!) if all 6 period
  /// blocks are already hot in L1 empty-rooms cache.
  RoomScheduleData? _synthesizeRoomScheduleFromL1({
    required EmptyRoomItem room,
    required AcademicTerm term,
    required int week,
    required int dayOfWeek,
  }) {
    final occupied = <RoomScheduleEntry>[];
    for (final block in _roomProbeBlocks) {
      final slotKey = EmptyRoomQuery(
        xnm: term.xnm,
        xqm: term.xqm,
        week: week,
        dayOfWeek: dayOfWeek,
        periods: block.toSet(),
      ).cacheKey;
      final hit = cache.peekEmptyRoomsCache(slotKey);
      if (hit == null) return null;
      final isFree = hit.rooms.any((r) => _matchesRoom(room, r));
      if (!isFree) {
        occupied.add(
          RoomScheduleEntry(
            dayOfWeek: dayOfWeek,
            startPeriod: block.first,
            endPeriod: block.last,
            courseName: '有课 / 已占用',
            weeksText: '第$week周',
            weeks: {week},
            isStatusOnly: true,
          ),
        );
      }
    }
    return RoomScheduleData(
      roomKey: room.roomId.isNotEmpty ? room.roomId : room.roomCode,
      roomName: room.roomName,
      xnm: term.xnm,
      xqm: term.xqm,
      week: week,
      entries: occupied,
      isOccupancyProbe: true,
      syncedAt: DateTime.now(),
    );
  }

  /// Synchronous L1 memory cache peek for instant zero-jank room detail sheet open.
  RoomScheduleData? peekRoomSchedule({
    required EmptyRoomItem room,
    required int week,
    required int dayOfWeek,
    bool fullWeek = false,
  }) {
    if (_isDemoMode) return null;
    final term = _selectedTerm;
    final roomId = room.roomId.isNotEmpty ? room.roomId : room.roomCode;
    final scope = fullWeek ? 'all' : 'd$dayOfWeek';
    final cacheKey = '${term.xnm}_${term.xqm}_w${week}_${scope}_$roomId';
    final direct = cache.peekRoomSchedule(cacheKey) ??
        (!fullWeek
            ? cache.peekRoomSchedule(
                '${term.xnm}_${term.xqm}_w${week}_all_$roomId',
              )
            : null);
    if (direct != null) return direct;
    if (!fullWeek) {
      return _synthesizeRoomScheduleFromL1(
        room: room,
        term: term,
        week: week,
        dayOfWeek: dayOfWeek,
      );
    }
    return null;
  }

  /// Loads a classroom's Venue Timetable (场地课表), matching empty-room switch
  /// speed via L1/L2 cache synthesis, single-flight deduplication, and skipping
  /// already-cached period blocks.
  Future<RoomScheduleData> loadRoomSchedule({
    required EmptyRoomItem room,
    required int week,
    required int dayOfWeek,
    bool fullWeek = false,
    bool forceRefresh = false,
  }) async {
    final term = _selectedTerm;
    final roomId = room.roomId.isNotEmpty ? room.roomId : room.roomCode;
    final scope = fullWeek ? 'all' : 'd$dayOfWeek';
    final cacheKey = '${term.xnm}_${term.xqm}_w${week}_${scope}_$roomId';

    if (_isDemoMode) {
      return DemoDataFactory.roomSchedule(
        room,
        xnm: term.xnm,
        xqm: term.xqm,
        week: week,
        dayOfWeek: dayOfWeek,
      );
    }

    if (!forceRefresh) {
      final cached = await cache.loadRoomSchedule(cacheKey);
      if (cached != null) return cached;
      // Also reuse full-week cache for single-day lookups
      if (!fullWeek) {
        final fullCached = await cache.loadRoomSchedule(
          '${term.xnm}_${term.xqm}_w${week}_all_$roomId',
        );
        if (fullCached != null) return fullCached;
      }

      // Join any identical in-flight prefetch/load instead of firing duplicate HTTP calls
      final pending = _inFlightRoomSchedules[cacheKey];
      if (pending != null) return pending;
    }

    Future<RoomScheduleData> run() async {
      // Reuse any empty-room period blocks already in L1/L2 disk cache so we
      // only send HTTP probes for truly missing blocks (0–5 instead of 6!).
      Map<String, bool>? knownBlockFree;
      if (!forceRefresh && !fullWeek) {
        final map = <String, bool>{};
        for (final block in _roomProbeBlocks) {
          final slotKey = EmptyRoomQuery(
            xnm: term.xnm,
            xqm: term.xqm,
            week: week,
            dayOfWeek: dayOfWeek,
            periods: block.toSet(),
          ).cacheKey;
          final hit = cache.peekEmptyRoomsCache(slotKey) ??
              await cache.loadEmptyRoomsCache(slotKey);
          if (hit != null) {
            map['${dayOfWeek}_${block.join(',')}'] =
                hit.rooms.any((r) => _matchesRoom(room, r));
          }
        }
        if (map.isNotEmpty) {
          knownBlockFree = map;
        }
        // All 6 period blocks already cached -> instant 0-network synthesis!
        if (map.length == _roomProbeBlocks.length) {
          final occupied = <RoomScheduleEntry>[];
          for (final block in _roomProbeBlocks) {
            final isFree = map['${dayOfWeek}_${block.join(',')}'] ?? true;
            if (!isFree) {
              occupied.add(
                RoomScheduleEntry(
                  dayOfWeek: dayOfWeek,
                  startPeriod: block.first,
                  endPeriod: block.last,
                  courseName: '有课 / 已占用',
                  weeksText: '第$week周',
                  weeks: {week},
                  isStatusOnly: true,
                ),
              );
            }
          }
          final synthesized = RoomScheduleData(
            roomKey: roomId,
            roomName: room.roomName,
            xnm: term.xnm,
            xqm: term.xqm,
            week: week,
            entries: occupied,
            isOccupancyProbe: true,
            syncedAt: DateTime.now(),
          );
          await cache.saveRoomSchedule(cacheKey, synthesized);
          return synthesized;
        }
      }

      final data = await client.fetchRoomSchedule(
        room: room,
        xnm: term.xnm,
        xqm: term.xqm,
        week: week,
        dayOfWeek: dayOfWeek,
        fullWeek: fullWeek,
        knownBlockFree: knownBlockFree,
      );
      await cache.saveRoomSchedule(cacheKey, data);
      return data;
    }

    final future = run();
    _inFlightRoomSchedules[cacheKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightRoomSchedules[cacheKey], future)) {
        _inFlightRoomSchedules.remove(cacheKey);
      }
    }
  }

  /// Gently prefetches a room's adjacent weekday schedule so tapping days in
  /// [RoomDetailSheet] feels instantaneous.
  Future<void> prefetchRoomSchedule({
    required EmptyRoomItem room,
    required int week,
    required int dayOfWeek,
  }) async {
    if (_disposed || _isDemoMode) return;
    if (peekRoomSchedule(room: room, week: week, dayOfWeek: dayOfWeek) != null) {
      return;
    }
    try {
      await loadRoomSchedule(
        room: room,
        week: week,
        dayOfWeek: dayOfWeek,
        forceRefresh: false,
      );
    } catch (_) {}
  }

  /// Ensures the campus-wide classroom catalog (ALL rooms) is populated for search.
  Future<void> ensureAllRoomsCatalogLoaded({bool forceRefresh = false}) async {
    if (_isDemoMode) return;
    if (_catalogFetchedThisSession && !forceRefresh && _allRoomsCatalog.isNotEmpty) {
      return;
    }
    try {
      final all = await client.fetchAllRoomsCatalog(
        xnm: _selectedTerm.xnm,
        xqm: _selectedTerm.xqm,
      );
      if (all.isNotEmpty) {
        _allRoomsCatalog = await cache.mergeAllRoomsCatalog(all);
        _catalogFetchedThisSession = true;
        notifyListeners();
      }
    } catch (_) {}
  }

  // Second Class (中青二课) & Campus Card actions
  Future<void> saveZq2keSession({
    required String token,
    required Map<String, dynamic> localStorage,
  }) async {
    _zq2keToken = token;
    _secondClassError = null;
    await vault.saveZq2keSession(token: token, localStorage: localStorage);
    notifyListeners();
    await syncSecondClass();
  }

  Future<void> syncSecondClass() async {
    if (_isDemoMode) {
      _secondClass = DemoDataFactory.secondClass();
      _markSynced();
      notifyListeners();
      return;
    }
    final token = _zq2keToken ?? await vault.loadZq2keToken();
    if (token == null || token.isEmpty) return;

    _loadingSecondClass = true;
    _secondClassError = null;
    notifyListeners();

    try {
      final storage = await vault.loadZq2keStorage();
      final stuNo = Zq2keClient.extractStudentNoFromStorage(storage);
      final data = await zq2keClient.fetchDashboard(
        token,
        studentNoHint: stuNo.isNotEmpty ? stuNo : (_profile?.studentId ?? ''),
      );
      _secondClass = data;
      await cache.saveSecondClass(data);
      _markSynced();
    } on Zq2keAuthExpiredException catch (e) {
      _secondClassError = e.message;
    } catch (e) {
      _secondClassError = '二课数据同步失败';
    } finally {
      _loadingSecondClass = false;
      notifyListeners();
    }
  }

  /// Live-fetches credit source records for a specific 中青二课 category (`必修`/`选修` or child).
  Future<List<SecondClassRecord>?> fetchSecondClassCategoryRecords({
    required String categoryId,
    int? bizType,
  }) async {
    if (_isDemoMode || categoryId.trim().isEmpty) return null;
    final token = _zq2keToken ?? await vault.loadZq2keToken();
    if (token == null || token.isEmpty) return null;
    try {
      return await zq2keClient.fetchCategoryRecords(
        token,
        categoryId: categoryId,
        bizType: bizType,
      );
    } on Zq2keAuthExpiredException catch (e) {
      _secondClassError = e.message;
      notifyListeners();
      return null;
    } catch (_) {
      return null;
    }
  }

  Set<String> get _activeCalendarPaths => _schoolCalendars
      .map((c) => c.localImagePath)
      .where((p) => p.isNotEmpty)
      .toSet();

  Set<String> get _activeCetPaths => {
        for (final s in _cetData.scores) ...[
          if (s.reportImagePath.isNotEmpty) s.reportImagePath,
          if (s.reportPdfPath.isNotEmpty) s.reportPdfPath,
        ],
      };

  /// Merges scraped CET-4/CET-6 historical scores & exam arrangements and persists offline.
  Future<void> mergeCetData({
    List<CetScoreRecord>? scores,
    List<CetExamSchedule>? exams,
  }) async {
    _cetData = _cetData.mergeWith(
      incomingScores: scores,
      incomingExams: exams,
    );
    await cache.saveCetData(_cetData);
    unawaited(
      cache.pruneOrphanFiles(
        subdirName: 'cet_reports',
        activePaths: _activeCetPaths,
      ),
    );
    _markSynced();
    _safeNotify();
  }

  Future<void> updateCetScoreRecord(CetScoreRecord updated) async {
    _cetData = _cetData.updateScoreRecord(updated);
    await cache.saveCetData(_cetData);
    unawaited(
      cache.pruneOrphanFiles(
        subdirName: 'cet_reports',
        activePaths: _activeCetPaths,
      ),
    );
    _safeNotify();
  }

  /// Incrementally scrapes `https://jiaowu.hbwe.edu.cn/xl.htm` and caches any
  /// newly published school calendar images locally on disk.
  Future<int> syncSchoolCalendars({bool force = false}) async {
    if (_isDemoMode) return 0;
    if (_loadingCalendars) return 0;

    _loadingCalendars = true;
    _calendarsError = null;
    notifyListeners();

    try {
      final result = await calendarService.syncCalendars(
        existing: _schoolCalendars,
        allowBadCert: _allowBadCert,
      );
      _schoolCalendars = result.items;
      await cache.saveSchoolCalendars(_schoolCalendars);
      unawaited(
        cache.pruneOrphanFiles(
          subdirName: 'school_calendars',
          activePaths: _activeCalendarPaths,
        ),
      );
      if (_schoolCalendars.isEmpty && force) {
        _calendarsError = '未在官网解析到校历图片，可点「官网网页抓取」';
      }
      return result.newlyAdded;
    } catch (_) {
      if (force || _schoolCalendars.isEmpty) {
        _calendarsError = '校历获取失败，可点「官网网页抓取」';
      }
      return 0;
    } finally {
      _loadingCalendars = false;
      notifyListeners();
    }
  }

  /// Saves a school calendar image captured from the WebView crawler/fallback.
  Future<bool> saveCapturedSchoolCalendarImage({
    required List<int> bytes,
    required String title,
    required String articleUrl,
    required String imageUrl,
    String academicYearHint = '',
    String semesterHint = '',
    int domIndex = 0,
  }) async {
    final item = await calendarService.saveCapturedImageBytes(
      bytes: bytes,
      title: title,
      articleUrl: articleUrl,
      imageUrl: imageUrl,
      academicYearHint: academicYearHint,
      semesterHint: semesterHint,
      domIndex: domIndex,
    );
    if (item == null) return false;
    final list = List<SchoolCalendarItem>.from(_schoolCalendars)..add(item);
    _schoolCalendars = SchoolCalendarService.deduplicateCalendars(list);
    _calendarsError = null;
    await cache.saveSchoolCalendars(_schoolCalendars);
    unawaited(
      cache.pruneOrphanFiles(
        subdirName: 'school_calendars',
        activePaths: _activeCalendarPaths,
      ),
    );
    _safeNotify();
    return true;
  }

  // Schedule & UI Customization actions (custom presets persist across season switches!)
  Future<void> switchSeason(ScheduleSeason season) async {
    if (season == ScheduleSeason.custom) {
      if (_scheduleConfig.customPresets.isNotEmpty) {
        _scheduleConfig = _scheduleConfig
            .activateCustomPreset(_scheduleConfig.customPresets.first.id);
      }
    } else {
      _scheduleConfig = _scheduleConfig.switchToBuiltIn(season);
    }
    await vault.setScheduleConfig(_scheduleConfig);
    notifyListeners();
  }

  Future<void> activateCustomPreset(String presetId) async {
    _scheduleConfig = _scheduleConfig.activateCustomPreset(presetId);
    await vault.setScheduleConfig(_scheduleConfig);
    notifyListeners();
  }

  Future<void> saveCustomPreset({
    String? id,
    required String name,
    required List<ClassPeriodTime> periods,
  }) async {
    _scheduleConfig = _scheduleConfig.upsertCustomPreset(
      id: id,
      name: name,
      periods: periods,
    );
    await vault.setScheduleConfig(_scheduleConfig);
    notifyListeners();
  }

  Future<void> deleteCustomPreset(String presetId) async {
    _scheduleConfig = _scheduleConfig.deleteCustomPreset(presetId);
    await vault.setScheduleConfig(_scheduleConfig);
    notifyListeners();
  }

  Future<void> saveCustomSchedule(List<ClassPeriodTime> periods) async {
    final activePreset = _scheduleConfig.activeCustomPreset;
    await saveCustomPreset(
      id: activePreset?.id,
      name: activePreset?.name ??
          '自定义${_scheduleConfig.customPresets.length + 1}',
      periods: periods,
    );
  }

  Future<void> updateUiPreferences(UiPreferences next) async {
    _uiPrefs = next;
    await vault.setUiPreferences(next);
    notifyListeners();
  }

  // Server & Security actions
  Future<void> updateServerConfig({
    required String baseUrl,
    required bool allowBadCert,
  }) async {
    await vault.setBaseUrl(baseUrl);
    await vault.setAllowBadCert(allowBadCert);
    _baseUrl = await vault.getBaseUrl();
    _allowBadCert = allowBadCert;
    await client.updateConfig(baseUrl: _baseUrl, allowBadCert: _allowBadCert);
    notifyListeners();
  }

  Future<void> updateTermStartDate(DateTime date) async {
    await vault.setTermStartMonday(date);
    _termStartMonday = await vault.getTermStartMonday();
    notifyListeners();
  }

  /// Toggles silent auto-relogin WITHOUT deleting saved encrypted credentials
  /// (so switching off and back on preserves seamless recovery; only explicit
  /// logout clears credentials). Returns `true` if saved credentials are present.
  Future<bool> setAutoLoginEnabled(bool enabled) async {
    _autoLoginEnabled = enabled;
    await vault.setAutoLogin(enabled);
    if (enabled) {
      _savedCredentials = await vault.loadCredentials();
      await vault.clearLastAutoReloginDate();
      client.resetDailyAutoReloginMemory();
    }
    _safeNotify();
    return _savedCredentials != null && _savedCredentials!.isComplete;
  }

  Future<int> computeClearableCacheBytes() => cache.computeClearableCacheBytes(
        activeCalendarPaths: _activeCalendarPaths,
        activeCetPaths: _activeCetPaths,
      );

  /// Safely clears temporary caches (empty rooms, venue schedules, WebView cache,
  /// and unreferenced orphan files) while keeping login, timetable, CET, and calendars.
  Future<void> clearTemporaryCache() async {
    await cache.clearTemporaryCache(
      activeCalendarPaths: _activeCalendarPaths,
      activeCetPaths: _activeCetPaths,
    );
    _allRoomsCatalog = const [];
    _catalogFetchedThisSession = false;
    _safeNotify();
  }

  Future<void> clearLocalCache() async {
    await cache.clearAllCache();
    _safeNotify();
  }

  Future<void> logout({bool clearCredentials = true}) async {
    await client.clearCookies();
    await vault.clearLastAutoReloginDate();
    client.resetDailyAutoReloginMemory();
    if (clearCredentials) {
      await vault.clearCredentials();
      _savedCredentials = null;
    }
    await cache.clearAllCache();
    _isAuthenticated = false;
    _isDemoMode = false;
    _profile = null;
    _timetable = null;
    _grades = const [];
    _exams = const [];
    _cetData = const CetData();
    _emptyRooms = const [];
    _emptyRoomsRequestSeq++;
    _activeEmptyRoomsQueryKey = null;
    _loadedEmptyRoomsQueryKey = null;
    _syncPhase = SyncPhase.idle;
    _syncMessage = null;
    _pendingCaptcha = null;
    notifyListeners();
  }
}
