import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ui/cloud_fallback.dart';

void main() {
  group('CloudFallbackGate', () {
    test('fires exactly once when live data drops on the ride tab', () {
      final gate = CloudFallbackGate();
      expect(gate.onBleState(anyActive: false, onRideTab: true), isFalse);
      expect(gate.onBleState(anyActive: true, onRideTab: true), isFalse);
      expect(gate.onBleState(anyActive: false, onRideTab: true), isTrue);
      // Reconnect retry churn (connecting -> error) must not re-trigger.
      expect(gate.onBleState(anyActive: false, onRideTab: true), isFalse);
      expect(gate.onBleState(anyActive: false, onRideTab: false), isFalse);
      expect(gate.onBleState(anyActive: false, onRideTab: true), isFalse);
    });

    test('re-arms only after a new live period on the ride tab', () {
      final gate = CloudFallbackGate();
      gate.onBleState(anyActive: true, onRideTab: true);
      expect(gate.onBleState(anyActive: false, onRideTab: true), isTrue);

      // Retry reaches active again; the user is on the cloud tab now.
      gate.onBleState(anyActive: true, onRideTab: false);
      expect(gate.onBleState(anyActive: false, onRideTab: false), isFalse);
      // Returning to the ride tab while data is down does not arm anything.
      gate.onTabSelected(onRideTab: true, anyActive: false);
      expect(gate.onBleState(anyActive: false, onRideTab: true), isFalse);

      // Next live period while on the ride tab arms a fresh fallback.
      gate.onBleState(anyActive: true, onRideTab: true);
      expect(gate.onBleState(anyActive: false, onRideTab: true), isTrue);
    });

    test('manual tab selection controls arming while live', () {
      final gate = CloudFallbackGate();
      gate.onBleState(anyActive: true, onRideTab: true); // armed
      gate.onTabSelected(onRideTab: false, anyActive: true); // manual cloud
      // Drop happens while the user is on the cloud tab: consumed, no switch.
      expect(gate.onBleState(anyActive: false, onRideTab: false), isFalse);
      // Back to ride while still down: stays disarmed.
      expect(gate.onBleState(anyActive: false, onRideTab: true), isFalse);
    });

    test('returning to the ride tab while live re-arms the fallback', () {
      final gate = CloudFallbackGate();
      gate.onBleState(anyActive: true, onRideTab: false); // live, on cloud
      expect(gate.armed, isFalse);
      gate.onTabSelected(onRideTab: true, anyActive: true);
      expect(gate.armed, isTrue);
      expect(gate.onBleState(anyActive: false, onRideTab: true), isTrue);
    });

    test('drop while on the cloud tab never switches', () {
      final gate = CloudFallbackGate();
      gate.onBleState(anyActive: true, onRideTab: false);
      expect(gate.onBleState(anyActive: false, onRideTab: false), isFalse);
      gate.onTabSelected(onRideTab: true, anyActive: false);
      expect(gate.onBleState(anyActive: false, onRideTab: true), isFalse);
    });

    test('second link keeps the gate active until the last one drops', () {
      final gate = CloudFallbackGate();
      // Both links active (represented as one anyActive signal).
      gate.onBleState(anyActive: true, onRideTab: true);
      // One link drops, the other is still active: no switch yet.
      expect(gate.onBleState(anyActive: true, onRideTab: true), isFalse);
      // Last link drops: fire once.
      expect(gate.onBleState(anyActive: false, onRideTab: true), isTrue);
    });
  });
}
