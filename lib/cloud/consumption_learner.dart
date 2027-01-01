import 'dart:math' as math;

/// Prior consumption (Wh/km) used only until the app has measured enough of
/// this vehicle's own riding. Derived conservatively from the 2027-01-01
/// 16:46 BMS ride log (≈23.1 Wh over the cloud's 0.50 km last ride ≈ 46
/// Wh/km, rounded up) because this vehicle's cloud reports 0 for its energy
/// fields. The learned value replaces it after ~0.5 km of measured riding.
const double kDefaultWhPerKm = 50.0;

/// Minimum newly recorded distance before a fresh consumption sample is
/// accepted into the running average.
const double kLearnMinDeltaKm = 0.2;

/// Total measured distance needed before the learned value is trusted.
const double kLearnUsableKm = 0.5;

/// Plausibility bounds for a measured sample (10–250 Wh/km).
const double kLearnMinWhPerKm = 10.0;
const double kLearnMaxWhPerKm = 250.0;

/// Running, self-correcting energy consumption learned from the phone's own
/// measurements: BMS pack voltage × current integrated over time (Wh) paired
/// with the distance increment the ZEEHO cloud reports for the same day.
///
/// The cloud's own "energy used" fields are 0 for this vehicle, so this is the
/// working replacement for [estimateRange]'s cloud-energy path. Every
/// additional measured ride adds distance/energy to [totalWh]/[totalKm], so
/// the estimate is corrected over multiple rides ("越骑越准").
class ConsumptionLearning {
  const ConsumptionLearning({
    this.totalWh = 0,
    this.totalKm = 0,
    this.dayKey,
    this.dayCloudKm,
    this.dayMeasuredWh = 0,
  });

  /// Lifetime measured energy (Wh) and the distance (km) it was paired with.
  final double totalWh;
  final double totalKm;

  /// Snapshot of the day's counters at the last sync.
  final String? dayKey;
  final double? dayCloudKm;
  final double dayMeasuredWh;

  /// Learned consumption in Wh/km once enough distance has been measured.
  double? get learnedWhPerKm => totalKm + 1e-9 >= kLearnUsableKm && totalWh > 0
      ? totalWh / totalKm
      : null;

  ConsumptionLearning copyWith({
    double? totalWh,
    double? totalKm,
    String? dayKey,
    double? dayCloudKm,
    double? dayMeasuredWh,
  }) {
    return ConsumptionLearning(
      totalWh: totalWh ?? this.totalWh,
      totalKm: totalKm ?? this.totalKm,
      dayKey: dayKey ?? this.dayKey,
      dayCloudKm: dayCloudKm ?? this.dayCloudKm,
      dayMeasuredWh: dayMeasuredWh ?? this.dayMeasuredWh,
    );
  }
}

/// Feeds one observation into the learner. Pure; callers persist the result.
///
/// [measuredWhToday] is the app-side BMS energy accumulator for the current
/// day; [cloudKmToday] is the cloud's "today riding distance". New distance is
/// only paired with energy measured over the same interval; distance the cloud
/// gained while the app was not measuring energy is skipped (no bogus sample).
ConsumptionLearning observeConsumption(
  ConsumptionLearning state, {
  required String dayKey,
  required double measuredWhToday,
  required double? cloudKmToday,
}) {
  if (!measuredWhToday.isFinite || measuredWhToday < 0) return state;
  final km =
      (cloudKmToday != null && cloudKmToday.isFinite && cloudKmToday >= 0)
      ? cloudKmToday
      : null;
  if (state.dayKey != dayKey) {
    // New day: start a fresh snapshot; lifetime totals persist.
    return ConsumptionLearning(
      totalWh: state.totalWh,
      totalKm: state.totalKm,
      dayKey: dayKey,
      dayCloudKm: km,
      dayMeasuredWh: measuredWhToday,
    );
  }
  if (km == null) return state;
  final lastKm = state.dayCloudKm;
  if (lastKm == null) {
    return state.copyWith(dayCloudKm: km, dayMeasuredWh: measuredWhToday);
  }
  final deltaKm = km - lastKm;
  final deltaWh = measuredWhToday - state.dayMeasuredWh;
  if (deltaKm < 0 || deltaWh < 0) {
    // A counter reset unexpectedly: restart the day snapshot, keep totals.
    return state.copyWith(dayCloudKm: km, dayMeasuredWh: measuredWhToday);
  }
  // Accumulated decimal deltas (e.g. 1.30 - 1.10) can be a hair below 0.2.
  if (deltaKm + 1e-9 < kLearnMinDeltaKm) return state;
  final next = state.copyWith(dayCloudKm: km, dayMeasuredWh: measuredWhToday);
  if (deltaWh <= 0) {
    // Distance recorded without app-side energy measurement (e.g. riding
    // without the phone connected): skip this interval, don't poison totals.
    return next;
  }
  final sample = deltaWh / deltaKm;
  if (!sample.isFinite ||
      sample < kLearnMinWhPerKm ||
      sample > kLearnMaxWhPerKm) {
    return next;
  }
  return next.copyWith(
    totalWh: state.totalWh + deltaWh,
    totalKm: state.totalKm + deltaKm,
  );
}

/// Whole-kilometre display value for an estimated range, floored and kept at
/// least 1 km when positive.
int? rangeKmFromEstimate(double? remainingKm) {
  if (remainingKm == null || !remainingKm.isFinite || remainingKm <= 0) {
    return null;
  }
  return math.max(1, remainingKm.floor());
}
