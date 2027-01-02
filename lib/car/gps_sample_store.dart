import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

/// One local-only GPS sample recorded while background recording is on.
///
/// Samples are written to the app's private Documents directory only. They are
/// never uploaded, never written to TestLog (which is uploaded), and never
/// leave the phone.
class GpsSample {
  const GpsSample({
    required this.at,
    required this.latitude,
    required this.longitude,
    this.speedKmh,
    this.headingDeg,
    this.altitudeM,
    this.accuracyM,
  });

  final DateTime at;
  final double latitude;
  final double longitude;
  final double? speedKmh;
  final double? headingDeg;
  final double? altitudeM;
  final double? accuracyM;

  Map<String, Object?> toJson() => <String, Object?>{
    't': at.toUtc().toIso8601String(),
    'lat': latitude,
    'lon': longitude,
    if (speedKmh != null) 'speedKmh': speedKmh,
    if (headingDeg != null) 'headingDeg': headingDeg,
    if (altitudeM != null) 'altitudeM': altitudeM,
    if (accuracyM != null) 'accuracyM': accuracyM,
  };

  static GpsSample fromPosition(Position position) {
    final speed = position.speed;
    final heading = position.heading;
    final accuracy = position.accuracy;
    return GpsSample(
      at: position.timestamp,
      latitude: position.latitude,
      longitude: position.longitude,
      speedKmh: position.hasSpeed && speed.isFinite && speed >= 0
          ? speed * 3.6
          : null,
      headingDeg:
          position.hasHeading &&
              heading.isFinite &&
              heading >= 0 &&
              heading <= 360
          ? heading
          : null,
      altitudeM: position.hasAltitude && position.altitude.isFinite
          ? position.altitude
          : null,
      accuracyM: accuracy.isFinite && accuracy > 0 ? accuracy : null,
    );
  }
}

/// Appends [GpsSample]s as JSON lines to
/// `<Documents>/gps-samples/gps-samples-YYYY-MM-DD.jsonl` (one file per local
/// day). Storage failures are swallowed: a non-writable directory must never
/// break the live GPS display.
class GpsSampleStore {
  GpsSampleStore({Future<String?> Function()? resolveDocumentsDirectory})
    : _resolveDocumentsDirectory =
          resolveDocumentsDirectory ?? _platformDocumentsDirectory;

  final Future<String?> Function() _resolveDocumentsDirectory;

  static const MethodChannel _diagnostics = MethodChannel(
    'evreadonly/diagnostics',
  );

  static Future<String?> _platformDocumentsDirectory() async {
    try {
      final dir = await _diagnostics.invokeMethod<String>('documentsPath');
      if (dir == null || dir.trim().isEmpty) return null;
      return dir.trim();
    } catch (_) {
      return null;
    }
  }

  static String dayKey(DateTime at) {
    final local = at.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)}';
  }

  /// Returns the file written, or null when the directory is unavailable.
  Future<String?> append(GpsSample sample) async {
    try {
      final root = await _resolveDocumentsDirectory();
      if (root == null || root.trim().isEmpty) return null;
      final directory = Directory('$root${Platform.pathSeparator}gps-samples');
      await directory.create(recursive: true);
      final file = File(
        '${directory.path}${Platform.pathSeparator}gps-samples-${dayKey(sample.at)}.jsonl',
      );
      await file.writeAsString(
        '${jsonEncode(sample.toJson())}\n',
        mode: FileMode.append,
        flush: false,
      );
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
