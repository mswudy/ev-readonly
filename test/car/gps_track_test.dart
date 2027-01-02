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

  group('GpsTrackStore.loadDay', () {
    test('reads the day file, skips bad lines and sorts by time', () async {
      final directory = await Directory.systemTemp.createTemp('ev-gps-load');
      addTearDown(() => directory.delete(recursive: true));
      final early = GpsSample(
        recordedAt: DateTime(2027, 1, 2, 9, 30),
        latitude: 30.1,
        longitude: 120.1,
        altitudeM: 10,
      );
      final middle = GpsSample(
        recordedAt: DateTime(2027, 1, 2, 9, 30, 30),
        latitude: 30.15,
        longitude: 120.15,
      );
      final late = GpsSample(
        recordedAt: DateTime(2027, 1, 2, 9, 31),
        latitude: 30.2,
        longitude: 120.2,
        altitudeM: 12,
      );
      await File('${directory.path}/ev-readonly-gps-2027-01-02.jsonl')
          .writeAsString(
            <String>[
              jsonEncode(late.toJson()),
              'this is not json',
              '',
              '   ',
              jsonEncode(<String, Object?>{
                'time': 'not-a-time',
                'latitude': 30.0,
                'longitude': 120.0,
              }),
              jsonEncode(<String, Object?>{
                'time': '2027-01-02T01:30:00.000Z',
                'latitude': 91,
                'longitude': 120,
              }),
              '[1, 2, 3]',
              jsonEncode(middle.toJson()),
              jsonEncode(early.toJson()),
            ].join('\n'),
          );
      // Another day's file must not leak into loadDay.
      await File(
        '${directory.path}/ev-readonly-gps-2027-01-03.jsonl',
      ).writeAsString(
        '${jsonEncode(GpsSample(recordedAt: DateTime(2027, 1, 3, 9), latitude: 31, longitude: 121).toJson())}\n',
      );

      final store = GpsTrackStore(
        directoryResolver: () async => directory.path,
        clock: () => DateTime(2027, 1, 2, 17, 30),
      );
      final loaded = await store.loadDay(DateTime(2027, 1, 2));

      expect(loaded, hasLength(3));
      expect(
        loaded.map((s) => s.recordedAt.microsecondsSinceEpoch).toList(),
        <int>[
          early.recordedAt.microsecondsSinceEpoch,
          middle.recordedAt.microsecondsSinceEpoch,
          late.recordedAt.microsecondsSinceEpoch,
        ],
      );
      expect(loaded.map((s) => s.latitude).toList(), <double>[
        30.1,
        30.15,
        30.2,
      ]);
      expect(loaded.last.altitudeM, 12);
      expect(loaded.last.toJson(), late.toJson());
    });

    test(
      'returns an empty list when the file or directory is missing',
      () async {
        final directory = await Directory.systemTemp.createTemp('ev-gps-empty');
        addTearDown(() => directory.delete(recursive: true));
        final store = GpsTrackStore(
          directoryResolver: () async => directory.path,
          clock: () => DateTime(2027, 1, 2, 17, 30),
        );
        expect(await store.loadDay(DateTime(2027, 1, 2)), isEmpty);

        final noDirectory = GpsTrackStore(directoryResolver: () async => null);
        expect(await noDirectory.loadDay(DateTime(2027, 1, 2)), isEmpty);
      },
    );

    test('waits for queued appends before reading', () async {
      final directory = await Directory.systemTemp.createTemp('ev-gps-queue');
      addTearDown(() => directory.delete(recursive: true));
      final store = GpsTrackStore(
        directoryResolver: () async => directory.path,
        clock: () => DateTime(2027, 1, 2, 17, 30),
      );
      final sample = GpsSample(
        recordedAt: DateTime(2027, 1, 2, 17, 30),
        latitude: 30.5,
        longitude: 120.5,
      );

      // Deliberately do not await the append: loadDay must wait for it.
      final pending = store.append(sample);
      final loaded = await store.loadDay(DateTime(2027, 1, 2));
      await pending;

      expect(loaded, hasLength(1));
      expect(loaded.single.latitude, 30.5);
    });

    test('uses only the local calendar day in the filename', () async {
      final directory = await Directory.systemTemp.createTemp('ev-gps-name');
      addTearDown(() => directory.delete(recursive: true));
      await File(
        '${directory.path}/ev-readonly-gps-2027-01-09.jsonl',
      ).writeAsString(
        '${jsonEncode(GpsSample(recordedAt: DateTime(2027, 1, 9, 8), latitude: 30, longitude: 120).toJson())}\n',
      );
      final store = GpsTrackStore(
        directoryResolver: () async => directory.path,
        clock: () => DateTime(2027, 1, 9, 17, 30),
      );
      final loaded = await store.loadDay(DateTime(2027, 1, 9, 23, 59));
      expect(loaded, hasLength(1));
      expect(await store.loadDay(DateTime(2027, 1, 10)), isEmpty);
    });
  });

  group('GpsTrackStore.loadRange', () {
    late Directory directory;
    late GpsTrackStore store;
    final day2 = <GpsSample>[
      GpsSample(
        recordedAt: DateTime(2027, 1, 2, 9),
        latitude: 30.01,
        longitude: 120.01,
      ),
      GpsSample(
        recordedAt: DateTime(2027, 1, 2, 10),
        latitude: 30.02,
        longitude: 120.02,
      ),
      GpsSample(
        recordedAt: DateTime(2027, 1, 2, 11),
        latitude: 30.03,
        longitude: 120.03,
      ),
    ];
    final day3 = <GpsSample>[
      GpsSample(
        recordedAt: DateTime(2027, 1, 3, 9),
        latitude: 30.04,
        longitude: 120.04,
      ),
      GpsSample(
        recordedAt: DateTime(2027, 1, 3, 10),
        latitude: 30.05,
        longitude: 120.05,
      ),
    ];

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('ev-gps-range');
      store = GpsTrackStore(
        directoryResolver: () async => directory.path,
        clock: () => DateTime(2027, 1, 3, 17, 30),
      );
      await _writeDayFile(directory, '2027-01-02', day2);
      await _writeDayFile(directory, '2027-01-03', day3);
      await _writeDayFile(directory, '2027-01-05', <GpsSample>[
        GpsSample(
          recordedAt: DateTime(2027, 1, 5, 9),
          latitude: 30.06,
          longitude: 120.06,
        ),
      ]);
    });

    tearDown(() async {
      await directory.delete(recursive: true);
    });

    test('filters a single day inclusively at both endpoints', () async {
      final loaded = await store.loadRange(
        DateTime(2027, 1, 2, 9),
        DateTime(2027, 1, 2, 10),
      );
      expect(loaded.map((s) => s.latitude).toList(), <double>[30.01, 30.02]);
    });

    test('reads every day file touched by the range', () async {
      final loaded = await store.loadRange(
        DateTime(2027, 1, 2, 10),
        DateTime(2027, 1, 3, 9),
      );
      expect(loaded.map((s) => s.latitude).toList(), <double>[
        30.02,
        30.03,
        30.04,
      ]);
      expect(
        loaded.map((s) => s.recordedAt.microsecondsSinceEpoch).toList(),
        <int>[
          day2[1].recordedAt.microsecondsSinceEpoch,
          day2[2].recordedAt.microsecondsSinceEpoch,
          day3[0].recordedAt.microsecondsSinceEpoch,
        ],
      );
    });

    test('skips missing days and excludes samples outside the range', () async {
      final loaded = await store.loadRange(
        DateTime(2027, 1, 4),
        DateTime(2027, 1, 5, 8),
      );
      expect(loaded, isEmpty);

      final onlyDay5 = await store.loadRange(
        DateTime(2027, 1, 4),
        DateTime(2027, 1, 5, 23, 59),
      );
      expect(onlyDay5.map((s) => s.latitude).toList(), <double>[30.06]);
    });

    test('returns an empty list when start is after end', () async {
      final loaded = await store.loadRange(
        DateTime(2027, 1, 3, 10),
        DateTime(2027, 1, 3, 9),
      );
      expect(loaded, isEmpty);
    });

    test('returns an empty list without a directory', () async {
      final store = GpsTrackStore(directoryResolver: () async => null);
      final loaded = await store.loadRange(
        DateTime(2027, 1, 2),
        DateTime(2027, 1, 3, 23, 59),
      );
      expect(loaded, isEmpty);
    });
  });
}

Future<void> _writeDayFile(
  Directory directory,
  String dayKey,
  List<GpsSample> samples,
) async {
  await File('${directory.path}/ev-readonly-gps-$dayKey.jsonl')
      .writeAsString(samples.map((s) => '${jsonEncode(s.toJson())}\n').join());
}
