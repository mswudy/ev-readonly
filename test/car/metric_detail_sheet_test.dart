import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/car/car_metrics.dart';
import 'package:evreadonly/car/car_telemetry.dart';
import 'package:evreadonly/car/gps_service.dart';
import 'package:evreadonly/car/gps_track.dart';
import 'package:evreadonly/car/metric_detail_sheet.dart';
import 'package:evreadonly/protocol/lingbo_protocol.dart';
import 'package:evreadonly/protocol/yanyang_protocol.dart';
import 'package:evreadonly/ui/app_theme.dart';

import 'fake_car_ble.dart';

GpsTrackStore _memoryTrackStore() =>
    GpsTrackStore(directoryResolver: () async => null);

Widget _host({required CarTelemetry telemetry, GpsService? gps}) {
  return MaterialApp(
    theme: buildAppTheme(Brightness.light),
    home: Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: FilledButton(
            onPressed: () {
              showMetricDetailSheet(context, telemetry: telemetry, gps: gps);
            },
            child: const Text('打开指标详情'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _openSheet(WidgetTester tester) async {
  await tester.tap(find.text('打开指标详情'));
  await tester.pumpAndSettle();
}

class _FakeGeolocator extends GeolocatorPlatform {
  final StreamController<Position> positions =
      StreamController<Position>.broadcast();

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    return positions.stream;
  }
}

void main() {
  final now = DateTime(2027, 1, 2, 10, 0, 0);

  CarTelemetry fullTelemetry() => CarTelemetry.from(
    ble: FakeCarBle(
      bms: sampleBms(updatedAt: now),
      controller: sampleController(updatedAt: now),
    ),
    wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
    now: now,
  );

  CarTelemetry emptyTelemetry() => CarTelemetry.from(
    ble: FakeCarBle(
      bms: null,
      controller: null,
      bmsPhase: LinkPhase.idle,
      controllerPhase: LinkPhase.idle,
      bmsName: null,
      controllerName: null,
    ),
    wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
    now: now,
  );

  testWidgets('tapping the trigger opens the sheet with all sections and live '
      'values', (tester) async {
    await tester.pumpWidget(_host(telemetry: fullTelemetry()));
    await _openSheet(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('指标详情'), findsOneWidget);
    expect(find.text('只读'), findsOneWidget);
    for (final section in <String>['连接与协议', '电池', '控制器 / 电机', 'GPS']) {
      expect(find.text(section), findsOneWidget, reason: 'section $section');
    }

    // Connection and protocol facts.
    expect(find.text('实时'), findsNWidgets(2));
    expect(find.text('YY-TEST'), findsOneWidget);
    expect(find.text('LBMC-TEST'), findsOneWidget);
    expect(find.text('10:00:00'), findsNWidgets(2));
    expect(find.text('彦阳 BMS'), findsOneWidget);
    expect(find.textContaining('FC03'), findsOneWidget);
    expect(find.text('凌博控制器 · AA55'), findsOneWidget);
    expect(find.textContaining('0x22 实时帧 + 0x20 标定帧'), findsOneWidget);

    // Battery section.
    for (final value in <String>[
      '63%',
      '78.5 V',
      '10.0 A',
      '18℃',
      '99%',
      '35 次',
      '49.1 / 78.0 Ah',
      '0 mV',
      '无告警',
      '放电',
    ]) {
      expect(find.text(value), findsWidgets, reason: 'battery $value');
    }
    expect(find.text('3.286 V'), findsNWidgets(2));

    // Controller / motor section.
    for (final value in <String>[
      '84 km/h',
      '2 挡',
      '1000 rpm',
      '78.2 V',
      '5.0 A',
      '391 W',
      '12.3 A',
      '30℃',
      '35℃',
      '无故障',
      '32 字节',
    ]) {
      expect(find.text(value), findsOneWidget, reason: 'controller $value');
    }

    // Without a GPS service the section says so instead of inventing values.
    expect(find.text('未开启 / 无数据'), findsOneWidget);
    expect(find.textContaining('数据不足'), findsOneWidget);

    // No credentials or coordinates are rendered anywhere in the sheet.
    for (final forbidden in <String>[
      'token',
      'password',
      '密码',
      'AT+BOND',
      'latitude',
      'longitude',
    ]) {
      expect(find.textContaining(forbidden), findsNothing, reason: forbidden);
    }

    // The body really scrolls inside the sheet.
    final scrollView = find.byType(SingleChildScrollView);
    expect(scrollView, findsOneWidget);
    await tester.drag(scrollView, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty telemetry opens without crashing, shows -- and '
      'data-insufficiency notes', (tester) async {
    await tester.pumpWidget(_host(telemetry: emptyTelemetry()));
    await _openSheet(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('指标详情'), findsOneWidget);
    for (final section in <String>['连接与协议', '电池', '控制器 / 电机', 'GPS']) {
      expect(find.text(section), findsOneWidget, reason: 'section $section');
    }

    expect(find.text('离线'), findsNWidgets(2));
    expect(find.text('--'), findsWidgets);
    expect(find.text('未开启 / 无数据'), findsOneWidget);
    expect(find.textContaining('数据不足：BMS、控制器 当前未实时'), findsOneWidget);
    expect(find.textContaining('数据不足：电池保护板离线'), findsOneWidget);
    expect(find.textContaining('数据不足：控制器离线'), findsOneWidget);
    expect(find.textContaining('数据不足：GPS 未开启或没有可用数据'), findsOneWidget);

    // Nothing is invented when there is no reading.
    expect(find.text('63%'), findsNothing);
    expect(find.text('0 mV'), findsNothing);
    expect(find.text('无告警'), findsNothing);
    expect(find.text('无故障'), findsNothing);

    final scrollView = find.byType(SingleChildScrollView);
    expect(scrollView, findsOneWidget);
    await tester.drag(scrollView, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('connected links with missing registers show -- per field and '
      'note partial data', (tester) async {
    final bms = YanyangBReading(
      model: 'YY-BCU14',
      cellCount: 3,
      packVoltageVolts: 78.5,
      currentAmps: 0,
      rawCurrentAmps: 0,
      socPercent: null,
      sohPercent: null,
      designCapacityAh: null,
      remainingCapacityAh: 49.1,
      cycles: null,
      cellVoltages: const <double?>[3.3, null, 0],
      mosTemperatureC: null,
      stateCode: 0,
      alarmBits: 0,
      stateWord: 0,
      updatedAt: now,
    );
    final controller = LingboRealtimeReading(
      rawRpm: 500,
      rpm: 500,
      phaseCurrentAmps: null,
      busVoltageVolts: null,
      busCurrentAmps: null,
      controllerTemperatureC: null,
      motorTemperatureC: null,
      faultBits: 0,
      gear: null,
      payloadLength: 25,
      updatedAt: now,
    );
    final telemetry = CarTelemetry.from(
      ble: FakeCarBle(bms: bms, controller: controller),
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );

    await tester.pumpWidget(_host(telemetry: telemetry));
    await _openSheet(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('实时'), findsNWidgets(2));
    expect(find.text('无告警'), findsOneWidget);
    expect(find.text('无故障'), findsOneWidget);
    expect(find.text('49.1 / -- Ah'), findsOneWidget);
    expect(find.text('3.300 V'), findsNWidgets(2));
    expect(find.text('25 字节'), findsOneWidget);
    expect(find.text('500 rpm'), findsOneWidget);
    expect(find.text('--'), findsWidgets);
    expect(find.textContaining('数据不足：部分电池字段当前无读数'), findsOneWidget);
    expect(find.textContaining('数据不足：部分控制器字段当前无读数'), findsOneWidget);

    // Missing registers are never replaced with fabricated values.
    expect(find.text('63%'), findsNothing);
    expect(find.text('2 挡'), findsNothing);
  });

  testWidgets('an explicit GPS service that is off shows the GPS section as '
      'not enabled', (tester) async {
    final gps = GpsService(
      initiallyEnabled: false,
      trackStore: _memoryTrackStore(),
    );
    addTearDown(gps.dispose);

    await tester.pumpWidget(_host(telemetry: emptyTelemetry(), gps: gps));
    await _openSheet(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('GPS 状态'), findsOneWidget);
    expect(find.text('GPS 未开启'), findsOneWidget);
    expect(find.textContaining('数据不足：GPS 辅助未开启'), findsOneWidget);
    expect(find.text('--'), findsWidgets);
    expect(find.textContaining('不展示任何位置点'), findsOneWidget);
  });

  testWidgets('active GPS shows status, altitude, heading, speed and accuracy '
      'but never raw coordinates', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final original = GeolocatorPlatform.instance;
    final fake = _FakeGeolocator();
    GeolocatorPlatform.instance = fake;
    final gps = GpsService(
      initiallyEnabled: true,
      trackStore: _memoryTrackStore(),
    );
    addTearDown(() async {
      GeolocatorPlatform.instance = original;
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await fake.positions.close();
    });

    try {
      await gps.start();
      fake.positions.add(
        Position(
          latitude: 30.123456,
          longitude: 120.654321,
          timestamp: DateTime.utc(2027, 1, 2, 9, 30, 15),
          accuracy: 5,
          altitude: 21,
          altitudeAccuracy: 0,
          heading: 63,
          headingAccuracy: 0,
          speed: 5,
          speedAccuracy: 0,
          hasAccuracy: true,
          hasAltitude: true,
          hasHeading: true,
          hasSpeed: true,
        ),
      );
      await tester.pump();
      expect(gps.active, isTrue);

      await tester.pumpWidget(_host(telemetry: fullTelemetry(), gps: gps));
      await _openSheet(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('GPS 状态'), findsOneWidget);
      expect(find.text('GPS 已定位'), findsOneWidget);
      expect(find.text('约 21 m'), findsOneWidget);
      expect(find.text('海拔来源'), findsOneWidget);
      expect(find.text('GPS 滤波'), findsOneWidget);
      expect(find.text('东北 63°'), findsOneWidget);
      expect(find.text('18.0 km/h'), findsOneWidget);
      expect(find.text('±5 m'), findsOneWidget);
      expect(find.textContaining('数据不足'), findsNothing);

      // Coordinates stay out of the widget tree.
      for (final forbidden in <String>[
        '30.123456',
        '120.654321',
        '30.123',
        '120.654',
        'latitude',
        'longitude',
      ]) {
        expect(find.textContaining(forbidden), findsNothing, reason: forbidden);
      }
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      gps.dispose();
    }
  });
}
