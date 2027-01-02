import 'dart:math' as math;

import 'gps_track.dart';

/// Mean Earth radius in metres used by [haversineDistanceMeters].
const double earthRadiusMeters = 6371000.0;

/// Great-circle distance between two WGS84 coordinates in metres.
///
/// Pure Dart so the track model can be unit-tested without platform channels
/// or a map SDK.
double haversineDistanceMeters(
  double latitude1,
  double longitude1,
  double latitude2,
  double longitude2,
) {
  double radians(double degrees) => degrees * math.pi / 180.0;
  final deltaLat = radians(latitude2 - latitude1);
  final deltaLon = radians(longitude2 - longitude1);
  final sinLat = math.sin(deltaLat / 2);
  final sinLon = math.sin(deltaLon / 2);
  final a =
      sinLat * sinLat +
      math.cos(radians(latitude1)) *
          math.cos(radians(latitude2)) *
          sinLon *
          sinLon;
  final clamped = a.clamp(0.0, 1.0);
  return 2 * earthRadiusMeters * math.asin(math.sqrt(clamped));
}

/// A contiguous piece of one ride: samples whose consecutive time gaps stay
/// within the threshold used by [RideTrack.fromSamples].
///
/// An empty segment is tolerated: [start]/[end] are null and every metric is
/// zero/null, so callers (for example summary cards) can build a segment before
/// checking whether there are any samples.
///
/// Coordinates stay on the device; this model is only ever built from local
/// [GpsSample]s.
class RideTrackSegment {
  RideTrackSegment({required Iterable<GpsSample> samples})
    : samples = _sortedSamples(samples);

  /// Samples ordered by [GpsSample.recordedAt] (unmodifiable).
  final List<GpsSample> samples;

  bool get isEmpty => samples.isEmpty;
  bool get isNotEmpty => samples.isNotEmpty;
  int get sampleCount => samples.length;

  DateTime? get start => samples.isEmpty ? null : samples.first.recordedAt;
  DateTime? get end => samples.isEmpty ? null : samples.last.recordedAt;

  /// Time between the first and last sample of this segment.
  Duration get duration =>
      samples.isEmpty ? Duration.zero : end!.difference(start!);

  /// Lowest non-null altitude in metres, or null when no sample reported one.
  double? get minAltitudeM {
    double? minimum;
    for (final sample in samples) {
      final altitude = sample.altitudeM;
      if (altitude == null || !altitude.isFinite) continue;
      if (minimum == null || altitude < minimum) minimum = altitude;
    }
    return minimum;
  }

  /// Highest non-null altitude in metres, or null when no sample reported one.
  double? get maxAltitudeM {
    double? maximum;
    for (final sample in samples) {
      final altitude = sample.altitudeM;
      if (altitude == null || !altitude.isFinite) continue;
      if (maximum == null || altitude > maximum) maximum = altitude;
    }
    return maximum;
  }

  /// Sum of haversine distances between consecutive samples, in metres.
  double get distanceM {
    var total = 0.0;
    for (var i = 1; i < samples.length; i++) {
      final previous = samples[i - 1];
      final current = samples[i];
      total += haversineDistanceMeters(
        previous.latitude,
        previous.longitude,
        current.latitude,
        current.longitude,
      );
    }
    return total;
  }

  double get distanceKm => distanceM / 1000.0;
}

/// A day (or any time window) of GPS samples split into [RideTrackSegment]s.
///
/// [RideTrack.fromSamples] starts a new segment whenever the gap between two
/// consecutive samples is strictly greater than [gapThreshold] (five minutes
/// by default). Gaps are excluded from [duration] and [distanceM], so a paused
/// ride does not look longer than it was.
class RideTrack {
  RideTrack(
    Iterable<RideTrackSegment> segments, {
    this.gapThreshold = defaultGapThreshold,
  }) : segments = _sortedSegments(segments);

