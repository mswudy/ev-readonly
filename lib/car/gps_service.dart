import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../diagnostics/test_log.dart';
import 'gps_telemetry.dart';

enum GpsState {
  off,
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  waiting,
  active,
  error,
}

/// Optional, local-only phone GPS assistance.
///
/// Used for compass heading, altitude, a GPS-vs-controller speed cross-check
/// and a wheel-circumference suggestion. Nothing is uploaded; the stream is
/// only active while the user has enabled the feature. Permission is requested
/// at the moment the user turns it on, never at app launch.
class GpsService extends ChangeNotifier {
  GpsService({bool? initiallyEnabled}) : _enabledOverride = initiallyEnabled;

  static const String _prefsKey = 'ev_gps_enabled';
  static const Duration _staleAfter = Duration(seconds: 5);

  final bool? _enabledOverride;
  bool _started = false;
  bool _disposed = false;
  bool _enabled = false;
  GpsState _state = GpsState.off;
  String _status = 'GPS 未开启';
  StreamSubscription<Position>? _subscription;
  DateTime? _fixAt;
  double? _speedKmh;
  double? _headingDeg;
  double? _altitudeM;
  double? _accuracyM;

  bool get enabled => _enabled;
  GpsState get state => _state;
  String get status => _status;

  /// True only when the last fix is recent enough to be displayed as live.
  bool get active =>
      _state == GpsState.active &&
      _fixAt != null &&
      DateTime.now().difference(_fixAt!) <= _staleAfter;

  double? get speedKmh => active ? _speedKmh : null;
  double? get headingDeg => active ? _headingDeg : null;
  double? get altitudeM => active ? _altitudeM : null;
  double? get accuracyM => active ? _accuracyM : null;

  String get headingText => gpsHeadingText(headingDeg);
  String get speedText =>
      speedKmh == null ? '--' : '${speedKmh!.toStringAsFixed(1)} km/h';
  String get altitudeText =>
      altitudeM == null ? '--' : '${altitudeM!.round()} m';
  String get accuracyText =>
      accuracyM == null ? '--' : '±${accuracyM!.toStringAsFixed(0)} m';

  /// Calibration hint: null unless the feature is active with a recent,
  /// accurate fix and a fresh controller speed.
  int? suggestedWheelCircumference({
    required int currentWheelMm,
    required double? controllerSpeedKmh,
  }) {
    return gpsSuggestedWheelCircumference(
      gpsSpeedKmh: speedKmh,
      controllerSpeedKmh: controllerSpeedKmh,
      accuracyM: accuracyM,
      currentWheelMm: currentWheelMm,
    );
  }

  /// Loads the persisted preference and, when enabled, starts listening.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    if (_enabledOverride != null) {
      _enabled = _enabledOverride;
    } else {
      try {
        final prefs = await SharedPreferences.getInstance();
        _enabled = prefs.getBool(_prefsKey) ?? false;
      } catch (_) {
        _enabled = false;
      }
    }
    if (_disposed) return;
    if (_enabled) {
      await _startListening();
    } else {
      _state = GpsState.off;
      _status = 'GPS 未开启';
      _notify();
    }
  }

  /// Turns GPS assistance on/off and persists the choice. Turning it on is the
  /// only moment the system location permission dialog may appear.
  Future<void> setEnabled(bool value) async {
    if (_disposed) return;
    if (_enabled == value && (_state != GpsState.off || !value)) return;
    _enabled = value;
    _notify();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, value);
    } catch (_) {
      // The current session still respects the in-memory choice.
    }
    if (value) {
      await _startListening();
    } else {
      await _stopListening();
    }
  }

  /// Re-tries after the user returns from system settings or turns location on.
  Future<void> retry() async {
    if (!_enabled) return;
    await _startListening();
  }

  Future<void> openAppSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {}
  }

  Future<void> openLocationSettings() async {
    try {
      await Geolocator.openLocationSettings();
    } catch (_) {}
  }

  Future<void> _startListening() async {
    if (_disposed || !_enabled) return;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (_disposed || !_enabled) return;
      if (!serviceEnabled) {
        _setState(GpsState.serviceDisabled, '系统定位已关闭');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (_disposed || !_enabled) return;
      if (permission == LocationPermission.deniedForever) {
        _setState(GpsState.permissionDeniedForever, '定位权限被永久拒绝，请到系统设置开启');
        return;
      }
      if (permission == LocationPermission.denied) {
        _setState(GpsState.permissionDenied, '需要定位权限');
        return;
      }
      await _subscription?.cancel();
      _setState(GpsState.waiting, '等待 GPS 定位…');
      _subscription =
          Geolocator.getPositionStream(
            locationSettings: AndroidSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 0,
              intervalDuration: Duration(seconds: 1),
              // LineageOS / devices without Google Play services: use the platform
              // LocationManager directly instead of FusedLocationProvider.
              forceLocationManager: true,
            ),
          ).listen(
            _onPosition,
            onError: (Object _) {
              if (_disposed || !_enabled) return;
              _setState(GpsState.error, 'GPS 定位异常');
            },
            cancelOnError: false,
          );
      _log('开启 GPS 辅助（仅本机使用，不上传位置）');
    } catch (_) {
      if (_disposed) return;
      _setState(GpsState.error, 'GPS 不可用');
    }
  }

  void _onPosition(Position position) {
    if (_disposed || !_enabled) return;
    _fixAt = DateTime.now();
    _accuracyM = position.accuracy.isFinite && position.accuracy > 0
        ? position.accuracy
        : null;
    _speedKmh =
        position.hasSpeed && position.speed.isFinite && position.speed >= 0
        ? position.speed * 3.6
        : null;
    _headingDeg =
        position.hasHeading &&
            position.heading.isFinite &&
            position.heading >= 0 &&
            position.heading <= 360
        ? position.heading
        : null;
    _altitudeM = position.hasAltitude && position.altitude.isFinite
        ? position.altitude
        : null;
    _state = GpsState.active;
    _status = 'GPS 已定位';
    _notify();
  }

  Future<void> _stopListening() async {
    await _subscription?.cancel();
    _subscription = null;
    _fixAt = null;
    _speedKmh = null;
    _headingDeg = null;
    _altitudeM = null;
    _accuracyM = null;
    if (_disposed) return;
    _state = GpsState.off;
    _status = 'GPS 未开启';
    _notify();
  }

  void _setState(GpsState state, String status) {
    _state = state;
    _status = status;
    _notify();
  }

  void _log(String message) {
    try {
      TestLog.instance.add('gps', message);
    } catch (_) {}
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    unawaited(_subscription?.cancel());
    _subscription = null;
    super.dispose();
  }
}
