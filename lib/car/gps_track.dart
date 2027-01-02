import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../ui/launch_diagnostics.dart';

/// One local GPS sample. The coordinates are deliberately stored only in the
/// on-device track file: they are never written to [TestLog] and never
/// uploaded by the diagnostic uploader.
class GpsSample {
  const GpsSample({
    required this.recordedAt,
    required this.latitude,
    required this.longitude,
    this.speedKmh,
    this.headingDeg,
    this.altitudeM,
    this.accuracyM,
  });

  final DateTime recordedAt;
  final double latitude;
  final double longitude;
  final double? speedKmh;
  final double? headingDeg;
  final double? altitudeM;
  final double? accuracyM;

  Map<String, Object?> toJson() => <String, Object?>{
    'time': recordedAt.toUtc().toIso8601String(),
    'latitude': latitude,
    'longitude': longitude,
    'speedKmh': speedKmh,
    'headingDeg': headingDeg,
    'altitudeM': altitudeM,
    'accuracyM': accuracyM,
  };

  static GpsSample? tryParse(Object? decoded) {
    if (decoded is! Map) return null;
    final time = DateTime.tryParse('${decoded['time'] ?? ''}');
    final lat = decoded['latitude'];
    final lon = decoded['longitude'];
    if (time == null || lat is! num || lon is! num) return null;
    if (!lat.isFinite || !lon.isFinite) return null;
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) return null;
    double? optional(String key) {
      final value = decoded[key];
      if (value is! num || !value.isFinite) return null;
      return value.toDouble();
    }

    return GpsSample(
      recordedAt: time,
      latitude: lat.toDouble(),
      longitude: lon.toDouble(),
      speedKmh: optional('speedKmh'),
      headingDeg: optional('headingDeg'),
      altitudeM: optional('altitudeM'),
      accuracyM: optional('accuracyM'),
    );
  }
}

/// Appends GPS samples to a per-day JSON Lines file in the app's local
/// Documents directory. Writes are serialised so a fast 1 Hz stream cannot
/// interleave partial lines. A missing directory is a quiet no-op (widget
/// tests, unsupported platforms).
class GpsTrackStore {
  GpsTrackStore({
    Future<String?> Function()? directoryResolver,
    DateTime Function()? clock,
  }) : _directoryResolver = directoryResolver ?? _defaultDirectoryResolver,
       _clock = clock ?? DateTime.now;

  static const String filePrefix = 'ev-readonly-gps-';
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

  Future<void> append(GpsSample sample) {
    final next = _queue.then((_) => _append(sample)).catchError((Object _) {});
    _queue = next;
    return next;
  }

  Future<void> _append(GpsSample sample) async {
    final rawDirectory = await (_directoryFuture ??= _directoryResolver());
    final directory = rawDirectory?.trim();
    if (directory == null || directory.isEmpty) return;
    final day = _clock().toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final dayKey = '${day.year}-${two(day.month)}-${two(day.day)}';
    final file = File('$directory/$filePrefix$dayKey$fileSuffix');
    await file.writeAsString(
      '${jsonEncode(sample.toJson())}\n',
      mode: FileMode.append,
      flush: false,
    );
  }
}
