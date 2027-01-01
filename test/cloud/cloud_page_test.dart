import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/cloud/zeeho_cloud_controller.dart';
import 'package:evreadonly/ui/cloud_page.dart';

import 'cloud_test_support.dart';

const String _vin = 'TESTVIN0000000001';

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

MockClient _gateway(List<http.Request> captured) {
  return MockClient((request) async {
    captured.add(request);
    final path = request.url.path;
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'cloud dashboard merges widgets/battery telemetry into the snapshot and battery card',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 5600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'zeeho_app_id': testAppId,
        'zeeho_app_secret': testAppSecret,
        'zeeho_basic': testBasic,
        'zeeho_token': accessToken,
        'zeeho_user_id': 'U42',
      });
      final captured = <http.Request>[];
      final controller = ZeehoCloudController(httpClient: _gateway(captured));
      addTearDown(controller.dispose);

      await tester.pumpWidget(MaterialApp(home: CloudPage(cloud: controller)));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (controller.widgets != null &&
            controller.batteryInfo != null &&
            controller.monthRide != null &&
            controller.unreadCount != null &&
            controller.signinMessage != null) {
          break;
        }
      }
      await tester.pump(const Duration(milliseconds: 50));

      expect(controller.sectionErrors, isEmpty);

      // Snapshot card and battery card both prefer live batteryInfo SOC over
      // the older home snapshot (55) and widget summary (69); address/voltage
      // come from widgets and the charging state from batteryInfo.
      expect(find.text('电池与充电'), findsOneWidget);
      expect(find.text('BMS 电量'), findsOneWidget);
      expect(find.text('55%'), findsNothing);
      expect(find.text('64%'), findsNWidgets(2));
      expect(find.text('测试地址'), findsOneWidget);
      expect(find.text('30.25000, 120.10000'), findsOneWidget);
      expect(find.text('充电中'), findsNWidgets(2));
      expect(find.text('79.1 V'), findsNWidgets(2));
      expect(find.text('在线'), findsOneWidget);
      expect(find.text('已锁'), findsOneWidget);
      expect(find.text('5.5 A'), findsOneWidget);
      expect(find.text('28 °C'), findsOneWidget);
      expect(find.text('55 km'), findsNWidgets(2));
      expect(find.text('1.2 kWh'), findsOneWidget);
      expect(find.text('23.4 kWh'), findsOneWidget);
      expect(find.text('12 次'), findsOneWidget);
      expect(find.text('--'), findsWidgets);

      // Cloud TPMS card: bound front sensor shown, unbound rear sensor stays
      // "未绑定" instead of showing a bogus 0 bar reading.
      expect(find.text('胎压（云端）'), findsOneWidget);
      expect(find.text('2.2 bar'), findsOneWidget);
      expect(find.text('31.5 °C'), findsOneWidget);
      expect(find.text('未绑定'), findsOneWidget);

      // Rides: today's row comes from myRideInfo's daily records (0.6 km /
      // 4 min), not from the stale home summary (0 km) or the last-ride
      // duration fallback. Month totals sum the two daily rows (10.6 km /
      // 19 min) and never reuse the all-time totals (6889.1 km / 9999 min).
      expect(find.text('0.6 km'), findsNWidgets(2));
      expect(find.text('4 分钟'), findsNWidgets(2));
      expect(find.text('10.6 km'), findsOneWidget);
      expect(find.text('19 分钟'), findsOneWidget);
      expect(find.text('6889.1 km'), findsNothing);
      expect(find.text('6889.1'), findsNothing);

      // The raw viewer header reflects the merged sources, while sensitive
      // keys (home encryptInfo, VIN-like keys) stay filtered out.
      expect(find.textContaining('更多数据（'), findsOneWidget);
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
    },
  );
}
