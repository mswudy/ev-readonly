import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../diagnostics/test_log.dart';
import 'car_platform.dart';
import 'gps_sample_store.dart';
import 'gps_telemetry.dart';

/// Location settings for the car edition.
///
/// iOS must use [AppleSettings]; the geolocator default there would be
/// `allowBackgroundLocationUpdates = true`, which silently asks iOS to keep
/// the location stream running in the background. Background delivery is only
/// enabled when [background] is true — that is, when the user has both GPS and
/// background recording on and has granted the Always permission. In that mode
/// iOS also shows its background-location indicator. Android keeps its existing
/// foreground settings.
LocationSettings gpsLocationSettings({
  required bool isIOS,
  bool background = false,
}) {
  if (isIOS) {
    return AppleSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
      pauseLocationUpdatesAutomatically: false,
      allowBackgroundLocationUpdates: background,
      showBackgroundLocationIndicator: background,
    );
  }
  return AndroidSettings(
    accuracy: LocationAccuracy.high,
    distanceFilter: 0,
    intervalDuration: const Duration(seconds: 1),
    forceLocationManager: true,
  );
}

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
///
/// Diagnostics in the test diary deliberately contain only state/accuracy/
/// speed/altitude — never the raw latitude/longitude.
class GpsService extends ChangeNotifier {
  GpsService({
    bool? initiallyEnabled,
    bool? isIOS,
    bool? backgroundRecording,
    GpsSampleStore? sampleStore,
  }) : _enabledOverride = initiallyEnabled,
       _isIOSOverride = isIOS,
       _backgroundRecording = backgroundRecording ?? false,
       _sampleStore = sampleStore ?? GpsSampleStore();

  static const String _prefsKey = 'ev_gps_enabled';
  static const MethodChannel _locationPermissionChannel = MethodChannel(
    'evreadonly/location_permission',
  );
  static const Duration _staleAfter = Duration(seconds: 5);
  static const Duration _lostAfter = Duration(seconds: 10);

  final bool? _enabledOverride;
  final bool? _isIOSOverride;
  final GpsSampleStore _sampleStore;
  bool get _isIOS => carIsIOS(_isIOSOverride);
  bool _backgroundRecording;
  bool _backgroundPaused = false;
  bool _alwaysPrompted = false;
  LocationPermission _permission = LocationPermission.unableToDetermine;
  bool _started = false;
  bool _disposed = false;
  bool _enabled = false;
  GpsState _state = GpsState.off;
  String _status = 'GPS 未开启';
  StreamSubscription<Position>? _subscription;
  Timer? _healthTimer;
  DateTime? _fixAt;
  DateTime? _lastFixLogAt;
  int _fixCount = 0;
  int _waitingSeconds = 0;
  double? _speedKmh;
  double? _headingDeg;
  double? _altitudeM;
  double? _accuracyM;

  bool get enabled => _enabled;
  GpsState get state => _state;
  String get status => _status;
  bool get backgroundRecording => _backgroundRecording;

  /// True while iOS may deliver location updates in the background: only when
  /// the user has GPS and background recording on and the recording has not
  /// been auto-stopped for idling.
  bool get backgroundGpsEnabled =>
      _isIOS && _backgroundRecording && !_backgroundPaused;

