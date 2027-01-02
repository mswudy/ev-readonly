import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/car/trip_computer.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

import 'fake_car_ble.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
  });

  test(
    'integrates distance, moving time and energy from fresh samples',
    () async {
      var now = DateTime(2027, 1, 2, 10, 0, 0);
      final ble = FakeCarBle(
        bms: sampleBms(updatedAt: now),
        controller: sampleController(updatedAt: now),
      );
      final wheel = ValueNotifier<int>(1402);
      final trip = TripComputer(
        ble: ble,
        wheelCircumferenceMm: wheel,
        autoTick: false,
        clock: () => now,
      );
      addTearDown(() {
        trip.dispose();
        wheel.dispose();
      });
      await trip.start();

      for (var i = 0; i < 60; i++) {
        now = now.add(const Duration(seconds: 1));
        ble.bmsValue = sampleBms(updatedAt: now);
        ble.controllerValue = sampleController(updatedAt: now);
        trip.tick();
      }

      // 1000 rpm × 1402 mm → 84.12 km/h → 1.402 km in 60 s.
      expect(trip.sessionDistanceKm, closeTo(1.402, 0.01));
      expect(trip.todayDistanceKm, closeTo(1.402, 0.01));
      expect(trip.sessionMovingMs, 60000);
      expect(trip.sessionMovingTime, const Duration(minutes: 1));
      expect(trip.sessionAvgSpeedKmh, closeTo(84.12, 0.2));
      expect(trip.sessionMaxSpeedKmh, closeTo(84.12, 0.01));
      expect(trip.sessionEnergyWh, closeTo(13.083, 0.02));
      expect(trip.todayEnergyWh, closeTo(13.083, 0.02));
      expect(trip.sessionDistanceText, '1.40 km');
      expect(trip.sessionDurationText, '1 分');
      expect(trip.sessionEnergyText, '13 Wh');
      expect(trip.sessionWhPerKmText, '9.3 Wh/km');
      // Under 2 km the learned consumption is not trusted yet.
      expect(trip.measuredWhPerKm, isNull);
      expect(trip.measuredConsumptionText, '--');
    },
  );

  test(
    'measured consumption becomes available after 2 km and feeds the range',
    () async {
      var now = DateTime(2027, 1, 2, 10, 0, 0);
      final ble = FakeCarBle(
        bms: sampleBms(updatedAt: now),
        controller: sampleController(updatedAt: now),
      );
      final wheel = ValueNotifier<int>(1402);
      final trip = TripComputer(
        ble: ble,
        wheelCircumferenceMm: wheel,
        autoTick: false,
        clock: () => now,
      );
      addTearDown(() {
        trip.dispose();
        wheel.dispose();
      });
      await trip.start();

      for (var i = 0; i < 120; i++) {
        now = now.add(const Duration(seconds: 1));
        ble.bmsValue = sampleBms(updatedAt: now);
        ble.controllerValue = sampleController(updatedAt: now);
        trip.tick();
      }

      expect(trip.todayDistanceKm, greaterThan(2.0));
      // 785 W at 84.12 km/h = 9.33 Wh/km.
      expect(trip.measuredWhPerKm, closeTo(9.33, 0.05));
      expect(trip.measuredConsumptionText, endsWith('Wh/km'));
      expect(trip.todayDistanceText, '2.80 km');
      expect(trip.todayAvgSpeedText, '84 km/h');
      expect(trip.todayMaxSpeedText, '84 km/h');
    },
  );

  test('gaps larger than 5 s are never counted as riding', () async {
    var now = DateTime(2027, 1, 2, 10, 0, 0);
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now),
      controller: sampleController(updatedAt: now),
    );
    final wheel = ValueNotifier<int>(1402);
    final trip = TripComputer(
      ble: ble,
      wheelCircumferenceMm: wheel,
      autoTick: false,
      clock: () => now,
    );
    addTearDown(() {
      trip.dispose();
      wheel.dispose();
    });
    await trip.start();

    for (var i = 0; i < 5; i++) {
      now = now.add(const Duration(seconds: 1));
      ble.bmsValue = sampleBms(updatedAt: now);
      ble.controllerValue = sampleController(updatedAt: now);
      trip.tick();
    }
    final distanceBefore = trip.sessionDistanceKm;
    final movingBefore = trip.sessionMovingMs;

    // Ten seconds pass without ticks (background / blocked timer).
    now = now.add(const Duration(seconds: 10));
    ble.bmsValue = sampleBms(updatedAt: now);
    ble.controllerValue = sampleController(updatedAt: now);
    trip.tick();
    expect(trip.sessionDistanceKm, distanceBefore);
    expect(trip.sessionMovingMs, movingBefore);

    // The next normal tick counts again.
    now = now.add(const Duration(seconds: 1));
    ble.bmsValue = sampleBms(updatedAt: now);
    ble.controllerValue = sampleController(updatedAt: now);
    trip.tick();
    expect(trip.sessionDistanceKm, greaterThan(distanceBefore));
  });

  test('stale readings do not accumulate energy and a stale controller does not add distance', () async {
    var now = DateTime(2027, 1, 2, 10, 0, 0);
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now),
      controller: sampleController(updatedAt: now),
    );
    final wheel = ValueNotifier<int>(1402);
    final trip = TripComputer(
      ble: ble,
      wheelCircumferenceMm: wheel,
      autoTick: false,
      clock: () => now,
    );
    addTearDown(() {
      trip.dispose();
      wheel.dispose();
    });
    await trip.start();

    for (var i = 0; i < 2; i++) {
      now = now.add(const Duration(seconds: 1));
      ble.bmsValue = sampleBms(updatedAt: now);
      ble.controllerValue = sampleController(updatedAt: now);
      trip.tick();
    }
    final energyBefore = trip.sessionEnergyWh;
    final distanceBefore = trip.sessionDistanceKm;

    // Only the BMS is stale now: speed still counts, energy does not.
    now = now.add(const Duration(seconds: 1));
    ble.bmsValue = sampleBms(
      updatedAt: now.subtract(const Duration(seconds: 10)),
    );
    ble.controllerValue = sampleController(updatedAt: now);
    trip.tick();
    expect(trip.sessionEnergyWh, energyBefore);
    expect(trip.sessionDistanceKm, greaterThan(distanceBefore));

    // Both stale: nothing changes.
    final d = trip.sessionDistanceKm;
    final e = trip.sessionEnergyWh;
    now = now.add(const Duration(seconds: 1));
    ble.bmsValue = sampleBms(
      updatedAt: now.subtract(const Duration(seconds: 20)),
    );
    ble.controllerValue = sampleController(
      updatedAt: now.subtract(const Duration(seconds: 10)),
    );
    trip.tick();
    expect(trip.sessionDistanceKm, d);
    expect(trip.sessionEnergyWh, e);
  });

  test('resetSession keeps today, resetToday clears both', () async {
    var now = DateTime(2027, 1, 2, 10, 0, 0);
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now),
      controller: sampleController(updatedAt: now),
    );
    final wheel = ValueNotifier<int>(1402);
    final trip = TripComputer(
      ble: ble,
      wheelCircumferenceMm: wheel,
      autoTick: false,
      clock: () => now,
    );
    addTearDown(() {
      trip.dispose();
      wheel.dispose();
    });
    await trip.start();

    for (var i = 0; i < 10; i++) {
      now = now.add(const Duration(seconds: 1));
      ble.bmsValue = sampleBms(updatedAt: now);
      ble.controllerValue = sampleController(updatedAt: now);
      trip.tick();
    }
    expect(trip.sessionDistanceKm, greaterThan(0));
    expect(trip.todayDistanceKm, closeTo(trip.sessionDistanceKm, 1e-9));

    trip.resetSession();
    expect(trip.sessionDistanceKm, 0);
    expect(trip.sessionMovingMs, 0);
    expect(trip.sessionEnergyWh, 0);
    expect(trip.todayDistanceKm, greaterThan(0));

    now = now.add(const Duration(seconds: 1));
    ble.bmsValue = sampleBms(updatedAt: now);
    ble.controllerValue = sampleController(updatedAt: now);
    trip.tick();
    final todayAfterOneTick = trip.todayDistanceKm;
    expect(todayAfterOneTick, greaterThan(0));
    expect(trip.sessionDistanceKm, greaterThan(0));

    trip.resetToday();
    expect(trip.todayDistanceKm, 0);
    expect(trip.sessionDistanceKm, 0);
    expect(trip.todayEnergyWh, 0);
    expect(trip.sessionMovingMs, 0);
  });

  test('crossing local midnight starts a new daily bucket', () async {
    var now = DateTime(2027, 1, 2, 23, 59, 50);
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now),
      controller: sampleController(updatedAt: now),
    );
    final wheel = ValueNotifier<int>(1402);
    final trip = TripComputer(
      ble: ble,
      wheelCircumferenceMm: wheel,
      autoTick: false,
      clock: () => now,
    );
    addTearDown(() {
      trip.dispose();
      wheel.dispose();
    });
    await trip.start();

    for (var i = 0; i < 15; i++) {
      now = now.add(const Duration(seconds: 1));
      ble.bmsValue = sampleBms(updatedAt: now);
      ble.controllerValue = sampleController(updatedAt: now);
      trip.tick();
    }
    // Ticks 1–9 are before midnight; tick 10 lands on 00:00:00 and resets the
    // daily bucket, so today holds ticks 10–15 (6 s) while the session keeps
    // all 15 seconds.
    expect(trip.todayDistanceKm, closeTo(6 * 84.12 / 3600, 0.01));
    expect(trip.sessionDistanceKm, closeTo(15 * 84.12 / 3600, 0.02));
  });

  test('persisted daily totals are loaded by a new instance', () async {
    var now = DateTime(2027, 1, 2, 10, 0, 0);
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now),
      controller: sampleController(updatedAt: now),
    );
    final wheel = ValueNotifier<int>(1402);
    final trip = TripComputer(
      ble: ble,
      wheelCircumferenceMm: wheel,
      autoTick: false,
      clock: () => now,
    );
    await trip.start();
    for (var i = 0; i < 8; i++) {
      now = now.add(const Duration(seconds: 1));
      ble.bmsValue = sampleBms(updatedAt: now);
      ble.controllerValue = sampleController(updatedAt: now);
      trip.tick();
    }
    final savedDistance = trip.todayDistanceKm;
    final savedEnergy = trip.todayEnergyWh;
    trip.dispose();
    // Let the unawaited SharedPreferences write from dispose() finish.
    await Future<void>.delayed(const Duration(milliseconds: 30));

    final second = TripComputer(
      ble: ble,
      wheelCircumferenceMm: wheel,
      autoTick: false,
      clock: () => now,
    );
    addTearDown(() {
      second.dispose();
      wheel.dispose();
    });
    await second.start();
    expect(second.todayDistanceKm, closeTo(savedDistance, 1e-9));
    expect(second.todayEnergyWh, closeTo(savedEnergy, 1e-9));
    expect(second.sessionDistanceKm, 0);
  });

  test('saves a qualifying ride after 3 minutes without movement', () async {
    var now = DateTime(2027, 1, 2, 10, 0, 0);
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now, current: 1),
      controller: sampleController(updatedAt: now),
    );
    final wheel = ValueNotifier<int>(1402);
    final trip = TripComputer(
      ble: ble,
      wheelCircumferenceMm: wheel,
      autoTick: false,
      clock: () => now,
    );
    addTearDown(() {
      trip.dispose();
      wheel.dispose();
    });
    await trip.start();

    for (var i = 0; i < 60; i++) {
      now = now.add(const Duration(seconds: 1));
      ble.bmsValue = sampleBms(updatedAt: now);
      ble.controllerValue = sampleController(updatedAt: now);
      trip.tick();
    }
    expect(trip.rideRecords, isEmpty);

    // Stand still for 181 seconds with fresh readings; the ride is finalised
    // after 180 seconds without movement.
    for (var i = 0; i < 181; i++) {
      now = now.add(const Duration(seconds: 1));
      ble.bmsValue = sampleBms(updatedAt: now, current: 1);
      ble.controllerValue = sampleController(updatedAt: now, rpm: 0);
      trip.tick();
    }

    expect(trip.rideRecords, hasLength(1));
    final ride = trip.rideRecords.single;
    expect(ride.distanceKm, closeTo(1.402, 0.01));
    expect(ride.movingMs, 60000);
    expect(ride.maxSpeedKmh, closeTo(84.12, 0.01));
    expect(ride.energyWh, closeTo(13.083, 0.02));
    expect(ride.avgSpeedKmh, closeTo(84.12, 0.2));
    expect(ride.whPerKm, closeTo(9.33, 0.05));
    expect(ride.endedAt.isBefore(now), isTrue);
  });

  test('a short ride under 30 s or 0.2 km is not saved', () async {
    var now = DateTime(2027, 1, 2, 10, 0, 0);
    final ble = FakeCarBle(
      bms: sampleBms(updatedAt: now),
      controller: sampleController(updatedAt: now),
    );
    final wheel = ValueNotifier<int>(1402);
    final trip = TripComputer(
      ble: ble,
      wheelCircumferenceMm: wheel,
      autoTick: false,
      clock: () => now,
    );
    addTearDown(() {
      trip.dispose();
      wheel.dispose();
    });
    await trip.start();

    for (var i = 0; i < 10; i++) {
      now = now.add(const Duration(seconds: 1));
      ble.bmsValue = sampleBms(updatedAt: now);
      ble.controllerValue = sampleController(updatedAt: now);
      trip.tick();
    }
    for (var i = 0; i < 181; i++) {
      now = now.add(const Duration(seconds: 1));
      ble.bmsValue = sampleBms(updatedAt: now);
      ble.controllerValue = sampleController(updatedAt: now, rpm: 0);
      trip.tick();
    }

    expect(trip.rideRecords, isEmpty);
  });

  test(
    'dispose finalises an active qualifying ride and history persists',
    () async {
      var now = DateTime(2027, 1, 2, 10, 0, 0);
      final ble = FakeCarBle(
        bms: sampleBms(updatedAt: now),
        controller: sampleController(updatedAt: now),
      );
      final wheel = ValueNotifier<int>(1402);
      final trip = TripComputer(
        ble: ble,
        wheelCircumferenceMm: wheel,
        autoTick: false,
        clock: () => now,
      );
      await trip.start();
      for (var i = 0; i < 60; i++) {
        now = now.add(const Duration(seconds: 1));
        ble.bmsValue = sampleBms(updatedAt: now);
        ble.controllerValue = sampleController(updatedAt: now);
        trip.tick();
      }
      expect(trip.rideRecords, isEmpty);
      trip.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(TestLog.instance.allText, contains('保存骑行：1.40 km'));

      final second = TripComputer(
        ble: ble,
        wheelCircumferenceMm: wheel,
        autoTick: false,
        clock: () => now,
      );
      addTearDown(() {
        second.dispose();
        wheel.dispose();
      });
      await second.start();
      expect(second.rideRecords, hasLength(1));
      expect(second.rideRecords.single.distanceKm, closeTo(1.402, 0.01));
      expect(second.todayDistanceKm, closeTo(1.402, 0.01));
      expect(TestLog.instance.allText, contains('行程开始：今日 1.40 km'));
    },
  );

  test(
    'clearRideRecords empties saved history without touching today',
    () async {
      var now = DateTime(2027, 1, 2, 10, 0, 0);
      final ble = FakeCarBle(
        bms: sampleBms(updatedAt: now),
        controller: sampleController(updatedAt: now),
      );
      final wheel = ValueNotifier<int>(1402);
      final trip = TripComputer(
        ble: ble,
        wheelCircumferenceMm: wheel,
        autoTick: false,
        clock: () => now,
      );
      addTearDown(() {
        trip.dispose();
        wheel.dispose();
      });
      await trip.start();
      for (var i = 0; i < 60; i++) {
        now = now.add(const Duration(seconds: 1));
        ble.bmsValue = sampleBms(updatedAt: now);
        ble.controllerValue = sampleController(updatedAt: now);
        trip.tick();
      }
      trip.resetSession();
      expect(trip.rideRecords, hasLength(1));
      final todayBefore = trip.todayDistanceKm;

      await trip.clearRideRecords();
      expect(trip.rideRecords, isEmpty);
      expect(trip.todayDistanceKm, todayBefore);
    },
  );

  test(
    'a ride in progress is snapshotted and settled after an abrupt kill',
    () async {
      var now = DateTime(2027, 1, 2, 10, 0, 0);
      final ble = FakeCarBle(
        bms: sampleBms(updatedAt: now),
        controller: sampleController(updatedAt: now),
      );
      final wheel = ValueNotifier<int>(1402);
      final trip = TripComputer(
        ble: ble,
        wheelCircumferenceMm: wheel,
        autoTick: false,
        clock: () => now,
      );
      await trip.start();
      for (var i = 0; i < 30; i++) {
        now = now.add(const Duration(seconds: 1));
        ble.bmsValue = sampleBms(updatedAt: now);
        ble.controllerValue = sampleController(updatedAt: now);
        trip.tick();
      }
      // The ride has not been saved yet (no 3-minute standstill, no dispose).
      expect(trip.rideRecords, isEmpty);
      expect(trip.sessionDistanceKm, greaterThan(0.2));
      // Let the throttled (5 s) background persist finish.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final prefs = await SharedPreferences.getInstance();
      final snapshot = prefs.getString('ev_ride_in_progress');
      expect(snapshot, isNotNull);

      // Simulate the process being killed without dispose, then reopening.
      final reopened = TripComputer(
        ble: ble,
        wheelCircumferenceMm: wheel,
        autoTick: false,
        clock: () => now,
      );
      addTearDown(() {
        reopened.dispose();
        wheel.dispose();
        trip.dispose();
      });
      await reopened.start();

      expect(reopened.rideRecords, hasLength(1));
      expect(reopened.rideRecords.single.distanceKm, closeTo(0.701, 0.01));
      expect(reopened.rideRecords.single.movingMs, 30000);
      expect(TestLog.instance.allText, contains('恢复上次未结算的骑行'));
      expect(prefs.getString('ev_ride_in_progress'), isNull);
      expect(prefs.getString('ev_ride_records'), contains('distanceKm'));
    },
  );
}
