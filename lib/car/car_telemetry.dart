import 'dart:math' as math;

import '../ble/ev_ble_controller.dart';
import '../protocol/lingbo_protocol.dart';
import '../protocol/yanyang_protocol.dart';
import 'car_metrics.dart';

/// How long a reading may be missing before it is treated as stale. The
/// controller updates roughly twice a second, the BMS every 2–3 seconds.
const Duration kCarControllerFreshFor = Duration(milliseconds: 2500);
const Duration kCarBmsFreshFor = Duration(seconds: 6);

/// Warning thresholds used by the dashboard alarm banner.
const double kCarLowSocWarnPercent = 20;
const double kCarLowSocSeverePercent = 10;
const double kCarTempWarnC = 75;
const double kCarTempSevereC = 85;

enum CarLinkState { offline, connecting, stale, live }

extension CarLinkStateLabel on CarLinkState {
  String get label => switch (this) {
    CarLinkState.live => '实时',
    CarLinkState.connecting => '连接中',
    CarLinkState.stale => '陈旧',
    CarLinkState.offline => '离线',
  };
}

class CarAlarm {
  const CarAlarm(this.message, {this.severe = false});

  final String message;
  final bool severe;
}

/// Pure, display-ready snapshot of the two local BLE links.
///
/// Freshness is decided here (not in the widgets) so stale values are never
/// shown as live: a stale BMS/controller is treated as "no data" for primary
/// numbers, while the link state still tells the user what happened. Power
/// never mixes voltage from one link with current from the other.
class CarTelemetry {
  CarTelemetry._({
    required this.bms,
    required this.controller,
    required this.bmsLink,
    required this.controllerLink,
    required this.hasSavedOrLive,
    required this.bmsName,
    required this.controllerName,
    required this.speedKmh,
    required this.powerWatts,
    required this.powerSource,
    required this.socPercent,
    required this.rangeKm,
    required this.rangeSource,
    required this.measuredWhPerKm,
    required this.wheelCircumferenceMm,
  });

  factory CarTelemetry.from({
    required EvBleController ble,
    required int wheelCircumferenceMm,
    DateTime? now,
    double? measuredWhPerKm,
  }) {
    final at = now ?? DateTime.now();
    final rawBms = ble.bmsReading;
    final rawController = ble.controllerReading;

    bool isFresh(DateTime updatedAt, Duration maxAge) {
      final age = at.difference(updatedAt);
      // Allow a couple of seconds of clock skew, but never accept old data.
      return age <= maxAge && age >= const Duration(seconds: -2);
    }

    final bmsOnline =
        ble.bmsPhase == LinkPhase.active || ble.bmsPhase == LinkPhase.connected;
    final controllerOnline =
        ble.controllerPhase == LinkPhase.active ||
        ble.controllerPhase == LinkPhase.connected;
    final bmsFresh =
        rawBms != null && isFresh(rawBms.updatedAt, kCarBmsFreshFor);
    final controllerFresh =
        rawController != null &&
        isFresh(rawController.updatedAt, kCarControllerFreshFor);
    final bms = bmsOnline && bmsFresh ? rawBms : null;
    final controller = controllerOnline && controllerFresh
        ? rawController
        : null;

    CarLinkState linkState(LinkPhase phase, bool online, bool fresh) {
      if (phase == LinkPhase.active || phase == LinkPhase.connected) {
        return online && fresh ? CarLinkState.live : CarLinkState.stale;
      }
      if (phase == LinkPhase.connecting) return CarLinkState.connecting;
      return CarLinkState.offline;
    }

    final hasSavedOrLive =
        bms != null ||
        controller != null ||
        ble.bmsWanted ||
        ble.controllerWanted ||
        ble.bmsId != null ||
        ble.controllerId != null;

    final powerWatts = carPowerWatts(bms: bms, controller: controller);
    String? powerSource;
    if (bms != null) {
      powerSource = '保护板';
    } else if (controller != null &&
        controller.busVoltageVolts != null &&
        controller.busCurrentAmps != null) {
      powerSource = '控制器';
    }

    final measured =
        measuredWhPerKm != null &&
            measuredWhPerKm.isFinite &&
            measuredWhPerKm > 0
        ? measuredWhPerKm
        : null;
    final whPerKm = measured ?? kCarDefaultWhPerKm;
    final remainingKwh = bms == null
        ? null
        : carRemainingEnergyKwh(
            socPercent: bms.socPercent,
            packVoltageVolts: bms.packVoltageVolts,
            designCapacityAh: bms.designCapacityAh,
            remainingCapacityAh: bms.remainingCapacityAh,
          );
    double? rangeKm;
    String rangeSource;
    if (remainingKwh == null || whPerKm <= 0) {
      rangeKm = null;
      rangeSource = '数据不足';
    } else {
      rangeKm = (remainingKwh / (whPerKm / 1000.0)).floorToDouble();
      rangeSource = measured != null
          ? '实测 ${measured.round()} Wh/km'
          : '默认 ${kCarDefaultWhPerKm.round()} Wh/km';
    }

    return CarTelemetry._(
      bms: bms,
      controller: controller,
      bmsLink: linkState(ble.bmsPhase, bmsOnline, bmsFresh),
      controllerLink: linkState(
        ble.controllerPhase,
        controllerOnline,
        controllerFresh,
      ),
      hasSavedOrLive: hasSavedOrLive,
      bmsName: ble.bmsName,
      controllerName: ble.controllerName,
      speedKmh: controller == null
          ? null
          : carSpeedKmh(
              rpm: controller.rpm,
              wheelCircumferenceMm: wheelCircumferenceMm,
            ),
      powerWatts: powerWatts,
      powerSource: powerSource,
      socPercent: bms?.socPercent,
      rangeKm: rangeKm,
      rangeSource: rangeSource,
      measuredWhPerKm: measured,
      wheelCircumferenceMm: wheelCircumferenceMm,
    );
  }

