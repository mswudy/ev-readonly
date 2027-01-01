import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble/ev_ble_controller.dart';
import 'car_metrics.dart';
import 'car_telemetry.dart';

/// Foreground trip totals for the car dashboard.
///
/// Everything stays on the phone: distance is integrated from the controller's
/// RPM-derived speed, energy from BMS voltage × current while the BMS link is
/// fresh. Gaps longer than [_maxGapSeconds] (background, reconnect, blocked
/// timers) are skipped and never counted. Daily totals are persisted; the
/// current session starts when the app/computer starts and can be reset.
///
/// This is deliberately a small, pure-Dart state machine so that the Android
/// background ride-recording work can later reuse the same rules instead of
/// introducing a second accounting model.
class TripComputer extends ChangeNotifier {
  TripComputer({
    required EvBleController ble,
    required ValueListenable<int> wheelCircumferenceMm,
    bool autoTick = true,
    DateTime Function()? clock,
  }) : _evBle = ble,
       _wheel = wheelCircumferenceMm,
       _enableAutoTick = autoTick,
       _clock = clock ?? DateTime.now;

  static const String _prefsDay = 'ev_trip_day';
  static const String _prefsDistance = 'ev_trip_distance_km';
  static const String _prefsMovingMs = 'ev_trip_moving_ms';
  static const String _prefsMaxSpeed = 'ev_trip_max_speed_kmh';
  static const String _prefsEnergyWh = 'ev_trip_energy_wh';
  static const int _maxGapSeconds = 5;
  static const double _minKmForConsumption = 2.0;

  final EvBleController _evBle;
  final ValueListenable<int> _wheel;
  final bool _enableAutoTick;
  final DateTime Function() _clock;

  Timer? _timer;
  bool _started = false;
  bool _disposed = false;
  DateTime? _lastTickAt;
  DateTime? _lastPersistAt;
  String _dayKey = '';

  // Current session (app start or since resetSession).
  DateTime? _sessionStart;
  double _sessionDistanceKm = 0;
  int _sessionMovingMs = 0;
  double _sessionMaxSpeedKmh = 0;
  double _sessionEnergyWh = 0;

  // Today (local calendar day).
  double _todayDistanceKm = 0;
  int _todayMovingMs = 0;
  double _todayMaxSpeedKmh = 0;
  double _todayEnergyWh = 0;

  double get sessionDistanceKm => _sessionDistanceKm;
  int get sessionMovingMs => _sessionMovingMs;
  Duration get sessionMovingTime => Duration(milliseconds: _sessionMovingMs);
  DateTime? get sessionStart => _sessionStart;
  double get sessionMaxSpeedKmh => _sessionMaxSpeedKmh;
  double get sessionEnergyWh => _sessionEnergyWh;

  double get todayDistanceKm => _todayDistanceKm;
  int get todayMovingMs => _todayMovingMs;
  Duration get todayMovingTime => Duration(milliseconds: _todayMovingMs);
  double get todayMaxSpeedKmh => _todayMaxSpeedKmh;
  double get todayEnergyWh => _todayEnergyWh;

  double? _avgSpeed(double km, int movingMs) {
    if (movingMs <= 0 || km <= 0) return null;
    return km / (movingMs / 3600000.0);
  }

  double? get sessionAvgSpeedKmh =>
      _avgSpeed(_sessionDistanceKm, _sessionMovingMs);
  double? get todayAvgSpeedKmh => _avgSpeed(_todayDistanceKm, _todayMovingMs);

  double? _consumption(double km, double wh) {
    if (km < 0.1 || wh <= 0) return null;
    return wh / km;
  }

  double? get sessionWhPerKm =>
      _consumption(_sessionDistanceKm, _sessionEnergyWh);
  double? get todayWhPerKm => _consumption(_todayDistanceKm, _todayEnergyWh);

  /// Rolling consumption used to replace the 50 Wh/km prior for the range
  /// estimate. Needs at least 2 km of measured distance so a short creep never
  /// dominates the estimate; falls back to the session when today's data is
  /// still too small (for example right after midnight).
  double? get measuredWhPerKm {
    if (_todayDistanceKm >= _minKmForConsumption && _todayEnergyWh > 0) {
      return _todayEnergyWh / _todayDistanceKm;
    }
    if (_sessionDistanceKm >= _minKmForConsumption && _sessionEnergyWh > 0) {
      return _sessionEnergyWh / _sessionDistanceKm;
    }
    return null;
  }

  String get sessionDistanceText => carTripDistanceText(_sessionDistanceKm);
  String get todayDistanceText => carTripDistanceText(_todayDistanceKm);
  String get sessionDurationText => carDurationText(sessionMovingTime);
  String get todayDurationText => carDurationText(todayMovingTime);
  String get sessionAvgSpeedText =>
      sessionAvgSpeedKmh == null ? '--' : '${sessionAvgSpeedKmh!.round()} km/h';
  String get todayAvgSpeedText =>
      todayAvgSpeedKmh == null ? '--' : '${todayAvgSpeedKmh!.round()} km/h';
  String get sessionMaxSpeedText =>
      _sessionMaxSpeedKmh <= 0 ? '--' : '${_sessionMaxSpeedKmh.round()} km/h';
  String get todayMaxSpeedText =>
      _todayMaxSpeedKmh <= 0 ? '--' : '${_todayMaxSpeedKmh.round()} km/h';
  String get sessionEnergyText => '${_sessionEnergyWh.round()} Wh';
  String get todayEnergyText => '${_todayEnergyWh.round()} Wh';
  String get sessionWhPerKmText => sessionWhPerKm == null
      ? '--'
      : '${sessionWhPerKm!.toStringAsFixed(1)} Wh/km';
  String get todayWhPerKmText =>
      todayWhPerKm == null ? '--' : '${todayWhPerKm!.toStringAsFixed(1)} Wh/km';
  String get measuredConsumptionText {
    final value = measuredWhPerKm;
    return value == null ? '--' : '${value.toStringAsFixed(1)} Wh/km';
  }