  /// Background GPS is wanted but iOS only granted "While Using". The stream
  /// keeps serving the foreground UI; the settings page shows the restriction.
  bool get backgroundRestricted =>
      backgroundGpsEnabled &&
      _enabled &&
      _permission == LocationPermission.whileInUse;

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
      _backgroundPaused = false;
      await _stopListening();
    }
  }

  /// iOS only: the user toggled "background recording". Restart the location
  /// stream when the GPS is already on so the new background setting applies.
  Future<void> setBackgroundRecording(bool value) async {
    if (_disposed || !_isIOS || _backgroundRecording == value) return;
    _backgroundRecording = value;
    if (!value) {
      _backgroundPaused = false;
    } else if (_enabled) {
      // Allow the Always upgrade prompt again if it was declined before.
      _alwaysPrompted = false;
    }
    if (_enabled && _started) await _restartListening();
    _notify();
  }

  /// iOS only: idle-stop ended background recording. Stop the location stream
  /// (and its background wake-ups) until the app returns to the foreground.
  Future<void> pauseForIdle() async {
    if (_disposed || !_isIOS || !_enabled || _backgroundPaused) return;
    _backgroundPaused = true;
    _stopHealthTimer();
    await _subscription?.cancel();
    _subscription = null;
    if (_disposed) return;
    _setState(GpsState.off, '后台记录已停，GPS 暂停');
  }

  /// iOS only: the app came back to the foreground after an idle stop.
  Future<void> resumeAfterIdle() async {
    if (_disposed || !_isIOS || !_enabled || !_backgroundPaused) return;
    _backgroundPaused = false;
    await _startListening();
  }

  /// Re-reads the system permission so an answered "Always" prompt (or a change
  /// made in Settings) is reflected without restarting the stream.
  Future<void> refreshPermission() async {
    if (_disposed || !_isIOS || !_enabled) return;
    try {
      final permission = await Geolocator.checkPermission();
      if (_disposed || !_enabled) return;
      if (permission != _permission) {
        _permission = permission;
        _notify();
      }
    } catch (_) {}
  }

  /// Re-tries after the user returns from system settings or turns location on.
  Future<void> retry() async {
    if (!_enabled) return;
    _log('手动重试 GPS 定位');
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
    if (_backgroundPaused) return;
    _stopHealthTimer();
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
      _permission = permission;
      if (permission == LocationPermission.deniedForever) {
        _setState(GpsState.permissionDeniedForever, '定位权限被永久拒绝，请到系统设置开启');
        return;
      }
      if (permission == LocationPermission.denied) {
        _setState(GpsState.permissionDenied, '需要定位权限');
        return;
      }
      if (!_isIOS) _permission = LocationPermission.unableToDetermine;
      if (_isIOS &&
          _backgroundRecording &&
          permission == LocationPermission.whileInUse &&
          !_alwaysPrompted) {
        // geolocator only ever asks for When In Use; ask iOS natively for the
        // Always upgrade. The stream already starts with background delivery
        // enabled, so once the user answers, updates begin flowing in the
        // background and the health timer picks up the new permission.
        _alwaysPrompted = true;
        unawaited(_requestAlwaysAuthorization());
      }
      await _subscription?.cancel();
      _waitingSeconds = 0;
      _lastFixLogAt = null;
      _setState(GpsState.waiting, '等待 GPS 定位…');
      _subscription =
          Geolocator.getPositionStream(
            locationSettings: gpsLocationSettings(
              isIOS: _isIOS,
              background: backgroundGpsEnabled,
            ),
          ).listen(
            handlePosition,
            onError: (Object error) {
              if (_disposed || !_enabled) return;
              _log('定位流错误：${error.runtimeType}');
              _setState(GpsState.error, 'GPS 定位异常');
            },
            cancelOnError: false,
          );
      _startHealthTimer();
      _log('开始监听定位（权限=${permission.name}，仅本机使用，不上传坐标）');
    } catch (error) {
      if (_disposed) return;
      _log('启动定位失败：${error.runtimeType}');
      _setState(GpsState.error, 'GPS 不可用');
    }
  }

  Future<void> _requestAlwaysAuthorization() async {
    try {
      await _locationPermissionChannel.invokeMethod<void>('requestAlways');
    } catch (_) {
      // Older builds / tests without the native channel: the settings page
      // still shows that background GPS needs "Always".
    }
  }

  Future<void> _restartListening() async {
    _stopHealthTimer();
    await _subscription?.cancel();
    _subscription = null;
    if (_disposed || !_enabled || _backgroundPaused) return;
    await _startListening();
  }

  /// Processes one location fix. The stream calls it; exposed (visible for
  /// testing) so tests can feed synthetic fixes without the geolocator plugin.
  @visibleForTesting
  void handlePosition(Position position) {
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
    _fixCount++;
    if (_isIOS && _backgroundRecording && !_backgroundPaused) {
      // Local-only sample (time, lat/lon, speed, heading, altitude, accuracy).
      // It is never uploaded and never written into TestLog; a storage failure
      // is ignored so the live GPS display is unaffected.
      unawaited(_sampleStore.append(GpsSample.fromPosition(position)));
    }
    if (_state != GpsState.active) {
      _setState(GpsState.active, 'GPS 已定位');
    } else {
      _notify();
    }
    final now = _fixAt!;
    final lastLog = _lastFixLogAt;
    if (_fixCount == 1 ||
        lastLog == null ||
        now.difference(lastLog) >= const Duration(seconds: 15)) {
      _lastFixLogAt = now;
      _log(
        '定位成功（第 $_fixCount 次更新）：精度 $accuracyText，'
        '速度 $speedText，方向 $headingText，海拔 $altitudeText',
      );
    }
  }

  void _startHealthTimer() {
    _stopHealthTimer();
    _healthTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_disposed || !_enabled) return;
      if (_isIOS &&
          _backgroundRecording &&
          !_backgroundPaused &&
          _permission == LocationPermission.whileInUse) {
        unawaited(refreshPermission());
      }
      if (_state == GpsState.active) {
        final fix = _fixAt;
        if (fix != null && DateTime.now().difference(fix) > _lostAfter) {
          _waitingSeconds = 0;
          _setState(GpsState.waiting, '定位信号丢失，等待重新定位…');
        }
        return;
      }
      if (_state != GpsState.waiting) return;
      _waitingSeconds += 5;
      final status = switch (_waitingSeconds) {
        >= 120 => '已等待 120 秒仍无定位：请到室外；若持续无定位请检查手机 GPS 是否可用',
        >= 60 => '已等待 60 秒无定位：请到室外；仍无定位可能是手机 GPS 不可用',
        >= 30 => '等待 GPS 定位…（已等待 30 秒，室内通常无卫星信号）',
        >= 15 => '等待 GPS 定位…（已等待 15 秒）',
        _ => '等待 GPS 定位…',
      };
      final thresholds = <int>[15, 30, 60, 120];
      if (thresholds.contains(_waitingSeconds)) {
        _log('等待定位 $_waitingSeconds 秒仍无信号：本轮仍会保持监听，请到室外重试');
      }
      _setState(GpsState.waiting, status);
    });
  }

  void _stopHealthTimer() {
    _healthTimer?.cancel();
    _healthTimer = null;
  }

  Future<void> _stopListening() async {
    _stopHealthTimer();
    await _subscription?.cancel();
    _subscription = null;
    _fixAt = null;
    _speedKmh = null;
    _headingDeg = null;
    _altitudeM = null;
    _accuracyM = null;
    if (_disposed) return;
    _setState(GpsState.off, 'GPS 未开启');
  }

  void _setState(GpsState state, String status) {
    if (_state != state || _status != status) {
      _log('状态：${_state.name} → ${state.name}（$status）');
    }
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
    _stopHealthTimer();
    unawaited(_subscription?.cancel());
    _subscription = null;
    super.dispose();
  }
}
