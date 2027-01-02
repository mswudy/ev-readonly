import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/car/car_app.dart';
import 'package:evreadonly/car/car_metrics.dart';
import 'package:evreadonly/diagnostics/test_log.dart';
import 'package:evreadonly/protocol/lingbo_protocol.dart';
import 'package:evreadonly/protocol/yanyang_protocol.dart';
import 'package:evreadonly/ui/settings_widgets.dart';

class _FakeBle extends EvBleController {
  _FakeBle({
    this._bms,
    this._controller,
    this._bmsPhase = LinkPhase.idle,
    this._controllerPhase = LinkPhase.idle,
    this._bmsName,
    this._controllerName,
  });

  final YanyangBReading? _bms;
  final LingboRealtimeReading? _controller;
  final LinkPhase _bmsPhase;
  final LinkPhase _controllerPhase;
  final String? _bmsName;
  final String? _controllerName;

  @override
  YanyangBReading? get bmsReading => _bms;

  @override
  LingboRealtimeReading? get controllerReading => _controller;

  @override
  LinkPhase get bmsPhase => _bmsPhase;

  @override
  LinkPhase get controllerPhase => _controllerPhase;

  @override
  String? get bmsName => _bmsName;

  @override
  String? get controllerName => _controllerName;

  @override
  String? get bmsId => _bmsName == null ? null : 'bms-id';

  @override
  String? get controllerId => _controllerName == null ? null : 'controller-id';

  @override
  bool get bmsWanted => false;

  @override
  bool get controllerWanted => false;

  @override
  bool get autoConnect => true;

  @override
  Future<void> start() async {}
}

YanyangBReading _bms() => YanyangBReading(
  model: 'YY-BCU14',
  cellCount: 24,
  packVoltageVolts: 78.5,
  currentAmps: 10,
  rawCurrentAmps: 10,
  socPercent: 63,
  sohPercent: 99,
  designCapacityAh: 78,
  // 63 % of 78 Ah, so the "remaining capacity first" range matches the old
  // SOC-based 77 km expectation.
  remainingCapacityAh: 49.1,
  cycles: 35,
  cellVoltages: List<double?>.generate(24, (_) => 3.286),
  mosTemperatureC: 18,
  stateCode: 0,
  alarmBits: 0,
  stateWord: 0,
  updatedAt: DateTime.now(),
);

LingboRealtimeReading _controller({int rpm = 1000}) => LingboRealtimeReading(
  rawRpm: rpm,
  rpm: rpm,
  phaseCurrentAmps: 12.3,
  busVoltageVolts: 78.2,
  busCurrentAmps: 5,
  controllerTemperatureC: 30,
  motorTemperatureC: 35,
  faultBits: 0,
  gear: 2,
  payloadLength: 32,
  updatedAt: DateTime.now(),
);