  static String _dayKeyFor(DateTime time) =>
      '${time.year}-${time.month}-${time.day}';

  /// Loads today's persisted totals and starts the 1-second integrator.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    final now = _clock();
    _dayKey = _dayKeyFor(now);
    _lastTickAt = now;
    _sessionStart = now;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_prefsDay) == _dayKey) {
        _todayDistanceKm = math.max(0, prefs.getDouble(_prefsDistance) ?? 0);
        _todayMovingMs = math.max(0, prefs.getInt(_prefsMovingMs) ?? 0);
        _todayMaxSpeedKmh = math.max(0, prefs.getDouble(_prefsMaxSpeed) ?? 0);
        _todayEnergyWh = math.max(0, prefs.getDouble(_prefsEnergyWh) ?? 0);
      }
    } catch (_) {
      // Storage unavailable: totals still work for this session in memory.
    }
    if (_disposed) return;
    _lastTickAt = _clock();
    _notify();
    if (_enableAutoTick) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    }
  }

  /// One integration step. Called by the 1-second timer in production; tests
  /// call it directly with a controlled clock.
  void tick() {
    if (_disposed || !_started) return;
    final now = _clock();
    final today = _dayKeyFor(now);
    var changed = false;
    if (today != _dayKey) {
      _rollDay(today);
      changed = true;
    }
    final last = _lastTickAt;
    _lastTickAt = now;
    if (last == null) return;
    final dtMs = now.difference(last).inMilliseconds;
    if (dtMs <= 0) return;
    if (dtMs > _maxGapSeconds * 1000) {
      // A gap (background / blocked timer) is never counted as riding.
      _persistMaybe(now, force: true);
      return;
    }
    final dt = dtMs / 1000.0;
    final telemetry = CarTelemetry.from(
      ble: _evBle,
      wheelCircumferenceMm: _wheel.value,
      now: now,
    );

    if (telemetry.controllerLink == CarLinkState.live &&
        telemetry.speedKmh != null) {
      final speed = telemetry.speedKmh!;
      final km = speed * dt / 3600.0;
      _sessionDistanceKm += km;
      _todayDistanceKm += km;
      if (speed > _sessionMaxSpeedKmh) _sessionMaxSpeedKmh = speed;
      if (speed > _todayMaxSpeedKmh) _todayMaxSpeedKmh = speed;
      if (speed > 0.5) {
        _sessionMovingMs += dtMs;
        _todayMovingMs += dtMs;
      }
      changed = true;
    }
    if (telemetry.bmsLink == CarLinkState.live && telemetry.bms != null) {
      final b = telemetry.bms!;
      final wh = b.packVoltageVolts * b.currentAmps * dt / 3600.0;
      if (wh.isFinite) {
        _sessionEnergyWh = math.max(0, _sessionEnergyWh + wh);
        _todayEnergyWh = math.max(0, _todayEnergyWh + wh);
        changed = true;
      }
    }
    _persistMaybe(now);
    if (changed) _notify();
  }

  void _rollDay(String newDay) {
    _dayKey = newDay;
    _todayDistanceKm = 0;
    _todayMovingMs = 0;
    _todayMaxSpeedKmh = 0;
    _todayEnergyWh = 0;
    _lastPersistAt = null;
    unawaited(_persist());
  }

  void resetSession() {
    if (_disposed) return;
    final now = _clock();
    _sessionStart = now;
    _sessionDistanceKm = 0;
    _sessionMovingMs = 0;
    _sessionMaxSpeedKmh = 0;
    _sessionEnergyWh = 0;
    _lastTickAt = now;
    _notify();
  }

  /// Clears today's local distance/time/energy totals (for example after a
  /// charge, or when starting the day from a fresh counter).
  void resetToday() {
    if (_disposed) return;
    final now = _clock();
    _dayKey = _dayKeyFor(now);
    _todayDistanceKm = 0;
    _todayMovingMs = 0;
    _todayMaxSpeedKmh = 0;
    _todayEnergyWh = 0;
    _sessionStart = now;
    _sessionDistanceKm = 0;
    _sessionMovingMs = 0;
    _sessionMaxSpeedKmh = 0;
    _sessionEnergyWh = 0;
    _lastTickAt = now;
    _lastPersistAt = null;
    unawaited(_persist());
    _notify();
  }

  void _persistMaybe(DateTime now, {bool force = false}) {
    final last = _lastPersistAt;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(seconds: 5)) {
      return;
    }
    _lastPersistAt = now;
    unawaited(_persist());
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsDay, _dayKey);
      await prefs.setDouble(_prefsDistance, _todayDistanceKm);
      await prefs.setInt(_prefsMovingMs, _todayMovingMs);
      await prefs.setDouble(_prefsMaxSpeed, _todayMaxSpeedKmh);
      await prefs.setDouble(_prefsEnergyWh, _todayEnergyWh);
    } catch (_) {
      // Best effort only.
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    // Persist the latest totals on the way out without waiting for the timer.
    unawaited(_persist());
    super.dispose();
  }
}
