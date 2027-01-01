import 'dart:math' as math;

import 'zeeho_models.dart';

/// Estimated remaining range calculated from the owner's real riding data,
/// instead of the manufacturer/cloud "remaining range" figure (which was not
/// accurate for this vehicle and is no longer shown on the dashboard).
///
/// Formula:
///   remaining energy (kWh) ≈ design capacity (Ah) × SOC% × pack voltage (V) / 1000
///   consumption (kWh/km)   = cloud "energy used" (kWh) ÷ cloud "distance" (km)
///   remaining range (km)   = remaining energy ÷ consumption
///
/// The consumption sample prefers the current month's totals: they already
/// sum every ride this month, so each additional ride refines (corrects) the
/// consumption rate. Today's sample is only a fallback when the month has
/// not yet accumulated [kMinSampleDistanceKm]. Missing or implausible inputs
/// return null — the UI then shows `--`.
class RangeEstimate {
  const RangeEstimate({
    required this.remainingKm,
    required this.whPerKm,
    required this.basis,
    required this.remainingKwh,
    required this.consumedKwh,
    required this.distanceKm,
  });

  /// Estimated remaining range in kilometres.
  final double remainingKm;

  /// Measured consumption in Wh/km (e.g. 45 means 0.045 kWh/km).
  final double whPerKm;

  /// Which riding records produced the consumption: `今日` or `本月`.
  final String basis;

  /// Estimated energy left in the pack.
  final double remainingKwh;
  final double consumedKwh;
  final double distanceKm;
}

/// Minimum distance a consumption sample must cover to be used.
const double kMinSampleDistanceKm = 1.0;

/// Plausibility bounds for consumption (kWh/km): 10–250 Wh/km.
const double kMinKwhPerKm = 0.01;
const double kMaxKwhPerKm = 0.25;

RangeEstimate? estimateRange({
  required double? socPercent,
  required double? packVoltageVolts,
  required double? designCapacityAh,
  required ZeehoBatteryInfo? batteryInfo,
  required ZeehoRideSummary? rideSummary,
  required ZeehoMonthRide? monthRide,
}) {
  final remainingKwh = remainingEnergyKwh(
    socPercent: socPercent,
    packVoltageVolts: packVoltageVolts,
    designCapacityAh: designCapacityAh,
  );
  if (remainingKwh == null) return null;

  double? usedKwh;
  double? distanceKm;
  String? basis;

  // Month-to-date first: an average over (usually) several rides, so the
  // estimate is corrected automatically as more rides are recorded.
  final monthKwh = batteryInfo?.powerUseMonth;
  final monthKm = monthRide?.totalMileageKm;
  if (monthKwh != null &&
      monthKm != null &&
      monthKwh.isFinite &&
      monthKm.isFinite &&
      monthKwh > 0 &&
      monthKm >= kMinSampleDistanceKm) {
    usedKwh = monthKwh;
    distanceKm = monthKm;
    basis = '本月';
  } else {
    final todayKwh = batteryInfo?.powerUseToday;
    final todayKm = rideSummary?.todayMileageKm;
    if (todayKwh != null &&
        todayKm != null &&
        todayKwh.isFinite &&
        todayKm.isFinite &&
        todayKwh > 0 &&
        todayKm >= kMinSampleDistanceKm) {
      usedKwh = todayKwh;
      distanceKm = todayKm;
      basis = '今日';
    }
  }
  if (usedKwh == null || distanceKm == null || basis == null) return null;

  final kwhPerKm = usedKwh / distanceKm;
  if (!kwhPerKm.isFinite ||
      kwhPerKm < kMinKwhPerKm ||
      kwhPerKm > kMaxKwhPerKm) {
    return null;
  }

  final remainingKm = remainingKwh / kwhPerKm;
  if (!remainingKm.isFinite || remainingKm <= 0 || remainingKm > 1500) {
    return null;
  }
  return RangeEstimate(
    remainingKm: remainingKm,
    whPerKm: kwhPerKm * 1000.0,
    basis: basis,
    remainingKwh: remainingKwh,
    consumedKwh: usedKwh,
    distanceKm: distanceKm,
  );
}

/// Remaining pack energy estimate (kWh): design capacity × SOC% × voltage.
///
/// Shared by the cloud-consumption estimate and the self-measured learner
/// fallback. Returns null for missing or out-of-range inputs.
double? remainingEnergyKwh({
  required double? socPercent,
  required double? packVoltageVolts,
  required double? designCapacityAh,
}) {
  if (socPercent == null ||
      packVoltageVolts == null ||
      designCapacityAh == null) {
    return null;
  }
  if (!socPercent.isFinite ||
      !packVoltageVolts.isFinite ||
      !designCapacityAh.isFinite ||
      socPercent <= 0 ||
      socPercent > 100 ||
      packVoltageVolts <= 0 ||
      designCapacityAh <= 0) {
    return null;
  }
  final remaining =
      designCapacityAh * (socPercent / 100.0) * packVoltageVolts / 1000.0;
  if (!remaining.isFinite || remaining <= 0) return null;
  return remaining;
}

/// Rounds the estimate down to whole kilometres for a conservative glanceable
/// figure (max 1 km, min 1 km while positive; 0 means "--").
int? estimatedRangeKmText(RangeEstimate? estimate) {
  if (estimate == null) return null;
  // floor avoids over-promising; clamp at 1 km so a small positive estimate
  // does not collapse to zero.
  final km = math.max(1, estimate.remainingKm.floor());
  return km;
}
