import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/car/ios_idle_stop.dart';

void main() {
  test('stops once after five idle minutes in the background, never restarts itself', () {
    fakeAsync((async) {
      var stops = 0;
      final guard = IosIdleStop(
        idleAfter: const Duration(minutes: 5),
        onStop: () => stops++,
      );

      guard.update(recordingActive: true, inBackground: true);
      async.elapse(const Duration(minutes: 4, seconds: 59));
      expect(stops, 0);
      async.elapse(const Duration(seconds: 2));
      expect(stops, 1);
      expect(guard.stopped, isTrue);

      // Even if recording demand flickers after the stop (disconnect clears
      // the wanted flags), it must not restart or fire again in the background.
      guard.update(recordingActive: false, inBackground: true);
      guard.update(recordingActive: true, inBackground: true);
      async.elapse(const Duration(minutes: 30));
      expect(stops, 1);

      // Foreground resumption: a fresh window, still no maximum duration.
      guard.resume();
      guard.update(recordingActive: true, inBackground: false);
      async.elapse(const Duration(minutes: 12));
      expect(stops, 1);
      expect(guard.idleExpired, isTrue);
      guard.dispose();
    });
  });

  test(
    'expired in the foreground stops as soon as the app goes to background',
    () {
      fakeAsync((async) {
        var stops = 0;
        final guard = IosIdleStop(
          idleAfter: const Duration(minutes: 5),
          onStop: () => stops++,
        );
        guard.update(recordingActive: true, inBackground: false);
        async.elapse(const Duration(minutes: 6));
        expect(guard.idleExpired, isTrue);
        expect(stops, 0, reason: 'the user is looking at the live dashboard');

        guard.update(recordingActive: true, inBackground: true);
        expect(stops, 1);
        guard.dispose();
      });
    },
  );

  test(
    'a moving reading restarts the idle window; idle notifications do not',
    () {
      fakeAsync((async) {
        var stops = 0;
        final guard = IosIdleStop(
          idleAfter: const Duration(minutes: 5),
          onStop: () => stops++,
        );
        guard.update(recordingActive: true, inBackground: true);
        async.elapse(const Duration(minutes: 4));
        guard.motion();
        async.elapse(const Duration(minutes: 4));
        expect(stops, 0);

        // Repeatedly calling update() (every BLE notification) must not extend
        // the window: the timer is armed once and only motion() resets it.
        for (var i = 0; i < 20; i++) {
          guard.update(recordingActive: true, inBackground: true);
          async.elapse(const Duration(seconds: 4));
        }
        expect(stops, 1);
        guard.dispose();
      });
    },
  );

  test('turning recording off disarms the guard and clears the expiry', () {
    fakeAsync((async) {
      var stops = 0;
      final guard = IosIdleStop(
        idleAfter: const Duration(minutes: 5),
        onStop: () => stops++,
      );
      guard.update(recordingActive: true, inBackground: false);
      async.elapse(const Duration(minutes: 6));
      expect(guard.idleExpired, isTrue);
      guard.update(recordingActive: false, inBackground: true);
      expect(guard.idleExpired, isFalse);
      expect(stops, 0);
      // Re-arming starts a fresh window rather than stopping immediately.
      guard.update(recordingActive: true, inBackground: true);
      expect(stops, 0);
      async.elapse(const Duration(minutes: 4));
      expect(stops, 0);
      async.elapse(const Duration(minutes: 2));
      expect(stops, 1);
      guard.dispose();
    });
  });
}