  /// Splits [samples] into segments by time gap.
  ///
  /// Input order does not matter: samples are sorted by time first. Samples
  /// with non-finite coordinates are ignored because they cannot be drawn or
  /// measured. Samples sharing a timestamp never split a segment.
  factory RideTrack.fromSamples(
    Iterable<GpsSample> samples, {
    Duration gapThreshold = defaultGapThreshold,
  }) {
    final ordered = _sortedSamples(
      samples.where(
        (sample) =>
            sample.latitude.isFinite &&
            sample.longitude.isFinite &&
            sample.latitude >= -90 &&
            sample.latitude <= 90 &&
            sample.longitude >= -180 &&
            sample.longitude <= 180,
      ),
    );
    if (ordered.isEmpty) {
      return RideTrack(const <RideTrackSegment>[], gapThreshold: gapThreshold);
    }
    final segments = <RideTrackSegment>[];
    var current = <GpsSample>[ordered.first];
    for (var i = 1; i < ordered.length; i++) {
      final sample = ordered[i];
      final gap = sample.recordedAt.difference(ordered[i - 1].recordedAt);
      if (gap > gapThreshold) {
        segments.add(RideTrackSegment(samples: current));
        current = <GpsSample>[sample];
      } else {
        current.add(sample);
      }
    }
    segments.add(RideTrackSegment(samples: current));
    return RideTrack(segments, gapThreshold: gapThreshold);
  }

  /// Default maximum gap between consecutive samples inside one segment.
  static const Duration defaultGapThreshold = Duration(minutes: 5);

  /// Segments ordered by start time (unmodifiable).
  final List<RideTrackSegment> segments;

  /// Gap threshold this track was built with; preserved by [inRange].
  final Duration gapThreshold;

  bool get isEmpty => segments.isEmpty;
  bool get isNotEmpty => segments.isNotEmpty;
  int get sampleCount =>
      segments.fold(0, (total, segment) => total + segment.samples.length);

  /// All samples in chronological order.
  Iterable<GpsSample> get samples =>
      segments.expand((segment) => segment.samples);

  RideTrackSegment? get firstSegment =>
      segments.isEmpty ? null : segments.first;

  /// The most recent segment, or null for an empty track.
  RideTrackSegment? get latestSegment =>
      segments.isEmpty ? null : segments.last;

  DateTime? get start => segments.isEmpty ? null : segments.first.start;
  DateTime? get end => segments.isEmpty ? null : segments.last.end;

  /// Sum of the segments' [RideTrackSegment.duration]s (gaps excluded).
  Duration get duration => segments.fold(
    Duration.zero,
    (total, segment) => total + segment.duration,
  );

  /// Sum of the segments' [RideTrackSegment.distanceM]s (gaps excluded).
  double get distanceM =>
      segments.fold(0.0, (total, segment) => total + segment.distanceM);

  /// Samples whose recorded time lies in the inclusive range [start]..[end],
  /// in chronological order. Returns an empty list when [start] is after
  /// [end].
  List<GpsSample> samplesInRange(DateTime start, DateTime end) {
    if (end.isBefore(start)) return const <GpsSample>[];
    return <GpsSample>[
      for (final sample in samples)
        if (!sample.recordedAt.isBefore(start) &&
            !sample.recordedAt.isAfter(end))
          sample,
    ];
  }

  /// Keeps only the samples inside the inclusive range [start]..[end] and
  /// re-segments them using the same [gapThreshold].
  RideTrack inRange(DateTime start, DateTime end) {
    return RideTrack.fromSamples(
      samplesInRange(start, end),
      gapThreshold: gapThreshold,
    );
  }
}

/// Stable chronological sort: equal timestamps keep their input order.
List<GpsSample> _sortedSamples(Iterable<GpsSample> samples) {
  final indexed = <({int index, GpsSample sample})>[];
  for (final sample in samples) {
    indexed.add((index: indexed.length, sample: sample));
  }
  indexed.sort((a, b) {
    final byTime = a.sample.recordedAt.compareTo(b.sample.recordedAt);
    return byTime != 0 ? byTime : a.index.compareTo(b.index);
  });
  return List<GpsSample>.unmodifiable(<GpsSample>[
    for (final entry in indexed) entry.sample,
  ]);
}

List<RideTrackSegment> _sortedSegments(Iterable<RideTrackSegment> segments) {
  final list = segments.toList();
  final indexed = <({int index, RideTrackSegment segment})>[];
  for (final segment in list) {
    indexed.add((index: indexed.length, segment: segment));
  }
  indexed.sort((a, b) {
    final byStart = (a.segment.start?.microsecondsSinceEpoch ?? -1).compareTo(
      b.segment.start?.microsecondsSinceEpoch ?? -1,
    );
    return byStart != 0 ? byStart : a.index.compareTo(b.index);
  });
  return List<RideTrackSegment>.unmodifiable(<RideTrackSegment>[
    for (final entry in indexed) entry.segment,
  ]);
}
