import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../ui/launch_diagnostics.dart';
import 'car_telemetry.dart';

double? _finite(double? value) =>
    value != null && value.isFinite ? value : null;

double? _finiteNumber(Object? value) {
  if (value is! num) return null;
  final asDouble = value.toDouble();
  return asDouble.isFinite ? asDouble : null;
}

/// One row of the local ride-telemetry history.
///
/// Every measurement besides [time] is nullable: a link can be offline, stale
/// or simply not report that value. Missing measurements are stored as JSON
/// `null` and never replaced with a fabricated zero.
class TelemetrySample {
  const TelemetrySample({
    required this.time,
    this.powerW,
    this.busCurrentA,
    this.busVoltageV,
    this.speedKmh,
    this.socPercent,
    this.bmsCurrentA,
    this.altitudeM,
    this.controllerTempC,
    this.motorTempC,
    this.rpm,
  });

  /// When the sample was taken. Serialized as UTC ISO-8601, like the GPS track.
  final DateTime time;

  /// Fused real-time power in watts (BMS voltage × current preferred).
  final double? powerW;

  /// Controller bus current in amps.
  final double? busCurrentA;

  /// Controller bus voltage in volts.
  final double? busVoltageV;

  /// RPM-derived road speed in km/h.
  final double? speedKmh;

  /// BMS state of charge in percent.
  final double? socPercent;

  /// BMS pack current in amps.
  final double? bmsCurrentA;

  /// Phone-GPS altitude in metres, when location assistance is available.
  final double? altitudeM;

  /// Controller temperature in degrees Celsius.
  final double? controllerTempC;

  /// Motor temperature in degrees Celsius.
  final double? motorTempC;

  /// Controller mechanical RPM (signed; reverse is negative).
  final double? rpm;

  Map<String, Object?> toJson() => <String, Object?>{
    'time': time.toUtc().toIso8601String(),
    'powerW': _finite(powerW),
    'busCurrentA': _finite(busCurrentA),
    'busVoltageV': _finite(busVoltageV),
    'speedKmh': _finite(speedKmh),
    'socPercent': _finite(socPercent),
    'bmsCurrentA': _finite(bmsCurrentA),
    'altitudeM': _finite(altitudeM),
    'controllerTempC': _finite(controllerTempC),
    'motorTempC': _finite(motorTempC),
    'rpm': _finite(rpm),
  };

  /// Parses one decoded JSON line. Returns null when the row has no usable
  /// timestamp; malformed or non-finite measurements simply become null.
  static TelemetrySample? tryParse(Object? decoded) {
    if (decoded is! Map) return null;
    final rawTime = decoded['time'];
    if (rawTime is! String) return null;
    final time = DateTime.tryParse(rawTime);
    if (time == null) return null;
    return TelemetrySample(
      time: time,
      powerW: _finiteNumber(decoded['powerW']),
      busCurrentA: _finiteNumber(decoded['busCurrentA']),
      busVoltageV: _finiteNumber(decoded['busVoltageV']),
      speedKmh: _finiteNumber(decoded['speedKmh']),
      socPercent: _finiteNumber(decoded['socPercent']),
      bmsCurrentA: _finiteNumber(decoded['bmsCurrentA']),
      altitudeM: _finiteNumber(decoded['altitudeM']),
      controllerTempC: _finiteNumber(decoded['controllerTempC']),
      motorTempC: _finiteNumber(decoded['motorTempC']),
      rpm: _finiteNumber(decoded['rpm']),
    );
  }
}

/// Appends telemetry samples to per-day JSON Lines files in the app's local
/// Documents directory (`ev-readonly-telemetry-YYYY-MM-DD.jsonl`).
///
/// The file day is the local calendar day of each sample's own [TelemetrySample.time],
/// so `loadDay`/`loadRange` always look in the file a sample was written to.
/// Writes are serialized, so a 1 Hz stream can never interleave partial lines.
/// A missing/blank directory is a quiet no-op (widget tests, unsupported
/// platforms), and malformed lines are skipped while loading. Nothing is ever
/// uploaded: these files are local history only.
class TelemetryHistoryStore {
  TelemetryHistoryStore({
    Future<String?> Function()? directoryResolver,
    DateTime Function()? clock,
  }) : _directoryResolver = directoryResolver ?? _defaultDirectoryResolver,
       _clock = clock ?? DateTime.now;

  static const String filePrefix = 'ev-readonly-telemetry-';
  static const String fileSuffix = '.jsonl';

