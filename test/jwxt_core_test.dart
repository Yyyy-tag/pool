import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:hbwe_jwxt/core/app_theme.dart';
import 'package:hbwe_jwxt/core/bitmask_utils.dart';
import 'package:hbwe_jwxt/core/constants.dart';
import 'package:hbwe_jwxt/core/rsa_encryptor.dart';
import 'package:hbwe_jwxt/models/models.dart';
import 'package:hbwe_jwxt/services/app_update_service.dart';
import 'package:hbwe_jwxt/services/cet_parser.dart';
import 'package:hbwe_jwxt/services/hub_cloud_service.dart';
import 'package:hbwe_jwxt/services/jwxt_client.dart';
import 'package:hbwe_jwxt/services/jwxt_parser.dart';
import 'package:hbwe_jwxt/services/local_cache.dart';
import 'package:hbwe_jwxt/services/school_calendar_service.dart';
import 'package:hbwe_jwxt/services/zq2ke_client.dart';
import 'package:hbwe_jwxt/state/app_controller.dart';
import 'package:hbwe_jwxt/ui/widgets/shuichi_web_helpers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _bigIntToBytes(BigInt value, int len) {
  final out = Uint8List(len);
  var v = value;
  for (int i = len - 1; i >= 0; i--) {
    out[i] = (v & BigInt.from(0xff)).toInt();
    v = v >> 8;
  }
  return out;
}

BigInt _bytesToBigInt(List<int> bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b & 0xff);
  }
  return result;
}

