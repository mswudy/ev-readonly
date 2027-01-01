import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/car/car_metrics.dart';
import 'package:evreadonly/car/car_telemetry.dart';

import 'fake_car_ble.dart';

void main() {
  final now = DateTime(2027, 1, 2, 10, 0, 0);

  FakeCarBle fullBle() => FakeCarBle(
    bms: sampleBms(updatedAt: now),
    controller: sampleController(updatedAt: now),
  );

  test('fresh links produce display-ready EV values', () {
    final t = CarTelemetry.from(
      ble: fullBle(),
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );

    expect(t.bmsLink, CarLinkState.live);
    expect(t.controllerLink, CarLinkState.live);
    expect(t.socPercent, 63);
    expect(t.rangeText, '77 km');
    expect(t.rangeSource, '默认 50 Wh/km');
    expect(t.measuredWhPerKm, isNull);
    expect(t.powerText, '785 W');
    expect(t.powerSource, '保护板');
    expect(t.speedText, '84');
    expect(t.gearText, '2 挡');
    expect(t.rpmText, '1000 rpm');
    expect(t.secondaryLine, '车速 84 km/h · 挡位 2 挡 · 1000 rpm');
    expect(t.packVoltageText, '78.5 V');
    expect(t.packCurrentText, '10.0 A');
    expect(t.cellDeltaText, '0 mV');
    expect(t.cellCount, 24);
    expect(t.cellSummaryText, '最低 3.286 V · 最高 3.286 V · 压差 0 mV');
    expect(t.mosTemperatureText, '18℃');
    expect(t.controllerTemperatureText, '30℃');
    expect(t.motorTemperatureText, '35℃');
    expect(t.bmsStateText, '放电');
    expect(t.faultText, '无故障');
    expect(t.phaseCurrentText, '12.3 A（推断）');
    expect(t.alarms, isEmpty);
  });

  test('measured consumption replaces the 50 Wh/km prior in the range', () {
    final t = CarTelemetry.from(
      ble: fullBle(),
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
      measuredWhPerKm: 40,
    );

    expect(t.measuredWhPerKm, 40);
    expect(t.rangeText, '96 km');
    expect(t.rangeSource, '实测 40 Wh/km');
  });

  test('a remaining-capacity register equal to design capacity is ignored', () {
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now, soc: 57, remainingAh: 78),
      controller: sampleController(updatedAt: now),
    );
    final t = CarTelemetry.from(
      ble: ble,
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );
    // 57 % × 78 Ah × 78.5 V / 50 Wh/km = 69.7 km → 69 km, not 122 km.
    expect(t.rangeText, '69 km');
  });

  test('stale BMS is hidden and power falls back to a fresh controller', () {
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now.subtract(const Duration(seconds: 7))),
      controller: sampleController(updatedAt: now),
    );
    final t = CarTelemetry.from(
      ble: ble,
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );

    expect(t.bmsLink, CarLinkState.stale);
    expect(t.bms, isNull);
    expect(t.socPercent, isNull);
    expect(t.rangeText, '--');
    expect(t.rangeSource, '数据不足');
    expect(t.packVoltageText, '--');
    expect(t.packCurrentText, '--');
    expect(t.cellDeltaText, '--');
    expect(t.cellSummaryText, '单体数据不足');
    expect(t.bmsStateText, '--');
    expect(t.powerWatts, 391);
    expect(t.powerSource, '控制器');
    expect(t.powerText, '391 W');
    expect(t.controllerLink, CarLinkState.live);
    expect(t.speedText, '84');
    expect(t.motorTemperatureText, '35℃');
    // A stale reading never raises alarms.
    expect(t.alarms, isEmpty);
  });

  test('stale controller hides speed and gear even if the BMS is fresh', () {
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now),
      controller: sampleController(
        updatedAt: now.subtract(const Duration(seconds: 3)),
      ),
    );
    final t = CarTelemetry.from(
      ble: ble,
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );

    expect(t.controllerLink, CarLinkState.stale);
    expect(t.controller, isNull);
    expect(t.speedText, '--');
    expect(t.gearText, '--');
    expect(t.rpmText, '-- rpm');
    expect(t.secondaryLine, '车速 -- km/h · 挡位 -- · -- rpm');
    expect(t.faultText, '--');
    expect(t.busVoltageText, '--');
    expect(t.powerSource, '保护板');
    expect(t.powerText, '785 W');
    expect(t.bmsLink, CarLinkState.live);
  });

  test('link states keep connecting and offline apart', () {
    final ble = FakeCarBle(
      bmsPhase: LinkPhase.connecting,
      controllerPhase: LinkPhase.idle,
    );
    final t = CarTelemetry.from(
      ble: ble,
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );
    expect(t.bmsLink, CarLinkState.connecting);
    expect(t.controllerLink, CarLinkState.offline);
    expect(t.hasSavedOrLive, isTrue);

    final idle = CarTelemetry.from(
      ble: FakeCarBle(
        bmsPhase: LinkPhase.idle,
        controllerPhase: LinkPhase.idle,
        bmsName: null,
        controllerName: null,
      ),
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );
    expect(idle.bmsLink, CarLinkState.offline);
    expect(idle.hasSavedOrLive, isFalse);
  });

  test('cell delta highlights an imbalanced pack', () {
    final cells = List<double?>.generate(24, (_) => 3.280);
    cells[3] = 3.250;
    cells[7] = 3.290;
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now, cells: cells),
      controller: sampleController(updatedAt: now),
    );
    final t = CarTelemetry.from(
      ble: ble,
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );
    expect(t.cellMinText, '3.250 V');
    expect(t.cellMaxText, '3.290 V');
    expect(t.cellDeltaText, '40 mV');
  });

  test('alarms cover battery, controller, temperatures and low SOC', () {
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now, soc: 8, alarmBits: 0x12, mosTemp: 90),
      controller: sampleController(
        updatedAt: now,
        faultBits: 0x10,
        controllerTemp: 76,
        motorTemp: 86,
      ),
    );
    final t = CarTelemetry.from(
      ble: ble,
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );
    final messages = t.alarms.map((a) => a.message).join(' | ');
    expect(messages, contains('电池告警：告警码 0x12'));
    expect(messages, contains('MOS 温度过高 90℃'));
    expect(messages, contains('电量过低 8%'));
    expect(messages, contains('控制器故障：故障码 0x10'));
    expect(messages, contains('控制器温度偏高 76℃'));
    expect(messages, contains('电机温度过高 86℃'));
    expect(t.alarms.where((a) => a.severe).length, 5);
    expect(
      t.alarms.firstWhere((a) => a.message.contains('控制器温度')).severe,
      isFalse,
    );
  });

  test('low SOC warning threshold and alarm bit text', () {
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now, soc: 18, alarmBits: 0),
      controller: sampleController(updatedAt: now),
    );
    final t = CarTelemetry.from(
      ble: ble,
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );
    expect(t.alarms.map((a) => a.message), contains('电量低 18%'));
    expect(t.alarmBitsText, '无告警');

    final alarm = CarTelemetry.from(
      ble: FakeCarBle(
        bms: sampleBms(updatedAt: now, alarmBits: 0xAB),
        controller: sampleController(updatedAt: now),
      ),
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );
    expect(alarm.alarmBitsText, '告警码 0xAB');
  });

  test('missing BMS keeps every battery-derived value unknown', () {
    final ble = FakeCarBle(
      bms: null,
      controller: sampleController(updatedAt: now),
    );
    final t = CarTelemetry.from(
      ble: ble,
      wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
      now: now,
    );
    expect(t.packVoltageText, '--');
    expect(t.bmsCapacityText, '--');
    expect(t.bmsSohText, '--');
    expect(t.bmsCyclesText, '--');
    expect(t.alarmBitsText, '--');
    expect(t.rangeText, '--');
    expect(t.rangeSource, '数据不足');
    expect(t.powerSource, '控制器');
    expect(t.controllerOnlyPowerText, '391 W');
  });

  test(
    'future timestamps within skew tolerance stay live, far ones do not',
    () {
      final slightFuture = CarTelemetry.from(
        ble: FakeCarBle(
          bms: sampleBms(updatedAt: now.add(const Duration(seconds: 1))),
          controller: sampleController(
            updatedAt: now.add(const Duration(seconds: 1)),
          ),
        ),
        wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
        now: now,
      );
      expect(slightFuture.bmsLink, CarLinkState.live);
      expect(slightFuture.controllerLink, CarLinkState.live);

      final farFuture = CarTelemetry.from(
        ble: FakeCarBle(
          bms: sampleBms(updatedAt: now.add(const Duration(seconds: 10))),
          controller: sampleController(
            updatedAt: now.add(const Duration(seconds: 10)),
          ),
        ),
        wheelCircumferenceMm: kCarDefaultWheelCircumferenceMm,
        now: now,
      );
      expect(farFuture.bmsLink, CarLinkState.stale);
      expect(farFuture.controllerLink, CarLinkState.stale);
    },
  );
}