  final Future<String?> Function() _directoryResolver;
  final DateTime Function() _clock;
  Future<String?>? _directoryFuture;
  Future<void> _queue = Future<void>.value();

  static Future<String?> _defaultDirectoryResolver() async {
    try {
      return await diagnosticsChannel.invokeMethod<String>('documentsPath');
    } catch (_) {
      return null;
    }
  }

  /// Local calendar day key used in the daily file name.
  static String dayKeyFor(DateTime time) {
    final local = time.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }

  /// Daily file name for a [dayKeyFor] key.
  static String fileNameForDay(String dayKey) =>
      '$filePrefix$dayKey$fileSuffix';

  Future<String?> _directory() async {
    try {
      final raw = await (_directoryFuture ??= _directoryResolver());
      final trimmed = raw?.trim();
      return trimmed == null || trimmed.isEmpty ? null : trimmed;
    } catch (_) {
      return null;
    }
  }

  /// Queues one sample to be appended to its day's file. Errors (no directory,
  /// unwritable file) are swallowed so recording never breaks the dashboard.
  Future<void> append(TelemetrySample sample) {
    final next = _queue.then((_) => _append(sample)).catchError((Object _) {});
    _queue = next;
    return next;
  }

  Future<void> _append(TelemetrySample sample) async {
    final directory = await _directory();
    if (directory == null) return;
    final file = File('$directory/${fileNameForDay(dayKeyFor(sample.time))}');
    await file.writeAsString(
      '${jsonEncode(sample.toJson())}\n',
      mode: FileMode.append,
      flush: false,
    );
  }

  /// Loads every valid sample of the local day containing [day] (defaults to
  /// the injected clock's today). Missing files and unreadable directories
  /// yield an empty list; malformed lines are skipped.
  Future<List<TelemetrySample>> loadDay([DateTime? day]) async {
    final directory = await _directory();
    if (directory == null) return <TelemetrySample>[];
    final dayKey = dayKeyFor(day ?? _clock());
    try {
      final file = File('$directory/${fileNameForDay(dayKey)}');
      if (!await file.exists()) return <TelemetrySample>[];
      return _parseLines(await file.readAsLines());
    } catch (_) {
      return <TelemetrySample>[];
    }
  }

  /// Loads valid samples with `from <= time < to`, reading every daily file
  /// the window touches. The result is sorted oldest-first. An empty or
  /// inverted window yields an empty list.
  Future<List<TelemetrySample>> loadRange(DateTime from, DateTime to) async {
    if (!to.isAfter(from)) return <TelemetrySample>[];
    final directory = await _directory();
    if (directory == null) return <TelemetrySample>[];
    final result = <TelemetrySample>[];
    final localFrom = from.toLocal();
    var cursor = DateTime(localFrom.year, localFrom.month, localFrom.day);
    while (cursor.isBefore(to)) {
      try {
        final file = File('$directory/${fileNameForDay(dayKeyFor(cursor))}');
        if (await file.exists()) {
          for (final sample in _parseLines(await file.readAsLines())) {
            if (!sample.time.isBefore(from) && sample.time.isBefore(to)) {
              result.add(sample);
            }
          }
        }
      } catch (_) {
        // A missing or unreadable day is skipped; other days still load.
      }
      cursor = DateTime(cursor.year, cursor.month, cursor.day + 1);
    }
    result.sort((a, b) => a.time.compareTo(b.time));
    return result;
  }

  static List<TelemetrySample> _parseLines(List<String> lines) {
    final result = <TelemetrySample>[];
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      try {
        final parsed = TelemetrySample.tryParse(jsonDecode(trimmed));
        if (parsed != null) result.add(parsed);
      } catch (_) {
        // Bad JSON line: skip it, keep the rest of the day.
      }
    }
    return result;
  }
}

/// Foreground 1 Hz recorder for local telemetry history.
///
/// Each tick reads the injected [telemetryProvider] (plus an optional
/// [altitudeProvider]), keeps the sample in [todaySamples] for the current
/// local day and appends it to [TelemetryHistoryStore]. Nothing leaves the
/// device. [start] also restores today's persisted samples so the history of a
/// day survives an app restart, and rolls [todaySamples] over at midnight.
///
/// The recorder is test-friendly: pass `autoTick: false` and call [tick]
/// manually with an injected clock. Production uses the default 1-second
/// timer, which [dispose] cancels.
class TelemetryRecorder extends ChangeNotifier {
  TelemetryRecorder({
    required CarTelemetry Function() telemetryProvider,
    double? Function()? altitudeProvider,
    TelemetryHistoryStore? store,
    DateTime Function()? clock,
    bool autoTick = true,
    Duration interval = const Duration(seconds: 1),
  }) : assert(interval > Duration.zero, 'interval must be positive'),
       _readTelemetry = telemetryProvider,
       _readAltitude = altitudeProvider,
       _store = store ?? TelemetryHistoryStore(clock: clock),
       _clock = clock ?? DateTime.now,
       _enableAutoTick = autoTick,
       _interval = interval,
       _dayKey = TelemetryHistoryStore.dayKeyFor((clock ?? DateTime.now)());

