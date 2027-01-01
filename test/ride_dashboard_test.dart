import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/protocol/lingbo_protocol.dart';
import 'package:evreadonly/protocol/yanyang_protocol.dart';
import 'package:evreadonly/ui/ride_page.dart';

YanyangBReading _bmsReading() => YanyangBReading(
  model: 'B',
  cellCount: 24,
  packVoltageVolts: 78.88,
  currentAmps: 0.0,
  rawCurrentAmps: 0.0,
  socPercent: 63,
  sohPercent: 97,
  designCapacityAh: 78.0,
  remainingCapacityAh: 78.0,
  cycles: 35,
  cellVoltages: List<double?>.generate(24, (i) => i == 5 ? 3.288 : 3.286),
  mosTemperatureC: 18.0,
  stateCode: 0,
  alarmBits: 0,
  stateWord: 0,
  updatedAt: DateTime(2027, 1, 1, 14, 4, 43),
);

LingboRealtimeReading _controllerReading() => LingboRealtimeReading(
  rawRpm: 2500,
  rpm: 2500,
  busVoltageVolts: 78.5,
  busCurrentAmps: 12.3,
  controllerTemperatureC: 35.0,
  motorTemperatureC: 42.0,
  faultBits: 0,
  gear: 2,
  payloadLength: 32,
  updatedAt: DateTime(2027, 1, 1, 14, 4, 43),
);

Widget _phone(Widget card) => MaterialApp(
  theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal)),
  home: Scaffold(
    body: ListView(padding: const EdgeInsets.all(16), children: [card]),
  ),
);

void main() {
  testWidgets(
    'BMS dashboard shows live readings and cell chart at phone width',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _phone(
          BmsDashboardCard(reading: _bmsReading(), deviceName: 'YY-AE4S-DFE4'),
        ),
      );
      expect(tester.takeException(), isNull);

      expect(find.text('彦阳 BMS'), findsOneWidget);
      expect(find.text('YY-AE4S-DFE4 · 24 串'), findsOneWidget);
      expect(find.text('63'), findsOneWidget);
      expect(find.text('SOC %'), findsOneWidget);
      expect(find.text('78.88'), findsOneWidget);
      expect(find.text('0.00 A'), findsOneWidget);
      expect(find.text('静置/未知'), findsOneWidget);
      expect(find.text('24 串'), findsOneWidget);
      expect(find.textContaining('压差 2 mV'), findsOneWidget);
      expect(find.text('18 °C'), findsOneWidget);
      expect(find.text('35 次'), findsOneWidget);
      expect(find.text('97 %'), findsOneWidget);
      expect(find.text('78.0 / 78.0'), findsOneWidget);
      expect(find.text('无'), findsOneWidget);
      expect(find.text('单体电压分布'), findsOneWidget);
      expect(find.text('24 个采样'), findsOneWidget);
      expect(find.text('最低 3.286 V'), findsOneWidget);
      expect(find.text('最高 3.288 V'), findsOneWidget);
    },
  );

  testWidgets('controller dashboard shows RPM and telemetry at phone width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _phone(
        ControllerDashboardCard(
          reading: _controllerReading(),
          deviceName: 'LBMC-87078F',
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    expect(find.text('凌博控制器'), findsOneWidget);
    expect(find.text('LBMC-87078F'), findsOneWidget);
    expect(find.text('2500'), findsOneWidget);
    expect(find.text('RPM'), findsOneWidget);
    expect(find.text('仅显示转速（不做时速换算）'), findsOneWidget);
    expect(find.text('78.50 V'), findsOneWidget);
    expect(find.text('12.30 A'), findsOneWidget);
    expect(find.text('35 °C'), findsOneWidget);
    expect(find.text('42 °C'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('无'), findsOneWidget);
    expect(find.textContaining('更新 14:04:43'), findsOneWidget);
  });
}
