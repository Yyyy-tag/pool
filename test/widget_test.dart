import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hbwe_jwxt/core/app_theme.dart';
import 'package:hbwe_jwxt/core/constants.dart';
import 'package:hbwe_jwxt/models/models.dart';
import 'package:hbwe_jwxt/services/app_update_service.dart';
import 'package:hbwe_jwxt/services/hub_cloud_service.dart';
import 'package:hbwe_jwxt/services/secure_vault.dart';
import 'package:hbwe_jwxt/state/app_controller.dart';
import 'package:hbwe_jwxt/ui/screens/login_screen.dart';
import 'package:hbwe_jwxt/ui/screens/main_shell.dart';
import 'package:hbwe_jwxt/ui/widgets/shuichi_hub_button.dart';
import 'package:hbwe_jwxt/ui/widgets/shuichi_refresh_wrapper.dart';
import 'package:hbwe_jwxt/ui/widgets/shuichi_toast.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      '水池 v2.1.17 UI: 冷启动懒加载页签, 课表视图持久化, 空教室搜索与弹窗流畅度, 作息|校历左右滑动, CET排版与详情报告单, TGS矢量动态头像, 清理缓存, 水池中心 & OIIA cat',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final oiiaCalls = <String>[];
    const oiiaChannel = MethodChannel('cn.edu.hbwe.shuichi/oiia');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(oiiaChannel, (call) async {
      oiiaCalls.add(call.method);
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(oiiaChannel, null);
    });

    SharedPreferences.setMockInitialValues({});
    final controller = AppController();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: AnimatedBuilder(
          animation: controller,
          builder: (_, _) => controller.isAuthenticated
              ? MainShell(controller: controller)
              : LoginScreen(controller: controller),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('水池'), findsOneWidget);

    final demoBtn = find.text('离线体验演示');
    await tester.ensureVisible(demoBtn);
    await tester.tap(demoBtn);
    await tester.pumpAndSettle();

    Finder navTab(String label) => find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        );

    // Tab 1 (课表): verify cold-start lazy tab mounting (unvisited Profile/OIIA cat NOT mounted on frame 1!),
    // 周课表 <-> 今日日程 toggle persists to uiPrefs, and 学期第 1 周 inside 课表设置
    expect(find.byKey(const ValueKey('oiia_cat_easter_egg')), findsNothing);
    expect(find.byType(ShuichiHubButton), findsOneWidget);
    final timetableHubRect = tester.getRect(find.byType(ShuichiHubButton));
    expect(find.text('池'), findsOneWidget);
    expect(controller.uiPrefs.timetableAgendaMode, isFalse);
    await tester.tap(find.byIcon(Icons.view_agenda_outlined));
    await tester.pumpAndSettle();
    expect(controller.uiPrefs.timetableAgendaMode, isTrue);
    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();
    expect(controller.uiPrefs.timetableAgendaMode, isFalse);

    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    expect(find.text('学期第 1 周'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Test new haptic live week slider sheet on Timetable
    final curWeek = controller.currentTeachingWeek.clamp(1, 20);
    await tester.tap(find.text('第$curWeek周'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('week_slider_control')), findsOneWidget);
    final nextBtn = find.byIcon(Icons.add_rounded);
    final prevBtn = find.byIcon(Icons.remove_rounded);
    await tester.tap(curWeek < 20 ? nextBtn : prevBtn);
    await tester.pumpAndSettle();
    expect(oiiaCalls.where((m) => m == 'tickVibrate').length, greaterThanOrEqualTo(1));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Tab 2: Empty Rooms — same exact 「池」 Rect + 64px vertical period rail + toast below weekday bar
    await tester.tap(navTab('空教室'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(ShuichiHubButton)), timetableHubRect);
    final syncSlot = tester.widget<Positioned>(
      find.byKey(const ValueKey('sync_status_bar_slot')),
    );
    expect(syncSlot.top, greaterThanOrEqualTo(86.0));
    expect(syncSlot.left, 64.0);
    expect(
      tester.getSize(find.byKey(const ValueKey('empty_room_period_rail'))).width,
      64.0,
    );
    expect(find.text('1-2'), findsNothing);
    expect(find.text('10-11'), findsNothing);
    expect(find.text('08:00'), findsNothing);
    expect(find.text('10'), findsAtLeastNWidgets(1));
    expect(find.text('11'), findsAtLeastNWidgets(1));

    // Swipe weekday bar left to next week -> rooms stay unchanged until a day is tapped!
    // Also verify top-right 「池」 button stays at the EXACT same pixel Rect (no squeezing!)
    final initialRoomsCount = controller.emptyRooms.length;
    await tester.drag(
      find.byKey(const ValueKey('empty_room_weekday_pager')),
      const Offset(-280, 0),
    );
    await tester.pumpAndSettle();
    expect(controller.emptyRooms.length, initialRoomsCount);
    expect(tester.getRect(find.byType(ShuichiHubButton)), timetableHubRect);

    // Expand an animated wing card ("A栋") and confirm rooms appear smoothly
    await tester.tap(find.text('A栋').first);
    await tester.pumpAndSettle();
    expect(find.text('A栋103'), findsOneWidget);

    // Sequential prefix search: "4b4" -> 4号楼B栋401 first;
    // pressing keyboard Search MUST keep search open, and tapping a room then tapping
    // the search box again MUST also keep search open!
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '4b4');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('4号楼B栋401'), findsOneWidget);
    expect(find.text('4号楼B栋402'), findsOneWidget);
    // Open room detail sheet from search results, close it, then tap search box again
    await tester.tap(find.text('4号楼B栋401'));
    await tester.pumpAndSettle();
    expect(find.textContaining('场地课表'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('4号楼B栋401'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // Tab 3: Swipeable 学业 — grade-based term, CET-4/CET-6 best & history, unified 172px banners
    await tester.tap(navTab('学业'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(ShuichiHubButton)), timetableHubRect);
    expect(find.text('平均绩点 GPA'), findsOneWidget);
    expect(find.text('英语四六级'), findsOneWidget);
    expect(find.text('548'), findsOneWidget);
    expect(find.text('486'), findsOneWidget);
    expect(find.text('2025年12月'), findsOneWidget);
    // Open CET-4 detail sheet and verify sub-scores + 电子成绩报告单 section
    await tester.tap(find.text('548'));
    await tester.pumpAndSettle();
    expect(find.text('分项成绩'), findsOneWidget);
    expect(find.text('188'), findsOneWidget);
    expect(find.text('195'), findsOneWidget);
    expect(find.text('165'), findsOneWidget);
    expect(find.text('电子成绩报告单'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(
      find.text(controller.formatTerm(controller.gradesTerm)),
      findsOneWidget,
    );
    final gradesBanner = find
        .ancestor(
          of: find.text('平均绩点 GPA'),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color == AppTheme.bannerGrades,
          ),
        )
        .first;
    final gradesHeight = tester.getSize(gradesBanner).height;
    expect(gradesHeight, closeTo(AppTheme.heroBannerHeight, 0.5));

    // Swipe Grades -> Exams via Academics PageView (drag on banner to avoid horizontal chip strip)
    await tester.drag(gradesBanner, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('下一场考试'), findsOneWidget);
    expect(find.text('全国大学英语六级笔试 (CET-6)'), findsAtLeastNWidgets(1));
    final examsBanner = find
        .ancestor(
          of: find.textContaining('下一场考试'),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color == AppTheme.bannerExams,
          ),
        )
        .first;
    final examsHeight = tester.getSize(examsBanner).height;
    expect(examsHeight, closeTo(AppTheme.heroBannerHeight, 0.5));

    // Tab 4: 中青二课 — same exact 「池」 Rect + 172px banner + 「我的」 instead of 「重新登录」
    await tester.tap(navTab('二课'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(ShuichiHubButton)), timetableHubRect);
    expect(find.text('重新登录'), findsNothing);
    expect(find.text('4.3'), findsOneWidget);
    final secondClassBanner = find
        .ancestor(
          of: find.text('4.3'),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color ==
                    AppTheme.bannerSecondClass,
          ),
        )
        .first;
    expect(
      find.descendant(of: secondClassBanner, matching: find.text('我的')),
      findsOneWidget,
    );
    final secondClassHeight = tester.getSize(secondClassBanner).height;
    expect(secondClassHeight, closeTo(AppTheme.heroBannerHeight, 0.5));

    await tester.tap(find.text('必修'));
    await tester.pumpAndSettle();
    expect(find.text('学分明细'), findsOneWidget);
    expect(find.text('参加文艺类竞赛'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Tab 5: 我的 — same exact 「池」 Rect, open Hub sheet, verify 二课原版网页 & OIIA cat
    // Helper for bounded frames once ProfileScreen's continuously looping animated WebP avatar is visible
    Future<void> pumpFrames([int count = 14]) async {
      for (int i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 55));
      }
    }

    await tester.tap(navTab('我的'));
    await pumpFrames();
    expect(tester.getRect(find.byType(ShuichiHubButton)), timetableHubRect);
    expect(find.text('校园卡'), findsNothing);
    expect(find.text('教务原版网页'), findsOneWidget);
    expect(find.text('二课原版网页'), findsOneWidget);
    expect(find.text('作息与校历'), findsOneWidget);
    expect(find.text('清理缓存'), findsOneWidget);
    // 学期第 1 周 moved to 课表设置; redundant 每日最多一次 subtitle removed
    expect(find.text('学期第 1 周'), findsNothing);
    expect(find.text('每日最多一次'), findsNothing);

    // Open 动态头像 picker and switch to duck_2 (triggers crisp tickVibrate haptic)
    final ticksBeforeAvatar =
        oiiaCalls.where((m) => m == 'tickVibrate').length;
    await tester.tap(find.byKey(const ValueKey('profile_dynamic_avatar')));
    await pumpFrames();
    expect(find.text('动态头像'), findsOneWidget);
    expect(find.text('表情'), findsOneWidget);
    expect(find.text('鸭子'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('avatar_opt_duck_2')));
    await pumpFrames();
    expect(controller.uiPrefs.avatarId, 'duck_2');
    expect(
      oiiaCalls.where((m) => m == 'tickVibrate').length,
      greaterThanOrEqualTo(ticksBeforeAvatar + 2),
    );

    // Open 作息与校历 and verify left/right swipeable 作息时间 | 学校校历 PageView
    await tester.tap(find.text('作息与校历'));
    await pumpFrames();
    expect(find.text('作息时间'), findsOneWidget);
    expect(find.text('学校校历'), findsOneWidget);
    expect(find.text('冬季作息'), findsOneWidget);
    await tester.drag(
      find.byKey(const ValueKey('schedule_calendar_pager')),
      const Offset(-320, 0),
    );
    await pumpFrames();
    expect(find.text('暂无已缓存校历'), findsOneWidget);
    expect(find.text('官网网页抓取'), findsOneWidget);
    // Swipe right back to 作息时间
    await tester.drag(
      find.byKey(const ValueKey('schedule_calendar_pager')),
      const Offset(320, 0),
    );
    await pumpFrames();
    expect(find.text('冬季作息'), findsOneWidget);
    await tester.pageBack();
    await pumpFrames();

    // Tap 「池」 button to open 水池中心 sheet
    await tester.tap(find.byType(ShuichiHubButton));
    await pumpFrames();
    expect(find.text('GitHub 开源仓库'), findsOneWidget);
    expect(find.text('问题反馈与建议'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('复制诊断日志'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await pumpFrames();

    final catFinder = find.byKey(const ValueKey('oiia_cat_easter_egg'));
    await tester.ensureVisible(catFinder);
    await pumpFrames();
    expect(catFinder, findsOneWidget);

    await tester.tap(catFinder);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(catFinder);
    await tester.pump(const Duration(milliseconds: 260));
    expect(oiiaCalls.where((m) => m == 'playWu').length, 2);

    final versionFinder = find.text('水池 v${JwxtConstants.appVersion}');
    await tester.ensureVisible(versionFinder);
    await pumpFrames(3);
    expect(versionFinder, findsOneWidget);
  });

  testWidgets(
      'ShuichiRefreshWrapper: vibrates when armed, locks page on pull & cancel, shows 已同步 then retracts cleanly',
      (WidgetTester tester) async {
    final haptics = <String>[];
    const channel = MethodChannel('cn.edu.hbwe.shuichi/oiia');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      haptics.add(call.method);
      return true;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final scrollCtrl = ScrollController();
    addTearDown(scrollCtrl.dispose);
    int refreshCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ShuichiRefreshWrapper(
            onRefresh: () async {
              refreshCount++;
            },
            child: ListView.builder(
              controller: scrollCtrl,
              itemCount: 30,
              itemBuilder: (_, i) => SizedBox(
                height: 60,
                child: Text('Item $i'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Pull down past armed -> push up to cancel -> release: page stationary, indicator cleared
    final gCancel = await tester.startGesture(const Offset(200, 200));
    await gCancel.moveBy(const Offset(0, 40));
    await tester.pump();
    expect(find.text('下拉刷新'), findsOneWidget);
    expect(scrollCtrl.offset, 0.0);

    await gCancel.moveBy(const Offset(0, 120));
    await tester.pump();
    expect(find.text('松手刷新'), findsOneWidget);
    expect(haptics.where((m) => m == 'refreshVibrate').length, 1);
    expect(scrollCtrl.offset, 0.0);

    await gCancel.moveBy(const Offset(0, -180));
    await tester.pump();
    expect(scrollCtrl.offset, 0.0);

    await gCancel.up();
    await tester.pumpAndSettle();
    expect(refreshCount, 0);
    expect(scrollCtrl.offset, 0.0);
    expect(find.text('下拉刷新'), findsNothing);
    expect(find.text('松手刷新'), findsNothing);
    expect(find.text('正在同步...'), findsNothing);
    expect(find.text('已同步'), findsNothing);
    expect(ShuichiRefreshCoordinator.pullOverlayActive.value, isFalse);

    // 2. Pull down past armed -> release -> 正在同步... -> 已同步 -> smooth upward retract to hidden
    final gRefresh = await tester.startGesture(const Offset(200, 200));
    await gRefresh.moveBy(const Offset(0, 160));
    await tester.pump();
    expect(find.text('松手刷新'), findsOneWidget);
    expect(haptics.where((m) => m == 'refreshVibrate').length, 2);

    await gRefresh.up();
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('正在同步...'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('已同步'), findsOneWidget);

    await tester.pumpAndSettle(const Duration(milliseconds: 1200));
    expect(refreshCount, 1);
    expect(scrollCtrl.offset, 0.0);
    expect(find.text('已同步'), findsNothing);
    expect(ShuichiRefreshCoordinator.pullOverlayActive.value, isFalse);

    // 3. Normal upward drag from top scrolls the page natively
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(scrollCtrl.offset, greaterThan(80.0));
  });

  testWidgets(
      'AppUpdateDialog: downloads in-app with progress, guides unknown-sources permission, and auto-installs on resume',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    bool permissionGranted = false;
    final nativeCalls = <String>[];
    const updaterChannel = MethodChannel('cn.edu.hbwe.shuichi/updater');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(updaterChannel, (call) async {
      nativeCalls.add(call.method);
      switch (call.method) {
        case 'canRequestPackageInstalls':
          return permissionGranted;
        case 'openInstallPermissionSettings':
          permissionGranted = true;
          return true;
        case 'installApk':
          if (!permissionGranted) {
            return {
              'status': 'permission_required',
              'message': '请先允许「水池」安装应用更新',
            };
          }
          return {'status': 'launched', 'message': ''};
        default:
          return null;
      }
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(updaterChannel, null);
    });

    final downloadGate = Completer<AppUpdateDownloadResult>();
    final fakeService = _MockDownloadUpdateService(
      downloadCompleter: downloadGate,
      updaterChannel: updaterChannel,
    );

    const release = AppReleaseInfo(
      version: '2.1.22',
      notes: '- 支持应用内直下更新\n- 自动唤起系统安装器',
      downloadUrl:
          'https://github.com/Yyyy-tag/pool/releases/download/v2.1.22/shuichi-v2.1.22.apk',
      mirrorUrl:
          'https://ghfast.top/https://github.com/Yyyy-tag/pool/releases/download/v2.1.22/shuichi-v2.1.22.apk',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showShuichiUpdateDialog(
                  ctx,
                  release,
                  updateService: fakeService,
                ),
                child: const Text('打开更新'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开更新'));
    await tester.pumpAndSettle();

    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('v2.1.22'), findsOneWidget);
    expect(find.text('立即更新'), findsOneWidget);

    // Start in-app download
    await tester.tap(find.text('立即更新'));
    await tester.pump();
    fakeService.emitProgress(
      const AppUpdateProgress(
        receivedBytes: 10 * 1024 * 1024,
        totalBytes: 20 * 1024 * 1024,
        bytesPerSecond: 3.5 * 1024 * 1024,
        routeLabel: '国内镜像加速',
      ),
    );
    await tester.pump();

    expect(find.text('正在下载 · 国内镜像加速'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    expect(find.text('取消下载'), findsOneWidget);

    // Complete download -> installApk reports permission_required
    downloadGate.complete(
      AppUpdateDownloadResult.success(
        filePath: '/tmp/shuichi-v2.1.22.apk',
        fileSize: 20 * 1024 * 1024,
        routeLabel: '国内镜像加速',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('前往授权'), findsOneWidget);
    expect(nativeCalls.contains('installApk'), isTrue);

    // Tap 前往授权 -> returns to app -> auto-resumes installApk
    await tester.tap(find.text('前往授权'));
    await tester.pumpAndSettle();
    expect(nativeCalls.contains('openInstallPermissionSettings'), isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(nativeCalls.where((m) => m == 'installApk').length, 2);
    expect(find.textContaining('下载完成'), findsOneWidget);
    expect(find.text('立即安装'), findsOneWidget);
  });

  testWidgets(
      'Hub red dot shows for unseen announcement/update, never auto-pops dialog, clears on open, and feedback toast stays visible above sheet without #id',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(ShuichiToast.dismiss);

    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path.endsWith('/api/v1/bootstrap')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'ok': true,
                  'latestRelease': {
                    'version': '2.9.0',
                    'buildNumber': 99,
                    'notes': '新版本体验优化',
                    'downloadUrl':
                        'https://github.com/Yyyy-tag/pool/releases/download/v2.9.0/shuichi-v2.9.0.apk',
                  },
                  'announcement': {
                    'id': 'ann_999',
                    'title': '新学期通知',
                    'body': '欢迎体验新版水池',
                    'level': 'info',
                  },
                  'remoteConfig': {},
                },
              ),
            );
            return;
          }
          if (options.path.endsWith('/api/v1/feedback')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 201,
                data: {'ok': true, 'id': 42},
              ),
            );
            return;
          }
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: {'ok': true},
            ),
          );
        },
      ),
    );

    final hubSvc = HubCloudService(
      dio: dio,
      cloudApiBaseUrl: 'https://pool-test.example.com',
    );
    final controller = AppController(hubService: hubSvc);
    addTearDown(controller.dispose);

    await tester.runAsync(() => controller.checkForUpdates(silent: true));
    expect(controller.hasHubRedDot, isTrue);
    expect(controller.hasUnreadUpdate, isTrue);
    expect(controller.hasUnreadAnnouncement, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          appBar: AppBar(
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: ShuichiHubButton(controller: controller),
              ),
            ],
          ),
          body: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Red dot is visible on top-right 「池」 button and no auto update dialog popped up
    expect(find.byKey(const ValueKey('hub_unread_red_dot')), findsOneWidget);
    expect(find.text('发现新版本'), findsNothing);

    // Tapping 「池」 opens 水池中心 and immediately clears the red dot
    await tester.tap(find.text('池'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));
    expect(controller.hasHubRedDot, isFalse);
    expect(find.byKey(const ValueKey('hub_unread_red_dot')), findsNothing);
    expect(find.text('新学期通知'), findsOneWidget);

    // Open feedback sheet -> submit < 4 chars -> floating toast & inline error visible above sheet
    await tester.tap(find.text('问题反馈与建议'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 350));

    await tester.tap(find.text('提交'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('请至少输入 4 个字的反馈说明'), findsNWidgets(2));

    // Enter valid feedback -> submit -> shows clean thank-you toast WITHOUT #42 sequence id
    await tester.enterText(find.byType(TextField).first, '界面很好看，希望越来越棒');
    await tester.tap(find.text('提交'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('感谢你的反馈！'), findsOneWidget);
    expect(find.textContaining('#42'), findsNothing);

    ShuichiToast.dismiss();
    await tester.pump();
  });

  test('SecureVault round-trips credentials via native Android Keystore channel',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = <String, String>{};
    const vaultChannel = MethodChannel('cn.edu.hbwe.shuichi/vault');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(vaultChannel, (call) async {
      final args = call.arguments as Map?;
      switch (call.method) {
        case 'write':
          store['${args?['key']}'] = '${args?['value']}';
          return true;
        case 'read':
          return store['${args?['key']}'];
        case 'readMany':
          final keys = (args?['keys'] as List?) ?? const [];
          return {for (final k in keys) '$k': store['$k']};
        case 'delete':
          store.remove('${args?['key']}');
          return true;
        default:
          return null;
      }
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(vaultChannel, null);
    });

    const vault = SecureVault(channel: vaultChannel);
    await vault.saveCredentials(
      const SavedCredentials(
        studentId: '2024010001',
        password: 'pw_secret_value',
        autoLogin: true,
      ),
    );
    final loaded = await vault.loadCredentials();
    expect(loaded?.studentId, '2024010001');
    expect(loaded?.password, 'pw_secret_value');
    expect(loaded?.autoLogin, isTrue);

    await vault.clearCredentials();
    expect(await vault.loadCredentials(), isNull);
  });
}

class _MockDownloadUpdateService extends AppUpdateService {
  final Completer<AppUpdateDownloadResult> downloadCompleter;
  void Function(AppUpdateProgress)? _progressCb;

  _MockDownloadUpdateService({
    required this.downloadCompleter,
    required MethodChannel updaterChannel,
  }) : super(
          isAndroidOverride: true,
          updaterChannel: updaterChannel,
        );

  void emitProgress(AppUpdateProgress p) => _progressCb?.call(p);

  @override
  Future<CachedApkInfo?> findCachedApk(AppReleaseInfo release) async => null;

  @override
  Future<AppUpdateDownloadResult> downloadApk(
    AppReleaseInfo release, {
    required void Function(AppUpdateProgress progress) onProgress,
    CancelToken? cancelToken,
    bool forceRedownload = false,
  }) {
    _progressCb = onProgress;
    return downloadCompleter.future;
  }
}
