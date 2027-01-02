import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/car/altitude_fusion.dart';

void main() {
  group('GPS filtering', () {
    test('first fix is used as-is and no barometer equals filtered GPS', () {
      final fusion = AltitudeFusion();
      expect(fusion.value, isNull);
      final v = fusion.addGps(21);
      expect(v, closeTo(21, 0.001));
      expect(fusion.value, closeTo(21, 0.001));
      expect(fusion.gpsFilteredM, closeTo(21, 0.001));
      expect(fusion.barometerActive, isFalse);
    });

    test('a single wild GPS altitude spike is rejected by the median', () {
      final fusion = AltitudeFusion();
      for (final v in <double>[20, 21, 20, 22, 20]) {
        fusion.addGps(v);
      }
      final before = fusion.value!;
      final afterSpike = fusion.addGps(500)!;
      expect(afterSpike, lessThan(25));
      expect(afterSpike, greaterThan(18));
      expect((afterSpike - before).abs(), lessThan(2));

      // The spike must not keep pulling the filter after it has left the window.
      for (final v in <double>[21, 20, 21, 20, 21]) {
        fusion.addGps(v);
      }
      expect(fusion.value!, greaterThan(19));
      expect(fusion.value!, lessThan(22));
    });

    test('samples with poor vertical accuracy are ignored', () {
      final fusion = AltitudeFusion(maxGpsVerticalAccuracyM: 40);
      expect(fusion.addGps(21, verticalAccuracyM: 5), closeTo(21, 0.001));
      // 60 m vertical accuracy is worse than the 40 m limit: rejected outright.
      expect(fusion.addGps(300, verticalAccuracyM: 60), closeTo(21, 0.001));
      // Missing vertical accuracy (old Android) is not a reason to reject.
      expect(fusion.addGps(22, verticalAccuracyM: null), closeTo(21.4, 0.5));
    });

    test(
      'follows a steady climb with smoothing (no raw step, no huge lag)',
      () {
        final fusion = AltitudeFusion();
        for (var v = 0.0; v <= 40; v += 1.0) {
          fusion.addGps(v);
        }
        final smoothed = fusion.value!;
        expect(smoothed, greaterThan(34));
        expect(smoothed, lessThanOrEqualTo(40));
        expect(fusion.gpsFilteredM, closeTo(smoothed, 0.001));
      },
    );

    test('invalid GPS values are ignored', () {
      final fusion = AltitudeFusion();
      expect(fusion.addGps(double.nan), isNull);
      expect(fusion.addGps(double.infinity), isNull);
      expect(fusion.value, isNull);
    });
  });

  group('barometer fusion', () {
    const t0 = '2027-01-02 20:20:00';

    DateTime at(int seconds) =>
        DateTime.parse('$t0.000').add(Duration(seconds: seconds));

    test('pressure drop raises altitude smoothly, anchored to GPS', () {
      final fusion = AltitudeFusion(maxBaroStepM: 100);
      expect(fusion.addGps(21, at: at(0)), closeTo(21, 0.001));
      // Same pressure as calibration: no change.
      expect(fusion.addPressure(1000, at: at(1)), closeTo(21, 0.001));
      expect(fusion.barometerActive, isTrue);

      // 995 hPa is about +42 m. A single reading is smoothed, repeated
      // readings converge on the new height.
      fusion.addPressure(995, at: at(2));
      final firstStep = fusion.value!;
      expect(firstStep, greaterThan(21.5));
      expect(firstStep, lessThan(40));
      for (var i = 3; i < 30; i++) {
        fusion.addPressure(995, at: at(i));
      }
      expect(fusion.value!, closeTo(63.3, 2.0));
    });

    test('pressure rise lowers altitude', () {
      final fusion = AltitudeFusion(maxBaroStepM: 100);
      fusion.addGps(100, at: at(0));
      fusion.addPressure(1000, at: at(0));
      for (var i = 1; i < 30; i++) {
        fusion.addPressure(1005, at: at(i));
      }
      // +5 hPa is roughly -42 m.
      expect(fusion.value!, closeTo(58, 3.0));
    });

    test('a barometer spike is ignored instead of jumping the altitude', () {
      final fusion = AltitudeFusion();
      fusion.addGps(21, at: at(0));
      fusion.addPressure(1000, at: at(1));
      final before = fusion.value!;
      final after = fusion.addPressure(900, at: at(2));
      expect(after, closeTo(before, 0.001));
      final recovered = fusion.addPressure(999.98, at: at(3));
      expect((recovered! - before).abs(), lessThan(2));
    });

    test('slow GPS correction pulls weather drift back toward GPS', () {
      final fusion = AltitudeFusion(maxBaroStepM: 100);
      fusion.addGps(21, at: at(0));
      fusion.addPressure(1000, at: at(0));
      for (var i = 1; i < 30; i++) {
        fusion.addPressure(995, at: at(i));
      }
      final drifted = fusion.value!;
      expect(drifted, greaterThan(55));

      // GPS stays at 21 m while the pressure stays low: each GPS sample only
      // corrects 2% of the error, so the value moves slowly, not in one jump.
      final afterOne = fusion.addGps(21, at: at(31))!;
      expect(afterOne, greaterThan(drifted - 2.0));
      expect(afterOne, lessThan(drifted));

      for (var i = 0; i < 400; i++) {
        fusion.addGps(21, at: at(32 + i));
      }
      expect(fusion.value!, closeTo(21, 1.5));
    });

    test('persistent large GPS disagreement recalibrates to GPS', () {
      final fusion = AltitudeFusion();
      fusion.addGps(21, at: at(0));
      fusion.addPressure(1000, at: at(0));
      // Weather/pressure drift pulls the barometric altitude far above the GPS
      // baseline: 0.5 hPa every reading down to 980 hPa (roughly +165 m).
      for (var i = 1; i <= 40; i++) {
        fusion.addPressure(1000 - i * 0.5, at: at(i));
      }
      final drifted = fusion.value!;
      expect(drifted, greaterThan(120));
      expect(drifted, greaterThan(21 + 80));
      expect(fusion.barometerActive, isTrue);

      // GPS stays at 21 m; a single disagreeing fix only applies the small
      // correction, five consistent ones re-anchor the barometer to GPS.
      final afterOne = fusion.addGps(21, at: at(41))!;
      expect(afterOne, greaterThan(drifted - 5));
      for (var i = 0; i < 4; i++) {
        fusion.addGps(21, at: at(42 + i));
      }
      expect(fusion.value!, closeTo(21, 0.5));
    });

    test('stale pressure falls back to filtered GPS and re-anchors later', () {
      final fusion = AltitudeFusion(
        maxBaroStepM: 100,
        baroStaleAfter: const Duration(seconds: 15),
      );
      fusion.addGps(21, at: at(0));
      fusion.addPressure(1000, at: at(1));
      for (var i = 0; i < 10; i++) {
        fusion.addPressure(995, at: at(2 + i));
      }
      expect(fusion.barometerActive, isTrue);
      expect(fusion.value!, greaterThan(55));

      final gpsOnly = fusion.addGps(21, at: at(40))!;
      expect(gpsOnly, closeTo(21, 0.001));
      expect(fusion.barometerActive, isFalse);

      // When pressure returns it is re-anchored at the current GPS altitude.
      final reanchored = fusion.addPressure(990, at: at(41))!;
      expect(reanchored, closeTo(21, 0.001));
      expect(fusion.barometerActive, isTrue);
    });

    test('pressure before the first GPS fix is remembered for calibration', () {
      final fusion = AltitudeFusion(maxBaroStepM: 100);
      expect(fusion.addPressure(1000, at: at(0)), isNull);
      expect(fusion.barometerActive, isFalse);
      // First GPS fix calibrates using the remembered pressure.
      expect(fusion.addGps(30, at: at(1)), closeTo(30, 0.001));
      expect(fusion.barometerActive, isTrue);
      // A pressure drop after calibration moves altitude up from 30 m.
      fusion.addPressure(995, at: at(2));
      for (var i = 3; i < 30; i++) {
        fusion.addPressure(995, at: at(i));
      }
      expect(fusion.value!, closeTo(72, 3.0));
    });

    test('invalid pressure values are ignored', () {
      final fusion = AltitudeFusion();
      fusion.addGps(21, at: at(0));
      fusion.addPressure(1000, at: at(1));
      fusion.addPressure(double.nan, at: at(2));
      fusion.addPressure(0, at: at(3));
      fusion.addPressure(-5, at: at(4));
      expect(fusion.value!, closeTo(21, 0.001));
      expect(fusion.barometerActive, isTrue);
    });

    test('reset clears GPS, barometer and pending pressure state', () {
      final fusion = AltitudeFusion();
      fusion.addGps(21, at: at(0));
      fusion.addPressure(1000, at: at(1));
      fusion.addPressure(995, at: at(2));
      fusion.reset();
      expect(fusion.value, isNull);
      expect(fusion.gpsFilteredM, isNull);
      expect(fusion.barometerActive, isFalse);
    });
  });

  test('barometric altitude delta matches the ISA approximation', () {
    expect(barometricAltitudeDeltaM(1000, 1000), closeTo(0, 1e-9));
    expect(barometricAltitudeDeltaM(995, 1000), closeTo(42.3, 0.5));
    expect(barometricAltitudeDeltaM(900, 1000), closeTo(879.8, 3));
    expect(barometricAltitudeDeltaM(1005, 1000), closeTo(-42.1, 0.3));
  });
}
