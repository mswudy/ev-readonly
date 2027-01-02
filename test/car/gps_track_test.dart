import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/car/gps_track.dart';

void main() {
  test('GpsSample keeps the required local fields and round-trips', () {
    final sample = GpsSample(
      recordedAt: DateTime.utc(2027, 1, 2, 9, 30, 15),
      latitude: 30.123456,
      longitude: 120.654321,
      speedKmh: 18.5,
      headingDeg: 123.4,
      altitudeM: 21,
      accuracyM: 5,
    );
    final json = sample.toJson();
    expect(json['time'], '2027-01-02T09:30:15.000Z');
    expect(json['latitude'], 30.123456);
    expect(json['longitude'], 120.654321);
    expect(json['speedKmh'], 18.5);
    expect(json['headingDeg'], 123.4);
    expect(json['altitudeM'], 21.0);
    expect(json['accuracyM'], 5.0);
    expect(GpsSample.tryParse(json)?.toJson(), json);
  });

  test(
    'GpsTrackStore appends one JSON line per sample to a daily file',
    () async {
      final directory = await Directory.systemTemp.createTemp('ev-gps-test');
      addTearDown(() => directory.delete(recursive: true));
      final store = GpsTrackStore(
        directoryResolver: () async => directory.path,
        clock: () => DateTime(2027, 1, 2, 17, 30),
      );
      final first = GpsSample(
        recordedAt: DateTime.utc(2027, 1, 2, 9, 30, 15),
        latitude: 30.1,
        longitude: 120.2,
        speedKmh: 0,
        headingDeg: null,
        altitudeM: 21,
        accuracyM: 5,
      );
      final second = GpsSample(
        recordedAt: DateTime.utc(2027, 1, 2, 9, 30, 16),
        latitude: 30.1001,
        longitude: 120.2001,
        speedKmh: 12.3,
        headingDeg: 90,
        altitudeM: 21,
        accuracyM: 4,
      );

      await store.append(first);
      await store.append(second);

      final files = directory.listSync().whereType<File>().toList();
      expect(files, hasLength(1));
      expect(files.single.path, endsWith('ev-readonly-gps-2027-01-02.jsonl'));
      final lines = await files.single.readAsLines();
      expect(lines, hasLength(2));
      expect((jsonDecode(lines[0]) as Map)['latitude'], 30.1);
      expect((jsonDecode(lines[1]) as Map)['longitude'], 120.2001);
    },
  );

  test(
    'GpsTrackStore is a no-op when no local directory is available',
    () async {
      final store = GpsTrackStore(directoryResolver: () async => null);
      await store.append(
        GpsSample(
          recordedAt: DateTime.utc(2027, 1, 2),
          latitude: 30,
          longitude: 120,
        ),
      );
    },
  );
}
