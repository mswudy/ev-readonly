import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/cloud/zeeho_cloud_controller.dart';
import 'package:evreadonly/ui/app_theme.dart';
import 'package:evreadonly/ui/ride_page.dart';

import 'cloud/cloud_test_support.dart';

const String _vin = 'TESTVIN0000000001';

/// Minimal cloud gateway: vehicle snapshot, widgets and battery info only.
/// Every other account endpoint fails, which the controller must isolate
/// without hiding the vehicle/battery data.
MockClient _gateway({bool withRideData = false}) {
  return MockClient((request) async {
    final path = request.url.path;
    if (path.endsWith('/vehicle/list')) {
      return okResponse(<Object?>[
        <String, Object?>{'vinNo': _vin, 'vehicleName': 'Test Bike'},
      ]);
    }
    if (path.endsWith('/vehicleHomePageV2/$_vin')) {
      return okResponse(<String, Object?>{
        'vinNo': _vin,
        'vehicleName': 'Test Bike',
        'bmssoc': '55',
        'hmiRidableMile': 11,
        'onlineStatus': 'ONLINE',
        'totalRideMile': 128.5,
        'whetherChargeState': '0',
        'seatLockState': 1,
        'refreshTime': '2026-10-23 21:00:00',
      });
    }
    if (path.endsWith('/vehicle/widgets/$_vin')) {
      return okResponse(<String, Object?>{
        'bmssoc': '69',
        'hmiRidableMile': 33,
        'voltage': 79.1,
        'address': '测试地址',
        'vehicleName': 'Widget Bike',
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
    if (path.endsWith('/signin/count')) {
      return okResponse(<String, Object?>{'count': 5, 'signStatus': 1});
    }
    if (withRideData && path.endsWith('/homeRideInfo')) {
      return okResponse(<String, Object?>{
        'rideMileageDay': 20,
        'lastRideMileage': 0.6,
        'lastRidingTimeUnitMinute': 4,
        'rideMileageTotal': 6889.1,
      });
    }
    if (withRideData && path.endsWith('/myRideInfo')) {
      return okResponse(<String, Object?>{'rideRecordList': <Object?>[]});
    }
    return http.Response(
      '{"code":"500","message":"unused in this test"}',
      500,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'cloud-only home shows cloud once and keeps the lower cards for live BLE data',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'zeeho_app_id': testAppId,
        'zeeho_app_secret': testAppSecret,
        'zeeho_basic': testBasic,
        'zeeho_token': accessToken,
        'zeeho_user_id': testUserId,
      });
      // Auto refresh off so no periodic timer is left running in the widget
      // test; the refresh-on-open path still runs.
      SharedPreferences.setMockInitialValues(<String, Object>{
        'zeeho_auto_refresh_minutes': 0,
      });
      final cloud = ZeehoCloudController(httpClient: _gateway());
      addTearDown(cloud.dispose);
      final ble = EvBleController();
      addTearDown(ble.dispose);

      await cloud.start();
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (cloud.home?.snapshot != null &&
            cloud.widgets != null &&
            cloud.batteryInfo != null) {
          break;
        }
      }
      expect(cloud.isLoggedIn, isTrue);
      expect(cloud.home?.snapshot, isNotNull);
      expect(cloud.batteryInfo, isNotNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: RidePage(ble: ble, cloud: cloud),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // Hero: the cloud fallback values appear once, with a cloud badge.
      expect(find.text('极核云端'), findsOneWidget);
      expect(find.text('预计续航'), findsOneWidget);
      // The mock has no riding history (the ride endpoints are not handled by
      // this gateway) and cloud energy is 0, so the estimate starts from the
      // conservative self-measured prior (50 Wh/km):
      // 78 Ah × 64% × 79.14 V ≈ 3.95 kWh → 3.95 / 0.05 ≈ 79 km.
      expect(find.text('79 km'), findsOneWidget);
      expect(find.text('按默认电耗'), findsOneWidget);
      expect(find.textContaining('数据时间'), findsOneWidget);
      expect(find.textContaining('11 km'), findsNothing);
      expect(find.textContaining('33 km'), findsNothing);
      expect(find.textContaining('55 km'), findsNothing);

      // One fused live card; cloud battery numbers are not repeated below.
      expect(find.byType(LiveReadingsCard), findsOneWidget);
      expect(find.text('电池保护板'), findsOneWidget);
      expect(find.text('控制器'), findsOneWidget);
      expect(find.text('未连接'), findsNWidgets(2));
      expect(find.text('总电压'), findsOneWidget);
      expect(find.text('母线电压'), findsOneWidget);
      expect(find.text('相电流'), findsOneWidget);
      expect(find.text('云端电池与充电'), findsNothing);
      expect(find.text('电池电量'), findsNothing);
      expect(find.text('充电状态'), findsNothing);
      expect(find.text('电池温度'), findsNothing);
      expect(find.text('今日用电'), findsNothing);
      expect(find.text('本月用电'), findsNothing);
      expect(find.text('充电次数'), findsNothing);
      expect(find.text('保护板未连接'), findsNothing);
      // The 7 live rows are "--" in this state.
      expect(find.text('--'), findsNWidgets(7));

      // Slim cloud strip keeps only odometer + location.
      expect(find.byType(CloudSummaryCard), findsOneWidget);
      expect(find.text('总里程'), findsOneWidget);
      expect(find.text('128.5 km'), findsOneWidget);
      expect(find.text('位置'), findsOneWidget);
      expect(find.text('测试地址'), findsOneWidget);
      expect(find.text('在线状态'), findsNothing);
      expect(find.text('锁状态'), findsNothing);

      // The whole dashboard, including the footnote, fits without scrolling.
      expect(
        find.text('只读数据 · 预计续航按骑行电耗估算，仅供参考').hitTestable(),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'estimated range comes from riding consumption, using the known 78 Ah pack when no capacity was saved',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'zeeho_app_id': testAppId,
        'zeeho_app_secret': testAppSecret,
        'zeeho_basic': testBasic,
        'zeeho_token': accessToken,
        'zeeho_user_id': testUserId,
      });
      SharedPreferences.setMockInitialValues(<String, Object>{
        'zeeho_auto_refresh_minutes': 0,
      });
      final cloud = ZeehoCloudController(
        httpClient: _gateway(withRideData: true),
      );
      addTearDown(cloud.dispose);
      final ble = EvBleController();
      addTearDown(ble.dispose);

      await cloud.start();
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (cloud.home?.snapshot != null &&
            cloud.widgets != null &&
            cloud.batteryInfo != null &&
            cloud.rideSummary != null) {
          break;
        }
      }
      expect(cloud.rideSummary?.todayMileageKm, 20);
      expect(cloud.batteryInfo?.powerUseToday, 1.2);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: RidePage(ble: ble, cloud: cloud),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(ble.lastKnownDesignCapacityAh, isNull);

      // Remaining energy = 78 Ah × 64% × 79.14 V ≈ 3.95 kWh.
      // Today's consumption = 1.2 kWh / 20 km = 0.06 kWh/km.
      // → 65.8 km, shown floored as 65 km, labelled with today's data.
      expect(find.text('预计续航'), findsOneWidget);
      expect(find.text('65 km'), findsOneWidget);
      expect(find.text('按今日电耗'), findsOneWidget);
      // The cloud-provided remaining range (55 km in the mock) is ignored.
      expect(find.textContaining('55 km'), findsNothing);
      expect(find.textContaining('33 km'), findsNothing);
      expect(find.textContaining('11 km'), findsNothing);
    },
  );

  testWidgets(
    'uses the consumption learned from measured riding once enough distance is accumulated',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'zeeho_app_id': testAppId,
        'zeeho_app_secret': testAppSecret,
        'zeeho_basic': testBasic,
        'zeeho_token': accessToken,
        'zeeho_user_id': testUserId,
      });
      SharedPreferences.setMockInitialValues(<String, Object>{
        'zeeho_auto_refresh_minutes': 0,
        // Lifetime measured totals: 23 Wh over 0.5 km → 46 Wh/km learned.
        'range_learn_total_wh': 23.0,
        'range_learn_total_km': 0.5,
      });
      final cloud = ZeehoCloudController(httpClient: _gateway());
      addTearDown(cloud.dispose);
      final ble = EvBleController();
      addTearDown(ble.dispose);

      await cloud.start();
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (cloud.home?.snapshot != null &&
            cloud.widgets != null &&
            cloud.batteryInfo != null) {
          break;
        }
      }
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: RidePage(ble: ble, cloud: cloud),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // Cloud energy is 0 and there is no cloud ride history here, so the
      // self-measured average is used: 78 Ah × 64% × 79.14 V ≈ 3.95 kWh
      // divided by 46 Wh/km ≈ 85.9 km → shown as 85 km.
      expect(find.text('预计续航'), findsOneWidget);
      expect(find.text('85 km'), findsOneWidget);
      expect(find.text('按实测电耗'), findsOneWidget);
      expect(find.text('按默认电耗'), findsNothing);
    },
  );

  testWidgets(
    'a logged-in account with no cloud data yet keeps the dashboard frame instead of onboarding',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'zeeho_app_id': testAppId,
        'zeeho_app_secret': testAppSecret,
        'zeeho_basic': testBasic,
        'zeeho_token': accessToken,
        'zeeho_user_id': testUserId,
      });
      SharedPreferences.setMockInitialValues(<String, Object>{
        'zeeho_auto_refresh_minutes': 0,
      });
      final cloud = ZeehoCloudController(
        httpClient: MockClient(
          (_) async => http.Response('{"code":"500","message":"offline"}', 500),
        ),
      );
      addTearDown(cloud.dispose);
      final ble = EvBleController();
      addTearDown(ble.dispose);

      await cloud.start();
      await tester.pump(const Duration(milliseconds: 300));
      expect(cloud.isLoggedIn, isTrue);
      expect(cloud.home?.snapshot, isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: RidePage(ble: ble, cloud: cloud),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      // No misleading "开始使用 / 前往设置" onboarding for a logged-in
      // account that is merely waiting on (or failed to fetch) cloud data.
      expect(find.text('开始使用'), findsNothing);
      expect(find.text('前往设置'), findsNothing);
      expect(find.byType(LiveReadingsCard), findsOneWidget);
      expect(find.text('总里程'), findsOneWidget);
      // The subtitle explains the pending state instead of inviting login.
      expect(find.text('极核云端 · 正在等待数据'), findsOneWidget);
    },
  );
}
