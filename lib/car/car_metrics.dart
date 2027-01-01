import '../protocol/lingbo_protocol.dart';
import '../protocol/yanyang_protocol.dart';

/// Values shared by the offline Android car dashboard. They intentionally do
/// not import or depend on the cloud controller: the car edition only uses
/// live BLE readings and local preferences.

/// Design capacity of this vehicle's Yanyang YY-BCU14 24S150A pack (Ah).
/// Only a fallback until the BMS reports a live design capacity.
const double kCarFallbackPackCapacityAh = 78.0;

/// Conservative prior used until enough local riding data has been learned.
const double kCarDefaultWhPerKm = 50.0;

const int kCarWheelMinMm = 800;
const int kCarWheelMaxMm = 2200;

/// Rear tyre on this bike is 110/70-12. Nominal circumference is ~1441 mm;
/// the same ~0.972 loaded-rolling factor used by the other presets gives
/// ~1402 mm. Users can override it after checking against GPS/cloud distance.
const int kCarDefaultWheelCircumferenceMm = 1402;

/// Presets for the rear tyre's estimated rolling circumference (mm).
const List<({String label, int mm})> kCarWheelPresets =
    <({String label, int mm})>[
      (label: '110/70-12', mm: 1402),
      (label: '100/80-12', mm: 1420),
      (label: '90/90-12', mm: 1426),
      (label: '80/90-12', mm: 1371),
    ];

int sanitizeWheelCircumferenceMm(int? value) {
  if (value == null || value < kCarWheelMinMm || value > kCarWheelMaxMm) {
    return kCarDefaultWheelCircumferenceMm;
  }
  return value;
}

/// Converts controller RPM to an estimated road speed.
///
/// `speedKmh = |rpm| * circumferenceMm * 60 / 1_000_000`.
/// Only 0–160 km/h is treated as valid; out-of-range samples show `--`.
double? carSpeedKmh({required int? rpm, required int wheelCircumferenceMm}) {
  if (rpm == null) return null;
  final circumference = sanitizeWheelCircumferenceMm(wheelCircumferenceMm);
  final speed = rpm.abs() * circumference * 60.0 / 1000000.0;
  if (!speed.isFinite || speed < 0 || speed > 160) return null;
  return speed;
}

/// Real-time power in watts, preferring the BMS on the same voltage/current
/// source; never mixes a voltage from one device with current from the other.
double? carPowerWatts({
  YanyangBReading? bms,
  LingboRealtimeReading? controller,
}) {
  if (bms != null) return bms.packVoltageVolts * bms.currentAmps;
  if (controller != null &&
      controller.busVoltageVolts != null &&
      controller.busCurrentAmps != null) {
    return controller.busVoltageVolts! * controller.busCurrentAmps!;
  }
  return null;
}

/// Remaining pack energy in kWh from BMS SOC, voltage and (fallback) capacity.
///
/// The Yanyang pack in this vehicle reports its "remaining capacity" register
/// as 78.0 Ah even at 56–58 % SOC (it mirrors the design capacity), so that
/// field must not be trusted blindly: the SOC-derived capacity is the primary
/// estimate, and a reported remaining Ah is only used when it is *lower* and
/// therefore more conservative. Mixing a voltage from one link with a
/// capacity from the other never happens here.
double? carRemainingEnergyKwh({
  required int? socPercent,
  required double? packVoltageVolts,
  double? designCapacityAh,
  double? remainingCapacityAh,
}) {
  if (packVoltageVolts == null || packVoltageVolts <= 0) return null;
  // Without SOC we intentionally return unknown: this BMS's remaining
  // capacity register cannot stand in for it (see the note above).
  if (socPercent == null) return null;
  final capacityAh = designCapacityAh ?? kCarFallbackPackCapacityAh;
  if (capacityAh <= 0) return null;
  var usableAh = capacityAh * socPercent / 100.0;
  if (remainingCapacityAh != null &&
      remainingCapacityAh > 0 &&
      remainingCapacityAh < usableAh) {
    usableAh = remainingCapacityAh;
  }
  final kwh = usableAh * packVoltageVolts / 1000.0;
  return kwh > 0 ? kwh : null;
}

/// Estimated remaining range in whole kilometres. Local-only: if SOC or
/// voltage is missing, returns null (the UI shows `--`, never cloud data).
double? carEstimatedRangeKm({
  required int? socPercent,
  required double? packVoltageVolts,
  double? designCapacityAh,
  double? remainingCapacityAh,
  double whPerKm = kCarDefaultWhPerKm,
}) {
  final kwh = carRemainingEnergyKwh(
    socPercent: socPercent,
    packVoltageVolts: packVoltageVolts,
    designCapacityAh: designCapacityAh,
    remainingCapacityAh: remainingCapacityAh,
  );
  if (kwh == null || whPerKm <= 0) return null;
  return (kwh / (whPerKm / 1000.0)).floorToDouble();
}

String carPowerText(double? watts) {
  if (watts == null) return '--';
  if (watts.abs() >= 1000) return '${(watts / 1000).toStringAsFixed(2)} kW';
  return '${watts.round()} W';
}

String carRangeText(double? km) => km == null ? '--' : '${km.round()} km';

String carSpeedText(double? kmh) => kmh == null ? '--' : '${kmh.round()}';

String carVoltageText(double? volts) =>
    volts == null ? '--' : '${volts.toStringAsFixed(1)} V';

String carCurrentText(double? amps) =>
    amps == null ? '--' : '${amps.toStringAsFixed(1)} A';

String carTemperatureText(double? celsius) =>
    celsius == null ? '--' : '${celsius.round()}℃';

/// Compact trip duration, e.g. `1h05m`, `35 分`, `<1 分`.
String carDurationText(Duration duration) {
  if (duration <= Duration.zero) return '0 分';
  final totalMinutes = duration.inMinutes;
  if (totalMinutes < 1) return '<1 分';
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  if (hours == 0) return '$minutes 分';
  return '${hours}h${minutes.toString().padLeft(2, '0')}m';
}

/// Distance with one decimal km; shows two decimals below 10 km.
String carTripDistanceText(double km) {
  final safe = km.isFinite ? km.clamp(0.0, 100000.0) : 0.0;
  return '${safe < 10 ? safe.toStringAsFixed(2) : safe.toStringAsFixed(1)} km';
}