  /// Fresh BMS reading, or null when offline/stale/missing.
  final YanyangBReading? bms;

  /// Fresh controller reading, or null when offline/stale/missing.
  final LingboRealtimeReading? controller;

  final CarLinkState bmsLink;
  final CarLinkState controllerLink;
  final bool hasSavedOrLive;
  final String? bmsName;
  final String? controllerName;
  final double? speedKmh;
  final double? powerWatts;
  final String? powerSource;
  final int? socPercent;
  final double? rangeKm;
  final String rangeSource;
  final double? measuredWhPerKm;
  final int wheelCircumferenceMm;

  // ------------------------------------------------------------- overview

  String get speedText => carSpeedText(speedKmh);
  String get powerText => carPowerText(powerWatts);
  String get rangeText => carRangeText(rangeKm);
  bool get hasSpeedAndGear => controller != null;

  String get gearText {
    final gear = controller?.gear;
    return gear == null ? '--' : '$gear 挡';
  }

  String get rpmText {
    final rpm = controller?.rawRpm;
    return rpm == null ? '-- rpm' : '$rpm rpm';
  }

  String get secondaryLine => '车速 $speedText km/h · 挡位 $gearText · $rpmText';

  /// Battery values shown on the overview come only from a fresh BMS.
  String get packVoltageText => carVoltageText(bms?.packVoltageVolts);
  String get packCurrentText => carCurrentText(bms?.currentAmps);
  String get mosTemperatureText => carTemperatureText(bms?.mosTemperatureC);
  String get controllerTemperatureText =>
      carTemperatureText(controller?.controllerTemperatureC);
  String get motorTemperatureText =>
      carTemperatureText(controller?.motorTemperatureC);

  List<double> get validCellVoltages {
    final cells = bms?.cellVoltages;
    if (cells == null) return const <double>[];
    return cells
        .whereType<double>()
        .where((v) => v.isFinite && v > 0.5 && v < 5.0)
        .toList(growable: false);
  }

  double? get cellMinV =>
      validCellVoltages.isEmpty ? null : validCellVoltages.reduce(math.min);

  double? get cellMaxV =>
      validCellVoltages.isEmpty ? null : validCellVoltages.reduce(math.max);

  double? get cellDeltaMv {
    final minV = cellMinV;
    final maxV = cellMaxV;
    if (minV == null || maxV == null) return null;
    return (maxV - minV) * 1000.0;
  }

  String get cellDeltaText {
    final delta = cellDeltaMv;
    return delta == null ? '--' : '${delta.round()} mV';
  }

  String get cellMinText => carVoltageTextPrecise(cellMinV);
  String get cellMaxText => carVoltageTextPrecise(cellMaxV);

