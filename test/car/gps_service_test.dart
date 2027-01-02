import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/car/gps_service.dart';
import 'package:evreadonly/car/gps_track.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

class _FakeGeolocator extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission requestResult = LocationPermission.whileInUse;
  final StreamController<Position> positions =
      StreamController<Position>.broadcast();

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    permission = requestResult;
    return permission;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    return positions.stream;
  }
}

Position _position({
  required double latitude,
  required double longitude,
  required DateTime timestamp,
}) {
  return Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: timestamp,
    accuracy: 5,
    altitude: 21,
    altitudeAccuracy: 0,
    heading: 90,
    headingAccuracy: 0,
    speed: 5,
    speedAccuracy: 0,
    hasAccuracy: true,
    hasAltitude: true,
    hasHeading: true,
    hasSpeed: true,
  );
}

String _dayFileName(DateTime localDay) {
  String two(int value) => value.toString().padLeft(2, '0');
  return 'ev-readonly-gps-${localDay.year}-${two(localDay.month)}-${two(localDay.day)}.jsonl';
}

Future<void> _writeDayFile(
  Directory directory,
  DateTime localDay,
  List<GpsSample> samples,
) async {
  await File('${directory.path}/${_dayFileName(localDay)}')
      .writeAsString(samples.map((s) => '${jsonEncode(s.toJson())}\n').join());
}

