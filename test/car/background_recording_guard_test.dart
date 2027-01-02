import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/car/background_recording_guard.dart';

void main() {
  test('auto-stops after five minutes without motion in the background', () {
    final guard = BackgroundRecordingGuard();
    final start = DateTime(2027, 1, 2, 17, 30);

    guard.onBackground(start);
    expect(
      guard.observe(
        now: start.add(const Duration(minutes: 4, seconds: 59)),
        moving: false,
      ),
      isFalse,
    );
    expect(guard.autoStopped, isFalse);
    expect(
      guard.observe(now: start.add(const Duration(minutes: 5)), moving: false),
      isTrue,
    );
    expect(guard.autoStopped, isTrue);
    // The stop transition is reported once; subsequent ticks stay stopped.
    expect(
      guard.observe(now: start.add(const Duration(minutes: 6)), moving: false),
      isFalse,
    );
  });

  test('motion resets the inactivity timer', () {
    final guard = BackgroundRecordingGuard();
    final start = DateTime(2027, 1, 2, 17, 30);

    guard.onBackground(start);
    expect(
      guard.observe(now: start.add(const Duration(minutes: 4)), moving: true),
      isFalse,
    );
    expect(
      guard.observe(
        now: start.add(const Duration(minutes: 8, seconds: 59)),
        moving: false,
      ),
      isFalse,
    );
    expect(
      guard.observe(now: start.add(const Duration(minutes: 9)), moving: false),
      isTrue,
    );
  });

  test('foreground resets the guard so the next background starts fresh', () {
    final guard = BackgroundRecordingGuard();
    final start = DateTime(2027, 1, 2, 17, 30);

    guard.onBackground(start);
    expect(
      guard.observe(now: start.add(const Duration(minutes: 5)), moving: false),
      isTrue,
    );
    guard.onForeground();
    expect(guard.autoStopped, isFalse);

    final second = start.add(const Duration(minutes: 10));
    guard.onBackground(second);
    expect(
      guard.observe(now: second.add(const Duration(minutes: 4)), moving: false),
      isFalse,
    );
    expect(
      guard.observe(now: second.add(const Duration(minutes: 5)), moving: false),
      isTrue,
    );
  });

  test('observing without entering the background never auto-stops', () {
    final guard = BackgroundRecordingGuard();
    final start = DateTime(2027, 1, 2, 17, 30);
    expect(
      guard.observe(now: start.add(const Duration(minutes: 10)), moving: false),
      isFalse,
    );
    expect(guard.autoStopped, isFalse);
  });
}
