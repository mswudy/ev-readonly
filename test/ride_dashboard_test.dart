import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/cloud/zeeho_models.dart';
import 'package:evreadonly/protocol/lingbo_protocol.dart';
import 'package:evreadonly/protocol/yanyang_protocol.dart';
import 'package:evreadonly/ui/app_theme.dart';
import 'package:evreadonly/ui/ride_page.dart';

YanyangBReading _bmsReading({double currentAmps = 0.0}) => YanyangBReading(
  model: 'B',
  cellCount: 24,
  packVoltageVolts: 78.88,
  currentAmps: currentAmps,
  rawCurrentAmps: currentAmps,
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
  phaseCurrentAmps: 20.0,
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
  theme: buildAppTheme(Brightness.light),
  home: Scaffold(
    body: ListView(padding: const EdgeInsets.all(16), children: [card]),
  ),
);

void main() {
  test(
    'real-time power multiplies voltage by current from one live source',
    () {
      // Live BMS wins when present; controller and cloud are fallbacks.
      expect(
        powerWatts(
          bms: _bmsReading(currentAmps: 30),
          controller: _controllerReading(),
        ),
        closeTo(78.88 * 30, 1e-9),
      );
      expect(
        powerWatts(controller: _controllerReading()),
        closeTo(78.5 * 12.3, 1e-9),
      );
      expect(
        powerWatts(
          battery: const ZeehoBatteryInfo(voltageVolts: 79.2, currentAmps: 5.5),
        ),
        closeTo(79.2 * 5.5, 1e-9),
      );
      expect(
        powerWatts(battery: const ZeehoBatteryInfo(voltageVolts: 79.2)),
        isNull,
      );
      expect(powerWatts(), isNull);
    },
  );

  testWidgets(
    'BMS panel shows live battery metrics and cell chart at phone width',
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

      expect(find.text('YY-AE4S-DFE4'), findsOneWidget);
      expect(find.text('更新 14:04:43'), findsOneWidget);
      expect(find.text('总电压'), findsOneWidget);
      expect(find.text('78.88 V'), findsOneWidget);
      expect(find.text('压差'), findsOneWidget);
      expect(find.text('2 mV'), findsOneWidget);
      expect(find.textContaining('压差'), findsOneWidget);
      expect(find.text('单体电压'), findsOneWidget);
      expect(find.text('24 串'), findsOneWidget);
      expect(find.text('MOS 温度'), findsOneWidget);
      expect(find.text('18 °C'), findsOneWidget);
      expect(find.text('健康度 SOH'), findsOneWidget);
      expect(find.text('97 %'), findsOneWidget);
      expect(find.text('循环次数'), findsOneWidget);
      expect(find.text('35 次'), findsOneWidget);
      expect(find.text('设计 / 剩余容量'), findsOneWidget);
      expect(find.text('78.0 / 78.0 Ah'), findsOneWidget);
      expect(find.text('告警字'), findsOneWidget);
      expect(find.text('无'), findsOneWidget);
      expect(find.text('单体电压分布'), findsOneWidget);
      expect(find.text('24 个采样'), findsOneWidget);
      expect(find.text('最低 3.286 V'), findsOneWidget);
      expect(find.text('最高 3.288 V'), findsOneWidget);
      expect(find.text('运行状态'), findsOneWidget);
      expect(find.text('静置'), findsOneWidget);
      expect(find.text('电流 0.00 A'), findsOneWidget);
      expect(find.text('B 代只读解析'), findsOneWidget);

      final tiles = tester.widgetList<MetricTile>(find.byType(MetricTile));
      final keyLabels = tiles
          .where((tile) => tile.emphasized)
          .map((tile) => tile.label)
          .toList();
      expect(keyLabels, <String>['总电压', '压差', 'MOS 温度']);
    },
  );

  testWidgets('controller panel shows RPM and telemetry at phone width', (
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

    expect(find.text('LBMC-87078F'), findsOneWidget);
    expect(find.text('更新 14:04:43'), findsOneWidget);
    expect(find.text('2500'), findsOneWidget);
    expect(find.text('RPM'), findsOneWidget);
    expect(find.text('电机转速 · 仅显示转速，不做时速换算'), findsOneWidget);
    expect(find.text('母线电压'), findsOneWidget);
    expect(find.text('78.50 V'), findsOneWidget);
    expect(find.text('母线电流'), findsOneWidget);
    expect(find.text('12.30 A'), findsOneWidget);
    expect(find.text('相电流'), findsOneWidget);
    expect(find.text('20.0 A'), findsOneWidget);
    expect(find.text('推断值'), findsOneWidget);
    expect(find.text('控制器温度'), findsNothing);
    expect(find.text('温度'), findsOneWidget);
    expect(find.text('35 °C'), findsOneWidget);
    expect(find.text('电机温度'), findsOneWidget);
    expect(find.text('42 °C'), findsOneWidget);
    expect(find.text('挡位'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('故障位'), findsOneWidget);
    expect(find.text('无'), findsOneWidget);
    expect(find.text('只读查询 0x20 / 0x22 · 未写入任何参数'), findsOneWidget);

    final tiles = tester.widgetList<MetricTile>(find.byType(MetricTile));
    final keyLabels = tiles
        .where((tile) => tile.emphasized)
        .map((tile) => tile.label)
        .toList();
    expect(keyLabels, <String>['母线电压', '母线电流', '相电流', '温度']);
  });
}
