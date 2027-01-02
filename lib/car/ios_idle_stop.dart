import 'dart:async';

import 'package:flutter/foundation.dart';

/// iOS lock-screen recording guard ("停车 5 分钟无运动自动停").
///
/// While recording is armed (background recording on and at least one link
/// wanted) the guard waits [idleAfter] without motion, then stops the capture
/// once — but only while the app is in the background. After a stop it stays
/// stopped until [resume] (the app returned to the foreground); it never
/// restarts itself in the background. There is no maximum recording duration.
///
/// The guard uses timers only, so widget tests can drive it with the test
/// binding's fake clock. If the timer expires while the app is in the
/// foreground nothing stops (the user is looking at the live dashboard); a
/// later move resets the state, otherwise entering the background stops
/// immediately because the idle window has already elapsed.
class IosIdleStop {
  IosIdleStop({required this.idleAfter, required this.onStop});

  final Duration idleAfter;
  final VoidCallback onStop;

  Timer? _timer;
  bool _armed = false;
  bool _inBackground = false;
  bool _expired = false;
  bool _stopped = false;
  bool _disposed = false;

  bool get idleExpired => _expired;
  bool get stopped => _stopped;

  /// Updates the recording demand and whether the app is in the background.
  /// Safe to call on every BLE notification: the timer is armed only once.
  void update({required bool recordingActive, required bool inBackground}) {
    if (_disposed) return;
    _armed = recordingActive;
    _inBackground = inBackground;
    if (_stopped) return;
    if (!_armed) {
      _timer?.cancel();
      _timer = null;
      _expired = false;
      return;
    }
    if (_expired) {
      if (_inBackground) _stop();
      return;
    }
    _timer ??= Timer(idleAfter, _onIdle);
  }

  /// A new reading shows the vehicle is moving: restart the idle window.
  void motion() {
    if (_disposed || _stopped) return;
    _expired = false;
    _timer?.cancel();
    _timer = Timer(idleAfter, _onIdle);
  }

  void _onIdle() {
    _timer = null;
    if (_disposed || _stopped) return;
    _expired = true;
    if (_armed && _inBackground) _stop();
  }

  void _stop() {
    _expired = false;
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    onStop();
  }

  /// The app returned to the foreground after an idle stop: allow recording
  /// again and start a fresh idle window (when still armed).
  void resume() {
    if (_disposed) return;
    _stopped = false;
    _expired = false;
    if (_armed) {
      _timer?.cancel();
      _timer = Timer(idleAfter, _onIdle);
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
