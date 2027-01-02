import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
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
  double altitude = 21,
  double altitudeAccuracy = 0,
  bool hasAltitudeAccuracy = false,
}) {
  return Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: timestamp,
    accuracy: 5,
    altitude: altitude,
    altitudeAccuracy: altitudeAccuracy,
    heading: 90,
    headingAccuracy: 0,
    speed: 5,
    speedAccuracy: 0,
    hasAccuracy: true,
    hasAltitude: true,
    hasAltitudeAccuracy: hasAltitudeAccuracy,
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
    // Wait for any queued track append before deleting the temp directory
    // (Windows refuses to delete a file that is still being written).
    await store.loadDay(now);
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

  test(
    'GPS altitude spikes are smoothed and the smoothed value is saved',
    () async {
      await gps.start();
      await gps.setEnabled(true);

      for (var i = 0; i < 5; i++) {
        fake.positions.add(
          _position(
            latitude: 30.0 + i * 0.0001,
            longitude: 120.0 + i * 0.0001,
            timestamp: now.add(Duration(seconds: i)),
            altitude: 21,
          ),
        );
      }
      await _waitUntil(
        () => gps.todaySamples.length == 5,
        reason: 'five fixes',
      );
      expect(gps.altitudeText, '约 21 m');

      // One wild +100 m spike must not reach the display or the saved track.
      fake.positions.add(
        _position(
          latitude: 30.0006,
          longitude: 120.0006,
          timestamp: now.add(const Duration(seconds: 6)),
          altitude: 121,
        ),
      );
      await _waitUntil(() => gps.todaySamples.length == 6, reason: 'spike fix');
      expect(gps.altitudeText, '约 21 m');
      expect(gps.todaySamples.last.altitudeM, closeTo(21, 0.01));

      // A sustained new height is followed (the filter is not stuck at 21).
      for (var i = 0; i < 10; i++) {
        fake.positions.add(
          _position(
            latitude: 30.001 + i * 0.0001,
            longitude: 120.001 + i * 0.0001,
            timestamp: now.add(Duration(seconds: 10 + i)),
            altitude: 80,
          ),
        );
      }
      await _waitUntil(
        () => gps.todaySamples.length == 16,
        reason: 'sustained climb fixes',
      );
      expect(gps.altitudeText, isNot('约 21 m'));
      final climbed = gps.todaySamples.last.altitudeM!;
      expect(climbed, greaterThan(70));
      expect(climbed, lessThanOrEqualTo(80));
    },
  );

  test('GPS fixes with poor vertical accuracy are ignored', () async {
    await gps.start();
    await gps.setEnabled(true);
    fake.positions.add(
      _position(latitude: 30.0, longitude: 120.0, timestamp: now, altitude: 21),
    );
    await _waitUntil(() => gps.active, reason: 'first fix');
    expect(gps.altitudeText, '约 21 m');

    // Vertical accuracy 80 m (> 40 m limit): the 121 m reading is discarded.
    fake.positions.add(
      _position(
        latitude: 30.0001,
        longitude: 120.0001,
        timestamp: now.add(const Duration(seconds: 1)),
        altitude: 121,
        altitudeAccuracy: 80,
        hasAltitudeAccuracy: true,
      ),
    );
    await _waitUntil(
      () => gps.todaySamples.length == 2,
      reason: 'poor vertical fix',
    );
    expect(gps.altitudeText, '约 21 m');
    expect(gps.todaySamples.last.altitudeM, closeTo(21, 0.01));
  });

  test(
    'barometer readings drive altitude with GPS as the absolute anchor',
    () async {
      final pressure = StreamController<double>.broadcast();
      final baroGps = GpsService(
        initiallyEnabled: true,
        trackStore: store,
        clock: () => now,
        useBarometer: true,
        pressureStream: pressure.stream,
      );
      addTearDown(() async {
        baroGps.dispose();
        await pressure.close();
      });
      await baroGps.start();
      fake.positions.add(
        _position(
          latitude: 30.123456,
          longitude: 120.654321,
          timestamp: now,
          altitude: 21,
        ),
      );
      await _waitUntil(() => baroGps.active, reason: 'barometer gps active');
      expect(baroGps.altitudeText, '约 21 m');
      expect(baroGps.barometerActive, isFalse);

      pressure.add(1000);
      await _waitUntil(
        () => baroGps.barometerActive,
        reason: 'barometer anchored',
      );
      expect(baroGps.altitudeText, '约 21 m');

      // 1000 -> 995 hPa is about +42 m. Real readings arrive at several Hz, so
      // change the pressure in 0.1 hPa steps and then hold at 995 hPa.
      for (var i = 1; i <= 50; i++) {
        pressure.add(1000 - i * 0.1);
      }
      for (var i = 0; i < 20; i++) {
        pressure.add(995);
      }
      await _waitUntil(
        () => baroGps.altitudeText == '约 63 m',
        reason: 'pressure drop raises altitude',
      );
      expect(baroGps.barometerActive, isTrue);

      // Turning GPS off clears the altitude and the barometer subscription.
      await baroGps.setEnabled(false);
      expect(baroGps.barometerActive, isFalse);
      expect(baroGps.altitudeText, '--');
      pressure.add(990);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(baroGps.altitudeText, '--');
    },
  );

  test(
    'a phone without a barometer logs once and falls back to filtered GPS',
    () async {
      final baroGps = GpsService(
        initiallyEnabled: true,
        trackStore: store,
        clock: () => now,
        useBarometer: true,
        pressureStream: Stream<double>.error(
          PlatformException(code: 'NO_SENSOR', message: 'Sensor not found'),
        ),
      );
      addTearDown(baroGps.dispose);
      await baroGps.start();
      fake.positions.add(
        _position(
          latitude: 30.123456,
          longitude: 120.654321,
          timestamp: now,
          altitude: 21,
        ),
      );
      await _waitUntil(
        () => baroGps.active,
        reason: 'gps active without barometer',
      );
      await _waitUntil(
        () => TestLog.instance.allText.contains('气压计不可用（无气压传感器）'),
        reason: 'barometer unavailable log',
      );
      expect(baroGps.barometerActive, isFalse);
      expect(baroGps.altitudeText, '约 21 m');
    },
  );
}
