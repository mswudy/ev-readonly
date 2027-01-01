import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/protocol/lingbo_protocol.dart';
import 'package:evreadonly/protocol/yanyang_protocol.dart';

/// Mutable two-link fake used by the telemetry and trip-computer unit tests.
class FakeCarBle extends EvBleController {
  FakeCarBle({
    YanyangBReading? bms,
    LingboRealtimeReading? controller,
    this.bmsPhase = LinkPhase.active,
    this.controllerPhase = LinkPhase.active,
    this.bmsName = 'YY-TEST',
    this.controllerName = 'LBMC-TEST',
  }) : bmsValue = bms,
       controllerValue = controller;

  YanyangBReading? bmsValue;
  LingboRealtimeReading? controllerValue;

  @override
  LinkPhase bmsPhase;

  @override
  LinkPhase controllerPhase;

  @override
  String? bmsName;

  @override
  String? controllerName;

  @override
  YanyangBReading? get bmsReading => bmsValue;

  @override
  LingboRealtimeReading? get controllerReading => controllerValue;

  @override
  String? get bmsId => bmsName == null ? null : 'bms-id';

  @override
  String? get controllerId => controllerName == null ? null : 'controller-id';

  @override
  bool get bmsWanted => false;

  @override
  bool get controllerWanted => false;

  @override
  bool get autoConnect => true;

  @override
  Future<void> start() async {}
}

YanyangBReading sampleBms({
  required DateTime updatedAt,
  int soc = 63,
  double remainingAh = 49.1,
  double voltage = 78.5,
  double current = 10,
  int alarmBits = 0,
  double mosTemp = 18,
  List<double?>? cells,
}) {
  return YanyangBReading(
    model: 'YY-BCU14',
    cellCount: 24,
    packVoltageVolts: voltage,
    currentAmps: current,
    rawCurrentAmps: current,
    socPercent: soc,
    sohPercent: 99,
    designCapacityAh: 78,
    remainingCapacityAh: remainingAh,
    cycles: 35,
    cellVoltages: cells ?? List<double?>.generate(24, (_) => 3.286),
    mosTemperatureC: mosTemp,
    stateCode: 0,
    alarmBits: alarmBits,
    stateWord: 0,
    updatedAt: updatedAt,
  );
}

LingboRealtimeReading sampleController({
  required DateTime updatedAt,
  int rpm = 1000,
  double phase = 12.3,
  double busVoltage = 78.2,
  double busCurrent = 5,
  double controllerTemp = 30,
  double motorTemp = 35,
  int faultBits = 0,
  int gear = 2,
}) {
  return LingboRealtimeReading(
    rawRpm: rpm,
    rpm: rpm,
    phaseCurrentAmps: phase,
    busVoltageVolts: busVoltage,
    busCurrentAmps: busCurrent,
    controllerTemperatureC: controllerTemp,
    motorTemperatureC: motorTemp,
    faultBits: faultBits,
    gear: gear,
    payloadLength: 32,
    updatedAt: updatedAt,
  );
}
