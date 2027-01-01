import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/cloud/consumption_learner.dart';

void main() {
  const day = '2027-1-1';

  /// Baseline snapshot for the day (cloud already shows 0.70 km today).
  ConsumptionLearning baseline() => observeConsumption(
    const ConsumptionLearning(),
    dayKey: day,
    measuredWhToday: 0,
    cloudKmToday: 0.70,
  );

  test('starts with a conservative prior and no learned value', () {
    const fresh = ConsumptionLearning();
    expect(fresh.learnedWhPerKm, isNull);
    expect(kDefaultWhPerKm, 50.0);
    final s = baseline();
    expect(s.totalWh, 0);
    expect(s.totalKm, 0);
    expect(s.dayCloudKm, 0.70);
    expect(s.learnedWhPerKm, isNull);
  });

  test('pairs measured BMS energy with cloud distance deltas and corrects over rides', () {
    var s = baseline();
    // Ride 1: +0.2 km, +12 Wh → 60 Wh/km sample. 0.2 km is not yet trusted.
    s = observeConsumption(
      s,
      dayKey: day,
      measuredWhToday: 12,
      cloudKmToday: 0.90,
    );
    expect(s.totalWh, closeTo(12, 1e-9));
    expect(s.totalKm, closeTo(0.2, 1e-9));
    expect(s.learnedWhPerKm, isNull);
    // Ride 2: +0.2 km, +11 Wh (55 Wh/km). Total 0.4 km → still below 0.5 km.
    s = observeConsumption(
      s,
      dayKey: day,
      measuredWhToday: 23,
      cloudKmToday: 1.10,
    );
    expect(s.totalKm, closeTo(0.4, 1e-9));
    expect(s.learnedWhPerKm, isNull);
    // Ride 3: +0.2 km, +7 Wh. Total 30 Wh / 0.6 km = 50 Wh/km → learned.
    s = observeConsumption(
      s,
      dayKey: day,
      measuredWhToday: 30,
      cloudKmToday: 1.30,
    );
    expect(s.totalWh, closeTo(30, 1e-9));
    expect(s.totalKm, closeTo(0.6, 1e-9));
    expect(s.learnedWhPerKm, closeTo(50, 1e-9));
    // More rides keep updating the running average (here 40/0.8 = 50).
    s = observeConsumption(
      s,
      dayKey: day,
      measuredWhToday: 40,
      cloudKmToday: 1.50,
    );
    expect(s.totalKm, closeTo(0.8, 1e-9));
    expect(s.learnedWhPerKm, closeTo(50, 1e-9));
  });

  test(
    'small increments wait until enough distance before making a sample',
    () {
      var s = baseline();
      // +0.05 km, +3 Wh: below kLearnMinDeltaKm, snapshot must not advance.
      final unchanged = observeConsumption(
        s,
        dayKey: day,
        measuredWhToday: 3,
        cloudKmToday: 0.75,
      );
      expect(identical(unchanged, s), isTrue);
      // Energy keeps accumulating while distance is still short.
      final same = observeConsumption(
        s,
        dayKey: day,
        measuredWhToday: 6,
        cloudKmToday: 0.75,
      );
      expect(identical(same, s), isTrue);
      // Now +0.2 km & +6 Wh over the snapshot → 30 Wh/km sample accepted.
      s = observeConsumption(
        s,
        dayKey: day,
        measuredWhToday: 6,
        cloudKmToday: 0.90,
      );
      expect(s.totalWh, closeTo(6, 1e-9));
      expect(s.totalKm, closeTo(0.2, 1e-9));
      expect(s.dayCloudKm, closeTo(0.90, 1e-9));
      expect(s.dayMeasuredWh, closeTo(6, 1e-9));
    },
  );

  test('distance without app-measured energy is skipped, not learned', () {
    var s = baseline();
    // Cloud distance grew 0.5 km while the app measured no energy (riding
    // without the phone): totals stay untouched, snapshot advances.
    s = observeConsumption(
      s,
      dayKey: day,
      measuredWhToday: 0,
      cloudKmToday: 1.20,
    );
    expect(s.totalWh, 0);
    expect(s.totalKm, 0);
    expect(s.dayCloudKm, closeTo(1.20, 1e-9));
    // Next ride with measurement: +0.2 km & +20 Wh → 100 Wh/km.
    s = observeConsumption(
      s,
      dayKey: day,
      measuredWhToday: 20,
      cloudKmToday: 1.40,
    );
    expect(s.totalWh, closeTo(20, 1e-9));
    expect(s.totalKm, closeTo(0.2, 1e-9));
  });

  test('implausible samples are dropped but the baseline still advances', () {
    var s = baseline();
    // +0.3 km & +100 Wh → 333 Wh/km, above the plausible 250 Wh/km bound.
    s = observeConsumption(
      s,
      dayKey: day,
      measuredWhToday: 100,
      cloudKmToday: 1.00,
    );
    expect(s.totalWh, 0);
    expect(s.totalKm, 0);
    expect(s.dayCloudKm, closeTo(1.00, 1e-9));
    expect(s.dayMeasuredWh, closeTo(100, 1e-9));
    // The next interval is judged on its own: +0.2 km, +10 Wh → 50 Wh/km.
    s = observeConsumption(
      s,
      dayKey: day,
      measuredWhToday: 110,
      cloudKmToday: 1.20,
    );
    expect(s.totalWh, closeTo(10, 1e-9));
    expect(s.totalKm, closeTo(0.2, 1e-9));
  });

  test('a new day starts a new snapshot but keeps lifetime totals', () {
    var s = baseline();
    s = observeConsumption(
      s,
      dayKey: day,
      measuredWhToday: 12,
      cloudKmToday: 0.90,
    );
    final nextDay = observeConsumption(
      s,
      dayKey: '2027-1-2',
      measuredWhToday: 0,
      cloudKmToday: 0.10,
    );
    expect(nextDay.totalWh, closeTo(12, 1e-9));
    expect(nextDay.totalKm, closeTo(0.2, 1e-9));
    expect(nextDay.dayKey, '2027-1-2');
    expect(nextDay.dayCloudKm, 0.10);
    expect(nextDay.dayMeasuredWh, 0);
  });

  test('range display floors, clamps small positive values to 1 km and ignores junk', () {
    expect(rangeKmFromEstimate(31.9), 31);
    expect(rangeKmFromEstimate(0.4), 1);
    expect(rangeKmFromEstimate(0), isNull);
    expect(rangeKmFromEstimate(-3), isNull);
    expect(rangeKmFromEstimate(double.nan), isNull);
    expect(rangeKmFromEstimate(null), isNull);
  });
}