  final CarTelemetry Function() _readTelemetry;
  final double? Function()? _readAltitude;
  final TelemetryHistoryStore _store;
  final DateTime Function() _clock;
  final bool _enableAutoTick;
  final Duration _interval;

  final List<TelemetrySample> _todaySamples = <TelemetrySample>[];
  Timer? _timer;
  bool _started = false;
  bool _disposed = false;
  String _dayKey;

  /// Samples recorded today (local calendar day), oldest first. Unmodifiable:
  /// the recorder is the only writer.
  List<TelemetrySample> get todaySamples =>
      List<TelemetrySample>.unmodifiable(_todaySamples);

  /// The store this recorder appends to; useful for reading older days.
  TelemetryHistoryStore get store => _store;

  /// Restores today's persisted samples and, when `autoTick` is on, starts the
  /// periodic sampler. Safe to call more than once.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    final dayKey = TelemetryHistoryStore.dayKeyFor(_clock());
    _dayKey = dayKey;
    List<TelemetrySample> persisted = const <TelemetrySample>[];
    try {
      persisted = await _store.loadDay(_clock());
    } catch (_) {
      persisted = const <TelemetrySample>[];
    }
    if (_disposed) return;
    // A tick may have crossed midnight while the day file was loading; in that
    // case the old day's rows no longer belong in today's memory.
    if (_dayKey == dayKey) _mergePersisted(persisted, dayKey);
    if (_enableAutoTick && _timer == null) {
      _timer = Timer.periodic(_interval, (_) {
        unawaited(tick());
      });
    }
  }

  void _mergePersisted(List<TelemetrySample> persisted, String dayKey) {
    final existing = _todaySamples
        .map((sample) => sample.time.microsecondsSinceEpoch)
        .toSet();
    final merged = <TelemetrySample>[
      for (final sample in persisted)
        if (TelemetryHistoryStore.dayKeyFor(sample.time) == dayKey &&
            !existing.contains(sample.time.microsecondsSinceEpoch))
          sample,
      ..._todaySamples,
    ]..sort((a, b) => a.time.compareTo(b.time));
    _todaySamples
      ..clear()
      ..addAll(merged);
  }

  /// Takes one sample and appends it to the store. The timer calls this once
  /// per second; tests call it directly with a controlled clock. The returned
  /// future completes after the queued disk append (or its quiet no-op).
  Future<void> tick() async {
    if (_disposed) return;
    final now = _clock();
    final dayKey = TelemetryHistoryStore.dayKeyFor(now);
    if (dayKey != _dayKey) {
      _dayKey = dayKey;
      _todaySamples.clear();
    }
    final sample = _capture(now);
    _todaySamples.add(sample);
    if (!_disposed) notifyListeners();
    await _store.append(sample);
  }

  TelemetrySample _capture(DateTime now) {
    CarTelemetry? telemetry;
    try {
      telemetry = _readTelemetry();
    } catch (_) {
      telemetry = null;
    }
    double? altitude;
    try {
      altitude = _readAltitude?.call();
    } catch (_) {
      altitude = null;
    }
    final bms = telemetry?.bms;
    final controller = telemetry?.controller;
    return TelemetrySample(
      time: now,
      powerW: _finite(telemetry?.powerWatts),
      busCurrentA: _finite(controller?.busCurrentAmps),
      busVoltageV: _finite(controller?.busVoltageVolts),
      speedKmh: _finite(telemetry?.speedKmh),
      socPercent: _finite(telemetry?.socPercent?.toDouble()),
      bmsCurrentA: _finite(bms?.currentAmps),
      altitudeM: _finite(altitude),
      controllerTempC: _finite(controller?.controllerTemperatureC),
      motorTempC: _finite(controller?.motorTemperatureC),
      rpm: controller?.rawRpm.toDouble(),
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
