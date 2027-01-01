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
    'one fused live card shows only the key BMS and controller readings at phone width',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _phone(
          LiveReadingsCard(
            bms: _bmsReading(),
            controller: _controllerReading(),
            bmsName: 'YY-AE4S-DFE4',
            controllerName: 'LBMC-87078F',
          ),
        ),
      );
      expect(tester.takeException(), isNull);

      // Both devices share one card, side by side.
      expect(find.byType(LiveReadingsCard), findsOneWidget);
      expect(find.text('电池保护板'), findsOneWidget);
      expect(find.text('控制器'), findsOneWidget);
      expect(find.text('实时'), findsNWidgets(2));
      expect(find.text('YY-AE4S-DFE4'), findsOneWidget);
      expect(find.text('LBMC-87078F'), findsOneWidget);

      // Battery: pack voltage, cell delta, MOS temperature.
      expect(find.text('总电压'), findsOneWidget);
      expect(find.text('78.88 V'), findsOneWidget);
      expect(find.text('压差'), findsOneWidget);
      expect(find.text('2 mV'), findsOneWidget);
      expect(find.text('MOS 温度'), findsOneWidget);
      expect(find.text('18 °C'), findsOneWidget);

      // Controller: bus voltage, bus current, phase current, temperature.
      expect(find.text('母线电压'), findsOneWidget);
      expect(find.text('78.50 V'), findsOneWidget);
      expect(find.text('母线电流'), findsOneWidget);
      expect(find.text('12.30 A'), findsOneWidget);
      expect(find.text('相电流'), findsOneWidget);
      expect(find.text('20.0 A'), findsOneWidget);
      expect(find.text('温度'), findsOneWidget);
      expect(find.text('35 °C'), findsOneWidget);

      // Secondary details are intentionally not on the dashboard anymore.
      for (final hidden in <String>[
        '单体电压分布',
        '健康度 SOH',
        '循环次数',
        '设计 / 剩余容量',
        '告警字',
        '运行状态',
        '2500',
        'RPM',
        '电机温度',
        '挡位',
        '故障位',
        '42 °C',
      ]) {
        expect(find.text(hidden), findsNothing, reason: hidden);
      }
    },
  );

  testWidgets(
    'fused live card shows dashes and connection state without devices',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _phone(
          const LiveReadingsCard(
            bms: null,
            controller: null,
            bmsName: 'YY-AE4S-DFE4',
            controllerName: 'LBMC-87078F',
            bmsStatus: '连接中',
            controllerStatus: '未连接',
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('电池保护板'), findsOneWidget);
      expect(find.text('控制器'), findsOneWidget);
      expect(find.text('连接中'), findsOneWidget);
      expect(find.text('未连接'), findsOneWidget);
      // 3 BMS rows + 4 controller rows all read "--" until live data arrives.
      expect(find.text('--'), findsNWidgets(7));
    },
  );
}
