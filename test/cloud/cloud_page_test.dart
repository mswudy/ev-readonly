import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/cloud/zeeho_cloud_controller.dart';
import 'package:evreadonly/ui/app_theme.dart';
import 'package:evreadonly/ui/cloud_page.dart';

import 'cloud_test_support.dart';

const String _vin = 'TESTVIN0000000001';

const List<String> _segments = <String>['概览', '电池', '骑行', '消息积分', '更多'];

const String _infoText =
    '云数据来自极核官方接口：仅在 App 前台刷新（打开 / 回到前台 / 手动 / 已设的自动间隔），'
    '不控车、不标已读、不后台轮询。登录可能顶掉官方 App（单会话）。';

const String _footerText = '极核云端只做读取与每日签到；签到是唯一允许的账号写入动作。';

const String _logoutExplain = '本机将清除登录令牌、手机号与车辆选择；App 凭据与云端偏好保留。';

Map<String, Object?> _homeData() => <String, Object?>{
  'vinNo': _vin,
  'vehicleName': 'Test Bike',
  'bindingUserId': 'U42',
  'bmssoc': '55',
  'hmiRidableMile': 11,
  'onlineStatus': 'ONLINE',
  'totalRideMile': 128.5,
  'whetherChargeState': '0',
  'seatLockState': 1,
  'location': <String, Object?>{'lat': '30.25', 'lng': 120.1},
  'refreshTime': '2026-10-23 21:00:00',
  'encryptInfo': <String, Object?>{'key': 'must-not-leak'},
};

MockClient _gateway(
  List<http.Request> captured, {
  Set<String> failPaths = const <String>{},
}) {
  return MockClient((request) async {
    captured.add(request);
    final path = request.url.path;
    if (failPaths.any(path.endsWith)) {
      return http.Response(
        jsonEncode(<String, Object?>{
          'code': '500',
          'message': 'partial failure',
        }),
        500,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
    }
    if (path.endsWith('/vehicle/list')) {
      return okResponse(<Object?>[
        <String, Object?>{'vinNo': _vin, 'vehicleName': 'Test Bike'},
      ]);
    }
    if (path.endsWith('/vehicleHomePageV2/$_vin')) {
      return okResponse(_homeData());
    }
    if (path.endsWith('/vehicle/widgets/$_vin')) {
      return okResponse(<String, Object?>{
        'bmssoc': '69',
        'batteryLevel': '100',
        'hmiRidableMile': 33,
        'voltage': 79.1,
        'address': '测试地址',
        'vehicleName': 'Widget Bike',
        'location': <String, Object?>{
          'latitude': '30.25',
          'longitude': 120.1,
          'locationTime': '2026-10-23 21:05:00',
        },
      });
    }
    if (path.endsWith('/batteryInfo/$_vin')) {
      return okResponse(<String, Object?>{
        'chargeStateStr': '充电中',
        'voltage': 79.14,
        'current': 5.5,
        'batteryTemp': 28,
        'bmssoc': 64,
        'hmiRidableMile': 55,
        'powerUseToday': '1.2',
        'powerUseMonth': 23.4,
        'chargeCount': '12',
      });
    }
    if (path.endsWith('/app/vehicle/tire/monitoring')) {
      return okResponse(<String, Object?>{
        'realTimeData': <Object?>[
          <String, Object?>{
            'sensorPosition': 1,
            'tirePressure': '2.2',
            'tireTemp': '31.5',
            'warningType': 0,
          },
          <String, Object?>{
            'sensorPosition': 2,
            'tirePressure': '0',
            'tireTemp': '0',
            'warningType': 1,
          },
        ],
      });
    }
    if (path.endsWith('/signin/count')) {
      return okResponse(<String, Object?>{'count': 5, 'signStatus': 1});
    }
    if (path.endsWith('/app/Message/allUnRead')) return okResponse(2);
    if (path.endsWith('/app/Message/list_v2')) {
      return okResponse(<String, Object?>{'records': <Object?>[], 'total': 0});
    }
    if (path.endsWith('/integral/totalIntegral')) return okResponse(120);
    if (path.endsWith('/integral/getByUserId')) {
      return okResponse(<Object?>[]);
    }
    if (path.endsWith('/setting/other/U42')) {
      return okResponse(<String, Object?>{'uid': 'U42', 'nickname': 'Tester'});
    }
    if (path.endsWith('/homeRideInfo')) {
      return okResponse(<String, Object?>{
        'rideMileageDay': 0,
        'lastRideMileage': 0.6,
        'lastRidingTimeUnitMinute': 4,
        'rideMileageTotal': 6889.1,
      });
    }
    if (path.endsWith('/myRideInfo')) {
      final now = DateTime.now();
      String dateText(DateTime d) =>
          '${d.year}.${d.month.toString().padLeft(2, '0')}.'
          '${d.day.toString().padLeft(2, '0')}';
      return okResponse(<String, Object?>{
        // All-time totals; they must never be displayed as this month's.
        'rideMileageTotal': 6889.1,
        'ridingTimeTotalUnitMinute': 9999,
        'rideRecordList': <Object?>[
          <String, Object?>{
            'date': dateText(now.subtract(const Duration(days: 1))),
            'rideMileage': '10',
            'ridingTimeDayUnitMinute': 15,
          },
          <String, Object?>{
            'date': dateText(now),
            'rideMileage': '0.6',
            'ridingTimeDayUnitMinute': 4,
            'maxSpeed': '25',
          },
        ],
      });
    }
    return http.Response(
      jsonEncode(<String, Object?>{
        'code': '500',
        'message': 'unhandled $path',
      }),
      500,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  });
}

void _quietPrefs() {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'zeeho_auto_refresh_minutes': 0,
    'zeeho_auto_signin': true,
  });
}