Future<void> _phone(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Unmounts the app so TripComputer's periodic timer is cancelled before the
/// test's fake-async zone checks for pending timers.
Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
  });

  group('car metrics', () {
    test(
      'speed uses RPM and wheel circumference, rejecting invalid values',
      () {
        expect(kCarWheelPresets.first.label, '110/70-12');
        expect(kCarWheelPresets.first.mm, 1402);
        expect(kCarDefaultWheelCircumferenceMm, 1402);
        expect(
          carSpeedKmh(
            rpm: 600,
            wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
          ),
          closeTo(50.47, 0.01),
        );
        expect(
          carSpeedKmh(
            rpm: 0,
            wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
          ),
          0,
        );
        expect(
          carSpeedKmh(
            rpm: 2500,
            wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
          ),
          isNull,
        );
        expect(
          carSpeedKmh(
            rpm: null,
            wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
          ),
          isNull,
        );
        expect(
          carSpeedKmh(rpm: 600, wheelCircumferenceMm: 800),
          closeTo(28.8, 0.01),
        );
      },
    );

    test('range is local-only and needs BMS SOC and voltage', () {
      expect(carEstimatedRangeKm(socPercent: 63, packVoltageVolts: 78.5), 77);
      expect(
        carEstimatedRangeKm(socPercent: null, packVoltageVolts: 78.5),
        isNull,
      );
      expect(
        carEstimatedRangeKm(socPercent: 63, packVoltageVolts: null),
        isNull,
      );
    });

    test('range prefers remaining capacity and honors a measured consumption', () {
      // 49.1 Ah × 78.5 V = 3.854 kWh; at 50 Wh/km that is 77 km.
      expect(
        carEstimatedRangeKm(
          socPercent: 63,
          packVoltageVolts: 78.5,
          designCapacityAh: 78,
          remainingCapacityAh: 49.1,
        ),
        77,
      );
      // A measured 40 Wh/km must change the estimate but keep the same energy.
      expect(
        carEstimatedRangeKm(
          socPercent: 63,
          packVoltageVolts: 78.5,
          designCapacityAh: 78,
          remainingCapacityAh: 49.1,
          whPerKm: 40,
        ),
        96,
      );
      // This pack's remaining-capacity register mirrors 78 Ah even at lower
      // SOC, so SOC × design capacity must win (not the misleading 122 km).
      expect(
        carEstimatedRangeKm(
          socPercent: 63,
          packVoltageVolts: 78.5,
          designCapacityAh: 78,
          remainingCapacityAh: 78,
        ),
        77,
      );
      // Without SOC the range stays unknown even if remaining Ah is present.
      expect(
        carEstimatedRangeKm(
          socPercent: null,
          packVoltageVolts: 78.5,
          remainingCapacityAh: 49.1,
        ),
        isNull,
      );
    });

    test('power prefers BMS and never mixes voltage and current sources', () {
      final bms = _bms();
      final controller = _controller();
      expect(carPowerWatts(bms: bms, controller: controller), 785);
      expect(carPowerWatts(bms: null, controller: controller), 391);
      expect(carPowerWatts(bms: null, controller: null), isNull);
    });
  });

  group('offline car UI', () {
    test('Android entry point selects the offline car app', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(main, contains('Platform.isAndroid ? CarApp'));
    });

    testWidgets('portrait overview is local-only and has no cloud entry', (
      tester,
    ) async {
      await _phone(tester, const Size(393, 851));
      await tester.pumpWidget(CarApp(ble: _FakeBle()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      for (final label in <String>['总览', '电池', '电机', '行程']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('连接车辆'), findsOneWidget);
      expect(find.text('前往设置'), findsOneWidget);
      expect(find.text('纯本地 · 无云端'), findsNothing);
      expect(find.text('纯本地 · 只读数据 · 无云端'), findsOneWidget);
      expect(find.textContaining('油门'), findsNothing);
      expect(find.text('保护板离线'), findsOneWidget);
      expect(find.text('控制器离线'), findsOneWidget);
      expect(find.text('极核云端'), findsNothing);
      expect(find.text('连接极核账号'), findsNothing);
      expect(find.text('自动签到'), findsNothing);
      expect(find.text('钥匙串'), findsNothing);

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('蓝牙设备'), findsOneWidget);
      expect(find.text('车速校准'), findsOneWidget);
      expect(find.text('测试记录'), findsOneWidget);
      expect(find.text('关于与只读声明'), findsOneWidget);
      expect(find.text('极核云端账号'), findsNothing);
      expect(find.text('自动签到'), findsNothing);
      expect(find.text('自动刷新云端数据'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('自动上传测试记录'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('自动上传测试记录'), findsOneWidget);
      expect(find.text('立即上传测试记录'), findsOneWidget);
      await _disposeApp(tester);
    });

    testWidgets('portrait overview shows EV data with speed as a small line', (
      tester,
    ) async {
      await _phone(tester, const Size(393, 851));
      await tester.pumpWidget(
        CarApp(
          ble: _FakeBle(
            bms: _bms(),
            controller: _controller(),
            bmsPhase: LinkPhase.active,
            controllerPhase: LinkPhase.active,
            bmsName: 'YY-TEST',
            controllerName: 'LBMC-TEST',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('保护板实时'), findsOneWidget);
      expect(find.text('控制器实时'), findsOneWidget);
      expect(find.text('预计续航'), findsOneWidget);
      expect(find.text('实时功率'), findsOneWidget);
      expect(find.text('77 km'), findsOneWidget);
      expect(find.text('785 W'), findsOneWidget);
      expect(find.textContaining('车速 84 km/h'), findsOneWidget);
      expect(find.textContaining('挡位 2 挡'), findsOneWidget);
      expect(find.textContaining('1000 rpm'), findsOneWidget);
      expect(find.text('电池总压'), findsOneWidget);
      expect(find.text('78.5 V'), findsOneWidget);
      expect(find.text('电池电流'), findsOneWidget);
      expect(find.text('10.0 A'), findsOneWidget);
      expect(find.text('单体压差'), findsOneWidget);
      expect(find.text('0 mV'), findsOneWidget);
      expect(find.text('MOS 温度'), findsOneWidget);
      expect(find.text('控制器温度'), findsOneWidget);
      expect(find.text('电机温度'), findsOneWidget);
      expect(find.text('18℃'), findsOneWidget);
      expect(find.text('30℃'), findsOneWidget);
      expect(find.text('35℃'), findsOneWidget);
      // No clock and no throttle opening on the dashboard.
      expect(find.textContaining('油门'), findsNothing);
      expect(find.text('纯本地 · 无云端'), findsNothing);
      await _disposeApp(tester);
    });

    testWidgets(
      'landscape auto-opens fullscreen; closing returns to the split dashboard',
      (tester) async {
        await _phone(tester, const Size(851, 393));
        await tester.pumpWidget(
          CarApp(
            ble: _FakeBle(
              bms: _bms(),
              controller: _controller(),
              bmsPhase: LinkPhase.active,
              controllerPhase: LinkPhase.active,
              bmsName: 'YY-TEST',
              controllerName: 'LBMC-TEST',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // Rotating to landscape opens the immersive cockpit automatically.
        expect(find.text('全屏仪表'), findsOneWidget);
        expect(find.text('预计续航'), findsOneWidget);
        expect(find.text('77 km'), findsOneWidget);

        // Closing it leaves the normal split dashboard usable in landscape.
        await tester.tap(
          find.byKey(const ValueKey<String>('fullscreen-close')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('全屏仪表'), findsNothing);

        for (final label in <String>['总览', '电池', '电机', '行程']) {
          expect(find.text(label), findsOneWidget);
        }
        expect(find.text('预计续航'), findsOneWidget);
        expect(find.text('实时功率'), findsOneWidget);
        expect(find.text('77 km'), findsOneWidget);
        expect(find.text('785 W'), findsOneWidget);
        expect(find.textContaining('车速 84 km/h'), findsOneWidget);
        expect(find.text('电池总压'), findsOneWidget);
        expect(find.text('控制器温度'), findsOneWidget);
        expect(find.text('保护板实时'), findsOneWidget);
        expect(find.text('控制器实时'), findsOneWidget);

        await tester.tap(find.text('设置'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('蓝牙设备'), findsOneWidget);
        expect(find.text('车速校准'), findsOneWidget);
        await _disposeApp(tester);
      },
    );

    testWidgets(
      'rotating to landscape opens fullscreen automatically and portrait exits it',
      (tester) async {
        await _phone(tester, const Size(393, 851));
        await tester.pumpWidget(CarApp(ble: _FakeBle()));
        await tester.pumpAndSettle();
        expect(find.text('全屏仪表'), findsNothing);
        expect(find.text('总览'), findsOneWidget);

        // Rotate the phone to landscape while on the riding dashboard.
        tester.view.physicalSize = const Size(851, 393);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('全屏仪表'), findsOneWidget);

        // Rotate back to portrait: the automatic fullscreen exits by itself.
        tester.view.physicalSize = const Size(393, 851);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('全屏仪表'), findsNothing);
        expect(find.text('总览'), findsOneWidget);

        await _disposeApp(tester);
      },
    );

    testWidgets('battery, motor and trip pages show their local data', (
      tester,
    ) async {
      await _phone(tester, const Size(393, 851));
      await tester.pumpWidget(
        CarApp(
          ble: _FakeBle(
            bms: _bms(),
            controller: _controller(),
            bmsPhase: LinkPhase.active,
            controllerPhase: LinkPhase.active,
            bmsName: 'YY-TEST',
            controllerName: 'LBMC-TEST',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('电池'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('单体电压'), findsOneWidget);
      expect(find.text('24 串'), findsOneWidget);
      expect(find.text('49.1 / 78.0 Ah'), findsOneWidget);
      expect(find.text('99%'), findsOneWidget);
      expect(find.text('35 次'), findsOneWidget);
      expect(find.text('无告警'), findsOneWidget);
      expect(find.text('今日实测能耗'), findsOneWidget);
      expect(find.text('剩余 / 设计容量'), findsOneWidget);
      expect(find.textContaining('最低 3.286 V'), findsOneWidget);

      await tester.tap(find.text('电机'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('电机转速'), findsOneWidget);
      expect(find.text('挡位'), findsOneWidget);
      expect(find.textContaining('车速 84 km/h'), findsNothing);
      expect(find.text('84 km/h'), findsOneWidget);
      expect(find.text('相电流'), findsOneWidget);
      expect(find.text('12.3 A'), findsOneWidget);
      expect(find.textContaining('故障：无故障'), findsOneWidget);
      expect(find.textContaining('油门'), findsNothing);

      await tester.tap(find.text('行程'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('本次'), findsOneWidget);
      expect(find.text('今日'), findsOneWidget);
      expect(find.text('重置本次'), findsOneWidget);
      expect(find.text('重置今日'), findsOneWidget);
      expect(find.text('预计续航'), findsOneWidget);
      expect(find.text('77 km'), findsOneWidget);
      expect(find.text('本机记录 · 支持后台'), findsOneWidget);
      expect(find.textContaining('开启后台记录'), findsOneWidget);
      await _disposeApp(tester);
    });

    testWidgets('background recording switch persists and updates trip copy', (
      tester,
    ) async {
      await _phone(tester, const Size(393, 851));
      await tester.pumpWidget(CarApp(ble: _FakeBle()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      final row = find.widgetWithText(SettingsSwitchRow, '后台记录（锁屏/切后台继续）');
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      final toggle = find.descendant(
        of: row,
        matching: find.byType(CupertinoSwitch),
      );
      expect(tester.widget<CupertinoSwitch>(toggle).value, isTrue);
      expect(find.text('辅助与后台'), findsOneWidget);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('ev_background_recording'), isFalse);
      expect(find.textContaining('仅在前台记录'), findsOneWidget);

      await tester.tap(find.text('骑行'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('行程'));
      await tester.pumpAndSettle();
      expect(find.text('本机记录 · 仅前台'), findsOneWidget);
      expect(find.textContaining('锁屏会暂停记录'), findsOneWidget);
      await _disposeApp(tester);
    });

    testWidgets('wheel calibration changes the live speed estimate', (
      tester,
    ) async {
      await _phone(tester, const Size(393, 851));
      await tester.pumpWidget(
        CarApp(
          ble: _FakeBle(
            bms: _bms(),
            controller: _controller(),
            bmsPhase: LinkPhase.active,
            controllerPhase: LinkPhase.active,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('车速 84 km/h'), findsOneWidget);

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(find.text('后轮滚动周长 1402 mm'), findsOneWidget);
      await tester.tap(find.text('车速校准'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('90/90-12 后胎'), findsOneWidget);
      await tester.tap(find.text('90/90-12 后胎'));
      await tester.pump();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('ev_ride_wheel_circumference_mm'), 1426);
      expect(prefs.getString('ev_ride_wheel_preset'), '90/90-12');
      expect(find.text('后轮滚动周长 1426 mm'), findsOneWidget);

      await tester.tap(find.text('骑行'));
      await tester.pumpAndSettle();
      expect(find.textContaining('车速 86 km/h'), findsOneWidget);
      await _disposeApp(tester);
    });
  });
}
