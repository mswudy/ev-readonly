import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'package:evreadonly/car/gps_sample_store.dart';
import 'package:evreadonly/car/gps_service.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

Position _fix({DateTime? at, double lat = 31.2304, double lon = 121.4737}) =>
    Position(
      latitude: lat,
      longitude: lon,
      timestamp: at ?? DateTime.utc(2027, 1, 2, 9, 30),
      accuracy: 5.5,
      altitude: 13.0,
      altitudeAccuracy: 3.0,
      heading: 172.0,
      headingAccuracy: 10.0,
      speed: 5.0,
      speedAccuracy: 0.5,
      hasAccuracy: true,
      hasAltitude: true,
      hasHeading: true,
      hasSpeed: true,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('ev-gps-test-');
    await TestLog.instance.clear();
  });

  tearDown(() async {
    try {
      await temp.delete(recursive: true);
    } catch (_) {}
  });

  test('gpsLocationSettings enables background delivery only when asked', () {
    final foreground = gpsLocationSettings(isIOS: true) as AppleSettings;
    expect(foreground.allowBackgroundLocationUpdates, isFalse);
    expect(foreground.showBackgroundLocationIndicator, isFalse);

    final background =
        gpsLocationSettings(isIOS: true, background: true) as AppleSettings;
    expect(background.allowBackgroundLocationUpdates, isTrue);
    expect(background.showBackgroundLocationIndicator, isTrue);
    expect(background.pauseLocationUpdatesAutomatically, isFalse);

    final android = gpsLocationSettings(isIOS: false, background: true);
    expect(android, isA<AndroidSettings>());
    expect((android as AndroidSettings).forceLocationManager, isTrue);
  });

  test('a position becomes a local-only sample with every required field', () {
    final sample = GpsSample.fromPosition(_fix());
    final json = sample.toJson();
    expect(json['t'], '2027-01-02T09:30:00.000Z');
    expect(json['lat'], 31.2304);
    expect(json['lon'], 121.4737);
    expect(json['speedKmh'], closeTo(18.0, 1e-9));
    expect(json['headingDeg'], 172.0);
    expect(json['altitudeM'], 13.0);
    expect(json['accuracyM'], 5.5);
  });

  test(
    'the store appends JSON lines per local day and never touches the diary',
    () async {
      final store = GpsSampleStore(
        resolveDocumentsDirectory: () async => temp.path,
      );
      final first = DateTime(2027, 1, 2, 9, 30);
      final second = DateTime(2027, 1, 2, 9, 31);
      final nextDay = DateTime(2027, 1, 3, 0, 30);
      final path = await store.append(GpsSample.fromPosition(_fix(at: first)));
      expect(path, isNotNull);
      await store.append(GpsSample.fromPosition(_fix(at: second)));
      await store.append(GpsSample.fromPosition(_fix(at: nextDay)));

      final dir = Directory('${temp.path}${Platform.pathSeparator}gps-samples');
      final files = dir.listSync().whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      expect(files, hasLength(2));
      final day1 = files.firstWhere(
        (f) => f.path.endsWith('gps-samples-2027-01-02.jsonl'),
      );
      final lines = await day1.readAsLines();
      expect(lines, hasLength(2));
      final decoded = jsonDecode(lines.first) as Map<String, dynamic>;
      expect(decoded['lat'], 31.2304);
      expect(decoded['lon'], 121.4737);
      expect(decoded['speedKmh'], closeTo(18.0, 1e-9));
      // The uploaded test diary is untouched: no coordinates in it.
      expect(TestLog.instance.allText, isEmpty);
    },
  );

  test('a missing documents directory is a silent no-op', () async {
    final store = GpsSampleStore(resolveDocumentsDirectory: () async => null);
    expect(await store.append(GpsSample.fromPosition(_fix())), isNull);
  });

  test(
    'GpsService records samples only while iOS background recording is active',
    () async {
      final store = GpsSampleStore(
        resolveDocumentsDirectory: () async => temp.path,
      );
      final service = GpsService(
        initiallyEnabled: true,
        isIOS: true,
        backgroundRecording: true,
        sampleStore: store,
      );
      addTearDown(service.dispose);
      await service.start(); // geolocator plugin is absent in host tests
      expect(service.backgroundGpsEnabled, isTrue);

      service.handlePosition(_fix());
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final dir = Directory('${temp.path}${Platform.pathSeparator}gps-samples');
      expect(dir.existsSync(), isTrue);
      final file = dir.listSync().whereType<File>().first;
      final firstText = await file.readAsString();
      expect(firstText, contains('"lat":31.2304'));
      expect(firstText, contains('"lon":121.4737'));

      // The test diary (which is uploaded) records the fix without coordinates.
      expect(TestLog.instance.allText, contains('定位成功'));
      expect(TestLog.instance.allText, isNot(contains('31.2304')));
      expect(TestLog.instance.allText, isNot(contains('121.4737')));

      // Idle stop pauses background GPS and stops sample writing.
      await service.pauseForIdle();
      expect(service.backgroundGpsEnabled, isFalse);
      expect(service.status, contains('GPS 暂停'));
      service.handlePosition(
        _fix(at: DateTime.utc(2027, 1, 2, 10, 0), lat: 30.123, lon: 120.456),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(await file.readAsString(), isNot(contains('30.123')));

      // Foreground resume: background GPS demand returns and samples continue.
      await service.resumeAfterIdle();
      expect(service.backgroundGpsEnabled, isTrue);
      service.handlePosition(
        _fix(at: DateTime.utc(2027, 1, 2, 10, 1), lat: 30.777, lon: 120.888),
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final resumedText = await file.readAsString();
      expect(resumedText, contains('"lat":30.777'));
      expect(TestLog.instance.allText, isNot(contains('30.777')));

      // Turning background recording off disables background GPS demand too.
      await service.setBackgroundRecording(false);
      expect(service.backgroundGpsEnabled, isFalse);
    },
  );
}
