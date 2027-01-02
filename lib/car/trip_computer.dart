import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble/ev_ble_controller.dart';
import '../diagnostics/test_log.dart';
import 'car_metrics.dart';
import 'car_telemetry.dart';

/// One local ride, saved after the scooter has been stationary for 3 minutes
/// (or when the app is closed/reset while a qualifying ride is in progress).
class RideRecord {
  const RideRecord({
    required this.startedAt,
    required this.endedAt,
    required this.distanceKm,
    required this.movingMs,
    required this.maxSpeedKmh,
    required this.energyWh,
  });

  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceKm;
  final int movingMs;
  final double maxSpeedKmh;
  final double energyWh;

  double? get avgSpeedKmh {
    if (movingMs <= 0 || distanceKm <= 0) return null;
    return distanceKm / (movingMs / 3600000.0);
  }

  double? get whPerKm {
    if (distanceKm < 0.1 || energyWh <= 0) return null;
    return energyWh / distanceKm;
  }

  Map<String, Object> toJson() => <String, Object>{
    'startedAt': startedAt.toIso8601String(),
    'endedAt': endedAt.toIso8601String(),
    'distanceKm': distanceKm,
    'movingMs': movingMs,
    'maxSpeedKmh': maxSpeedKmh,
    'energyWh': energyWh,
  };