  String get cellSummaryText {
    if (validCellVoltages.isEmpty) return '单体数据不足';
    return '最低 $cellMinText · 最高 $cellMaxText · 压差 $cellDeltaText';
  }

  // --------------------------------------------------------------- battery

  String get bmsStateText => bms?.operatingStateLabel ?? '--';
  String get bmsSohText =>
      bms?.sohPercent == null ? '--' : '${bms!.sohPercent}%';
  String get bmsCyclesText => bms?.cycles == null ? '--' : '${bms!.cycles} 次';
  String get bmsCapacityText {
    final remaining = bms?.remainingCapacityAh;
    final design = bms?.designCapacityAh;
    if (remaining == null && design == null) return '--';
    String fmt(double? value) =>
        value == null ? '--' : value.toStringAsFixed(1);
    return '${fmt(remaining)} / ${fmt(design)} Ah';
  }

  int get cellCount => validCellVoltages.isNotEmpty
      ? validCellVoltages.length
      : (bms?.cellCount ?? 0);

  String get alarmBitsText {
    final bits = bms?.alarmBits;
    if (bits == null) return '--';
    return bits == 0 ? '无告警' : '告警码 0x${bits.toRadixString(16).toUpperCase()}';
  }

  // ------------------------------------------------------------- controller

  String get faultText {
    final c = controller;
    if (c == null) return '--';
    return c.faultBits == 0
        ? '无故障'
        : '故障码 0x${c.faultBits.toRadixString(16).toUpperCase()}';
  }

  String get phaseCurrentText {
    final phase = controller?.phaseCurrentAmps;
    if (phase == null) return '--';
    return '${phase.toStringAsFixed(1)} A（推断）';
  }

  String get busVoltageText => carVoltageText(controller?.busVoltageVolts);
  String get busCurrentText => carCurrentText(controller?.busCurrentAmps);
  String get controllerOnlyPowerText {
    final c = controller;
    if (c == null || c.busVoltageVolts == null || c.busCurrentAmps == null) {
      return '--';
    }
    return carPowerText(c.busVoltageVolts! * c.busCurrentAmps!);
  }

  // ---------------------------------------------------------------- alarms

  List<CarAlarm> get alarms {
    final result = <CarAlarm>[];
    final b = bms;
    if (b != null) {
      if (b.alarmBits != 0) {
        result.add(
          CarAlarm(
            '电池告警：告警码 0x${b.alarmBits.toRadixString(16).toUpperCase()}',
            severe: true,
          ),
        );
      }
      final mos = b.mosTemperatureC;
      if (mos != null) {
        if (mos >= kCarTempSevereC) {
          result.add(CarAlarm('MOS 温度过高 ${mos.round()}℃', severe: true));
        } else if (mos >= kCarTempWarnC) {
          result.add(CarAlarm('MOS 温度偏高 ${mos.round()}℃'));
        }
      }
      final soc = b.socPercent;
      if (soc != null) {
        if (soc <= kCarLowSocSeverePercent) {
          result.add(CarAlarm('电量过低 $soc%', severe: true));
        } else if (soc <= kCarLowSocWarnPercent) {
          result.add(CarAlarm('电量低 $soc%'));
        }
      }
    }
    final c = controller;
    if (c != null) {
      if (c.faultBits != 0) {
        result.add(
          CarAlarm(
            '控制器故障：故障码 0x${c.faultBits.toRadixString(16).toUpperCase()}',
            severe: true,
          ),
        );
      }
      final controllerTemp = c.controllerTemperatureC;
      if (controllerTemp != null) {
        if (controllerTemp >= kCarTempSevereC) {
          result.add(
            CarAlarm('控制器温度过高 ${controllerTemp.round()}℃', severe: true),
          );
        } else if (controllerTemp >= kCarTempWarnC) {
          result.add(CarAlarm('控制器温度偏高 ${controllerTemp.round()}℃'));
        }
      }
      final motorTemp = c.motorTemperatureC;
      if (motorTemp != null) {
        if (motorTemp >= kCarTempSevereC) {
          result.add(CarAlarm('电机温度过高 ${motorTemp.round()}℃', severe: true));
        } else if (motorTemp >= kCarTempWarnC) {
          result.add(CarAlarm('电机温度偏高 ${motorTemp.round()}℃'));
        }
      }
    }
    return result;
  }
}

String carVoltageTextPrecise(double? volts) =>
    volts == null ? '--' : '${volts.toStringAsFixed(3)} V';