void _loggedInStorage() {
  FlutterSecureStorage.setMockInitialValues(<String, String>{
    'zeeho_app_id': testAppId,
    'zeeho_app_secret': testAppSecret,
    'zeeho_basic': testBasic,
    'zeeho_token': accessToken,
    'zeeho_user_id': 'U42',
  });
}

void _configuredOnlyStorage() {
  FlutterSecureStorage.setMockInitialValues(<String, String>{
    'zeeho_app_id': testAppId,
    'zeeho_app_secret': testAppSecret,
    'zeeho_basic': testBasic,
  });
}

Future<void> _pumpUntilDashboard(
  WidgetTester tester,
  ZeehoCloudController controller,
) async {
  for (var i = 0; i < 120; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (controller.widgets != null &&
        controller.batteryInfo != null &&
        controller.tirePressure != null &&
        controller.monthRide != null &&
        controller.rideSummary != null &&
        controller.profile != null &&
        controller.signinMessage != null &&
        !controller.isBusy &&
        !controller.isSigninBusy) {
      break;
    }
  }
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _tapSegment(WidgetTester tester, String label) async {
  final finder = find.text(label);
  expect(finder, findsOneWidget);
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

double _listOffset(WidgetTester tester) {
  final state = tester.state<ScrollableState>(
    find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  return state.position.pixels;
}

Finder _selectedSegment() => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      widget.properties.button == true &&
      widget.properties.selected == true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'cloud dashboard shows one segment at a time and keeps every section reachable',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 5600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      _quietPrefs();
      _loggedInStorage();
      final captured = <http.Request>[];
      final controller = ZeehoCloudController(httpClient: _gateway(captured));
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: CloudPage(cloud: controller),
        ),
      );
      await _pumpUntilDashboard(tester, controller);
      expect(controller.sectionErrors, isEmpty);
      // No refresh is in flight once the dashboard has settled; switching
      // segments below must not add a single request.
      final requestsBeforeTabs = captured.length;

      // Logged in: five segments, overview selected by default.
      for (final label in _segments) {
        expect(find.text(label), findsOneWidget);
      }
      expect(_selectedSegment(), findsOneWidget);
      expect(
        find.descendant(of: _selectedSegment(), matching: find.text('概览')),
        findsOneWidget,
      );
      expect(find.byTooltip('刷新云数据'), findsOneWidget);
      expect(find.byTooltip('退出登录'), findsNothing);

      // Overview: snapshot merges live battery/widget telemetry (SOC 64 from
      // batteryInfo, not 55 home / 69 widgets; voltage/address from widgets).
      expect(find.text('Test Bike'), findsOneWidget);
      expect(find.text('在线'), findsOneWidget);
      expect(find.text('已锁'), findsOneWidget);
      expect(find.text('测试地址'), findsOneWidget);
      expect(find.text('30.25000, 120.10000'), findsOneWidget);
      expect(find.text('剩余电量'), findsOneWidget);
      expect(find.text('64%'), findsOneWidget);
      expect(find.text('55%'), findsNothing);
      expect(find.text('55 km'), findsOneWidget);
      expect(find.text('79.1 V'), findsOneWidget);
      expect(find.text('充电中'), findsOneWidget);
      expect(find.text('128.5 km'), findsOneWidget);

      // Nothing from the other four segments is built while on overview.
      expect(find.text('已登录：Tester'), findsNothing);
      expect(find.text('电池与充电'), findsNothing);
      expect(find.text('BMS 电量'), findsNothing);
      expect(find.text('胎压（云端）'), findsNothing);
      expect(find.text('每日签到'), findsNothing);
      expect(find.text('积分与消息'), findsNothing);
      expect(find.text('骑行统计'), findsNothing);
      expect(find.text('本月每日记录'), findsNothing);
      expect(find.textContaining('更多数据（'), findsNothing);
      expect(find.text('退出登录'), findsNothing);
      expect(find.text(_infoText), findsNothing);
      expect(find.text(_footerText), findsNothing);

      // Battery: battery card + tire card only. SOC 64 / charging / range 55
      // are the live values; the snapshot's location and online chip are gone.
      await _tapSegment(tester, '电池');
      expect(find.text('电池与充电'), findsOneWidget);
      expect(find.text('BMS 电量'), findsOneWidget);
      expect(find.text('55%'), findsNothing);
      expect(find.text('64%'), findsOneWidget);
      expect(find.text('充电中'), findsOneWidget);
      expect(find.text('79.1 V'), findsOneWidget);
      expect(find.text('5.5 A'), findsOneWidget);
      expect(find.text('28 °C'), findsOneWidget);
      expect(find.text('55 km'), findsOneWidget);
      expect(find.text('1.2 kWh'), findsOneWidget);
      expect(find.text('23.4 kWh'), findsOneWidget);
      expect(find.text('12 次'), findsOneWidget);
      expect(find.text('--'), findsWidgets);
      // Cloud TPMS: bound front sensor shown, unbound rear sensor stays
      // "未绑定" instead of showing a bogus 0 bar reading.
      expect(find.text('胎压（云端）'), findsOneWidget);
      expect(find.text('2.2 bar'), findsOneWidget);
      expect(find.text('31.5 °C'), findsOneWidget);
      expect(find.text('未绑定'), findsOneWidget);
      expect(find.text('测试地址'), findsNothing);
      expect(find.text('剩余电量'), findsNothing);
      expect(find.text('在线'), findsNothing);
      expect(find.text('128.5 km'), findsNothing);
      expect(find.text('骑行统计'), findsNothing);
      expect(find.text('每日签到'), findsNothing);
      expect(find.textContaining('更多数据（'), findsNothing);
      expect(
        find.descendant(of: _selectedSegment(), matching: find.text('电池')),
        findsOneWidget,
      );

      // Rides: today's row comes from myRideInfo's daily records (0.6 km /
      // 4 min), not from the stale home summary (0 km) or the last-ride
      // duration fallback. Month totals sum the two daily rows (10.6 km /
      // 19 min) and never reuse the all-time totals (6889.1 km / 9999 min).
      await _tapSegment(tester, '骑行');
      expect(find.text('骑行统计'), findsOneWidget);
      expect(find.text('本月每日记录'), findsOneWidget);
      expect(find.text('0.6 km'), findsNWidgets(2));
      expect(find.text('4 分钟'), findsNWidgets(2));
      expect(find.text('10.6 km'), findsOneWidget);
      expect(find.text('19 分钟'), findsOneWidget);
      expect(find.text('6889.1 km'), findsNothing);
      expect(find.text('6889.1'), findsNothing);
      expect(find.text('电池与充电'), findsNothing);
      expect(find.text('每日签到'), findsNothing);
      expect(find.text('更多数据（'), findsNothing);

      // Messages & points: sign-in first, then points and messages.
      await _tapSegment(tester, '消息积分');
      expect(find.text('每日签到'), findsOneWidget);
      expect(find.text('积分与消息'), findsOneWidget);
      expect(find.text('立即签到'), findsOneWidget);
      expect(find.text('可用积分'), findsOneWidget);
      expect(find.text('未读消息'), findsOneWidget);
      expect(find.text('电池与充电'), findsNothing);
      expect(find.text('骑行统计'), findsNothing);
      expect(find.textContaining('更多数据（'), findsNothing);
      expect(
        find.descendant(of: _selectedSegment(), matching: find.text('消息积分')),
        findsOneWidget,
      );

      // More: account, credentials, raw viewer, logout, and the two full
      // policy statements that used to sit at the top / bottom of the page.
      await _tapSegment(tester, '更多');
      expect(find.text('已登录：Tester'), findsOneWidget);
      expect(find.text('凭据已保存在本机钥匙串'), findsOneWidget);
      expect(find.textContaining('更多数据（'), findsOneWidget);
      expect(find.text('退出登录'), findsOneWidget);
      expect(find.text(_infoText), findsOneWidget);
      expect(find.text(_footerText), findsOneWidget);
      expect(find.text('测试地址'), findsNothing);
      expect(find.text('电池与充电'), findsNothing);
      expect(find.text('每日签到'), findsNothing);
      expect(find.text('骑行统计'), findsNothing);
      expect(find.text('在线'), findsNothing);

      // Credential replacement copy is unchanged; it appears when the
      // credential card is expanded (this test saved local credentials, so
      // the "built-in App credentials" variant is not the one shown).
      expect(find.text('内置 App 级凭据已启用'), findsNothing);
      await tester.tap(find.text('凭据已保存在本机钥匙串'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('需要更换时重新填写并保存；清除会退出登录并删除令牌、手机号与设备选择。'), findsOneWidget);
      expect(find.text('保存新凭据'), findsOneWidget);

      // The raw viewer header reflects the merged sources, while sensitive
      // keys (home encryptInfo, VIN-like keys) stay filtered out.
      await tester.ensureVisible(find.textContaining('更多数据（'));
      await tester.tap(find.textContaining('更多数据（'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('widgets.address'), findsOneWidget);
      expect(find.text('batteryInfo.current'), findsOneWidget);
      expect(find.text('tirePressure.realTimeData'), findsOneWidget);
      expect(find.text('encryptInfo'), findsNothing);
      expect(find.textContaining('must-not-leak'), findsNothing);
      expect(find.text('vinNo'), findsNothing);
      expect(find.text('widgets.vinNo'), findsNothing);
      expect(captured.length, requestsBeforeTabs);
    },
  );

  testWidgets(
    'more → logout asks for confirmation and returns to the login card',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 5600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      _quietPrefs();
      _loggedInStorage();
      final controller = ZeehoCloudController(
        httpClient: _gateway(<http.Request>[]),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: CloudPage(cloud: controller),
        ),
      );
      await _pumpUntilDashboard(tester, controller);

      await _tapSegment(tester, '更多');
      expect(find.text('退出登录'), findsOneWidget);
      await tester.tap(find.text('退出登录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // First confirmation: cancel keeps the session and the segments.
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('退出登录？'), findsOneWidget);
      expect(find.text(_logoutExplain), findsOneWidget);
      expect(find.widgetWithText(TextButton, '取消'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, '退出登录'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(AlertDialog), findsNothing);
      expect(controller.isLoggedIn, isTrue);
      expect(find.text('概览'), findsOneWidget);
      expect(find.text('更多'), findsOneWidget);
      expect(find.text('退出登录'), findsOneWidget);
      expect(find.text('手机号 + 短信验证码登录'), findsNothing);

      // Second confirmation: confirming logs out and drops the segment view.
      await tester.tap(find.text('退出登录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, '退出登录'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(controller.isLoggedIn, isFalse);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('手机号 + 短信验证码登录'), findsOneWidget);
      expect(find.text('凭据已保存在本机钥匙串'), findsOneWidget);
      expect(find.text('连接极核账号'), findsNothing);
      for (final label in _segments) {
        expect(find.text(label), findsNothing);
      }
      expect(find.text('退出登录'), findsNothing);
      expect(find.text('已登录：Tester'), findsNothing);
      expect(find.byTooltip('刷新云数据'), findsNothing);
      // The logged-out page keeps the notice, the info banner and the footer.
      expect(find.text('已退出登录，凭据仍保留在本机钥匙串。'), findsOneWidget);
      expect(find.text(_infoText), findsOneWidget);
      expect(find.text(_footerText), findsOneWidget);
    },
  );

  testWidgets(
    'unconfigured cloud page asks for App credentials without a segment bar',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      _quietPrefs();
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      final controller = ZeehoCloudController(
        httpClient: MockClient(
          (_) async => http.Response('{"code":"500","message":"offline"}', 500),
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: CloudPage(cloud: controller),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }

      expect(controller.isConfigured, isFalse);
      expect(controller.isLoggedIn, isFalse);
      expect(find.text('连接极核账号'), findsOneWidget);
      for (final label in _segments) {
        expect(find.text(label), findsNothing, reason: 'segment $label');
      }
      expect(find.text(_infoText), findsOneWidget);
      expect(find.text(_footerText), findsOneWidget);
    },
  );

  testWidgets(
    'configured but logged-out cloud page keeps summary and login card without segments',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      _quietPrefs();
      _configuredOnlyStorage();
      final controller = ZeehoCloudController(
        httpClient: MockClient(
          (_) async => http.Response('{"code":"500","message":"offline"}', 500),
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: CloudPage(cloud: controller),
        ),
      );
      for (var i = 0; i < 40 && !controller.isConfigured; i++) {
        await tester.pump(const Duration(milliseconds: 25));
      }
      await tester.pump(const Duration(milliseconds: 50));

      expect(controller.isConfigured, isTrue);
      expect(controller.isLoggedIn, isFalse);
      expect(find.text('凭据已保存在本机钥匙串'), findsOneWidget);
      expect(find.text('手机号 + 短信验证码登录'), findsOneWidget);
      expect(find.text('连接极核账号'), findsNothing);
      for (final label in _segments) {
        expect(find.text(label), findsNothing, reason: 'segment $label');
      }
      expect(find.byTooltip('刷新云数据'), findsNothing);
      expect(find.text(_infoText), findsOneWidget);
      expect(find.text(_footerText), findsOneWidget);
    },
  );

  testWidgets('a cloud error stays above the segments while tabs change', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    _quietPrefs();
    _loggedInStorage();
    final controller = ZeehoCloudController(
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode(<String, Object?>{'code': '500', 'message': 'offline'}),
          500,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: CloudPage(cloud: controller),
      ),
    );
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (controller.error != null && !controller.isBusy) break;
    }
    await tester.pump(const Duration(milliseconds: 100));

    expect(controller.isLoggedIn, isTrue);
    expect(controller.error, isNotNull);
    final errorText = controller.error!;
    expect(find.text(errorText), findsOneWidget);
    expect(find.text('概览'), findsOneWidget);
    // The global banner sits in the fixed area above the segment bar.
    expect(
      tester.getTopLeft(find.text(errorText)).dy,
      lessThan(tester.getTopLeft(find.text('概览')).dy),
    );
    expect(find.text('剩余电量'), findsNothing);
    expect(find.text('暂无快照；点击右上角刷新。'), findsOneWidget);

    await _tapSegment(tester, '骑行');
    expect(find.text('骑行统计'), findsOneWidget);
    expect(find.text('暂无快照；点击右上角刷新。'), findsNothing);
    expect(find.text(errorText), findsOneWidget);

    await _tapSegment(tester, '更多');
    expect(find.text('退出登录'), findsOneWidget);
    expect(find.text(errorText), findsOneWidget);
  });

  testWidgets('a cloud notice stays above the segments across tab switches', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 5600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    _quietPrefs();
    _loggedInStorage();
    final controller = ZeehoCloudController(
      httpClient: _gateway(<http.Request>[]),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: CloudPage(cloud: controller),
      ),
    );
    await _pumpUntilDashboard(tester, controller);

    // Re-saving the credentials sets cloud.notice without dropping the
    // session; the notice must sit above the segment bar and survive a switch.
    await controller.saveAppCredentials(
      appId: testAppId,
      appSecret: testAppSecret,
      basic: testBasic,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.isLoggedIn, isTrue);
    expect(controller.notice, '凭据已保存到本机钥匙串。');
    expect(find.text('凭据已保存到本机钥匙串。'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('凭据已保存到本机钥匙串。')).dy,
      lessThan(tester.getTopLeft(find.text('概览')).dy),
    );

    await _tapSegment(tester, '电池');
    expect(find.text('电池与充电'), findsOneWidget);
    expect(find.text('凭据已保存到本机钥匙串。'), findsOneWidget);

    await _tapSegment(tester, '更多');
    expect(find.text('凭据已保存到本机钥匙串。'), findsOneWidget);
  });

  testWidgets('section errors stay inside their own segment', (tester) async {
    tester.view.physicalSize = const Size(1200, 5600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    _quietPrefs();
    _loggedInStorage();
    final controller = ZeehoCloudController(
      httpClient: _gateway(
        <http.Request>[],
        failPaths: <String>{'/batteryInfo/$_vin', '/signin/count'},
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: CloudPage(cloud: controller),
      ),
    );
    await _pumpUntilDashboard(tester, controller);

    // Only section-level failures: no global cloud.error banner.
    expect(controller.error, isNull);
    expect(
      controller.sectionErrors.keys,
      containsAll(<String>['battery', 'signin']),
    );

    // Overview shows the snapshot but neither section's error.
    expect(find.text('在线'), findsOneWidget);
    expect(find.textContaining('电池数据读取失败'), findsNothing);
    expect(find.textContaining('签到状态读取失败'), findsNothing);

    await _tapSegment(tester, '电池');
    expect(find.text('电池与充电'), findsOneWidget);
    expect(find.textContaining('电池数据读取失败'), findsOneWidget);
    expect(find.textContaining('签到状态读取失败'), findsNothing);

    await _tapSegment(tester, '消息积分');
    expect(find.text('每日签到'), findsOneWidget);
    expect(find.textContaining('签到状态读取失败'), findsOneWidget);
    expect(find.textContaining('电池数据读取失败'), findsNothing);

    await _tapSegment(tester, '更多');
    expect(find.text('退出登录'), findsOneWidget);
    expect(find.textContaining('电池数据读取失败'), findsNothing);
    expect(find.textContaining('签到状态读取失败'), findsNothing);
  });

  testWidgets('cloud segments render at 1.3x text on a phone-sized screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    _quietPrefs();
    _loggedInStorage();
    final controller = ZeehoCloudController(
      httpClient: _gateway(<http.Request>[]),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: CloudPage(cloud: controller),
      ),
    );
    await _pumpUntilDashboard(tester, controller);
    expect(tester.takeException(), isNull);

    for (final label in _segments) {
      expect(find.text(label), findsOneWidget);
    }

    for (final label in <String>['电池', '骑行', '消息积分', '更多', '概览']) {
      await _tapSegment(tester, label);
      expect(tester.takeException(), isNull, reason: 'segment $label');
    }
  });

  testWidgets('each segment remembers its own scroll offset across switches', (
    tester,
  ) async {
    // A deliberately short window so the cards overflow and both segments can
    // be scrolled. Width still matches the phone layout (390).
    tester.view.physicalSize = const Size(390, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    _quietPrefs();
    _loggedInStorage();
    final controller = ZeehoCloudController(
      httpClient: _gateway(<http.Request>[]),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: CloudPage(cloud: controller),
      ),
    );
    await _pumpUntilDashboard(tester, controller);

    // Scroll the overview down a little (it is the shortest segment).
    expect(_listOffset(tester), 0);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final overviewOffset = _listOffset(tester);
    expect(overviewOffset, greaterThan(5));

    // Battery starts at its own top; coming back restores overview's offset.
    await _tapSegment(tester, '电池');
    expect(_listOffset(tester), 0);
    await _tapSegment(tester, '概览');
    expect(_listOffset(tester), overviewOffset);

    // 更多 keeps its own offset as well, independent of overview / battery.
    await _tapSegment(tester, '更多');
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final moreOffset = _listOffset(tester);
    expect(moreOffset, greaterThan(5));
    expect(moreOffset, isNot(overviewOffset));
    await _tapSegment(tester, '骑行');
    expect(_listOffset(tester), 0);
    await _tapSegment(tester, '更多');
    expect(_listOffset(tester), moreOffset);
    await _tapSegment(tester, '概览');
    expect(_listOffset(tester), overviewOffset);
  });

  testWidgets('initialTab opens the requested segment directly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    _quietPrefs();
    _loggedInStorage();
    final controller = ZeehoCloudController(
      httpClient: _gateway(<http.Request>[]),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: CloudPage(cloud: controller, initialTab: 'battery'),
      ),
    );
    await _pumpUntilDashboard(tester, controller);

    expect(find.text('电池与充电'), findsOneWidget);
    expect(find.text('胎压（云端）'), findsOneWidget);
    expect(find.text('剩余电量'), findsNothing);
    expect(find.text('测试地址'), findsNothing);
    expect(
      find.descendant(of: _selectedSegment(), matching: find.text('电池')),
      findsOneWidget,
    );
  });

  testWidgets('an unknown initialTab falls back to overview', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    _quietPrefs();
    _loggedInStorage();
    final controller = ZeehoCloudController(
      httpClient: _gateway(<http.Request>[]),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: CloudPage(cloud: controller, initialTab: 'does-not-exist'),
      ),
    );
    await _pumpUntilDashboard(tester, controller);

    expect(find.text('剩余电量'), findsOneWidget);
    expect(find.text('电池与充电'), findsNothing);
    expect(
      find.descendant(of: _selectedSegment(), matching: find.text('概览')),
      findsOneWidget,
    );
  });

  testWidgets('the -evCloudTab launch argument selects the first segment', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const channel = MethodChannel('evreadonly/diagnostics');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'launchArguments') {
        return <String>['Runner', '-evCloudTab', 'messages'];
      }
      return null;
    });

    _quietPrefs();
    _loggedInStorage();
    final controller = ZeehoCloudController(
      httpClient: _gateway(<http.Request>[]),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: CloudPage(cloud: controller),
      ),
    );
    await _pumpUntilDashboard(tester, controller);

    expect(find.text('每日签到'), findsOneWidget);
    expect(find.text('积分与消息'), findsOneWidget);
    expect(find.text('剩余电量'), findsNothing);
    expect(
      find.descendant(of: _selectedSegment(), matching: find.text('消息积分')),
      findsOneWidget,
    );
  });
}
