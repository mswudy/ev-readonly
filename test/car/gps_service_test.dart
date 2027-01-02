import 'dart:async';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GeolocatorPlatform original;
  late _FakeGeolocator fake;
  late Directory directory;
  late GpsTrackStore store;
  late GpsService gps;

  setUp(() async {
    original = GeolocatorPlatform.instance;
    fake = _FakeGeolocator();
    GeolocatorPlatform.instance = fake;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
    directory = await Directory.systemTemp.createTemp('ev-gps-service-test');
    store = GpsTrackStore(
      directoryResolver: () async => directory.path,
      clock: () => DateTime(2027, 1, 2, 17, 30),
    );
    gps = GpsService(trackStore: store);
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
      Position(
        latitude: 30.123456,
        longitude: 120.654321,
        timestamp: DateTime.utc(2027, 1, 2, 9, 30, 15),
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
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final files = directory.listSync().whereType<File>().toList();
    expect(files, hasLength(1));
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
        Position(
          latitude: 30.1,
          longitude: 120.2,
          timestamp: DateTime.utc(2027, 1, 2, 9, 30, 15),
          accuracy: 5,
          altitude: 21,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
          hasAltitude: true,
          hasAccuracy: true,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      await gps.suspendForBackgroundIdle();
      expect(gps.pausedForIdle, isTrue);
      expect(gps.active, isFalse);
      expect(gps.enabled, isTrue);

      await gps.resumeAfterBackgroundIdle();
      expect(gps.pausedForIdle, isFalse);
      expect(gps.state, GpsState.waiting);
    },
  );
}
