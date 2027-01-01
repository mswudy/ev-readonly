import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/cloud/range_estimator.dart';
import 'package:evreadonly/cloud/zeeho_models.dart';

void main() {
  // 78 Ah × 50% × 80 V = 3.12 kWh remaining.
  RangeEstimate? estimate({
    double? soc = 50,
    double? voltage = 80,
    double? capacity = 78,
    double? todayKwh,
    double? todayKm,
    double? monthKwh,
    double? monthKm,
  }) {
    return estimateRange(
      socPercent: soc,
      packVoltageVolts: voltage,
      designCapacityAh: capacity,
      batteryInfo: ZeehoBatteryInfo(
        powerUseToday: todayKwh,
        powerUseMonth: monthKwh,
      ),
      rideSummary: ZeehoRideSummary(todayMileageKm: todayKm),
      monthRide: ZeehoMonthRide(totalMileageKm: monthKm),
    );
  }

  test('prefers today riding data once at least 1 km is recorded', () {
    final e = estimate(todayKwh: 2.0, todayKm: 20, monthKwh: 6.0, monthKm: 100);
    expect(e, isNotNull);
    expect(e!.basis, '今日');
    expect(e.remainingKwh, closeTo(3.12, 1e-9));
    expect(e.whPerKm, closeTo(100, 1e-9));
    expect(e.remainingKm, closeTo(31.2, 1e-9));
    expect(estimatedRangeKmText(e), 31);
  });

  test('falls back to this month when today has no usable sample', () {
    final e = estimate(
      todayKwh: 0.01,
      todayKm: 0.5, // below the 1 km minimum today
      monthKwh: 6.0,
      monthKm: 100,
    );
    expect(e, isNotNull);
    expect(e!.basis, '本月');
    expect(e.whPerKm, closeTo(60, 1e-9));
    expect(e.remainingKm, closeTo(52.0, 1e-9));
    expect(estimatedRangeKmText(e), 52);
    // A zero today sample also falls through to the month.
    expect(
      estimate(todayKwh: 0, todayKm: 30, monthKwh: 6.0, monthKm: 100)!.basis,
      '本月',
    );
  });

  test('returns null when inputs are missing, empty or implausible', () {
    expect(estimate(soc: null, monthKwh: 6, monthKm: 100), isNull);
    expect(estimate(voltage: null, monthKwh: 6, monthKm: 100), isNull);
    expect(estimate(capacity: null, monthKwh: 6, monthKm: 100), isNull);
    expect(estimate(soc: 0, monthKwh: 6, monthKm: 100), isNull);
    expect(estimate(soc: 101, monthKwh: 6, monthKm: 100), isNull);
    expect(estimate(capacity: 0, monthKwh: 6, monthKm: 100), isNull);
    // No riding sample at all.
    expect(estimate(todayKwh: 0, todayKm: 0, monthKwh: 0, monthKm: 0), isNull);
    // Both samples cover less than the minimum distance.
    expect(
      estimate(todayKwh: 1, todayKm: 0.9, monthKwh: 1, monthKm: 0.5),
      isNull,
    );
    // Energy recorded as ~0 is not a usable sample.
    expect(
      estimate(monthKwh: 0.01, monthKm: 100), // 0.0001 kWh/km
      isNull,
    );
    // Implausibly high consumption (2 kWh/km).
    expect(estimate(monthKwh: 200, monthKm: 100), isNull);
    // Month energy without month distance.
    expect(estimate(monthKwh: 6), isNull);
  });

  test('rounding down keeps the estimate conservative', () {
    const e = RangeEstimate(
      remainingKm: 31.99,
      whPerKm: 100,
      basis: '今日',
      remainingKwh: 3.2,
      consumedKwh: 2,
      distanceKm: 20,
    );
    expect(estimatedRangeKmText(e), 31);
    const tiny = RangeEstimate(
      remainingKm: 0.4,
      whPerKm: 100,
      basis: '今日',
      remainingKwh: 0.04,
      consumedKwh: 2,
      distanceKm: 20,
    );
    expect(estimatedRangeKmText(tiny), 1);
    expect(estimatedRangeKmText(null), isNull);
  });
}
