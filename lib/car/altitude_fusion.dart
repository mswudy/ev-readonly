import 'dart:collection';
import 'dart:math' as math;

/// Altitude approximation used between two pressure levels (ISA, troposphere).
///
/// Returns metres gained when the pressure falls from [referencePressureHpa]
/// to [pressureHpa]; negative for a pressure rise. At 1000 hPa a drop to
/// 995 hPa is roughly +42 m and 900 hPa roughly +880 m.
double barometricAltitudeDeltaM(
  double pressureHpa,
  double referencePressureHpa,
) {
  if (!pressureHpa.isFinite ||
      !referencePressureHpa.isFinite ||
      pressureHpa <= 0 ||
      referencePressureHpa <= 0) {
    return 0;
  }
  return 44330.77 *
      (1.0 - math.pow(pressureHpa / referencePressureHpa, 0.190263));
}

/// Fuses the phone's noisy GPS altitude with an optional barometer.
///
/// * **GPS only** (no barometer, e.g. the nova5z): a sliding median of the last
///   [gpsWindowSize] fixes rejects single spikes, then an EMA smooths the
///   remaining jitter. Fixes whose reported vertical accuracy is worse than
///   [maxGpsVerticalAccuracyM] are ignored entirely.
/// * **With a barometer**: the first accepted pressure reading is anchored to
///   the filtered GPS altitude. From then on pressure changes drive the
///   altitude (much smoother and more sensitive than GPS), while each GPS fix
///   applies a small [gpsCorrectionGain] correction so weather drift does not
///   accumulate. Persistent large disagreement (more than
///   [largeGpsErrorM] for [largeGpsErrorsToRecalibrate] consecutive fixes)
///   re-anchors the barometer to GPS. If pressure stops arriving for longer
///   than [baroStaleAfter], the value falls back to filtered GPS and the next
///   pressure reading re-anchors.
///
/// The raw samples stored on disk are never changed by this class; it only
/// produces the smoothed value shown live and saved into telemetry/GPS points.
class AltitudeFusion {
  AltitudeFusion({
    this.gpsWindowSize = 5,
    this.gpsEmaAlpha = 0.4,
    this.maxGpsVerticalAccuracyM = 40,
    this.baroEmaAlpha = 0.25,
    this.gpsCorrectionGain = 0.02,
    this.maxBaroStepM = 30,
    this.baroStaleAfter = const Duration(seconds: 15),
    this.largeGpsErrorM = 80,
    this.largeGpsErrorsToRecalibrate = 5,
  }) : assert(gpsWindowSize >= 1),
       assert(gpsEmaAlpha > 0 && gpsEmaAlpha <= 1),
       assert(baroEmaAlpha > 0 && baroEmaAlpha <= 1),
       assert(gpsCorrectionGain > 0 && gpsCorrectionGain <= 1);

  final int gpsWindowSize;
  final double gpsEmaAlpha;
  final double? maxGpsVerticalAccuracyM;
  final double baroEmaAlpha;
  final double gpsCorrectionGain;

  /// A single pressure reading that would move the barometric altitude by more
  /// than this is treated as a sensor glitch and ignored.
  final double maxBaroStepM;
  final Duration baroStaleAfter;
  final double largeGpsErrorM;
  final int largeGpsErrorsToRecalibrate;

  final ListQueue<double> _gpsWindow = ListQueue<double>();
  double? _gpsEma;
  double? _baroBaselinePressureHpa;
  double? _baroBaselineAltitudeM;
  double? _baroAltitudeM;
  double? _lastPressureHpa;
  DateTime? _lastPressureAt;
  double? _pendingPressureHpa;
  bool _baroStale = false;
  int _largeGpsErrors = 0;

  /// Current fused altitude in metres, or null before the first usable fix.
  double? get value {
    if (_baroAltitudeM != null && !_baroStale) return _baroAltitudeM;
    return _gpsEma;
  }

  /// Smoothed GPS-only altitude (used for tests/diagnostics).
  double? get gpsFilteredM => _gpsEma;

  /// True when barometric pressure is currently driving the altitude.
  bool get barometerActive =>
      _baroAltitudeM != null && !_baroStale && _baroBaselinePressureHpa != null;

  void reset() {
    _gpsWindow.clear();
    _gpsEma = null;
    _baroBaselinePressureHpa = null;
    _baroBaselineAltitudeM = null;
    _baroAltitudeM = null;
    _lastPressureHpa = null;
    _lastPressureAt = null;
    _pendingPressureHpa = null;
    _baroStale = false;
    _largeGpsErrors = 0;
  }

