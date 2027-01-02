import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../diagnostics/test_log.dart';
import 'altitude_fusion.dart';
import 'gps_telemetry.dart';
import 'gps_track.dart';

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
    GpsTrackStore? trackStore,
    DateTime Function()? clock,
    this.useBarometer = false,
    this.pressureStream,
  }) : _enabledOverride = initiallyEnabled,
       _trackStore = trackStore ?? GpsTrackStore(),
       _clock = clock ?? DateTime.now,
       _altitude = AltitudeFusion();

  static const String _prefsKey = 'ev_gps_enabled';
  static const Duration _staleAfter = Duration(seconds: 5);
  static const Duration _lostAfter = Duration(seconds: 10);

  final bool? _enabledOverride;
  final GpsTrackStore _trackStore;
  final DateTime Function() _clock;

  /// Whether to listen for the phone's barometer. Phones without a pressure
  /// sensor (e.g. nova5z) simply stay on the filtered-GPS altitude path.
  final bool useBarometer;

  /// Optional pressure source in hPa (tests inject a stream; production uses
  /// sensors_plus' barometer event stream).
  final Stream<double>? pressureStream;

  final AltitudeFusion _altitude;
  bool _started = false;
  bool _disposed = false;
  bool _enabled = false;
  bool _permissionGranted = false;
  bool _backgroundGranted = false;
  bool _pausedForIdle = false;
  GpsState _state = GpsState.off;
  String _status = 'GPS 未开启';
  StreamSubscription<Position>? _subscription;
  StreamSubscription<double>? _pressureSubscription;
  bool _barometerActive = false;
  bool _barometerUnavailableLogged = false;
  Timer? _healthTimer;
  DateTime? _fixAt;
  DateTime? _lastFixLogAt;
  int _fixCount = 0;
  int _waitingSeconds = 0;
  double? _speedKmh;
  double? _headingDeg;
  double? _altitudeM;
  double? _accuracyM;
  List<GpsSample> _todaySamples = <GpsSample>[];
  Set<String> _sampleKeys = <String>{};
  List<GpsSample> _fileSamples = <GpsSample>[];
  List<GpsSample> _liveSamples = <GpsSample>[];
  String _samplesDayKey = '';
  int _todayLoadGeneration = 0;

  bool get enabled => _enabled;
  bool get permissionGranted => _permissionGranted;

  /// True only when Android/iOS granted "always" location access. Without it
  /// the optional local GPS track can still work in the foreground, but not
  /// with the screen locked.
  bool get backgroundGranted => _backgroundGranted;
  bool get pausedForIdle => _pausedForIdle;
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

  /// True when a barometer is feeding readings and is currently anchoring the
  /// altitude (GPS remains the absolute reference). False on phones without a
  /// pressure sensor (e.g. nova5z): altitude is then smoothed GPS only.
  bool get barometerActive => _barometerActive;

  String get headingText => gpsHeadingText(headingDeg);
  String get speedText =>
      speedKmh == null ? '--' : '${speedKmh!.toStringAsFixed(1)} km/h';
  String get altitudeText =>
      altitudeM == null ? '--' : '约 ${altitudeM!.round()} m';
  String get accuracyText =>
      accuracyM == null ? '--' : '±${accuracyM!.toStringAsFixed(0)} m';

  /// Today's local track: samples loaded from the on-device JSONL file plus
  /// live fixes received since, sorted by time. The coordinates stay on the
  /// device — they are never uploaded and never written to TestLog.
  ///
  /// When the local date rolls over, the stale samples are dropped and the new
  /// day's file is loaded in the background.
  List<GpsSample> get todaySamples {
    _syncSampleDay();
    return UnmodifiableListView<GpsSample>(_todaySamples);
  }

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
    await _loadTodaySamples();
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
      _pausedForIdle = false;
      await _startListening();
    } else {
      _pausedForIdle = false;
      await _stopListening();
    }
  }

  /// Stops the location stream when background recording auto-stops after five
  /// minutes without motion. The user's GPS preference stays on; returning to
  /// the foreground resumes the stream.
  Future<void> suspendForBackgroundIdle() async {
    if (_disposed || !_enabled || _pausedForIdle) return;
    _pausedForIdle = true;
    _stopHealthTimer();
    await _subscription?.cancel();
    _subscription = null;
    await _pressureSubscription?.cancel();
    _pressureSubscription = null;
    _altitude.reset();
    _barometerActive = false;
    _fixAt = null;
    _speedKmh = null;
    _headingDeg = null;
    _altitudeM = null;
    _accuracyM = null;
    if (_disposed) return;
    _setState(GpsState.off, '后台无运动已暂停定位（回前台继续）');
  }

  Future<void> resumeAfterBackgroundIdle() async {
    if (_disposed || !_pausedForIdle) return;
    _pausedForIdle = false;
    if (_enabled) await _startListening();
  }

  /// Re-tries after the user returns from system settings or turns location on.
  Future<void> retry() async {
    if (!_enabled) return;
    _log('手动重试 GPS 定位');
    await _startListening();
  }

  /// Reloads today's samples from the on-device track file. Useful when the
  /// app returns to the foreground or the local date has changed; live fixes
  /// received so far are kept and merged without duplicates.
  Future<void> reloadTodaySamples() => _loadTodaySamples();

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

  /// Asks for the "allow all the time" location permission needed to keep
  /// saving local GPS samples while the screen is locked. Android 11+ may
  /// require the user to flip the switch on the system app-settings page.
  Future<bool> requestBackgroundPermission() async {
    if (_disposed) return _backgroundGranted;
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.whileInUse) {
        // geolocator adds ACCESS_BACKGROUND_LOCATION when the manifest
        // declares it. Some OEMs still leave the choice to app settings.
        permission = await Geolocator.requestPermission();
      }
      _permissionGranted =
          permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
      _backgroundGranted = permission == LocationPermission.always;
      _notify();
      if (!_backgroundGranted && permission == LocationPermission.whileInUse) {
        await openAppSettings();
      }
    } catch (_) {
      // Keep the current known state; the status row explains what is missing.
    }
    return _backgroundGranted;
  }

  /// Re-reads the permission after the user returns from system settings.
  Future<void> refreshPermission() async {
    if (_disposed) return;
    try {
      final permission = await Geolocator.checkPermission();
      final wasGranted = _permissionGranted;
      _permissionGranted =
          permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
      _backgroundGranted = permission == LocationPermission.always;
      if (_enabled && _permissionGranted && !wasGranted) {
        await _startListening();
        return;
      }
      _notify();
    } catch (_) {}
  }

  Future<void> _startListening() async {
    if (_disposed || !_enabled) return;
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
      _permissionGranted =
          permission == LocationPermission.always ||
          permission == LocationPermission.whileInUse;
      _backgroundGranted = permission == LocationPermission.always;
      if (permission == LocationPermission.deniedForever) {
        _setState(GpsState.permissionDeniedForever, '定位权限被永久拒绝，请到系统设置开启');
        return;
      }
      if (permission == LocationPermission.denied) {
        _setState(GpsState.permissionDenied, '需要定位权限');
        return;
      }
      await _subscription?.cancel();
      _waitingSeconds = 0;
      _lastFixLogAt = null;
      _setState(GpsState.waiting, '等待 GPS 定位…');
      _subscription =
          Geolocator.getPositionStream(
            locationSettings: AndroidSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 0,
              intervalDuration: const Duration(seconds: 1),
              forceLocationManager: true,
            ),
          ).listen(
            _onPosition,
            onError: (Object error) {
              if (_disposed || !_enabled) return;
              _log('定位流错误：${error.runtimeType}');
              _setState(GpsState.error, 'GPS 定位异常');
            },
            cancelOnError: false,
          );
      _startBarometer();
      _startHealthTimer();
      _log('开始监听定位（权限=${permission.name}，仅本机使用，不上传坐标）');
    } catch (error) {
      if (_disposed) return;
      _log('启动定位失败：${error.runtimeType}');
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
    final rawAltitude = position.hasAltitude && position.altitude.isFinite
        ? position.altitude
        : null;
    final verticalAccuracy =
        position.hasAltitudeAccuracy &&
            position.altitudeAccuracy.isFinite &&
            position.altitudeAccuracy > 0
        ? position.altitudeAccuracy
        : null;
    if (rawAltitude != null) {
      // Median + EMA smoothing rejects GPS altitude spikes; when a barometer
      // is present the same filter fuses pressure-driven relative altitude
      // with this GPS absolute reference.
      _altitudeM = _altitude.addGps(
        rawAltitude,
        verticalAccuracyM: verticalAccuracy,
        at: _clock(),
      );
    } else {
      _altitudeM = _altitude.value ?? _altitudeM;
    }
    _barometerActive = _altitude.barometerActive;
    _fixCount++;
    if (position.latitude.isFinite && position.longitude.isFinite) {
      final sample = GpsSample(
        recordedAt: position.timestamp,
        latitude: position.latitude,
        longitude: position.longitude,
        speedKmh: _speedKmh,
        headingDeg: _headingDeg,
        altitudeM: _altitudeM,
        accuracyM: _accuracyM,
      );
      unawaited(_trackStore.append(sample));
      _rememberLiveSample(sample);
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

  Future<void> _loadTodaySamples() async {
    final now = _clock();
    final key = GpsTrackStore.dayKey(now);
    final generation = ++_todayLoadGeneration;
    if (key != _samplesDayKey) {
      _samplesDayKey = key;
      _fileSamples = <GpsSample>[];
      _liveSamples = <GpsSample>[
        for (final sample in _liveSamples)
          if (_sampleDayKeyOf(sample) == key) sample,
      ];
      _rebuildTodaySamples();
    }
    final loaded = await _trackStore.loadDay(now);
    if (_disposed || generation != _todayLoadGeneration) return;
    if (key != _samplesDayKey) return;
    if (key != GpsTrackStore.dayKey(_clock())) {
      // The local date rolled over while reading: load the new day instead.
      unawaited(_loadTodaySamples());
      return;
    }
    _fileSamples = loaded;
    _rebuildTodaySamples();
    if (loaded.isNotEmpty) {
      _log('已加载当天本机轨迹 ${loaded.length} 个定位点');
    }
    _notify();
  }

  /// Drops samples from a previous local day and starts loading the new one.
  void _syncSampleDay() {
    final key = GpsTrackStore.dayKey(_clock());
    if (key == _samplesDayKey) return;
    _samplesDayKey = key;
    _fileSamples = <GpsSample>[];
    _liveSamples = <GpsSample>[
      for (final sample in _liveSamples)
        if (_sampleDayKeyOf(sample) == key) sample,
    ];
    _rebuildTodaySamples();
    unawaited(_loadTodaySamples());
  }

  void _rememberLiveSample(GpsSample sample) {
    _syncSampleDay();
    if (_sampleDayKeyOf(sample) != _samplesDayKey) return;
    if (!_sampleKeys.add(_sampleIdentity(sample))) return;
    _liveSamples.add(sample);
    final samples = _todaySamples;
    samples.add(sample);
    // Live fixes normally arrive in order; only pay for a sort when a late
    // timestamp lands before the previous tail.
    if (samples.length > 1 &&
        sample.recordedAt.isBefore(samples[samples.length - 2].recordedAt)) {
      _stableSortSamples(samples);
    }
  }

  void _rebuildTodaySamples() {
    final key = _samplesDayKey;
    final merged = <GpsSample>[];
    final keys = <String>{};
    void add(GpsSample sample) {
      if (_sampleDayKeyOf(sample) != key) return;
      if (keys.add(_sampleIdentity(sample))) merged.add(sample);
    }

    for (final sample in _fileSamples) {
      add(sample);
    }
    for (final sample in _liveSamples) {
      add(sample);
    }
    _stableSortSamples(merged);
    _todaySamples = merged;
    _sampleKeys = keys;
  }

  static String _sampleDayKeyOf(GpsSample sample) =>
      GpsTrackStore.dayKey(sample.recordedAt);

  /// Two entries are the same fix when they share instant and position; a
  /// live fix that was already flushed into the day file must not appear twice.
  static String _sampleIdentity(GpsSample sample) {
    final instant = sample.recordedAt.toUtc().microsecondsSinceEpoch;
    return '$instant|${sample.latitude}|${sample.longitude}';
  }

  static void _stableSortSamples(List<GpsSample> samples) {
    final indexed = <({int index, GpsSample sample})>[];
    for (var i = 0; i < samples.length; i++) {
      indexed.add((index: i, sample: samples[i]));
    }
    indexed.sort((a, b) {
      final byTime = a.sample.recordedAt.compareTo(b.sample.recordedAt);
      return byTime != 0 ? byTime : a.index.compareTo(b.index);
    });
    for (var i = 0; i < indexed.length; i++) {
      samples[i] = indexed[i].sample;
    }
  }

  void _startHealthTimer() {
    _stopHealthTimer();
    _healthTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_disposed || !_enabled) return;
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
    await _pressureSubscription?.cancel();
    _pressureSubscription = null;
    _altitude.reset();
    _barometerActive = false;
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

  /// Subscribes to the phone's barometer when [useBarometer] is enabled.
  /// Phones without a pressure sensor report NO_SENSOR; that is expected and
  /// simply leaves altitude on the filtered-GPS path.
  void _startBarometer() {
    if (!useBarometer || _pressureSubscription != null) return;
    try {
      final source =
          pressureStream ??
          barometerEventStream(samplingPeriod: SensorInterval.normalInterval)
              .map((event) => event.pressure);
      _pressureSubscription = source.listen(
        _onPressure,
        onError: (Object error) {
          _barometerActive = false;
          _pressureSubscription = null;
          if (!_barometerUnavailableLogged) {
            _barometerUnavailableLogged = true;
            _log('气压计不可用（${_barometerErrorText(error)}），海拔使用 GPS 滤波');
          }
        },
        cancelOnError: true,
      );
    } catch (error) {
      _barometerActive = false;
      if (!_barometerUnavailableLogged) {
        _barometerUnavailableLogged = true;
        _log('气压计不可用（${_barometerErrorText(error)}），海拔使用 GPS 滤波');
      }
    }
  }

  void _onPressure(double pressureHpa) {
    if (_disposed || !_enabled) return;
    final next = _altitude.addPressure(pressureHpa, at: _clock());
    if (next != null) {
      _altitudeM = next;
    }
    _barometerActive = _altitude.barometerActive;
  }

  static String _barometerErrorText(Object error) {
    final text = error.toString();
    if (text.contains('NO_SENSOR') || text.contains('Sensor not found')) {
      return '无气压传感器';
    }
    if (text.contains('MissingPluginException')) {
      return '当前环境不支持';
    }
    return error.runtimeType.toString();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _todayLoadGeneration++;
    _stopHealthTimer();
    unawaited(_subscription?.cancel());
    _subscription = null;
    unawaited(_pressureSubscription?.cancel());
    _pressureSubscription = null;
    _altitude.reset();
    _barometerActive = false;
    super.dispose();
  }
}