  static RideRecord? tryParse(Object? decoded) {
    if (decoded is! Map) return null;
    final json = Map<String, dynamic>.from(decoded);
    final started = DateTime.tryParse('${json['startedAt'] ?? ''}');
    final ended = DateTime.tryParse('${json['endedAt'] ?? ''}');
    final distance = json['distanceKm'];
    final moving = json['movingMs'];
    final maxSpeed = json['maxSpeedKmh'];
    final energy = json['energyWh'];
    if (started == null || ended == null) return null;
    if (distance is! num ||
        moving is! num ||
        maxSpeed is! num ||
        energy is! num) {
      return null;
    }
    if (!distance.isFinite ||
        distance < 0 ||
        moving < 0 ||
        maxSpeed < 0 ||
        energy < 0) {
      return null;
    }
    return RideRecord(
      startedAt: started,
      endedAt: ended,
      distanceKm: distance.toDouble(),
      movingMs: moving.toInt(),
      maxSpeedKmh: maxSpeed.toDouble(),
      energyWh: energy.toDouble(),
    );
  }
}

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
  static const String _prefsRideRecords = 'ev_ride_records';
  static const String _prefsRideInProgress = 'ev_ride_in_progress';
  static const int _maxGapSeconds = 5;
  static const int _idleFinishSeconds = 180;
  static const double _minKmForConsumption = 2.0;
  static const double _minRideKm = 0.2;
  static const int _minRideMovingMs = 30000;
  static const int _maxRideRecords = 20;

  final EvBleController _evBle;
  final ValueListenable<int> _wheel;
  final bool _enableAutoTick;
  final DateTime Function() _clock;

  Timer? _timer;
  bool _started = false;
  bool _disposed = false;
  DateTime? _lastTickAt;
  DateTime? _lastPersistAt;
  DateTime? _lastRideSnapshotAt;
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

  // Current ride: starts at the first movement sample and is saved after three
  // minutes without movement (or on dispose/reset if it qualifies).
  bool _rideActive = false;
  DateTime? _rideStartedAt;
  DateTime? _rideLastMovingAt;
  double _rideDistanceKm = 0;
  int _rideMovingMs = 0;
  double _rideMaxSpeedKmh = 0;
  double _rideEnergyWh = 0;
  final List<RideRecord> _records = <RideRecord>[];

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
  List<RideRecord> get rideRecords => List<RideRecord>.unmodifiable(_records);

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
      final rawRecords = prefs.getString(_prefsRideRecords);
      if (rawRecords != null && rawRecords.isNotEmpty) {
        try {
          final decoded = jsonDecode(rawRecords);
          if (decoded is List) {
            final parsed =
                decoded
                    .map(RideRecord.tryParse)
                    .whereType<RideRecord>()
                    .toList()
                  ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
            _records
              ..clear()
              ..addAll(parsed.take(_maxRideRecords));
          }
        } catch (_) {
          // Corrupt history is ignored; today's totals still work.
        }
      }
      // A ride that was still in progress when the process died (swiped away,
      // killed by the system, or exited without dispose) is snapshotted every
      // few seconds. Settle a qualifying snapshot once we are opened again so
      // a real ride is not lost just because the app did not exit cleanly.
      final rawActive = prefs.getString(_prefsRideInProgress);
      if (rawActive != null && rawActive.isNotEmpty) {
        try {
          final recovered = RideRecord.tryParse(jsonDecode(rawActive));
          if (recovered != null &&
              recovered.distanceKm >= _minRideKm &&
              recovered.movingMs >= _minRideMovingMs &&
              !_records.any(
                (record) => record.startedAt == recovered.startedAt,
              )) {
            _records
              ..add(recovered)
              ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
            while (_records.length > _maxRideRecords) {
              _records.removeLast();
            }
            _log(
              'trip',
              '恢复上次未结算的骑行：${recovered.distanceKm.toStringAsFixed(2)} km，'
                  '${carDurationText(Duration(milliseconds: recovered.movingMs))}',
            );
          }
        } catch (_) {
          // Ignore a corrupt snapshot; it was only a best-effort recovery.
        }
        await prefs.remove(_prefsRideInProgress);
        await prefs.setString(
          _prefsRideRecords,
          jsonEncode(_records.map((record) => record.toJson()).toList()),
        );
      }
    } catch (_) {
      // Storage unavailable: totals still work for this session in memory.
    }
    if (_disposed) return;
    _lastTickAt = _clock();
    _notify();
    _log(
      'trip',
      '行程开始：今日 ${_todayDistanceKm.toStringAsFixed(2)} km / '
          '${_todayEnergyWh.round()} Wh，历史 ${_records.length} 条',
    );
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
    _maybeFinishRide(now);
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
        if (!_rideActive) {
          _rideActive = true;
          _rideStartedAt = now;
          _rideDistanceKm = 0;
          _rideMovingMs = 0;
          _rideMaxSpeedKmh = 0;
          _rideEnergyWh = 0;
        }
        _rideLastMovingAt = now;
        _rideDistanceKm += km;
        _rideMovingMs += dtMs;
        if (speed > _rideMaxSpeedKmh) _rideMaxSpeedKmh = speed;
      }
      changed = true;
    }
    final movingNow =
        telemetry.controllerLink == CarLinkState.live &&
        (telemetry.speedKmh ?? 0) > 0.5;
    if (telemetry.bmsLink == CarLinkState.live && telemetry.bms != null) {
      final b = telemetry.bms!;
      final wh = b.packVoltageVolts * b.currentAmps * dt / 3600.0;
      if (wh.isFinite) {
        _sessionEnergyWh = math.max(0, _sessionEnergyWh + wh);
        _todayEnergyWh = math.max(0, _todayEnergyWh + wh);
        // Ride energy only accumulates while the ride is actually moving, so
        // the trailing idle minutes before a ride is finalised do not inflate
        // its Wh/km figure.
        if (_rideActive && movingNow) {
          _rideEnergyWh = math.max(0, _rideEnergyWh + wh);
        }
        changed = true;
      }
    }
    _maybeFinishRide(now);
    _persistMaybe(now);
    _persistRideSnapshotMaybe(now);
    if (changed) _notify();
  }

  void _maybeFinishRide(DateTime now) {
    if (!_rideActive) return;
    final last = _rideLastMovingAt;
    if (last == null) {
      _clearActiveRide();
      return;
    }
    if (now.difference(last) >= const Duration(seconds: _idleFinishSeconds)) {
      _finishRide(endAt: last);
    }
  }

  void _finishRide({required DateTime endAt}) {
    final startedAt = _rideStartedAt;
    final qualifies =
        _rideActive &&
        startedAt != null &&
        _rideDistanceKm >= _minRideKm &&
        _rideMovingMs >= _minRideMovingMs;
    if (qualifies) {
      final record = RideRecord(
        startedAt: startedAt,
        endedAt: endAt.isAfter(startedAt) ? endAt : startedAt,
        distanceKm: _rideDistanceKm,
        movingMs: _rideMovingMs,
        maxSpeedKmh: _rideMaxSpeedKmh,
        energyWh: _rideEnergyWh,
      );
      _records.insert(0, record);
      while (_records.length > _maxRideRecords) {
        _records.removeLast();
      }
      _log(
        'trip',
        '保存骑行：${record.distanceKm.toStringAsFixed(2)} km，'
            '${carDurationText(Duration(milliseconds: record.movingMs))}，'
            '平均 ${record.avgSpeedKmh?.round() ?? '--'} km/h，'
            '最高 ${record.maxSpeedKmh.round()} km/h，'
            '电耗 ${record.whPerKm?.toStringAsFixed(1) ?? '--'} Wh/km',
      );
      unawaited(_persist());
    }
    _clearActiveRide();
  }

  void _clearActiveRide() {
    _rideActive = false;
    _rideStartedAt = null;
    _rideLastMovingAt = null;
    _rideDistanceKm = 0;
    _rideMovingMs = 0;
    _rideMaxSpeedKmh = 0;
    _rideEnergyWh = 0;
    _lastRideSnapshotAt = null;
  }

  /// Keeps the in-progress snapshot close to real time (every second while a
  /// ride is active) so even an abrupt kill loses at most about a second of
  /// a ride that is right at the 30 s / 0.2 km qualification threshold.
  void _persistRideSnapshotMaybe(DateTime now) {
    if (!_rideActive) return;
    final last = _lastRideSnapshotAt;
    if (last != null && now.difference(last) < const Duration(seconds: 1)) {
      return;
    }
    _lastRideSnapshotAt = now;
    unawaited(_persistRideSnapshot());
  }

  Future<void> _persistRideSnapshot() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final active = _activeRideRecord();
      if (active == null) {
        await prefs.remove(_prefsRideInProgress);
      } else {
        await prefs.setString(
          _prefsRideInProgress,
          jsonEncode(active.toJson()),
        );
      }
    } catch (_) {
      // Best effort only.
    }
  }

  /// The current ride as it would look if it ended at the last movement
  /// sample. Persisted every few seconds so an abrupt process death does not
  /// lose the ride; `endedAt` is the last moving time, not the kill time.
  RideRecord? _activeRideRecord() {
    final startedAt = _rideStartedAt;
    final lastMovingAt = _rideLastMovingAt;
    if (!_rideActive || startedAt == null || lastMovingAt == null) {
      return null;
    }
    return RideRecord(
      startedAt: startedAt,
      endedAt: lastMovingAt.isAfter(startedAt) ? lastMovingAt : startedAt,
      distanceKm: _rideDistanceKm,
      movingMs: _rideMovingMs,
      maxSpeedKmh: _rideMaxSpeedKmh,
      energyWh: _rideEnergyWh,
    );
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
    _finishRide(endAt: _rideLastMovingAt ?? now);
    _log('trip', '重置本次行程（今日累计保留）');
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
    _finishRide(endAt: _rideLastMovingAt ?? now);
    _log('trip', '重置今日累计与本次行程');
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
      await prefs.setString(
        _prefsRideRecords,
        jsonEncode(_records.map((record) => record.toJson()).toList()),
      );
      final active = _activeRideRecord();
      if (active == null) {
        await prefs.remove(_prefsRideInProgress);
      } else {
        await prefs.setString(
          _prefsRideInProgress,
          jsonEncode(active.toJson()),
        );
      }
    } catch (_) {
      // Best effort only.
    }
  }

  void _log(String category, String message) {
    try {
      TestLog.instance.add(category, message);
    } catch (_) {}
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Clears the saved ride history (not today's running totals).
  Future<void> clearRideRecords() async {
    if (_disposed) return;
    _records.clear();
    await _persist();
    _log('trip', '清空骑行记录');
    _notify();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _finishRide(endAt: _rideLastMovingAt ?? _clock());
    // Persist the latest totals on the way out without waiting for the timer.
    unawaited(_persist());
    super.dispose();
  }
}
