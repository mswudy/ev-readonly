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

  /// `YYYY-MM-DD` key for the local calendar day of [day], matching the daily
  /// file names written by [append].
  static String dayKey(DateTime day) {
    final local = day.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }

  Future<String?> _resolveDirectory() async {
    try {
      return await (_directoryFuture ??= _directoryResolver());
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
    final rawDirectory = await _resolveDirectory();
    final directory = rawDirectory?.trim();
    if (directory == null || directory.isEmpty) return;
    final day = _clock().toLocal();
    final file = File('$directory/$filePrefix${dayKey(day)}$fileSuffix');
    await file.writeAsString(
      '${jsonEncode(sample.toJson())}\n',
      mode: FileMode.append,
      flush: false,
    );
  }

  /// Reads the local daily track file for [day] (local calendar day) and
  /// returns its samples sorted by time. Malformed lines are skipped, a
  /// missing file or directory yields an empty list, and queued appends are
  /// awaited first so a just-recorded sample is visible.
  Future<List<GpsSample>> loadDay(DateTime day) async {
    final rawDirectory = await _resolveDirectory();
    final directory = rawDirectory?.trim();
    if (directory == null || directory.isEmpty) return const <GpsSample>[];
    await _queue;
    final file = File('$directory/$filePrefix${dayKey(day)}$fileSuffix');
    return _readSamples(file);
  }

  /// Reads every local daily track file touched by [start]..[end] and returns
  /// the samples whose recorded time falls inside the inclusive range, sorted
  /// by time. Missing days/files are skipped and malformed lines are ignored.
  Future<List<GpsSample>> loadRange(DateTime start, DateTime end) async {
    if (end.isBefore(start)) return const <GpsSample>[];
    final rawDirectory = await _resolveDirectory();
    final directory = rawDirectory?.trim();
    if (directory == null || directory.isEmpty) return const <GpsSample>[];
    await _queue;
    final startLocal = start.toLocal();
    final endLocal = end.toLocal();
    var day = DateTime(startLocal.year, startLocal.month, startLocal.day);
    final lastDay = DateTime(endLocal.year, endLocal.month, endLocal.day);
    final samples = <GpsSample>[];
    while (!day.isAfter(lastDay)) {
      final file = File('$directory/$filePrefix${dayKey(day)}$fileSuffix');
      final daySamples = await _readSamples(file);
      for (final sample in daySamples) {
        final time = sample.recordedAt;
        if (!time.isBefore(start) && !time.isAfter(end)) {
          samples.add(sample);
        }
      }
      // Normalising the day component handles month/year rollover and DST.
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return _sortSamples(samples);
  }

  Future<List<GpsSample>> _readSamples(File file) async {
    if (!await file.exists()) return const <GpsSample>[];
    final samples = <GpsSample>[];
    try {
      final lines = file
          .openRead()
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());
      await for (final line in lines) {
        final text = line.trim();
        if (text.isEmpty) continue;
        try {
          final sample = GpsSample.tryParse(jsonDecode(text));
          if (sample != null) samples.add(sample);
        } catch (_) {
          // A torn or corrupt line must not hide the rest of the day.
        }
      }
    } catch (_) {
      return const <GpsSample>[];
    }
    return _sortSamples(samples);
  }

  /// Stable chronological sort: samples sharing a timestamp keep their file
  /// order so the rebuilt track is deterministic.
  static List<GpsSample> _sortSamples(List<GpsSample> samples) {
    final indexed = <({int index, GpsSample sample})>[];
    for (var i = 0; i < samples.length; i++) {
      indexed.add((index: i, sample: samples[i]));
    }
    indexed.sort((a, b) {
      final byTime = a.sample.recordedAt.compareTo(b.sample.recordedAt);
      return byTime != 0 ? byTime : a.index.compareTo(b.index);
    });
    return <GpsSample>[for (final entry in indexed) entry.sample];
  }
}
