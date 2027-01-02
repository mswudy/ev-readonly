import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/car/gps_track.dart';
import 'package:evreadonly/car/ride_track.dart';

GpsSample _sample(
  DateTime time, {
  double latitude = 30.0,
  double longitude = 120.0,
  double? altitudeM,
}) {
  return GpsSample(
    recordedAt: time,
    latitude: latitude,
    longitude: longitude,
    altitudeM: altitudeM,
  );
}

void main() {
  final t0 = DateTime(2027, 1, 2, 9);

  group('haversineDistanceMeters', () {
    test('is zero for identical points', () {
      expect(haversineDistanceMeters(30.123, 120.456, 30.123, 120.456), 0);
    });

    test('matches one degree of latitude on the mean earth radius', () {
      // pi / 180 * 6371000 m = 111194.93 m
      expect(haversineDistanceMeters(0, 0, 1, 0), closeTo(111194.93, 0.05));
      expect(haversineDistanceMeters(0, 0, 0, 1), closeTo(111194.93, 0.05));
    });
  });

  group('RideTrackSegment', () {
    test('exposes start, end, duration, sample count and altitude range', () {
      final segment = RideTrackSegment(
        samples: [
          _sample(t0, altitudeM: 10),
          _sample(t0.add(const Duration(seconds: 30))),
          _sample(t0.add(const Duration(seconds: 90)), altitudeM: 25),
          _sample(t0.add(const Duration(minutes: 2)), altitudeM: 5),
        ],
      );

      expect(segment.samples, hasLength(4));
      expect(segment.start, t0);
      expect(segment.end, t0.add(const Duration(minutes: 2)));
      expect(segment.duration, const Duration(minutes: 2));
      expect(segment.minAltitudeM, 5);
      expect(segment.maxAltitudeM, 25);
    });

    test('returns null altitude bounds when no sample has an altitude', () {
      final segment = RideTrackSegment(
        samples: [_sample(t0), _sample(t0.add(const Duration(seconds: 1)))],
      );
      expect(segment.minAltitudeM, isNull);
      expect(segment.maxAltitudeM, isNull);
    });

    test('sorts samples by time so start/end are always the extremes', () {
      final segment = RideTrackSegment(
        samples: [
          _sample(t0.add(const Duration(seconds: 10))),
          _sample(t0),
          _sample(t0.add(const Duration(seconds: 5))),
        ],
      );
      expect(segment.samples.map((s) => s.recordedAt).toList(), [
        t0,
        t0.add(const Duration(seconds: 5)),
        t0.add(const Duration(seconds: 10)),
      ]);
    });

    test('accumulates GPS distance between consecutive samples', () {
      final segment = RideTrackSegment(
        samples: [
          _sample(t0, latitude: 0, longitude: 0),
          _sample(
            t0.add(const Duration(seconds: 1)),
            latitude: 0,
            longitude: 1,
          ),
          _sample(
            t0.add(const Duration(seconds: 2)),
            latitude: 1,
            longitude: 1,
          ),
        ],
      );
      expect(segment.distanceM, closeTo(2 * 111194.93, 0.1));
      expect(segment.distanceKm, closeTo(2 * 111.19493, 0.001));
    });

    test('has zero distance for a single sample', () {
      expect(RideTrackSegment(samples: [_sample(t0)]).distanceM, 0);
    });

    test('tolerates an empty sample list for summary cards', () {
      final segment = RideTrackSegment(samples: const <GpsSample>[]);
      expect(segment.isEmpty, isTrue);
      expect(segment.samples, isEmpty);
      expect(segment.sampleCount, 0);
      expect(segment.start, isNull);
      expect(segment.end, isNull);
      expect(segment.duration, Duration.zero);
      expect(segment.minAltitudeM, isNull);
      expect(segment.maxAltitudeM, isNull);
      expect(segment.distanceM, 0);
      expect(segment.distanceKm, 0);
    });
  });

  group('RideTrack.fromSamples', () {
    test('returns an empty track for no samples', () {
      final track = RideTrack.fromSamples(const <GpsSample>[]);
      expect(track.isEmpty, isTrue);
      expect(track.segments, isEmpty);
      expect(track.latestSegment, isNull);
      expect(track.sampleCount, 0);
      expect(track.start, isNull);
      expect(track.end, isNull);
      expect(track.duration, Duration.zero);
      expect(track.distanceM, 0);
    });

    test('does not split when the gap is exactly the five-minute default', () {
      final track = RideTrack.fromSamples([
        _sample(t0),
        _sample(t0.add(const Duration(minutes: 1))),
        _sample(t0.add(const Duration(minutes: 6))),
      ]);
      expect(track.segments, hasLength(1));
      expect(track.segments.single.samples, hasLength(3));
      expect(track.duration, const Duration(minutes: 6));
    });

    test('splits into a new segment when the gap exceeds five minutes', () {
      final track = RideTrack.fromSamples([
        _sample(t0),
        _sample(t0.add(const Duration(minutes: 1))),
        _sample(t0.add(const Duration(minutes: 6))),
        _sample(t0.add(const Duration(minutes: 13))),
        _sample(t0.add(const Duration(minutes: 14))),
      ]);

      expect(track.segments, hasLength(2));
      expect(track.segments[0].samples, hasLength(3));
      expect(track.segments[1].samples, hasLength(2));
      expect(track.segments[0].duration, const Duration(minutes: 6));
      expect(track.segments[1].duration, const Duration(minutes: 1));
      expect(track.start, t0);
      expect(track.end, t0.add(const Duration(minutes: 14)));
      // Total duration excludes the gap between segments.
      expect(track.duration, const Duration(minutes: 7));

      final latest = track.latestSegment!;
      expect(latest.start, t0.add(const Duration(minutes: 13)));
      expect(latest.end, t0.add(const Duration(minutes: 14)));
      expect(latest.samples, hasLength(2));
    });

    test('uses a custom gap threshold', () {
      final track = RideTrack.fromSamples([
        _sample(t0),
        _sample(t0.add(const Duration(seconds: 30))),
        _sample(t0.add(const Duration(seconds: 91))),
      ], gapThreshold: const Duration(seconds: 60));
      expect(track.segments, hasLength(2));
      expect(track.segments[0].samples, hasLength(2));
      expect(track.segments[1].samples, hasLength(1));
    });

    test('sorts unsorted input by time before splitting', () {
      final times = [
        t0.add(const Duration(minutes: 13)),
        t0,
        t0.add(const Duration(minutes: 14)),
        t0.add(const Duration(minutes: 1)),
        t0.add(const Duration(minutes: 6)),
      ];
      final track = RideTrack.fromSamples(
        times.map((t) => _sample(t)).toList(),
      );
      expect(track.segments, hasLength(2));
      expect(track.segments[0].samples, hasLength(3));
      expect(track.segments[1].samples, hasLength(2));
      expect(track.latestSegment!.start, t0.add(const Duration(minutes: 13)));
      expect(track.samples.map((s) => s.recordedAt).toList(), [
        t0,
        t0.add(const Duration(minutes: 1)),
        t0.add(const Duration(minutes: 6)),
        t0.add(const Duration(minutes: 13)),
        t0.add(const Duration(minutes: 14)),
      ]);
      expect(track.sampleCount, 5);
    });

    test('sums distance across all segments', () {
      final track = RideTrack.fromSamples([
        _sample(t0, latitude: 0, longitude: 0),
        _sample(t0.add(const Duration(seconds: 1)), latitude: 0, longitude: 1),
        _sample(t0.add(const Duration(minutes: 20)), latitude: 1, longitude: 1),
        _sample(
          t0.add(const Duration(minutes: 20, seconds: 1)),
          latitude: 2,
          longitude: 1,
        ),
      ]);
      expect(track.segments, hasLength(2));
      expect(track.distanceM, closeTo(2 * 111194.93, 0.1));
    });
  });

  group('RideTrack range filtering', () {
    final samples = [
      _sample(t0),
      _sample(t0.add(const Duration(minutes: 1))),
      _sample(t0.add(const Duration(minutes: 6))),
      _sample(t0.add(const Duration(minutes: 13))),
      _sample(t0.add(const Duration(minutes: 14))),
    ];
    final track = RideTrack.fromSamples(samples);

    test('samplesInRange includes both endpoints and keeps time order', () {
      final filtered = track.samplesInRange(
        t0.add(const Duration(minutes: 1)),
        t0.add(const Duration(minutes: 13)),
      );
      expect(filtered.map((s) => s.recordedAt).toList(), [
        t0.add(const Duration(minutes: 1)),
        t0.add(const Duration(minutes: 6)),
        t0.add(const Duration(minutes: 13)),
      ]);
    });

    test('inRange re-segments the selected samples', () {
      final filtered = track.inRange(
        t0.add(const Duration(minutes: 1)),
        t0.add(const Duration(minutes: 13)),
      );
      expect(filtered.segments, hasLength(2));
      expect(filtered.segments[0].samples, hasLength(2));
      expect(filtered.segments[1].samples, hasLength(1));
      expect(filtered.start, t0.add(const Duration(minutes: 1)));
      expect(filtered.end, t0.add(const Duration(minutes: 13)));
    });

    test('inRange returns an empty track when nothing matches', () {
      final filtered = track.inRange(
        t0.add(const Duration(minutes: 30)),
        t0.add(const Duration(minutes: 40)),
      );
      expect(filtered.isEmpty, isTrue);
      expect(filtered.latestSegment, isNull);
    });

    test('inRange returns an empty track when start is after end', () {
      final filtered = track.inRange(
        t0.add(const Duration(minutes: 10)),
        t0.add(const Duration(minutes: 1)),
      );
      expect(filtered.isEmpty, isTrue);
    });
  });
}
