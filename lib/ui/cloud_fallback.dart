/// Decides when losing live BLE data should move the user from the ride tab to
/// the cloud snapshot tab.
///
/// Requirements encoded here:
/// - edge-triggered and one-shot: a drop fires the fallback once; the retry
///   loop's repeated connecting/error transitions must never re-trigger it;
/// - only when the user was actually looking at the ride page when live data
///   disappeared;
/// - switching back to the ride page while data is live re-arms the fallback;
/// - selecting the cloud tab manually disarms it;
/// - a drop observed while on the cloud tab is consumed without switching.
///
/// The gate is pure so the historically buggy transitions can be unit-tested
/// without a BLE stack.
class CloudFallbackGate {
  bool _wasAnyActive = false;
  bool _armed = false;

  bool get wasAnyActive => _wasAnyActive;
  bool get armed => _armed;

  /// Call on every BLE state change. Returns true exactly once per armed loss
  /// (when at least one link was active and now none is) if the ride tab was
  /// visible at that moment.
  bool onBleState({required bool anyActive, required bool onRideTab}) {
    if (anyActive) {
      if (!_wasAnyActive) {
        _wasAnyActive = true;
        _armed = onRideTab;
      }
      return false;
    }
    if (!_wasAnyActive) return false;
    _wasAnyActive = false;
    final armed = _armed;
    _armed = false;
    return armed && onRideTab;
  }

  /// Call when the user selects a tab manually.
  void onTabSelected({required bool onRideTab, required bool anyActive}) {
    if (!onRideTab) {
      _armed = false;
    } else if (anyActive) {
      _armed = true;
    }
  }
}
