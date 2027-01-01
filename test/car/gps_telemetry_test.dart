import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/car/gps_telemetry.dart';

void main() {
  test('compassLabel maps degrees to an 8-point Chinese compass', () {
    expect(compassLabel(0), '北');
    expect(compassLabel(45), '东北');
    expect(compassLabel(90), '东');
    expect(compassLabel(135), '东南');
    expect(compassLabel(180), '南');
    expect(compassLabel(225), '西南');
    expect(compassLabel(270), '西');
    expect(compassLabel(315), '西北');
    expect(compassLabel(359), '北');
    expect(compassLabel(360), '北');
    expect(compassLabel(720 + 90), '东');
  });

  test('unknown or negative headings are not shown as north', () {
    expect(compassLabel(null), '--');
    expect(compassLabel(-1), '--');
    expect(compassLabel(double.nan), '--');
    expect(compassLabel(double.infinity), '--');
    expect(gpsHeadingText(null), '--');
    expect(gpsHeadingText(-1), '--');
    expect(gpsHeadingText(142), '东南 142°');
  });

  test('wheel suggestion uses the GPS/controller speed ratio', () {
    final suggested = gpsSuggestedWheelCircumference(
      gpsSpeedKmh: 50,
      controllerSpeedKmh: 48.4,
      accuracyM: 8,
      currentWheelMm: 1402,
    );
    expect(suggested, 1448);
  });

  test('wheel suggestion stays null until the sample is trustworthy', () {
    int? suggest({
      double? gps = 50,
      double? controller = 50,
      double? accuracy = 8,
      int wheel = 1402,
    }) => gpsSuggestedWheelCircumference(
      gpsSpeedKmh: gps,
      controllerSpeedKmh: controller,
      accuracyM: accuracy,
      currentWheelMm: wheel,
    );

    expect(suggest(), 1402);
    expect(suggest(gps: null), isNull);
    expect(suggest(controller: null), isNull);
    expect(suggest(accuracy: null), isNull);
    // Both speeds must be at least 15 km/h.
    expect(suggest(gps: 12, controller: 12), isNull);
    expect(suggest(gps: 20, controller: 10), isNull);
    // Poor GPS accuracy is rejected.
    expect(suggest(accuracy: 26), isNull);
    expect(suggest(accuracy: 25), isNotNull);
    // Implausible ratios are rejected.
    expect(suggest(gps: 60, controller: 50), isNull);
    expect(suggest(gps: 40, controller: 50), isNull);
    // Out of the allowed wheel range is rejected.
    expect(suggest(wheel: 799), isNull);
    expect(suggest(wheel: 2201), isNull);
    // Non-finite values never produce a suggestion.
    expect(suggest(gps: double.nan), isNull);
    expect(suggest(controller: double.infinity), isNull);
  });
}
