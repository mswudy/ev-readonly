import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'package:evreadonly/car/ride_motion_detector.dart';

void main() {
  test(
    'detects acceleration changes and clears moving after the window',
    () async {
      final controller = StreamController<AccelerometerEvent>.broadcast();
      addTearDown(controller.close);
      var now = DateTime(2027, 1, 2, 17, 30);
      final detector = RideMotionDetector(
        stream: controller.stream,
        clock: () => now,
      );
      addTearDown(detector.dispose);
      detector.start();

      controller.add(AccelerometerEvent(0, 0, 9.8, now));
      await Future<void>.delayed(Duration.zero);
      expect(detector.moving, isFalse);

      controller.add(AccelerometerEvent(3, 0, 9.8, now));
      await Future<void>.delayed(Duration.zero);
      expect(detector.moving, isTrue);

      now = now.add(const Duration(seconds: 6));
      expect(detector.moving, isFalse);
    },
  );

  test('steady gravity and small noise do not count as motion', () async {
    final controller = StreamController<AccelerometerEvent>.broadcast();
    addTearDown(controller.close);
    final now = DateTime(2027, 1, 2, 17, 30);
    final detector = RideMotionDetector(
      stream: controller.stream,
      clock: () => now,
    );
    addTearDown(detector.dispose);
    detector.start();

    for (final magnitude in <double>[9.8, 9.9, 9.7, 9.8]) {
      controller.add(AccelerometerEvent(0, 0, magnitude, now));
      await Future<void>.delayed(Duration.zero);
    }
    expect(detector.moving, isFalse);
  });
}