void main() {
  group('ZhengfangRsaEncryptor', () {
    test('encrypts password with valid PKCS#1 v1.5 padding and round-trips', () {
      // Deterministic 256-bit RSA keypair for unit verification
      final p = BigInt.parse('170141183460469231731687303715884105727'); // 2^127 - 1 (Mersenne prime)
      final q = BigInt.parse('340282366920938463463374607431768211297'); // prime
      final n = p * q;
      final phi = (p - BigInt.one) * (q - BigInt.one);
      final e = BigInt.from(65537);
      final d = e.modInverse(phi);

      final keyByteLen = (n.bitLength + 7) >> 3;
      final modulusB64 = base64.encode(_bigIntToBytes(n, keyByteLen));
      final exponentB64 = base64.encode(_bigIntToBytes(e, 3));

      const secret = 'Hbwe@2026!';
      final cipherB64 = ZhengfangRsaEncryptor.encryptPassword(
        plaintext: secret,
        modulusBase64: modulusB64,
        exponentBase64: exponentB64,
        random: Random(42),
      );

      final cipherBytes = base64.decode(cipherB64);
      expect(cipherBytes.length, keyByteLen);

      final c = _bytesToBigInt(cipherBytes);
      final m = c.modPow(d, n);
      final padded = _bigIntToBytes(m, keyByteLen);

      expect(padded[0], 0x00);
      expect(padded[1], 0x02);
      final sepIdx = padded.indexOf(0x00, 2);
      expect(sepIdx, greaterThanOrEqualTo(10)); // >= 8 bytes of PS
      for (int i = 2; i < sepIdx; i++) {
        expect(padded[i], isNot(0x00));
      }
      final decrypted = utf8.decode(padded.sublist(sepIdx + 1));
      expect(decrypted, secret);
    });
  });

  group('ZhengfangBitmask', () {
    test('computes week and period bitmasks accurately', () {
      expect(ZhengfangBitmask.weeksToBitmask([1]), 1);
      expect(ZhengfangBitmask.weeksToBitmask([1, 3]), 5);
      expect(ZhengfangBitmask.periodsToBitmask([1, 2]), 3);
      expect(ZhengfangBitmask.periodsToBitmask([3, 4]), 12);
      expect(ZhengfangBitmask.periodsToBitmask([9, 10]), 768);
    });

    test('parses complex Zhengfang week expressions', () {
      expect(ZhengfangBitmask.parseWeeksText('1-4周'), {1, 2, 3, 4});
      expect(ZhengfangBitmask.parseWeeksText('1-6周(单)'), {1, 3, 5});
      expect(ZhengfangBitmask.parseWeeksText('1-6周(双)'), {2, 4, 6});
      expect(
        ZhengfangBitmask.parseWeeksText('1-2周,5周,8-10周(双)'),
        {1, 2, 5, 8, 10},
      );
    });

    test('parses period ranges and computes current teaching week', () {
      expect(ZhengfangBitmask.parsePeriodRange('3-4节'), (start: 3, end: 4));
      expect(ZhengfangBitmask.parsePeriodRange('7'), (start: 7, end: 7));
      final week = ZhengfangBitmask.computeCurrentWeek(
        DateTime(2026, 9, 1),
        now: DateTime(2026, 9, 16),
      );
      expect(week, 3);
    });
  });

  group('JwxtParser', () {
    test('extracts csrftoken, hidden captcha, and tips from login HTML', () {
      const html = '''
      <form id="loginForm">
        <input type="hidden" id="csrftoken" name="csrftoken" value="abc-123-token" />
        <div id="yzmDiv" style="display:none;">
          <input id="yzm" name="yzm" />
        </div>
        <p id="tips">用户名或密码不正确，请重新输入！</p>
      </form>
      ''';
      final info = JwxtParser.parseLoginPage(html);
      expect(info.csrfToken, 'abc-123-token');
      expect(info.hasVisibleCaptcha, isFalse);
      expect(info.errorTips, contains('用户名或密码不正确'));
    });

    test('discovers dynamic gnmkdm codes from index_initMenu HTML', () {
      const menuHtml = '''
      <div class="media-heading">林思远</div>
      <a onclick="clickMenu('N215100','/kbcx/xskbcx_cxXskbcxIndex.html','学生课表查询')">课表</a>
      <a onclick="clickMenu('N215599','/cdjy/cdjy_cxKxcdlb.html','空闲教室查询')">空教室</a>
      <a onclick="clickMenu('N305005','/cjcx/cjcx_cxDgXscj.html','学生成绩查询')">成绩</a>
      <a onclick="clickMenu('N358105','/kwgl/kscx_cxXsksxxIndex.html','考试信息查询')">考试</a>
      ''';
      final parsed = JwxtParser.parseInitMenu(menuHtml);
      expect(parsed.studentName, '林思远');
      expect(parsed.endpoints.timetableGnmkdm, 'N215100');
      expect(parsed.endpoints.emptyRoomGnmkdm, 'N215599');
      expect(parsed.endpoints.gradesGnmkdm, 'N305005');
      expect(parsed.endpoints.examsGnmkdm, 'N358105');
    });

    test('parses room filter select options from HTML', () {
      const html = '''
      <select id="xqh_id">
        <option value="">全部</option>
        <option value="01">主校区</option>
      </select>
      <select id="lh">
        <option value="">请选择</option>
        <option value="J1">第一教学楼</option>
        <option value="J2">第二教学楼</option>
      </select>
      ''';
      final opts = JwxtParser.parseRoomFilterOptions(html);
      expect(opts.campuses.length, 1);
      expect(opts.campuses.first.label, '主校区');
      expect(opts.buildings.length, 2);
      expect(opts.buildings.last.value, 'J2');
    });

    test('parses timetable, empty rooms, grades, and exams JSON', () {
      final tt = JwxtParser.parseTimetableJson(
        {
          'xsxx': {'XM': '张三', 'BJMC': '水工2401'},
          'kbList': [
            {
              'kch_id': 'SL01',
              'kcmc': '水力学',
              'xm': '张老师',
              'cdmc': '一教302',
              'xqj': '1',
              'jcs': '1-2',
              'zcd': '1-16周',
              'xf': '4.0',
            }
          ]
        },
        xnm: '2026',
        xqm: '3',
      );
      expect(tt.studentName, '张三');
      expect(tt.courses.length, 1);
      expect(tt.courses.first.isInWeek(5), isTrue);

      final rooms = JwxtParser.parseEmptyRoomsJson({
        'items': [
          {
            'cdbh': 'J1-201',
            'cdmc': '第一教学楼201',
            'jxlmc': '第一教学楼',
            'zws': '80',
          }
        ]
      });
      expect(rooms.length, 1);
      expect(rooms.first.seats, 80);

      final grades = JwxtParser.parseGradesJson({
        'items': [
          {
            'kch': 'SX01',
            'kcmc': '高等数学',
            'cj': '90',
            'xf': '4.0',
            'jd': '4.0',
          },
          {
            'kch': 'YY01',
            'kcmc': '大学英语',
            'cj': '80',
            'xf': '2.0',
            'jd': '3.0',
          },
        ]
      });
      final summary = GradeSummary.fromGrades(grades);
      expect(summary.totalCredits, 6.0);
      expect(summary.weightedGpa, closeTo(3.67, 0.01));

      final exams = JwxtParser.parseExamsJson({
        'items': [
          {
            'kch': 'SL01',
            'kcmc': '水力学',
            'kssj': '2026-12-20(08:30-10:30)',
            'cdmc': '一教302',
            'zwh': '15',
          }
        ]
      });
      expect(exams.length, 1);
      expect(exams.first.startTime, DateTime(2026, 12, 20, 8, 30));
      expect(exams.first.seatNumber, '15');
    });

    test('detects session expiration HTML vs valid JSON', () {
      expect(JwxtParser.isSessionExpiredBody('{"items":[]}'), isFalse);
      expect(
        JwxtParser.isSessionExpiredBody('<html><form action="login_slogin.html">'),
        isTrue,
      );
    });
  });

  group('ScheduleConfig & UiPreferences', () {
    test('Winter & Summer schedules match exact 45m/5m/15m HBWE bell rules', () {
      final winter = ScheduleConfig.forSeason(ScheduleSeason.winter);
      expect(winter.periods.length, 11);
      expect(winter.periodAt(1).start, '08:00');
      expect(winter.periodAt(1).end, '08:45');
      expect(winter.periodAt(2).start, '08:50');
      expect(winter.periodAt(2).end, '09:35');
      expect(winter.periodAt(3).start, '09:50');
      expect(winter.periodAt(4).end, '11:25');
      expect(winter.periodAt(5).start, '11:30');
      expect(winter.periodAt(5).end, '12:15');
      expect(winter.periodAt(6).start, '14:00');
      expect(winter.periodAt(7).start, '14:50');
      expect(winter.periodAt(8).start, '15:50');
      expect(winter.periodAt(9).end, '17:25');
      expect(winter.periodAt(10).start, '19:00');
      expect(winter.periodAt(11).end, '20:35');

      final summer = ScheduleConfig.forSeason(ScheduleSeason.summer);
      expect(summer.periodAt(5).start, '11:30');
      expect(summer.periodAt(5).end, '12:15');
      expect(summer.periodAt(6).start, '14:30');
      expect(summer.periodAt(8).start, '16:20');
      expect(summer.periodAt(9).end, '17:55');
      expect(summer.periodAt(10).start, '19:30');
      expect(summer.periodAt(11).end, '21:05');

      // Legacy saved winter JSON with stale 12:00 period 5 auto-upgrades to 11:30-12:15
      final staleJson = winter.toJsonString().replaceAll('11:30', '12:00').replaceAll('12:15', '12:45');
      final upgraded = ScheduleConfig.fromJsonString(staleJson);
      expect(upgraded.season, ScheduleSeason.winter);
      expect(upgraded.periodAt(5).start, '11:30');
      expect(upgraded.periodAt(5).end, '12:15');

      final custom = ScheduleConfig.buildFromStarts(
        morningStartMin: 8 * 60 + 10,
        noonStartMin: 12 * 60 + 15,
        afternoonStartMin: 14 * 60 + 15,
        eveningStartMin: 19 * 60 + 15,
      );
      expect(custom[0].start, '08:10');
      expect(custom[1].start, '09:00');
      expect(custom[2].start, '10:00');
      expect(custom[5].start, '14:15');
      expect(custom[9].start, '19:15');

      final roundTrip = ScheduleConfig.fromJsonString(summer.toJsonString());
      expect(roundTrip.season, ScheduleSeason.summer);
      expect(roundTrip.periodAt(10).start, '19:30');

      // Custom preset persists across Winter/Summer switches!
      final withCustom = winter.upsertCustomPreset(
        name: '考试周',
        periods: custom,
      );
      expect(withCustom.season, ScheduleSeason.custom);
      expect(withCustom.customPresets.length, 1);
      final switchedBack = withCustom.switchToBuiltIn(ScheduleSeason.summer);
      expect(switchedBack.season, ScheduleSeason.summer);
      expect(switchedBack.customPresets.length, 1);
      final restored =
          switchedBack.activateCustomPreset(switchedBack.customPresets.first.id);
      expect(restored.season, ScheduleSeason.custom);
      expect(restored.periodAt(1).start, '08:10');
    });

    test('UiPreferences enforces profile always far-right and migrates legacy tabs', () {
      const prefs = UiPreferences();
      final custom = prefs.copyWith(
        navTabs: [AppTabId.profile, AppTabId.emptyRoom, AppTabId.academics],
        defaultTab: AppTabId.timetable,
      );
      expect(custom.navTabs, [
        AppTabId.emptyRoom,
        AppTabId.academics,
        AppTabId.profile,
      ]);
      expect(custom.navTabs.last, AppTabId.profile);
      expect(custom.defaultTab, AppTabId.emptyRoom);
      expect(AppTabId.fromKey('grades'), AppTabId.academics);
      expect(AppTabId.fromKey('exams'), AppTabId.academics);

      final decoded = UiPreferences.fromJsonString(custom.toJsonString());
      expect(decoded.defaultTab, AppTabId.emptyRoom);
      expect(decoded.navTabs.last, AppTabId.profile);

      // Legacy removed `campusCard` key migrates cleanly without duplicates
      final migrated = UiPreferences.fromJsonString(
        '{"defaultTab":"campusCard","navTabs":["timetable","campusCard","academics","profile"],"allCustomizableOrder":["campusCard","timetable","emptyRoom"]}',
      );
      expect(migrated.navTabs, [
        AppTabId.timetable,
        AppTabId.academics,
        AppTabId.profile,
      ]);
      expect(migrated.defaultTab, AppTabId.timetable);
    });

    test('Zq2keClient extracts userInfo token/userNo and parses real H5 creditDetails & sources', () {
      final tok = Zq2keClient.extractTokenFromStorage({
        'userInfo':
            '{"token":"eyJhbGciOiJIUzI1NiJ9.realpayload.sig","user":{"userName":"林思远","userNo":"2024010815"}}',
      });
      expect(tok, 'eyJhbGciOiJIUzI1NiJ9.realpayload.sig');
      expect(
        Zq2keClient.extractStudentNoFromStorage({
          'userInfo':
              '{"token":"abc","user":{"userName":"林思远","userNo":"2024010815"}}',
        }),
        '2024010815',
      );

      // Exact live frant.zq2ke.com /app/h5/student/creditDetails schema
      final parsed = Zq2keClient.parseCreditDetails({
        'code': 200,
        'data': {
          'oneScore': 4.3,
          'twoScore': 4.3,
          'invalidScore': 0.2,
          'creditCategoryDetailsList': [
            {
              'categoryId': '101',
              'categoryName': '必修',
              'actualCredit': 2.8,
              'actualCreditScore': 2.8,
              'requiredCreditScore': 4,
              'invalidCredit': 0,
              'qualified': false,
              'childList': [
                {
                  'categoryId': '1011',
                  'categoryName': '思想政治素养',
                  'actualCredit': 0.3,
                  'actualCreditScore': 0.3,
                  'requiredCreditScore': 1,
                  'qualified': false,
                },
                {
                  'categoryId': '1014',
                  'categoryName': '美育实践',
                  'actualCredit': 2.2,
                  'actualCreditScore': 2.2,
                  'requiredCreditScore': 1,
                  'qualified': true,
                },
              ],
            },
            {
              'categoryId': '102',
              'categoryName': '选修',
              'actualCredit': 1.5,
              'actualCreditScore': 1.5,
              'requiredCreditScore': 1,
              'qualified': true,
              'childList': [
                {
                  'categoryId': '1021',
                  'categoryName': '文体活动',
                  'actualCredit': 0.5,
                  'actualCreditScore': 0.5,
                  'requiredCreditScore': 0,
                  'qualified': true,
                },
              ],
            },
          ],
        },
      });
      expect(parsed.totalScore, 4.3);
      expect(parsed.invalidScore, 0.2);
      expect(parsed.groups.length, 2);
      expect(parsed.groups.first.categoryId, '101');
      expect(parsed.groups.first.name, '必修');
      expect(parsed.groups.first.score, 2.8);
      expect(parsed.groups.first.requiredScore, 2.0);
      expect(parsed.groups.first.effectiveScore, closeTo(1.3, 0.001));
      expect(parsed.groups.first.percent, 65);
      expect(parsed.groups.first.isMet, isFalse);
      expect(parsed.groups.first.children.length, 2);
      expect(parsed.groups.first.children[1].categoryId, '1014');
      expect(parsed.groups.first.children[1].score, 2.2);
      expect(parsed.groups.last.score, 1.5);
      expect(parsed.groups.last.isMet, isTrue);
      expect(parsed.groups.last.children.first.targetScore, 0.0);

      // Exact live frant.zq2ke.com /app/h5/studentTranscript/type/grades schema
      final recs = Zq2keClient.parseRecords({
        'code': 200,
        'data': [
          {
            'id': 'rec1',
            'bizType': 2,
            'typeFullName': '必修-美育实践',
            'bizName': '参加文艺类竞赛',
            'obtainingTime': '2025-05-15 00:00:00',
            'type': 1,
            'credit': 0.2,
            'invalidCredit': 0,
          },
          {
            'id': 'rec2',
            'bizType': 0,
            'historyMarkSource': 0,
            'typeFullName': '必修-志愿服务',
            'bizName': '第二课堂活动',
            'obtainingTime': 1748995200000, // 2025-06-04 UTC
            'type': 1,
            'credit': 0.3,
          },
        ],
      }, fallbackCategoryId: '101');
      expect(recs.length, 2);
      expect(recs[0].source, '项目申报');
      expect(recs[0].category, '必修-美育实践');
      expect(recs[0].title, '参加文艺类竞赛');
      expect(recs[0].score, 0.2);
      expect(recs[0].date, '2025-05-15');
      expect(
        recs[0].matchesCategory(
          groupName: '必修',
          childName: '美育实践',
          groupCategoryId: '101',
          childCategoryId: '1014',
        ),
        isTrue,
      );
      expect(
        recs[0].matchesCategory(
          groupName: '必修',
          childName: '志愿服务',
          groupCategoryId: '101',
          childCategoryId: '1012',
        ),
        isFalse,
      );

      expect(recs[1].source, '历史成绩(活动参与)');
      expect(recs[1].sourceGroupLabel, '历史成绩');
      expect(recs[1].category, '必修-志愿服务');
      expect(recs[1].title, '第二课堂活动');
      expect(recs[1].date, '2025-06-04');

      // Merging prefers primary type/grades over creditRecord/page duplicates
      final merged = Zq2keClient.mergeRecords(
        recs,
        Zq2keClient.parseRecords({
          'data': [
            {
              'id': 'rec1',
              'bizType': 2,
              'bizName': '参加文艺类竞赛',
              'obtainingTime': '2025-05-15 00:00:00',
              'type': 1,
              'credit': 0.2,
            },
            {
              'id': 'rec3',
              'bizType': 1,
              'typeFullName': '选修-创新创业',
              'bizName': '双创讲座',
              'obtainingTime': '2025-07-01 10:00:00',
              'type': 1,
              'credit': 0.5,
            },
          ],
        }),
      );
      expect(merged.length, 3);
      expect(merged.first.id, 'rec3'); // newest first
      expect(
        merged.firstWhere((r) => r.id == 'rec1').category,
        '必修-美育实践',
      );

      final decls = Zq2keClient.parseDeclarations({
        'data': [
          {
            'id': 'd1',
            'projectName': '水利创新大赛',
            'rewardName': '校级二等奖',
            'score': 0.5,
            'status': 0,
            'applicationDate': '2026-11-28 12:00:00',
          },
          {
            'id': 'd2',
            'projectName': '已撤回测试项目',
            'status': 3,
            'createTime': '2026-10-01 09:00:00',
          },
        ],
      });
      expect(decls.length, 2);
      expect(decls.first.status, '待审核');
      expect(decls.first.rewardName, '校级二等奖');
      expect(decls.last.status, '已撤回');
    });

    test('EmptyRoomItem smart search (3a101), floor inference, and building/wing grouping', () {
      const r3a = EmptyRoomItem(
        roomId: 'id3a',
        roomCode: '3-A101',
        roomName: '3号楼A栋101',
        building: '第三教学楼',
        seats: 90,
      );
      const r4a = EmptyRoomItem(
        roomId: 'id4a',
        roomCode: '4A-106',
        roomName: '4号楼A栋106',
        building: '第四教学楼',
        seats: 150,
      );
      const r4b = EmptyRoomItem(
        roomId: 'id4b',
        roomCode: '4B-203',
        roomName: '四教B203',
        building: '4号教学楼',
        seats: 72,
      );
      const rLab = EmptyRoomItem(
        roomId: 'idsx',
        roomCode: 'SX-204',
        roomName: '实训楼204',
        building: '实训楼',
        seats: 64,
      );
      const r7 = EmptyRoomItem(
        roomId: 'id7',
        roomCode: '7-101',
        roomName: '7号楼101',
        building: '7号教学楼',
        seats: 60,
      );

      expect(r3a.matchesSearch('3a101'), isTrue);
      expect(r3a.matchesSearch('3A101'), isTrue);
      expect(r3a.matchesSearch('3-a101'), isTrue);
      expect(r3a.matchesSearch('三a101'), isTrue);
      expect(r3a.inferredFloor, '1层');
      expect(r4b.matchesSearch('4b203'), isTrue);
      expect(r4b.inferredFloor, '2层');

      expect(r4a.buildingGroupKey, '4');
      expect(r4a.wingLabel, 'A栋');
      expect(r4b.buildingGroupKey, '4');
      expect(r4b.wingLabel, 'B栋');
      expect(rLab.buildingGroupKey, 'other');
      expect(rLab.actualBuildingName, '实训楼');
      expect(rLab.wingLabel, '');
      expect(r7.buildingGroupKey, 'other');
      expect(r7.actualBuildingName, '7号教学楼');

      final page = JwxtParser.parseEmptyRoomsPage({
        'totalResult': 320,
        'totalPage': 2,
        'currentPage': 1,
        'items': [
          {'cd_id': 'id4a', 'cdbh': '4A-106', 'cdmc': '4号楼A栋106', 'jxlmc': '第四教学楼', 'zws': '150'},
        ],
      });
      expect(page.totalCount, 320);
      expect(page.totalPage, 2);
      expect(page.rooms.first.roomId, 'id4a');

      final sched = JwxtParser.parseRoomScheduleJson({
        'kbList': [
          {
            'kcmc': '水力学',
            'xm': '张建华',
            'xqj': '2',
            'jcs': '6-7',
            'zcd': '1-16周',
          }
        ]
      });
      expect(sched.length, 1);
      expect(sched.first.courseName, '水力学');
      expect(sched.first.startPeriod, 6);
    });
  });

  group('v2.1.5 Core Enhancements', () {
    test('monthClosestTo matches cross-month selected date & adjacent week swipe rules', () {
      // Week of Mon Nov 30 .. Sun Dec 6, 2026
      final week14Mon = DateTime(2026, 11, 30);
      final week15Mon = DateTime(2026, 12, 7);
      final week13Mon = DateTime(2026, 11, 23);

      final monNov30 = DateTime(2026, 11, 30);
      final tueDec1 = DateTime(2026, 12, 1);

      // Selecting Mon Nov 30 shows Nov; selecting Tue Dec 1 shows Dec
      expect(JwxtConstants.monthClosestTo(monNov30, week14Mon), 11);
      expect(JwxtConstants.monthClosestTo(tueDec1, week14Mon), 12);

      // Keeping Mon Nov 30 selected and swiping to next week (Dec 7-13) switches to Dec
      expect(JwxtConstants.monthClosestTo(monNov30, week15Mon), 12);

      // Keeping Tue Dec 1 selected and swiping to previous week (Nov 23-29) switches to Nov
      expect(JwxtConstants.monthClosestTo(tueDec1, week13Mon), 11);
    });

    test('grade-based academic term labels and enrollment-to-graduation options', () {
      expect(
        JwxtConstants.inferEnrollmentYear(
          gradeYear: '2024级',
          studentId: '2024010815',
        ),
        2024,
      );
      expect(
        JwxtConstants.inferEnrollmentYear(studentId: '2023051234'),
        2023,
      );
      expect(
        JwxtConstants.inferEnrollmentYear(className: '水工2402班'),
        2024,
      );

      final terms = JwxtConstants.availableTerms(
        enrollmentYear: 2024,
        referenceDate: DateTime(2026, 12, 5),
      );
      expect(terms.length, 8);
      expect(
        terms.map((t) => t.gradeDisplayName(enrollmentYear: 2024)).toList(),
        [
          '大一上学期',
          '大一下学期',
          '大二上学期',
          '大二下学期',
          '大三上学期',
          '大三下学期',
          '大四上学期',
          '大四下学期',
        ],
      );
      // Supports both Zhengfang code ('12') and GradeItem string ('2025-2026', '2')
      expect(
        const AcademicTerm(xnm: '2025-2026', xqm: '2')
            .gradeDisplayName(enrollmentYear: 2024),
        '大二下学期',
      );
      expect(
        const AcademicTerm(xnm: '', xqm: '')
            .gradeDisplayName(enrollmentYear: 2024),
        '全部学期',
      );
    });

    test('EmptyRoomItem sequential prefix search prioritizes 4 -> 4号楼A/B/C and 4b4 -> 4号楼B栋4层', () {
      const rooms = [
        EmptyRoomItem(roomId: '1a104', roomCode: '1A-104', roomName: '1号楼A栋104', building: '1号教学楼'),
        EmptyRoomItem(roomId: '2a104', roomCode: '2A-104', roomName: '2号楼A栋104', building: '2号教学楼'),
        EmptyRoomItem(roomId: '4c301', roomCode: '4C-301', roomName: '4号楼C栋301', building: '4号教学楼'),
        EmptyRoomItem(roomId: '4b204', roomCode: '4B-204', roomName: '4号楼B栋204', building: '4号教学楼'),
        EmptyRoomItem(roomId: '4b402', roomCode: '4B-402', roomName: '4号楼B栋402', building: '4号教学楼'),
        EmptyRoomItem(roomId: '4b401', roomCode: '4B-401', roomName: '4号楼B栋401', building: '4号教学楼'),
        EmptyRoomItem(roomId: '4a106', roomCode: '4A-106', roomName: '4号楼A栋106', building: '4号教学楼'),
      ];

      List<EmptyRoomItem> search(String q) {
        final hits = rooms
            .map((r) => (room: r, rank: r.searchMatchRank(q)))
            .where((e) => e.rank >= 0)
            .toList()
          ..sort((a, b) {
            final rc = a.rank.compareTo(b.rank);
            if (rc != 0) return rc;
            final bk = a.room.buildingGroupKey.compareTo(b.room.buildingGroupKey);
            if (bk != 0) return bk;
            return EmptyRoomItem.compareByRoomNumber(a.room, b.room);
          });
        return hits.map((e) => e.room).toList();
      }

      // Searching "4" -> 4号楼 A/B/C strictly ahead of 1A104/2A104
      final res4 = search('4');
      expect(res4.take(5).map((r) => r.roomCode).toList(), [
        '4A-106',
        '4B-204',
        '4B-401',
        '4B-402',
        '4C-301',
      ]);
      expect(res4.skip(5).map((r) => r.roomCode).toList(), ['1A-104', '2A-104']);

      // Searching "4b4" -> 4号楼B栋4层 rooms first in natural order
      final res4b4 = search('4b4');
      expect(res4b4.map((r) => r.roomCode).toList(), ['4B-401', '4B-402']);
    });

    test('CetParser extracts JSON & DOM scores/exams and computes best CET-4/CET-6', () {
      final jsonParsed = CetParser.parseJsonPayload(
        jsonEncode({
          'code': 0,
          'data': [
            {
              'TAB_TYPE': 'CET4_251_DANGCI',
              'SCORE': 462,
              'SCO_LC': 145,
              'SCO_RD': 172,
              'SCO_WT': 145,
              'ID': '130124251100815',
            },
            {
              'TAB_TYPE': 'CET4_252_DANGCI',
              'SCORE': 548,
              'SCO_LC': 188,
              'SCO_RD': 195,
              'SCO_WT': 165,
              'ID': '130124252100815',
            },
            {
              'subjectName': '全国大学英语六级笔试(CET6)',
              'examTime': '2026-12-12 15:00-17:25',
              'examRoom': '2号教学楼301',
              'seatNo': '16',
              'zkzh': '130124262200815',
            },
          ],
        }),
      );
      expect(jsonParsed.scores.length, 2);
      expect(jsonParsed.scores.first.examSession, '2025年12月');
      expect(jsonParsed.scores.last.examSession, '2025年6月');
      expect(jsonParsed.exams.length, 1);
      expect(jsonParsed.exams.first.level, CetLevel.cet6);
      expect(jsonParsed.exams.first.startTime, DateTime(2026, 12, 12, 15, 0));

      final domParsed = CetParser.parseDomSnapshot(
        pageText: '全国大学英语六级考试(CET-6)\n考试时间：2026年6月\n总分：486\n听力：158 阅读：176 写作和翻译：152',
        tableRows: const [],
        url: 'https://cjcx.neea.edu.cn/html1/folder/21083/9970-1.htm',
      );
      expect(domParsed.scores.length, 1);
      expect(domParsed.scores.first.level, CetLevel.cet6);
      expect(domParsed.scores.first.totalScore, 486);

      final merged = const CetData()
          .mergeWith(
            incomingScores: jsonParsed.scores,
            incomingExams: jsonParsed.exams,
          )
          .mergeWith(incomingScores: domParsed.scores);
      expect(merged.scores.length, 3);
      expect(merged.bestCet4?.totalScore, 548);
      expect(merged.bestCet6?.totalScore, 486);
      expect(merged.exams.length, 1);
    });

    test('JwxtClient v2.1.12 recovers from overnight/CAS 302 expiry with anti-spam cooldown & cookie safety', () async {
      final client = JwxtClient();
      String? persistedMarker;
      int reloginCalls = 0;
      DateTime fakeNow = DateTime(2026, 12, 5, 9, 0);

      client.clock = () => fakeNow;
      client.credentialsProvider = () async => const SavedCredentials(
            studentId: '2024010815',
            password: 'secret',
            autoLogin: true,
          );
      client.lastAutoReloginDateProvider = () async => persistedMarker;
      client.onAutoReloginDateSaved = (m) async => persistedMarker = m;
      client.reloginOverrideForTest = (_) async {
        reloginCalls++;
      };

      // 1st expiry on Dec 5 (simulated HTTP 302 -> CAS on protected API!) -> silently re-logs in!
      int attempts = 0;
      final firstResult = await client.runWithAutoRelogin(() async {
        attempts++;
        if (attempts == 1) {
          throw DioException.badResponse(
            statusCode: 302,
            requestOptions: RequestOptions(path: '/kbcx/xskbcx_cxXsgrkb.html'),
            response: Response(
              requestOptions: RequestOptions(path: '/kbcx/xskbcx_cxXsgrkb.html'),
              statusCode: 302,
              headers: Headers.fromMap({
                'location': ['https://cas.hbwe.edu.cn/cas/login?service=https://jwxt.hbwe.edu.cn/jwglxt'],
              }),
            ),
          );
        }
        return 'ok-after-cas-302';
      });
      expect(firstResult, 'ok-after-cas-302');
      expect(reloginCalls, 1);
      expect(persistedMarker, '2026-12-05:1');

      // Immediate 2nd expiry (within 90s cooldown) -> blocked so broken cookies can NEVER loop!
      await expectLater(
        () => client.runWithAutoRelogin(() async {
          throw SessionExpiredException();
        }),
        throwsA(isA<SessionExpiredException>()),
      );
      expect(reloginCalls, 1);

      // 3 hours later same day (normal Tomcat timeout) -> recovers smoothly!
      fakeNow = DateTime(2026, 12, 5, 12, 0);
      attempts = 0;
      final afternoonResult = await client.runWithAutoRelogin(() async {
        attempts++;
        if (attempts == 1) throw SessionExpiredException();
        return 'ok-afternoon';
      });
      expect(afternoonResult, 'ok-afternoon');
      expect(reloginCalls, 2);
      expect(persistedMarker, '2026-12-05:2');

      // Next calendar day (overnight expiry) -> fresh daily counter!
      fakeNow = DateTime(2026, 12, 6, 8, 30);
      attempts = 0;
      final nextDayResult = await client.runWithAutoRelogin(() async {
        attempts++;
        if (attempts == 1) throw SessionExpiredException();
        return 'ok-day2';
      });
      expect(nextDayResult, 'ok-day2');
      expect(reloginCalls, 3);
      expect(persistedMarker, '2026-12-06:1');

      // Secondary module with allowAutoRelogin: false NEVER triggers silent re-login!
      await expectLater(
        () => client.runWithAutoRelogin(
          () async => throw SessionExpiredException(),
          allowAutoRelogin: false,
        ),
        throwsA(isA<SessionExpiredException>()),
      );
      expect(reloginCalls, 3);

      // Cookie header guard detects missing HttpOnly JSESSIONID vs complete session cookie
      expect(JwxtClient.hasSessionCookieInHeader('route=abc123; lang=zh'), isFalse);
      expect(JwxtClient.hasSessionCookieInHeader('route=abc123; JSESSIONID=9F8E7D6C'), isTrue);

      // Zero-dependency ShuichiTimeFormat replaces package:intl accurately
      final dt = DateTime(2026, 9, 5, 8, 7, 3);
      expect(ShuichiTimeFormat.hhmm(dt), '08:07');
      expect(ShuichiTimeFormat.hhmmss(dt), '08:07:03');
      expect(ShuichiTimeFormat.yyyyMmDd(dt), '2026-09-05');
      expect(ShuichiTimeFormat.mmDdCn(dt), '09月05日');
      expect(ShuichiTimeFormat.formatBytes(0), '0 KB');
      expect(ShuichiTimeFormat.formatBytes(1536 * 1024), '1.5 MB');

      // Curated 18 TelegramAnimatedEmoji .tgs vector avatars + UiPreferences persistence
      expect(ShuichiAvatars.emojis.length, 11);
      expect(ShuichiAvatars.ducks.length, 7);
      expect(ShuichiAvatars.all.length, 18);
      expect(ShuichiAvatars.normalizeId('duck_20'), 'duck_20');
      expect(ShuichiAvatars.normalizeId('unknown'), ShuichiAvatars.defaultId);
      final avatarPrefs = UiPreferences.fromJsonString(
        const UiPreferences(avatarId: 'duck_12').toJsonString(),
      );
      expect(avatarPrefs.avatarId, 'duck_12');

      // Verify ALL 18 bundled .tgs files decode cleanly at native 60fps & exact 2.5s-3.1s duration
      for (final opt in ShuichiAvatars.all) {
        final raw = File(opt.assetPath).readAsBytesSync();
        expect(raw.length, greaterThan(1000));
        expect(raw[0], 0x1F);
        expect(raw[1], 0x8B);
        final comp = LottieComposition.parseJsonBytes(gzip.decode(raw));
        expect(comp.frameRate, closeTo(60.0, 0.5));
        expect(comp.duration.inMilliseconds, inInclusiveRange(2500, 3100));
        expect(comp.bounds.width, 512);
        expect(comp.bounds.height, 512);
      }
    });

    test('CetParser v2.1.6 separates multi-row cards, avoids 四六级 header bleed, and binds report images', () {
      // Umbrella header says "全国大学英语四、六级考试" & boilerplate mentions 710/425 — must NOT pollute!
      final dom = CetParser.parseDomSnapshot(
        pageText: '''
全国大学英语四、六级考试(CET)历史成绩查询
注意事项：笔试满分710分，425分及以上可报考六级。
2025年12月
全国大学英语四级考试(CET4)
总分：548
查看详情
2026年6月
全国大学英语六级考试(CET6)
总分：486
查看详情
''',
        tableRows: const [],
        cardBlocks: const [
          '2025年12月 全国大学英语四级考试(CET4) 548 查看详情',
          '2026年6月 全国大学英语六级考试(CET6) 486 查看详情',
        ],
        url: 'https://cjcx.neea.edu.cn/html1/folder/21033/653-1.htm',
      );
      expect(dom.scores.length, 2);
      final cet4 = dom.scores.firstWhere((s) => s.level == CetLevel.cet4);
      final cet6 = dom.scores.firstWhere((s) => s.level == CetLevel.cet6);
      expect(cet4.totalScore, 548);
      expect(cet4.examSession, '2025年12月');
      expect(cet6.totalScore, 486);
      expect(cet6.examSession, '2026年6月');

      // Attach official detail report image to the exact matching CET-4 record via click hints
      final withImg = const CetData()
          .mergeWith(incomingScores: dom.scores)
          .attachReportImage(
            imagePath: '/tmp/cet4_548.jpg',
            levelHint: CetLevel.cet4,
            totalScoreHint: 548,
            sessionHint: '2025年12月',
          );
      expect(withImg.bestCet4?.reportImagePath, '/tmp/cet4_548.jpg');
      expect(withImg.bestCet6?.reportImagePath, isEmpty);

      // Merging later sub-scores preserves previously captured reportImagePath!
      final withSub = withImg.mergeWith(
        incomingScores: const [
          CetScoreRecord(
            id: 'cet4_detail',
            level: CetLevel.cet4,
            examSession: '2025年12月',
            totalScore: 548,
            listeningScore: 188,
            readingScore: 195,
            writingScore: 165,
          ),
        ],
      );
      expect(withSub.bestCet4?.listeningScore, 188);
      expect(withSub.bestCet4?.reportImagePath, '/tmp/cet4_548.jpg');
    });

    test('SchoolCalendarService parses HBWE xl.htm article list and __local calendar images', () {
      const listHtml = '''
      <ul>
        <li><a href="info/1036/1608.htm" title="2026-2027学年校历">2026-2027学年校历</a><span>2026-07-02</span></li>
        <li><a href="info/1036/1420.htm">2025-2026学年校历</a><span>2025-07-05</span></li>
        <li><a href="index.htm">首页</a></li>
      </ul>
      ''';
      final links = SchoolCalendarService.parseCalendarListHtml(
        listHtml,
        baseUri: Uri.parse('https://jiaowu.hbwe.edu.cn/xl.htm'),
      );
      expect(links.length, 2);
      expect(links.first.title, '2026-2027学年校历');
      expect(links.first.url, 'https://jiaowu.hbwe.edu.cn/info/1036/1608.htm');
      expect(links.first.date, '2026-07-02');

      const articleHtml = '''
      <header><img src="/images/logo.png" /></header>
      <div id="vsb_content">
        <p><img src="/__local/5/78/F9/BB47BE46B32F919BD0A0CA7EB4F_BF57BB13_52F17.jpg" /></p>
      </div>
      ''';
      final imgs = SchoolCalendarService.parseCalendarImageUrlsHtml(
        articleHtml,
        baseUri: Uri.parse('https://jiaowu.hbwe.edu.cn/info/1036/1608.htm'),
      );
      expect(imgs, [
        'https://jiaowu.hbwe.edu.cn/__local/5/78/F9/BB47BE46B32F919BD0A0CA7EB4F_BF57BB13_52F17.jpg',
      ]);

      expect(
        ShuichiWebBackGuard.normalizeUrl(
          'https://jwxt.hbwe.edu.cn/jwglxt/xtgl/index_initMenu.html?jsdm=&_t=123456&echarts=1',
        ),
        ShuichiWebBackGuard.normalizeUrl(
          'https://jwxt.hbwe.edu.cn/jwglxt/xtgl/index_initMenu.html?jsdm=&_t=999999&echarts=1',
        ),
      );
    });

    test('v2.1.7 SchoolCalendarService handles year links, src-before-orisrc, and Spring/Autumn captions', () {
      const indexHtml = '''
      <ul>
        <li><a href="xl/2026-2027.htm">2026-2027学年</a><span>2026-06-18</span></li>
        <li><a href="info/1020/2296.htm">2025年</a><span>2025-07-01</span></li>
        <li><a href="index.htm">首页</a></li>
      </ul>
      ''';
      final links = SchoolCalendarService.parseCalendarListHtml(
        indexHtml,
        baseUri: Uri.parse('https://jiaowu.hbwe.edu.cn/xl.htm'),
      );
      expect(links.length, 2);
      expect(links.first.academicYear, '2026-2027学年');
      expect(links.last.academicYear, '2025年');

      const yearPageHtml = '''
      <div id="vsb_content_2">
        <p>2026-2027学年秋季学期校历</p>
        <p><img src="/__local/A/B/C/AUTUMN.jpg" orisrc="/_mediafile/private_404.jpg" /></p>
        <p>2026-2027学年春季学期校历</p>
        <p><img src="/__local/D/E/F/SPRING.png" orisrc="/_mediafile/private_404_2.png" /></p>
      </div>
      ''';
      final cands = SchoolCalendarService.parseCalendarImagesHtml(
        yearPageHtml,
        baseUri: Uri.parse('https://jiaowu.hbwe.edu.cn/xl/2026-2027.htm'),
      );
      expect(cands.length, 2);
      expect(cands[0].primaryUrl, 'https://jiaowu.hbwe.edu.cn/__local/A/B/C/AUTUMN.jpg');
      expect(cands[0].semesterTag, '秋季');
      expect(cands[1].primaryUrl, 'https://jiaowu.hbwe.edu.cn/__local/D/E/F/SPRING.png');
      expect(cands[1].semesterTag, '春季');

      expect(SchoolCalendarService.isValidImageBytes([0xFF, 0xD8, 0xFF, ...List.filled(3100, 0)]), isTrue);
      expect(SchoolCalendarService.isValidImageBytes(utf8.encode('<html>404 Not Found</html>' * 200)), isFalse);
    });

    test('v2.1.7 CetParser captures exam session, sub-scores across tables/JSON, and PDF reports', () {
      // 1. JSON with session only in sourceUrl/zkzh + SCO_RC/SCO_W_T + PDF URL
      final jsonRes = CetParser.parseJsonPayload(
        jsonEncode({
          'code': 0,
          'score': '532',
          'SCO_LC': '175',
          'SCO_RC': '192',
          'SCO_W_T': '165',
          'zkzh': '130124252100815',
          'id': '252113012400815',
          'reportCardUrl': 'https://cjcx.neea.edu.cn/downloadPdf?id=252113012400815',
        }),
        sourceUrl: 'https://cacheapi.neea.edu.cn/api/latest/results/cet?e=CET4_252_DANGCI&km=1',
      );
      expect(jsonRes.scores.length, 1);
      expect(jsonRes.scores.first.level, CetLevel.cet4);
      expect(jsonRes.scores.first.examSession, '2025年12月');
      expect(jsonRes.scores.first.listeningScore, 175);
      expect(jsonRes.scores.first.readingScore, 192);
      expect(jsonRes.scores.first.writingScore, 165);
      expect(jsonRes.pdfs.length, 1);
      expect(jsonRes.pdfs.first.source, contains('downloadPdf'));

      // 2. Header-mapped table & Vertical KV detail table
      final domTables = CetParser.parseDomSnapshot(
        pageText: '全国大学英语四级考试(CET4)\n总分 548\n考试时间：2025年12月',
        tableRows: const [],
        tables: const [
          [
            ['考试时间', '考试科目', '笔试总分', '听力', '阅读', '写作和翻译'],
            ['2025年下半年', '全国大学英语四级考试(CET4)', '548', '188', '195', '165'],
          ],
          [
            ['考试科目', '全国大学英语六级考试(CET6)'],
            ['考试时间', '2026年上半年'],
            ['笔试总分', '486'],
            ['听力理解', '158'],
            ['阅读理解', '176'],
            ['写作和翻译', '152'],
          ],
        ],
      );
      expect(domTables.scores.length, 2);
      final c4 = domTables.scores.firstWhere((s) => s.level == CetLevel.cet4);
      final c6 = domTables.scores.firstWhere((s) => s.level == CetLevel.cet6);
      expect(c4.examSession, '2025年12月');
      expect(c4.listeningScore, 188);
      expect(c4.readingScore, 195);
      expect(c4.writingScore, 165);
      expect(c6.examSession, '2026年6月');
      expect(c6.listeningScore, 158);
      expect(c6.readingScore, 176);
      expect(c6.writingScore, 152);

      // 3. Attach both PDF & preview PNG to matching record
      final withReport = const CetData()
          .mergeWith(incomingScores: domTables.scores)
          .attachReportFiles(
            pdfPath: '/tmp/cet6.pdf',
            imagePath: '/tmp/cet6.png',
            levelHint: CetLevel.cet6,
            totalScoreHint: 486,
            sessionHint: '2026年6月',
          );
      expect(withReport.bestCet6?.reportPdfPath, '/tmp/cet6.pdf');
      expect(withReport.bestCet6?.reportImagePath, '/tmp/cet6.png');
      expect(withReport.bestCet6?.hasReport, isTrue);
      expect(withReport.reportCount, 1);
    });

    test('v2.1.8-v2.1.11 SchoolCalendarService deduplicates same-year duplicates in DOM order without Spring/Autumn labels, and filters QR/banners', () {
      // Unify en-dash & fullwidth dash spans, and keep calendar-year images grouped in one year
      expect(SchoolCalendarItem.normalizeAcademicYear('2025–2026学年校历'), '2025-2026学年');
      expect(SchoolCalendarItem.normalizeAcademicYear('2025－2026校历'), '2025-2026学年');
      expect(SchoolCalendarItem.normalizeAcademicYear('2025年春季学期校历'), '2025年');
      expect(SchoolCalendarItem.normalizeAcademicYear('2025年秋季学期校历'), '2025年');

      final now = DateTime(2026, 12, 5);
      final raw = [
        // Two images from the same year page in DOM order (even if hash id of 1 < 0!)
        SchoolCalendarItem(
          id: 'zzz_first',
          title: '2025年校历',
          articleUrl: 'https://jiaowu.hbwe.edu.cn/info/1036/1501.htm',
          imageUrl: 'https://jiaowu.hbwe.edu.cn/__local/A/1.jpg',
          localImagePath: '',
          publishedDate: '2025-07-10',
          fetchedAt: now,
          contentHash: 'hash_spring_25',
          domIndex: 0,
        ),
        SchoolCalendarItem(
          id: 'aaa_second',
          title: '2025年校历',
          articleUrl: 'https://jiaowu.hbwe.edu.cn/info/1036/1501.htm',
          imageUrl: 'https://jiaowu.hbwe.edu.cn/__local/A/2.jpg',
          localImagePath: '',
          publishedDate: '2025-07-10',
          fetchedAt: now,
          contentHash: 'hash_autumn_25',
          domIndex: 1,
        ),
        // Duplicate image via http scheme with identical byte hash
        SchoolCalendarItem(
          id: 'dup_spring',
          title: '2025年校历',
          articleUrl: 'http://jiaowu.hbwe.edu.cn/info/1036/1499.htm',
          imageUrl: 'http://jiaowu.hbwe.edu.cn/__local/B/dup.jpg',
          localImagePath: '',
          publishedDate: '2025-07-01',
          fetchedAt: now,
          contentHash: 'hash_spring_25',
          domIndex: 0,
        ),
        // Older duplicate article for the exact same year
        SchoolCalendarItem(
          id: 'old_article',
          title: '2025年校历',
          articleUrl: 'https://jiaowu.hbwe.edu.cn/info/1036/1400.htm',
          imageUrl: 'https://jiaowu.hbwe.edu.cn/__local/C/old.jpg',
          localImagePath: '',
          publishedDate: '2025-06-20',
          fetchedAt: now,
          contentHash: 'hash_old_25',
          domIndex: 0,
        ),
      ];
      final deduped = SchoolCalendarService.deduplicateCalendars(raw);
      expect(deduped.length, 2);
      expect(deduped.map((e) => e.displayYear).toSet(), {'2025年'});
      expect(deduped.every((e) => e.displaySemester.isEmpty), isTrue);
      expect(
        deduped.every(
          (e) => !e.title.contains('春季') && !e.title.contains('秋季'),
        ),
        isTrue,
      );
      expect(deduped.first.id, 'zzz_first');
      expect(deduped.last.id, 'aaa_second');

      // Dimension validator rejects small square QR codes (300x300) and thin banners (1200x160), accepts calendars (1000x1400)
      List<int> fakePng(int w, int h) {
        final b = List<int>.filled(4000, 0);
        b[0] = 0x89;
        b[1] = 0x50;
        b[2] = 0x4E;
        b[3] = 0x47;
        b[16] = (w >> 24) & 0xFF;
        b[17] = (w >> 16) & 0xFF;
        b[18] = (w >> 8) & 0xFF;
        b[19] = w & 0xFF;
        b[20] = (h >> 24) & 0xFF;
        b[21] = (h >> 16) & 0xFF;
        b[22] = (h >> 8) & 0xFF;
        b[23] = h & 0xFF;
        return b;
      }

      expect(SchoolCalendarService.isValidImageBytes(fakePng(300, 300)), isFalse);
      expect(SchoolCalendarService.isValidImageBytes(fakePng(1200, 160)), isFalse);
      expect(SchoolCalendarService.isValidImageBytes(fakePng(1000, 1400)), isTrue);
    });

    test('v2.1.9 rejects wide NEEA header banners, prevents CET-4/CET-6 report cross-binding, and persists agendaMode', () {
      List<int> fakePngBytes(int w, int h) {
        final b = List<int>.filled(9000, 0);
        b[0] = 0x89;
        b[1] = 0x50;
        b[2] = 0x4E;
        b[3] = 0x47;
        b[16] = (w >> 24) & 0xFF;
        b[17] = (w >> 16) & 0xFF;
        b[18] = (w >> 8) & 0xFF;
        b[19] = w & 0xFF;
        b[20] = (h >> 24) & 0xFF;
        b[21] = (h >> 16) & 0xFF;
        b[22] = (h >> 8) & 0xFF;
        b[23] = h & 0xFF;
        return b;
      }

      // Reject wide `中国教育考试网` header banner (600x130) & accept A4 portrait report (1000x1414)
      expect(CetParser.isValidReportImageBytes(fakePngBytes(600, 130)), isFalse);
      expect(CetParser.isValidReportImageBytes(fakePngBytes(1000, 1414)), isTrue);

      // Extract exact level & reportNo from PDF URL/bytes
      final pdfHint = CetParser.extractHintsFromPdfOrUrl(
        url: 'https://cjcx.neea.edu.cn/downloadPdf?id=261213071003606',
      );
      expect(pdfHint.level, CetLevel.cet6);
      expect(pdfHint.session, '2026年6月');
      expect(pdfHint.reportNo, '261213071003606');

      // Strict level guard: CET-6 report MUST bind to CET-6 and NEVER overwrite CET-4!
      const base = CetData(
        scores: [
          CetScoreRecord(
            id: 'cet4_202512_518',
            level: CetLevel.cet4,
            examSession: '2025年12月',
            totalScore: 518,
            reportNumber: '252113071003606',
          ),
          CetScoreRecord(
            id: 'cet6_202606_486',
            level: CetLevel.cet6,
            examSession: '2026年6月',
            totalScore: 486,
            reportNumber: '261213071003606',
          ),
        ],
      );
      final res6 = base.attachReportFilesWithMatch(
        pdfPath: '/tmp/cet6.pdf',
        imagePath: '/tmp/cet6.png',
        levelHint: CetLevel.cet6,
        reportNoHint: '261213071003606',
      );
      expect(res6.attachedTo?.level, CetLevel.cet6);
      expect(res6.data.bestCet4?.hasReport, isFalse);
      expect(res6.data.bestCet6?.reportPdfPath, '/tmp/cet6.pdf');

      // Ambiguous report with NO matching hints does NOT blindly corrupt CET-4 when 2 records exist
      final resNoHint = base.attachReportFilesWithMatch(imagePath: '/tmp/unknown.png');
      expect(resNoHint.attachedTo, isNull);
      expect(resNoHint.data.bestCet4?.hasReport, isFalse);
      expect(resNoHint.data.bestCet6?.hasReport, isFalse);

      // UiPreferences persists timetableAgendaMode across restarts
      const prefs = UiPreferences(timetableAgendaMode: true);
      final restored = UiPreferences.fromJsonString(prefs.toJsonString());
      expect(restored.timetableAgendaMode, isTrue);
    });
  });

  group('HubCloudService & Cloudflare Worker + D1 integration', () {
    test('compares semantic versions and parses Worker & GitHub release payloads', () {
      expect(compareAppVersions('2.1.18', '2.1.17'), greaterThan(0));
      expect(compareAppVersions('v2.2.0', '2.1.17'), greaterThan(0));
      expect(compareAppVersions('2.1.17', 'v2.1.17'), 0);
      expect(compareAppVersions('2.1.16', '2.1.17'), lessThan(0));

      final workerData = HubCloudService.parseWorkerBootstrap({
        'ok': true,
        'latestRelease': {
          'version': '2.2.0',
          'buildNumber': 25,
          'notes': '- 新增云端更新检查',
          'downloadUrl': 'https://github.com/Yyyy-tag/pool/releases/download/v2.2.0/shuichi-v2.2.0.apk',
          'mirrorUrl': 'https://dl.example.com/shuichi-v2.2.0.apk',
          'htmlUrl': 'https://github.com/Yyyy-tag/pool/releases',
          'forceUpdate': false,
          'source': 'd1',
        },
        'announcement': {
          'id': 'ann_1',
          'title': '教务系统维护通知',
          'body': '今晚 23:00 例行维护',
          'level': 'warn',
        },
        'remoteConfig': {'term_start_monday': '2026-08-31'},
      });

      expect(workerData.latestRelease, isNotNull);
      expect(
        workerData.latestRelease!.isNewerThan(
          currentVersion: '2.1.17',
          currentBuild: 24,
        ),
        isTrue,
      );
      expect(
        workerData.latestRelease!.preferredDownloadUrl,
        'https://dl.example.com/shuichi-v2.2.0.apk',
      );
      expect(workerData.announcement?.isWarn, isTrue);
      expect(workerData.remoteConfig['term_start_monday'], '2026-08-31');

      final ghRel = HubCloudService.parseGitHubLatestRelease({
        'tag_name': 'v2.1.18',
        'body': 'Release notes',
        'html_url': 'https://github.com/Yyyy-tag/pool/releases/tag/v2.1.18',
        'assets': [
          {
            'name': 'shuichi-v2.1.18.apk',
            'browser_download_url':
                'https://github.com/Yyyy-tag/pool/releases/download/v2.1.18/shuichi-v2.1.18.apk',
          },
        ],
      });
      expect(ghRel?.version, '2.1.18');
      expect(
        ghRel?.downloadUrl,
        'https://github.com/Yyyy-tag/pool/releases/download/v2.1.18/shuichi-v2.1.18.apk',
      );
      expect(
        ghRel?.preferredDownloadUrl,
        'https://ghfast.top/https://github.com/Yyyy-tag/pool/releases/download/v2.1.18/shuichi-v2.1.18.apk',
      );
    });

    test('sanitizes diagnostics PII and deduplicates daily anonymous pings', () async {
      final cleaned = HubCloudService.sanitizeDiagnosticsText(
        'Cookie: JSESSIONID=ABC123XYZ; route=deadbeef; token=secret_val; '
        'user=2024010815 jwt=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTYifQ.sig1234567890',
      );
      expect(cleaned, isNot(contains('ABC123XYZ')));
      expect(cleaned, isNot(contains('deadbeef')));
      expect(cleaned, isNot(contains('secret_val')));
      expect(cleaned, isNot(contains('2024010815')));
      expect(cleaned, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(cleaned, contains('[STUDENT_ID_REDACTED]'));
      expect(cleaned, contains('[JWT_REDACTED]'));

      expect(
        HubCloudService.beijingDayKey(DateTime.utc(2026, 12, 9, 17, 30)),
        '2026-12-10',
      );

      SharedPreferences.setMockInitialValues({});
      int pingHits = 0;
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.endsWith('/api/v1/ping')) {
              pingHits++;
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'ok': true, 'day': '2026-12-09'},
                ),
              );
              return;
            }
            handler.next(options);
          },
        ),
      );

      var now = DateTime.utc(2026, 12, 9, 5, 0); // 13:00 Beijing
      final svc = HubCloudService(
        dio: dio,
        cloudApiBaseUrl: 'https://pool-api.example.com',
        clock: () => now,
      );

      expect(await svc.sendDailyPingIfNeeded(), isTrue);
      expect(await svc.sendDailyPingIfNeeded(), isFalse);
      expect(pingHits, 1);

      // Next Beijing day allows another ping
      now = DateTime.utc(2026, 12, 10, 5, 0);
      expect(await svc.sendDailyPingIfNeeded(), isTrue);
      expect(pingHits, 2);
    });
  });

  group('AppUpdateService in-app APK downloader', () {
    test('builds ordered direct APK routes and ignores webpage-only links', () {
      const release = AppReleaseInfo(
        version: '2.1.21',
        downloadUrl:
            'https://github.com/Yyyy-tag/pool/releases/download/v2.1.21/shuichi-v2.1.21.apk',
        mirrorUrl:
            'https://ghfast.top/https://github.com/Yyyy-tag/pool/releases/download/v2.1.21/shuichi-v2.1.21.apk',
        htmlUrl: 'https://github.com/Yyyy-tag/pool/releases/tag/v2.1.21',
      );
      final routes = AppUpdateService.buildCandidateRoutes(release);
      expect(routes.length, 2);
      expect(routes[0].label, '主连接');
      expect(routes[0].label, isNot(contains('镜像')));
      expect(routes[0].url, release.mirrorUrl);
      expect(routes[1].label, '备用连接');
      expect(routes[1].label, isNot(contains('镜像')));
      expect(routes[1].url, release.downloadUrl);

      const pageOnly = AppReleaseInfo(
        version: '2.1.21',
        downloadUrl: 'https://github.com/Yyyy-tag/pool/releases/tag/v2.1.21',
        htmlUrl: 'https://github.com/Yyyy-tag/pool/releases/tag/v2.1.21',
      );
      expect(AppUpdateService.buildCandidateRoutes(pageOnly), isEmpty);
      expect(AppUpdateService.apkFileNameFor('v2.1.21'), 'shuichi-v2.1.21.apk');
    });

    test(
        'falls back when mirror returns HTML, validates APK header, reuses cache, and cleans outdated APKs',
        () async {
      final tmpRoot = await Directory.systemTemp.createTemp('shuichi_upd_test_');
      addTearDown(() async {
        if (await tmpRoot.exists()) {
          await tmpRoot.delete(recursive: true);
        }
      });

      final fakeApkBytes = Uint8List(4096);
      fakeApkBytes[0] = 0x50; // P
      fakeApkBytes[1] = 0x4B; // K
      fakeApkBytes[2] = 0x03;
      fakeApkBytes[3] = 0x04;
      for (int i = 4; i < fakeApkBytes.length; i++) {
        fakeApkBytes[i] = i % 251;
      }

      int mirrorHits = 0;
      int directHits = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((HttpRequest req) async {
        if (req.uri.path == '/mirror/shuichi-v2.1.21.apk') {
          mirrorHits++;
          req.response.statusCode = 200;
          req.response.headers.contentType = ContentType.html;
          req.response.write('<html><body>502 Bad Gateway</body></html>');
          await req.response.close();
          return;
        }
        if (req.uri.path == '/direct/shuichi-v2.1.21.apk') {
          directHits++;
          req.response.statusCode = 200;
          req.response.headers.contentType =
              ContentType('application', 'vnd.android.package-archive');
          req.response.headers.contentLength = fakeApkBytes.length;
          req.response.add(fakeApkBytes);
          await req.response.close();
          return;
        }
        req.response.statusCode = 404;
        await req.response.close();
      });

      final base = 'http://127.0.0.1:${server.port}';
      final release = AppReleaseInfo(
        version: '2.1.21',
        mirrorUrl: '$base/mirror/shuichi-v2.1.21.apk',
        downloadUrl: '$base/direct/shuichi-v2.1.21.apk',
      );

      final svc = AppUpdateService(
        updatesDirProvider: () async => tmpRoot,
        minValidApkBytes: 1024,
        isAndroidOverride: true,
      );

      final events = <AppUpdateProgress>[];
      final res = await svc.downloadApk(
        release,
        onProgress: events.add,
      );

      expect(res.isSuccess, isTrue);
      expect(res.fromCache, isFalse);
      expect(res.fileSize, fakeApkBytes.length);
      expect(res.routeLabel, '备用连接');
      expect(res.routeLabel, isNot(contains('镜像')));
      expect(mirrorHits, 1);
      expect(directHits, 1);
      expect(events.any((e) => e.switchingRoute), isTrue);
      expect(await File(res.filePath!).exists(), isTrue);

      // Second call hits local cache with zero extra network calls
      final cachedRes = await svc.downloadApk(
        release,
        onProgress: (_) {},
      );
      expect(cachedRes.isSuccess, isTrue);
      expect(cachedRes.fromCache, isTrue);
      expect(mirrorHits, 1);
      expect(directHits, 1);

      // Outdated APK cleanup keeps newer version and removes <= currentVersion + .part
      final newerApk = File('${tmpRoot.path}${Platform.pathSeparator}shuichi-v2.1.22.apk');
      final partFile = File('${tmpRoot.path}${Platform.pathSeparator}shuichi-v2.1.22.apk.part');
      await newerApk.writeAsBytes(fakeApkBytes);
      await partFile.writeAsBytes(const [1, 2, 3]);

      await svc.cleanupOutdatedApks(currentVersion: '2.1.21');
      expect(await File(res.filePath!).exists(), isFalse);
      expect(await partFile.exists(), isFalse);
      expect(await newerApk.exists(), isTrue);
    });
  });

  group('EmptyRoom async race condition protection', () {
    test(
        'switching Cached -> Uncached -> Cached quickly keeps cached rooms even after slow uncached request resolves (both date and period)',
        () async {
      final cache = _InMemoryEmptyRoomCache();
      final client = _ControlledEmptyRoomClient();
      final controller = AppController(cache: cache, client: client);
      addTearDown(controller.dispose);

      const roomA = EmptyRoomItem(
        roomId: 'A101',
        roomCode: '4-A101',
        roomName: '4号楼A栋101',
        building: '4号楼',
      );
      const roomB = EmptyRoomItem(
        roomId: 'B202',
        roomCode: '4-B202',
        roomName: '4号楼B栋202',
        building: '4号楼',
      );
      const roomP34 = EmptyRoomItem(
        roomId: 'C303',
        roomCode: '4-C303',
        roomName: '4号楼C栋303',
        building: '4号楼',
      );

      final queryA = EmptyRoomQuery(
        xnm: '2026',
        xqm: '3',
        week: 10,
        dayOfWeek: 1,
        periods: {1, 2},
      );
      final queryB = EmptyRoomQuery(
        xnm: '2026',
        xqm: '3',
        week: 10,
        dayOfWeek: 2,
        periods: {1, 2},
      );
      final queryPeriod34 = EmptyRoomQuery(
        xnm: '2026',
        xqm: '3',
        week: 10,
        dayOfWeek: 1,
        periods: {3, 4},
      );

      await cache.saveEmptyRoomsCache(queryA.cacheKey, const [roomA]);

      // 1. Load cached Date A
      await controller.queryEmptyRooms(queryA);
      expect(controller.emptyRooms.map((r) => r.roomId), ['A101']);
      expect(controller.loadedEmptyRoomsQueryKey, queryA.cacheKey);

      // 2. Switch to uncached Date B (stays in flight)
      final completerB = Completer<List<EmptyRoomItem>>();
      client.pending[queryB.cacheKey] = completerB;
      final futureB = controller.queryEmptyRooms(queryB);
      await Future<void>.delayed(Duration.zero);
      expect(controller.loadingRooms, isTrue);

      // 3. Rapidly switch back to cached Date A before B finishes:
      //    L1 synchronous peek updates state BEFORE any await -> 0ms zero flash!
      final switchBackFuture = controller.queryEmptyRooms(queryA);
      expect(controller.loadingRooms, isFalse);
      expect(controller.emptyRooms.map((r) => r.roomId), ['A101']);
      expect(controller.loadedEmptyRoomsQueryKey, queryA.cacheKey);
      await switchBackFuture;

      // 4. Slow Date B finally returns: must NOT overwrite currently displayed Date A,
      //    yet should still populate cache for Date B!
      completerB.complete(const [roomB]);
      await futureB;
      expect(controller.emptyRooms.map((r) => r.roomId), ['A101']);
      expect(controller.loadedEmptyRoomsQueryKey, queryA.cacheKey);
      expect(controller.loadingRooms, isFalse);
      final cachedB = await cache.loadEmptyRoomsCache(queryB.cacheKey);
      expect(cachedB?.rooms.map((r) => r.roomId), ['B202']);

      // 5. Same race test for rapid period switch: {1,2} -> uncached {3,4} -> back to {1,2}
      final completerP34 = Completer<List<EmptyRoomItem>>();
      client.pending[queryPeriod34.cacheKey] = completerP34;
      final futureP34 = controller.queryEmptyRooms(queryPeriod34);
      await Future<void>.delayed(Duration.zero);
      await controller.queryEmptyRooms(queryA);
      completerP34.complete(const [roomP34]);
      await futureP34;
      expect(controller.emptyRooms.map((r) => r.roomId), ['A101']);
      expect(controller.loadedEmptyRoomsQueryKey, queryA.cacheKey);
    });
  });

  group('v2.1.25 Core Logic', () {
    test('ScheduleConfig.findActiveOrRecentCourse matches during class and within 10 min after end', () {
      final schedule = ScheduleConfig.forSeason(ScheduleSeason.winter);
      final tt = TimetableData(
        xnm: '2026',
        xqm: '3',
        syncedAt: DateTime(2026, 12, 14),
        courses: [
          CourseItem(
            courseId: 'SL101',
            name: '水力学',
            teacher: '张建华',
            room: '1号楼 302',
            dayOfWeek: 1, // Monday (08:00 - 09:35)
            startPeriod: 1,
            endPeriod: 2,
            weeksText: '1-16周',
            weeks: {1, 2, 3},
          ),
          CourseItem(
            courseId: 'SX202',
            name: '无教室课程',
            teacher: '李老师',
            room: '',
            dayOfWeek: 1,
            startPeriod: 3,
            endPeriod: 4,
            weeksText: '1-16周',
            weeks: {1, 2, 3},
          ),
        ],
      );

      // Monday 2026-12-14
      expect(
        schedule.findActiveOrRecentCourse(
          tt,
          currentWeek: 2,
          now: DateTime(2026, 12, 14, 7, 55),
        ),
        isNull,
      );
      expect(
        schedule
            .findActiveOrRecentCourse(
              tt,
              currentWeek: 2,
              now: DateTime(2026, 12, 14, 8, 15),
            )
            ?.name,
        '水力学',
      );
      // 5-min break between period 1 and 2
      expect(
        schedule
            .findActiveOrRecentCourse(
              tt,
              currentWeek: 2,
              now: DateTime(2026, 12, 14, 8, 47),
            )
            ?.name,
        '水力学',
      );
      // 7 minutes after 09:35 end -> still within 10-min window
      expect(
        schedule
            .findActiveOrRecentCourse(
              tt,
              currentWeek: 2,
              now: DateTime(2026, 12, 14, 9, 42),
            )
            ?.name,
        '水力学',
      );
      // Exact +10:00 boundary (09:45:00)
      expect(
        schedule
            .findActiveOrRecentCourse(
              tt,
              currentWeek: 2,
              now: DateTime(2026, 12, 14, 9, 45, 0),
            )
            ?.name,
        '水力学',
      );
      // +10:01 -> expired, back to null
      expect(
        schedule.findActiveOrRecentCourse(
          tt,
          currentWeek: 2,
          now: DateTime(2026, 12, 14, 9, 45, 1),
        ),
        isNull,
      );
      // Empty-room course during 3-4 (10:00) is skipped
      expect(
        schedule.findActiveOrRecentCourse(
          tt,
          currentWeek: 2,
          now: DateTime(2026, 12, 14, 10, 0),
        ),
        isNull,
      );
      // Non-matching teaching week
      expect(
        schedule.findActiveOrRecentCourse(
          tt,
          currentWeek: 8,
          now: DateTime(2026, 12, 14, 8, 15),
        ),
        isNull,
      );
    });

    test('SecondClass enforces 1 credit per 必修 item and 1 total credit for 选修', () {
      final data = SecondClassData(
        totalScore: 5.2,
        targetScore: 5.0,
        syncedAt: DateTime(2026, 12, 16),
        groups: const [
          SecondClassGroup(
            name: '必修',
            score: 4.2,
            requiredScore: 4.0,
            children: [
              SecondClassCategory(name: '思想政治素养', score: 0.0, targetScore: 0.0),
              SecondClassCategory(name: '志愿服务', score: 0.0, targetScore: 0.0),
              SecondClassCategory(name: '社会实践', score: 0.0, targetScore: 0.0),
              SecondClassCategory(name: '美育实践', score: 4.2, targetScore: 1.0),
            ],
          ),
          SecondClassGroup(
            name: '选修',
            score: 1.0,
            requiredScore: 1.0,
            children: [
              SecondClassCategory(name: '创新创业', score: 0.6, targetScore: 1.0),
              SecondClassCategory(name: '文体活动', score: 0.4, targetScore: 0.0),
            ],
          ),
        ],
        records: const [],
      );

      final req = data.groups[0];
      final elec = data.groups[1];

      // 必修: 4.2 in one item only satisfies 1 of 4 items (capped at 1.0 -> 25%)
      expect(req.effectiveRequiredScore, 4.0);
      expect(req.effectiveScore, 1.0);
      expect(req.metChildrenCount, 1);
      expect(req.isMet, isFalse);
      expect(req.progress, closeTo(0.25, 0.001));
      for (final c in req.children) {
        expect(req.childTargetScore(c), 1.0);
      }

      // 选修: 0.6 + 0.4 = 1.0 total meets the 1-credit elective requirement; no per-child target
      expect(elec.effectiveRequiredScore, 1.0);
      expect(elec.isMet, isTrue);
      expect(elec.progress, closeTo(1.0, 0.001));
      for (final c in elec.children) {
        expect(elec.childTargetScore(c), 0.0);
      }

      // Overall graduation progress: (1.0 + 1.0) / 5.0 = 40%, not all met
      expect(data.effectiveTargetScore, 5.0);
      expect(data.effectiveEarnedScore, 2.0);
      expect(data.progress, closeTo(0.4, 0.001));
      expect(data.isAllMet, isFalse);
    });

    test('HubCloudService cleans verbose GitHub notes and auto-syncs missing Worker notes', () async {
      final cleaned = HubCloudService.cleanReleaseNotes('''
对比上一版本 `v2.1.24`，本次 `v2.1.25` 主要更新内容如下：
> 涉及模块：课表 · 空教室

### ✨ 新增与改进
- **课表**新增液态玻璃回本周按钮
- 空教室新增定位教室功能

### 📦 安装包信息
- **文件名**：`shuichi-v2.1.25.apk`
- **SHA-256**：`deadbeef`
- **国内镜像加速直链**：https://ghfast.top/https://github.com/Yyyy-tag/pool/releases/download/v2.1.25/shuichi-v2.1.25.apk
''');
      expect(cleaned, '- 课表新增液态玻璃回本周按钮\n- 空教室新增定位教室功能');
      expect(cleaned, isNot(contains('镜像')));
      expect(cleaned, isNot(contains('SHA-256')));

      // When Worker returns empty notes, HubCloudService supplements from GitHub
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
                      'version': '2.1.25',
                      'notes': '',
                      'downloadUrl':
                          'https://github.com/Yyyy-tag/pool/releases/download/v2.1.25/shuichi-v2.1.25.apk',
                    },
                  },
                ),
              );
              return;
            }
            if (options.path.contains('releases/latest')) {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'tag_name': 'v2.1.25',
                    'body': '- 自动同步的精简更新日志',
                    'assets': [
                      {
                        'name': 'shuichi-v2.1.25.apk',
                        'browser_download_url':
                            'https://github.com/Yyyy-tag/pool/releases/download/v2.1.25/shuichi-v2.1.25.apk',
                      }
                    ],
                  },
                ),
              );
              return;
            }
            handler.reject(DioException(requestOptions: options));
          },
        ),
      );
      final hub = HubCloudService(
        dio: dio,
        cloudApiBaseUrl: 'https://pool-test.example.com',
        githubLatestReleaseApiUrl: 'https://api.github.com/repos/test/pool/releases/latest',
      );
      final boot = await hub.fetchBootstrap();
      expect(boot?.latestRelease?.version, '2.1.25');
      expect(boot?.latestRelease?.notes, '- 自动同步的精简更新日志');
    });

    test(
        'UiPreferences defaults to pastel Soft-Glow cards and AppTheme assigns 20 unique non-repeating course colors',
        () {
      const defPrefs = UiPreferences();
      expect(defPrefs.cardStyle, TimetableCardStyle.pastel);

      // Legacy v1 preferences (without cardStyleSchema) migrate cleanly to pastel once
      final legacy = UiPreferences.fromJsonString(
        '{"defaultTab":"timetable","cardStyle":"vibrant"}',
      );
      expect(legacy.cardStyle, TimetableCardStyle.pastel);

      // Explicit v2 user selection of vibrant persists across reloads
      final explicitVibrant = UiPreferences.fromJsonString(
        defPrefs.copyWith(cardStyle: TimetableCardStyle.vibrant).toJsonString(),
      );
      expect(explicitVibrant.cardStyle, TimetableCardStyle.vibrant);

      // 20 distinct courses in one semester receive 20 unique colors (zero duplicates!)
      expect(AppTheme.courseColors.length, greaterThanOrEqualTo(20));
      const courses = [
        '水力学',
        '工程测量',
        '高等数学A',
        '大学英语',
        '理论力学',
        '材料力学',
        '结构力学',
        '土力学',
        '工程地质',
        '水工建筑物',
        '水利工程施工',
        '水文学原理',
        '水资源规划',
        '钢筋混凝土结构',
        '计算机程序设计',
        '概率论与数理统计',
        '线性代数',
        '马克思主义基本原理',
        '工程制图与CAD',
        '泵站与水电站',
      ];
      final colorMap = AppTheme.buildCourseColorMap(courses);
      expect(colorMap.length, courses.length);
      expect(colorMap.values.toSet().length, courses.length);

      // Same course resolves deterministically across calls
      final colorMapShuffled = AppTheme.buildCourseColorMap(courses.reversed);
      for (final c in courses) {
        expect(colorMapShuffled[c], colorMap[c]);
      }
    });

    test(
        'salute_cat.webp decodes cleanly via Skia with 43 frames and zero previous-frame ghosting',
        () async {
      final bytes =
          File('assets/easter_egg/salute_cat.webp').readAsBytesSync();
      final codec = await ui.instantiateImageCodec(bytes);
      expect(codec.frameCount, 43);

      // Decode sequentially through frame 35 to exercise real Skia frame disposal
      ui.Image? frame0Img;
      ui.Image? frame35Img;
      for (int i = 0; i <= 35; i++) {
        final fi = await codec.getNextFrame();
        if (i == 0) {
          frame0Img = fi.image;
        } else if (i == 35) {
          frame35Img = fi.image;
        } else {
          fi.image.dispose();
        }
      }

      expect(frame0Img!.width, 366);
      expect(frame0Img.height, 340);
      final rgba0 =
          (await frame0Img.toByteData(format: ui.ImageByteFormat.rawRgba))!
              .buffer
              .asUint8List();
      final rgba35 =
          (await frame35Img!.toByteData(format: ui.ImageByteFormat.rawRgba))!
              .buffer
              .asUint8List();

      // Pixel (45, 210) is on the raised saluting arm in frame 0 (opaque),
      // and MUST be completely cleared (alpha == 0) in frame 35 (handshake)!
      final off = (210 * 366 + 45) * 4 + 3;
      expect(rgba0[off], greaterThan(180));
      expect(rgba35[off], 0);

      frame0Img.dispose();
      frame35Img.dispose();
      codec.dispose();
    });

    test(
        'EmptyRoomItem & JwxtParser exclude useless placeholders, 沧州师院, and 高新区/7号楼 while keeping 本部 classrooms',
        () {
      final parsed = JwxtParser.parseEmptyRoomsJson({
        'items': [
          {'cd_id': '1', 'cdbh': '2-B503', 'cdmc': '2-B503', 'jxlmc': '2号楼', 'xqmc': '本部', 'zws': '72'},
          {'cd_id': '2', 'cdbh': '4-B308', 'cdmc': '4-B308', 'jxlmc': '4号楼', 'xqmc': '本部', 'zws': '90'},
          {'cd_id': '3', 'cdbh': 'DH1', 'cdmc': '大学生活动中心', 'jxlmc': '大活', 'xqmc': '本部', 'zws': '400'},
          {'cd_id': '4', 'cdbh': 'WLXX', 'cdmc': '网络学习', 'jxlmc': '无楼号', 'xqmc': '本部', 'zws': '0'},
          {'cd_id': '5', 'cdbh': 'XNPT', 'cdmc': '校内普通教室', 'jxlmc': '无楼号', 'xqmc': '本部', 'zws': '0'},
          {'cd_id': '6', 'cdbh': 'XNJF', 'cdmc': '校内机房', 'jxlmc': '无楼号', 'xqmc': '本部', 'zws': '0'},
          {'cd_id': '7', 'cdbh': 'XY', 'cdmc': '校园', 'jxlmc': '校园', 'xqmc': '本部', 'zws': '0'},
          {'cd_id': '8', 'cdbh': 'CZSY1', 'cdmc': '沧州师院东阶1', 'jxlmc': '沧州师院', 'xqmc': '沧州师院', 'zws': '100'},
          {'cd_id': '9', 'cdbh': '7-A101', 'cdmc': '7-A101', 'jxlmc': '7号楼', 'xqmc': '高新区校区', 'zws': '60'},
          {'cd_id': '10', 'cdbh': 'GXQ2', 'cdmc': '实训室1', 'jxlmc': '无楼号', 'xqmc': '高新区校区', 'zws': '50'},
        ],
      });

      expect(parsed.map((r) => r.roomName).toList(), [
        '2-B503',
        '4-B308',
        '大学生活动中心',
      ]);

      final opts = JwxtParser.parseRoomFilterOptions('''
        <select id="xqh_id">
          <option value="">全部</option>
          <option value="1">本部</option>
          <option value="2">高新区校区</option>
          <option value="3">沧州师院</option>
        </select>
        <select id="lh">
          <option value="1">1号楼</option>
          <option value="7">7号楼</option>
          <option value="9">校园</option>
        </select>
      ''');
      expect(opts.campuses.map((e) => e.label).toList(), ['本部']);
      expect(opts.buildings.map((e) => e.label).toList(), ['1号楼']);
    });

    test(
        'parseTimetableJson captures xsxx college/major/gradeYear and HubCloudService sends privacy-safe cohort ping',
        () async {
      final tt = JwxtParser.parseTimetableJson(
        {
          'xsxx': {
            'XM': '张同学',
            'BJMC': '水工2402班',
            'JGMC': '水利工程系',
            'ZYMC': '水利水电工程',
            'NJDM_ID': '2024',
          },
          'kbList': const [],
        },
        xnm: '2026',
        xqm: '3',
      );
      expect(tt.studentName, '张同学');
      expect(tt.className, '水工2402班');
      expect(tt.college, '水利工程系');
      expect(tt.major, '水利水电工程');
      expect(tt.gradeYear, '2024');

      final gradeMeta = JwxtParser.extractProfileMetaFromGradesJson({
        'items': [
          {
            'kcmc': '水力学',
            'jgmc': '水利工程系',
            'zymc': '水利水电工程',
            'bj': '水工2402班',
            'njdm_id': '2024',
          },
        ],
      });
      expect(gradeMeta.college, '水利工程系');
      expect(gradeMeta.major, '水利水电工程');
      expect(gradeMeta.className, '水工2402班');
      expect(gradeMeta.gradeYear, '2024');

      SharedPreferences.setMockInitialValues({});
      final sentPayloads = <Map<String, dynamic>>[];
      bool serverSupportsCohort = false;
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            sentPayloads.add(Map<String, dynamic>.from(options.data as Map));
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'ok': true,
                  if (serverSupportsCohort) 'cohortSaved': true,
                },
              ),
            );
          },
        ),
      );

      final hub = HubCloudService(
        dio: dio,
        cloudApiBaseUrl: 'https://example.test',
        clock: () => DateTime.utc(2026, 12, 19, 4, 0),
      );

      // 1. Cold-start ping without demographics
      expect(
        await hub.sendDailyPingIfNeeded(appVersion: '2.1.27', buildNumber: 35),
        isTrue,
      );
      expect(sentPayloads.length, 1);
      expect(sentPayloads.last.containsKey('gradeYear'), isFalse);

      // 2. Duplicate call with same empty demographics -> deduped
      expect(
        await hub.sendDailyPingIfNeeded(appVersion: '2.1.27', buildNumber: 35),
        isFalse,
      );
      expect(sentPayloads.length, 1);

      // 3. Ping against older Worker (without cohortSaved) must NOT permanently lock stamp
      expect(
        await hub.sendDailyPingIfNeeded(
          appVersion: '2.1.27',
          buildNumber: 35,
          gradeYear: '2024',
          college: '水利工程系',
          major: '水利水电工程',
          className: '水工2402班',
        ),
        isTrue,
      );
      expect(sentPayloads.length, 2);

      // 4. Once backend upgrades and acknowledges cohortSaved: true -> sends and then dedupes
      serverSupportsCohort = true;
      expect(
        await hub.sendDailyPingIfNeeded(
          appVersion: '2.1.27',
          buildNumber: 35,
          gradeYear: '2024',
          college: '水利工程系',
          major: '水利水电工程',
          className: '水工2402班',
        ),
        isTrue,
      );
      expect(sentPayloads.length, 3);
      expect(sentPayloads.last['gradeYear'], '2024级');
      expect(sentPayloads.last['college'], '水利工程系');
      expect(sentPayloads.last['major'], '水利水电工程');
      expect(sentPayloads.last['className'], '水工2402班');
      expect(sentPayloads.last.containsKey('studentId'), isFalse);
      expect(sentPayloads.last.containsKey('name'), isFalse);

      // 5. Repeat with same cohort metadata on same day -> deduped
      expect(
        await hub.sendDailyPingIfNeeded(
          appVersion: '2.1.27',
          buildNumber: 35,
          gradeYear: '2024级',
          college: '水利工程系',
          major: '水利水电工程',
          className: '水工2402班',
        ),
        isFalse,
      );
      expect(sentPayloads.length, 3);
    });

    test(
        'inferEnrollmentYear and case-insensitive exam/timetable cohort extraction handle all HBWE class formats',
        () {
      expect(JwxtConstants.inferEnrollmentYear(className: '水工2402班'), 2024);
      expect(JwxtConstants.inferEnrollmentYear(className: '计算机24-1班'), 2024);
      expect(JwxtConstants.inferEnrollmentYear(className: '24级土木1班'), 2024);
      expect(JwxtConstants.inferEnrollmentYear(className: '23软件工程2班'), 2023);
      expect(JwxtConstants.inferEnrollmentYear(className: '水工241班'), 2024);
      expect(JwxtConstants.inferEnrollmentYear(className: '2025级电气1班'), 2025);

      final ttAlt = JwxtParser.parseTimetableJson(
        {
          'xsxx': {
            'xh_id': '2023051234',
            'xsxm': '李同学',
            'xzb': '23计算机1班',
            'xymc': '计算机系',
            'zyfxmc': '计算机科学与技术',
            'rxnj': '2023',
          },
          'kbList': const [],
        },
        xnm: '2026',
        xqm: '3',
      );
      expect(ttAlt.studentId, '2023051234');
      expect(ttAlt.studentName, '李同学');
      expect(ttAlt.className, '23计算机1班');
      expect(ttAlt.college, '计算机系');
      expect(ttAlt.major, '计算机科学与技术');
      expect(ttAlt.gradeYear, '2023');

      final examMeta = JwxtParser.extractProfileMetaFromExamsJson({
        'items': [
          {
            'kcmc': '工程力学',
            'XYMC': '土木工程系',
            'ZYMC': '土木工程',
            'BJMC': '土木24-2班',
            'NJMC': '2024级',
          },
        ],
      });
      expect(examMeta.college, '土木工程系');
      expect(examMeta.major, '土木工程');
      expect(examMeta.className, '土木24-2班');
      expect(examMeta.gradeYear, '2024级');
    });
  });
}

