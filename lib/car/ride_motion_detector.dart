import 'dart:async';
import 'dart:math' as math;

import 'package:sensors_plus/sensors_plus.dart';

/// Lightweight accelerometer-based motion hint for the background auto-stop.
///
/// The controller speed and GPS speed are the primary movement signals. This
/// sensor is only an auxiliary: a significant change of the acceleration
/// vector (for example vibration or a bump) keeps the recording alive even
/// when both BLE and GPS are temporarily unavailable. A missing sensor or a
/// plugin error degrades to "not moving" without affecting recording.
class RideMotionDetector {
  RideMotionDetector({
    this.stream,
    DateTime Function()? clock,
    this.deviationThreshold = 1.2,
    this.movingWindow = const Duration(seconds: 5),
  }) : _clock = clock ?? DateTime.now;

  final Stream<AccelerometerEvent>? stream;
  final DateTime Function() _clock;
  final double deviationThreshold;
  final Duration movingWindow;

  StreamSubscription<AccelerometerEvent>? _subscription;
  double? _gravityX;
  double? _gravityY;
  double? _gravityZ;
  DateTime? _lastMotionAt;

  bool get moving {
    final last = _lastMotionAt;
    if (last == null) return false;
    return _clock().difference(last) <= movingWindow;
  }

  void start() {
    if (_subscription != null) return;
    try {
      final events = stream ?? accelerometerEventStream();
      _subscription = events.listen(_onEvent, onError: (Object _) {});
    } catch (_) {
      // No accelerometer / plugin missing: speed signals still drive auto-stop.
    }
  }

  void _onEvent(AccelerometerEvent event) {
    final x = event.x;
    final y = event.y;
    final z = event.z;
    if (!x.isFinite || !y.isFinite || !z.isFinite) return;
    final gx = _gravityX;
    final gy = _gravityY;
    final gz = _gravityZ;
    if (gx == null || gy == null || gz == null) {
      _gravityX = x;
      _gravityY = y;
      _gravityZ = z;
      return;
    }
    // Compare against the low-pass gravity vector so a steady orientation is
    // not mistaken for motion, while a sudden bump or vibration is detected.
    final dx = x - gx;
    final dy = y - gy;
    final dz = z - gz;
    final deviation = math.sqrt(dx * dx + dy * dy + dz * dz);
    _gravityX = gx * 0.9 + x * 0.1;
    _gravityY = gy * 0.9 + y * 0.1;
    _gravityZ = gz * 0.9 + z * 0.1;
    if (deviation >= deviationThreshold) {
      _lastMotionAt = _clock();
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