  /// Feeds one raw GPS altitude (metres above the WGS-84 ellipsoid) and
  /// returns the fused altitude. [verticalAccuracyM] is the platform's
  /// reported altitude accuracy (null when the platform does not provide it).
  double? addGps(double altitudeM, {double? verticalAccuracyM, DateTime? at}) {
    if (!altitudeM.isFinite) return value;
    final limit = maxGpsVerticalAccuracyM;
    if (limit != null &&
        verticalAccuracyM != null &&
        verticalAccuracyM.isFinite &&
        verticalAccuracyM > limit) {
      // Too unreliable vertically: keep the current estimate untouched.
      return value;
    }

    _gpsWindow.addLast(altitudeM);
    while (_gpsWindow.length > gpsWindowSize) {
      _gpsWindow.removeFirst();
    }
    final sorted = _gpsWindow.toList()..sort();
    final median = sorted.length.isOdd
        ? sorted[sorted.length ~/ 2]
        : (sorted[sorted.length ~/ 2 - 1] + sorted[sorted.length ~/ 2]) / 2;
    final previous = _gpsEma;
    _gpsEma = previous == null
        ? median
        : previous + gpsEmaAlpha * (median - previous);
    final gps = _gpsEma!;

    if (_baroBaselinePressureHpa == null) {
      final pending = _pendingPressureHpa;
      if (pending != null) {
        _pendingPressureHpa = null;
        _anchor(pending, gps, at);
      }
      return value;
    }

    if (_baroStale || (at != null && _baroAltitudeM != null && isStaleAt(at))) {
      _baroStale = true;
      // Pressure has gone quiet: show filtered GPS until it returns.
      return gps;
    }

    final baro = _baroAltitudeM;
    if (baro == null) return gps;
    final diff = gps - baro;
    if (diff.abs() > largeGpsErrorM) {
      _largeGpsErrors++;
      if (_largeGpsErrors >= largeGpsErrorsToRecalibrate) {
        _anchor(_lastPressureHpa ?? _baroBaselinePressureHpa!, gps, at);
        _largeGpsErrors = 0;
      }
    } else {
      _largeGpsErrors = 0;
      final correction = diff * gpsCorrectionGain;
      _baroBaselineAltitudeM = (_baroBaselineAltitudeM ?? baro) + correction;
      _baroAltitudeM = baro + correction;
    }
    return value;
  }

  /// Feeds one barometric pressure reading in hPa and returns the fused
  /// altitude. Readings outside a plausible range or implausibly large jumps
  /// are ignored.
  double? addPressure(double pressureHpa, {DateTime? at}) {
    if (!pressureHpa.isFinite || pressureHpa <= 0) return value;
    _lastPressureHpa = pressureHpa;
    _lastPressureAt = at ?? _lastPressureAt;

    final gps = _gpsEma;
    if (gps == null) {
      // No GPS anchor yet: remember it so the first GPS fix can calibrate.
      _pendingPressureHpa = pressureHpa;
      return value;
    }

    final baselinePressure = _baroBaselinePressureHpa;
    if (baselinePressure == null || _baroStale || _baroAltitudeM == null) {
      _anchor(pressureHpa, gps, at);
      return value;
    }

    final raw =
        (_baroBaselineAltitudeM ?? gps) +
        barometricAltitudeDeltaM(pressureHpa, baselinePressure);
    final current = _baroAltitudeM!;
    if ((raw - current).abs() > maxBaroStepM) {
      // Sensor glitch (or a sudden pressure event far beyond normal weather).
      return value;
    }
    _baroAltitudeM = current + baroEmaAlpha * (raw - current);
    return value;
  }

  /// Whether the barometer has gone quiet for longer than [at] allows.
  bool isStaleAt(DateTime at) {
    final last = _lastPressureAt;
    return last != null && at.difference(last) > baroStaleAfter;
  }

  void _anchor(double pressureHpa, double altitudeM, DateTime? at) {
    _baroBaselinePressureHpa = pressureHpa;
    _baroBaselineAltitudeM = altitudeM;
    _baroAltitudeM = altitudeM;
    _baroStale = false;
    _largeGpsErrors = 0;
    _lastPressureHpa = pressureHpa;
    _lastPressureAt = at ?? _lastPressureAt;
  }
}