class _InMemoryEmptyRoomCache extends LocalCacheService {
  final Map<String, CachedEmptyRooms> _store = {};
  List<EmptyRoomItem> _catalog = const [];

  @override
  CachedEmptyRooms? peekEmptyRoomsCache(
    String queryKey, {
    Duration maxAge = const Duration(hours: 12),
  }) {
    return _store[queryKey];
  }

  @override
  Future<void> saveEmptyRoomsCache(
    String queryKey,
    List<EmptyRoomItem> rooms,
  ) async {
    _store[queryKey] = CachedEmptyRooms(
      rooms: List<EmptyRoomItem>.from(rooms),
      cachedAt: DateTime.now(),
    );
  }

  @override
  Future<CachedEmptyRooms?> loadEmptyRoomsCache(
    String queryKey, {
    Duration maxAge = const Duration(hours: 12),
  }) async {
    return _store[queryKey];
  }

  @override
  Future<List<EmptyRoomItem>> mergeAllRoomsCatalog(
    List<EmptyRoomItem> incoming,
  ) async {
    _catalog = [..._catalog, ...incoming];
    return _catalog;
  }
}

class _ControlledEmptyRoomClient extends JwxtClient {
  final Map<String, Completer<List<EmptyRoomItem>>> pending = {};

  @override
  Future<RoomFilterOptions> fetchRoomFilterOptions({
    bool allowAutoRelogin = true,
  }) async {
    return const RoomFilterOptions(
      campuses: [SelectOption(value: '1', label: '主校区')],
    );
  }

  @override
  Future<List<EmptyRoomItem>> fetchEmptyRooms(
    EmptyRoomQuery query, {
    bool allowAutoRelogin = true,
  }) {
    final c = pending[query.cacheKey];
    if (c != null) return c.future;
    return Future.value(const []);
  }
}
