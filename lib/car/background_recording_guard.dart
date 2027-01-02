/// Decides when a background ride recording has been immobile for too long.
///
/// The Android foreground service keeps the BLE/GPS collectors alive while the
/// screen is off. That is useful while riding, but a parked scooter should not
/// keep a GPS/BLE foreground service running indefinitely. Five minutes without
/// any movement signal stops background capture; the foreground screen starts
/// it again when the user returns.
class BackgroundRecordingGuard {
  BackgroundRecordingGuard({this.idleLimit = const Duration(minutes: 5)});

  final Duration idleLimit;

  bool _inBackground = false;
  bool _autoStopped = false;
  DateTime? _lastMotionAt;

  bool get autoStopped => _autoStopped;
  bool get inBackground => _inBackground;

  /// Called when the app really becomes backgrounded (paused or hidden).
  void onBackground(DateTime now) {
    _inBackground = true;
    _autoStopped = false;
    _lastMotionAt = now;
  }

  /// Feeds one motion observation. Returns true only on the tick that crosses
  /// the idle limit and therefore asks the caller to stop background capture.
  bool observe({required DateTime now, required bool moving}) {
    if (!_inBackground || _autoStopped) return false;
    if (moving) {
      _lastMotionAt = now;
      return false;
    }
    final last = _lastMotionAt;
    if (last == null) {
      _lastMotionAt = now;
      return false;
    }
    if (now.difference(last) >= idleLimit) {
      _autoStopped = true;
      return true;
    }
    return false;
  }

  /// The app is visible again: a fresh background period may start later.
  void onForeground() {
    _inBackground = false;
    _autoStopped = false;
    _lastMotionAt = null;
  }
}