Future<void> _waitUntil(
  bool Function() condition, {
  String reason = 'condition',
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for $reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GeolocatorPlatform original;
  late _FakeGeolocator fake;
  late Directory directory;
  late GpsTrackStore store;
  late GpsService gps;
  late DateTime now;

  setUp(() async {
    original = GeolocatorPlatform.instance;
    fake = _FakeGeolocator();
    GeolocatorPlatform.instance = fake;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
    directory = await Directory.systemTemp.createTemp('ev-gps-service-test');
    now = DateTime(2027, 1, 2, 17, 30);
    store = GpsTrackStore(
      directoryResolver: () async => directory.path,
      clock: () => now,
    );
    gps = GpsService(trackStore: store, clock: () => now);
  });

  tearDown(() async {
    gps.dispose();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    GeolocatorPlatform.instance = original;
    await fake.positions.close();
    await directory.delete(recursive: true);
  });

  test('saves a local sample and never logs the coordinates', () async {
    await gps.start();
    await gps.setEnabled(true);
    expect(gps.permissionGranted, isTrue);
    expect(gps.backgroundGranted, isFalse);

    fake.positions.add(
      _position(
        latitude: 30.123456,
        longitude: 120.654321,
        timestamp: now.add(const Duration(seconds: 5)),
      ),
    );
    await _waitUntil(
      () => gps.todaySamples.any((s) => s.latitude == 30.123456),
      reason: 'live sample',
    );

    final files = directory.listSync().whereType<File>().toList();
    expect(files, hasLength(1));
    expect(files.single.path, endsWith('ev-readonly-gps-2027-01-02.jsonl'));
    final line = await files.single.readAsLines();
    expect(line, hasLength(1));
    expect(line.single, contains('30.123456'));
    expect(line.single, contains('120.654321'));
    expect(TestLog.instance.allText, isNot(contains('30.123456')));
    expect(TestLog.instance.allText, isNot(contains('120.654321')));
  });

  test('requests always permission and reports background access', () async {
    await gps.start();
    await gps.setEnabled(true);
    fake.requestResult = LocationPermission.always;
    expect(await gps.requestBackgroundPermission(), isTrue);
    expect(gps.backgroundGranted, isTrue);
  });

  test(
    'background auto-stop pauses the stream and foreground resumes it',
    () async {
      await gps.start();
      await gps.setEnabled(true);
      fake.positions.add(
        _position(
          latitude: 30.1,
          longitude: 120.2,
          timestamp: now.add(const Duration(seconds: 5)),
        ),
      );
      await _waitUntil(
        () => gps.todaySamples.isNotEmpty,
        reason: 'live sample',
      );

      await gps.suspendForBackgroundIdle();
      expect(gps.pausedForIdle, isTrue);
      expect(gps.active, isFalse);
      expect(gps.enabled, isTrue);
      // Suspending the stream keeps the loaded track visible.
      expect(gps.todaySamples, isNotEmpty);

      await gps.resumeAfterBackgroundIdle();
      expect(gps.pausedForIdle, isFalse);
      expect(gps.state, GpsState.waiting);
    },
  );

  test(
    'start loads today\'s samples from disk even while GPS is off',
    () async {
      final first = GpsSample(
        recordedAt: DateTime(2027, 1, 2, 8),
        latitude: 30.01,
        longitude: 120.01,
      );
      final second = GpsSample(
        recordedAt: DateTime(2027, 1, 2, 9),
        latitude: 30.02,
        longitude: 120.02,
      );
      await _writeDayFile(directory, DateTime(2027, 1, 2), [second, first]);
      // Yesterday's file must not be loaded for today.
      await _writeDayFile(directory, DateTime(2027, 1, 1), [
        GpsSample(
          recordedAt: DateTime(2027, 1, 1, 9),
          latitude: 30.99,
          longitude: 120.99,
        ),
      ]);

      await gps.start();

      expect(gps.enabled, isFalse);
      expect(gps.state, GpsState.off);
      expect(gps.todaySamples.map((s) => s.latitude).toList(), <double>[
        30.01,
        30.02,
      ]);
      expect(TestLog.instance.allText, isNot(contains('30.01')));
      expect(TestLog.instance.allText, isNot(contains('120.01')));
    },
  );

  test(
    'live fixes are appended to loaded history and survive a reload',
    () async {
      final loaded = <GpsSample>[
        GpsSample(
          recordedAt: DateTime(2027, 1, 2, 8),
          latitude: 30.01,
          longitude: 120.01,
        ),
        GpsSample(
          recordedAt: DateTime(2027, 1, 2, 8, 1),
          latitude: 30.02,
          longitude: 120.02,
        ),
      ];
      await _writeDayFile(directory, DateTime(2027, 1, 2), loaded);
      await gps.start();
      await gps.setEnabled(true);
      expect(gps.todaySamples, hasLength(2));

      fake.positions.add(
        _position(
          latitude: 30.03,
          longitude: 120.03,
          timestamp: DateTime(2027, 1, 2, 17, 31),
        ),
      );
      await _waitUntil(
        () => gps.todaySamples.length == 3,
        reason: 'live append',
      );

      final samples = gps.todaySamples;
      expect(samples.map((s) => s.latitude).toList(), <double>[
        30.01,
        30.02,
        30.03,
      ]);
      expect(samples.last.recordedAt, DateTime(2027, 1, 2, 17, 31));

      // The live fix was also written locally.
      final lines = await File(
        '${directory.path}/ev-readonly-gps-2027-01-02.jsonl',
      ).readAsLines();
      expect(lines, hasLength(3));

      // Reloading reads the same three fixes from disk; the live copy is not
      // duplicated.
      await gps.reloadTodaySamples();
      expect(gps.todaySamples, hasLength(3));
      expect(gps.todaySamples.map((s) => s.latitude).toList(), <double>[
        30.01,
        30.02,
        30.03,
      ]);
      expect(TestLog.instance.allText, isNot(contains('30.03')));
    },
  );

  test(
    'reloadTodaySamples picks up a new day and drops stale samples',
    () async {
      await _writeDayFile(directory, DateTime(2027, 1, 2), [
        GpsSample(
          recordedAt: DateTime(2027, 1, 2, 9),
          latitude: 30.01,
          longitude: 120.01,
        ),
      ]);
      await _writeDayFile(directory, DateTime(2027, 1, 3), [
        GpsSample(
          recordedAt: DateTime(2027, 1, 3, 8),
          latitude: 31.01,
          longitude: 121.01,
        ),
        GpsSample(
          recordedAt: DateTime(2027, 1, 3, 8, 1),
          latitude: 31.02,
          longitude: 121.02,
        ),
      ]);
      now = DateTime(2027, 1, 2, 23, 59);
      await gps.start();
      expect(gps.todaySamples.map((s) => s.latitude).toList(), <double>[30.01]);

      now = DateTime(2027, 1, 3, 8, 5);
      await gps.reloadTodaySamples();

      expect(gps.todaySamples.map((s) => s.latitude).toList(), <double>[
        31.01,
        31.02,
      ]);
    },
  );

  test(
    'date rollover while running reloads the new day and merges a live fix',
    () async {
      await _writeDayFile(directory, DateTime(2027, 1, 2), [
        GpsSample(
          recordedAt: DateTime(2027, 1, 2, 23, 50),
          latitude: 30.01,
          longitude: 120.01,
        ),
      ]);
      now = DateTime(2027, 1, 2, 23, 59);
      await gps.start();
      await gps.setEnabled(true);
      expect(gps.todaySamples, hasLength(1));

      // The new day's file already has one fix on disk.
      await _writeDayFile(directory, DateTime(2027, 1, 3), [
        GpsSample(
          recordedAt: DateTime(2027, 1, 3, 8),
          latitude: 31.01,
          longitude: 121.01,
        ),
      ]);
      now = DateTime(2027, 1, 3, 8, 5);

      // A live fix right after midnight rolls the day over and triggers the
      // background reload of the new day's file.
      fake.positions.add(
        _position(latitude: 31.03, longitude: 121.03, timestamp: now),
      );
      await _waitUntil(
        () =>
            gps.todaySamples.length == 2 &&
            gps.todaySamples.last.latitude == 31.03,
        reason: 'new day file merge',
      );

      expect(gps.todaySamples.map((s) => s.latitude).toList(), <double>[
        31.01,
        31.03,
      ]);
      expect(
        gps.todaySamples.any((s) => s.latitude == 30.01),
        isFalse,
        reason: 'yesterday\'s samples are dropped',
      );
    },
  );

  test(
    'accessing todaySamples after midnight reloads the new day file',
    () async {
      await _writeDayFile(directory, DateTime(2027, 1, 2), [
        GpsSample(
          recordedAt: DateTime(2027, 1, 2, 9),
          latitude: 30.01,
          longitude: 120.01,
        ),
      ]);
      now = DateTime(2027, 1, 2, 23, 59);
      await gps.start();
      expect(gps.todaySamples, hasLength(1));

      await _writeDayFile(directory, DateTime(2027, 1, 3), [
        GpsSample(
          recordedAt: DateTime(2027, 1, 3, 8),
          latitude: 31.01,
          longitude: 121.01,
        ),
      ]);
      now = DateTime(2027, 1, 3, 8, 5);

      // The getter drops stale data immediately and loads the new day async.
      expect(gps.todaySamples, isEmpty);
      await _waitUntil(
        () => gps.todaySamples.length == 1,
        reason: 'new day load',
      );
      expect(gps.todaySamples.single.latitude, 31.01);
    },
  );

  test('start is idempotent and does not duplicate loaded samples', () async {
    await _writeDayFile(directory, DateTime(2027, 1, 2), [
      GpsSample(
        recordedAt: DateTime(2027, 1, 2, 8),
        latitude: 30.01,
        longitude: 120.01,
      ),
      GpsSample(
        recordedAt: DateTime(2027, 1, 2, 9),
        latitude: 30.02,
        longitude: 120.02,
      ),
    ]);
    await gps.start();
    await gps.start();
    await gps.reloadTodaySamples();
    expect(gps.todaySamples, hasLength(2));
  });
}
