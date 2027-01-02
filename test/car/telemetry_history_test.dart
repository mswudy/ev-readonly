import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/car/car_telemetry.dart';
import 'package:evreadonly/car/telemetry_history.dart';

import 'fake_car_ble.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TelemetrySample', () {
    test('round-trips every field through JSON', () {
      final sample = TelemetrySample(
        time: DateTime.utc(2027, 1, 2, 9, 30, 15),
        powerW: 1234.5,
        busCurrentA: 15.2,
        busVoltageV: 78.2,
        speedKmh: 42.5,
        socPercent: 63,
        bmsCurrentA: 16.25,
        altitudeM: 21.5,
        controllerTempC: 30.5,
        motorTempC: 35.25,
        rpm: 1000,
      );

      final json = sample.toJson();
      expect(json['time'], '2027-01-02T09:30:15.000Z');
      expect(json['powerW'], 1234.5);
      expect(json['busCurrentA'], 15.2);
      expect(json['busVoltageV'], 78.2);
      expect(json['speedKmh'], 42.5);
      expect(json['socPercent'], 63.0);
      expect(json['bmsCurrentA'], 16.25);
      expect(json['altitudeM'], 21.5);
      expect(json['controllerTempC'], 30.5);
      expect(json['motorTempC'], 35.25);
      expect(json['rpm'], 1000.0);

      final parsed = TelemetrySample.tryParse(json);
      expect(parsed, isNotNull);
      expect(parsed!.toJson(), json);
      expect(parsed.time, sample.time);
      expect(parsed.time.isUtc, isTrue);
    });

    test('nullable fields stay null and non-finite values are dropped', () {
      final minimal = TelemetrySample.tryParse(<String, Object?>{
        'time': '2027-01-02T09:30:15.000Z',
      });
      expect(minimal, isNotNull);
      final json = minimal!.toJson();
      expect(json['powerW'], isNull);
      expect(json['busCurrentA'], isNull);
      expect(json['busVoltageV'], isNull);
      expect(json['speedKmh'], isNull);
      expect(json['socPercent'], isNull);
      expect(json['bmsCurrentA'], isNull);
      expect(json['altitudeM'], isNull);
      expect(json['controllerTempC'], isNull);
      expect(json['motorTempC'], isNull);
      expect(json['rpm'], isNull);

      final nonFinite = TelemetrySample(
        time: DateTime.utc(2027, 1, 2, 9, 30, 15),
        powerW: double.nan,
        busCurrentA: double.infinity,
        altitudeM: double.negativeInfinity,
      );
      // jsonEncode throws on NaN/Infinity, so the sample must sanitize first.
      final encoded = jsonEncode(nonFinite.toJson());
      final decoded = TelemetrySample.tryParse(jsonDecode(encoded));
      expect(decoded, isNotNull);
      expect(decoded!.powerW, isNull);
      expect(decoded.busCurrentA, isNull);
      expect(decoded.altitudeM, isNull);
    });

    test('rejects malformed payloads and ignores wrongly typed fields', () {
      expect(TelemetrySample.tryParse(null), isNull);
      expect(TelemetrySample.tryParse('not a map'), isNull);
      expect(TelemetrySample.tryParse(<Object?>[]), isNull);
      expect(TelemetrySample.tryParse(<String, Object?>{}), isNull);
      expect(
        TelemetrySample.tryParse(<String, Object?>{'time': 'not-a-date'}),
        isNull,
      );
      expect(
        TelemetrySample.tryParse(<String, Object?>{'time': 12345}),
        isNull,
      );

      final partial = TelemetrySample.tryParse(<String, Object?>{
        'time': '2027-01-02T09:30:15.000Z',
        'powerW': 'oops',
        'busCurrentA': true,
        'altitudeM': 12.5,
      });
      expect(partial, isNotNull);
      expect(partial!.powerW, isNull);
      expect(partial.busCurrentA, isNull);
      expect(partial.altitudeM, 12.5);
    });
  });

  group('TelemetryHistoryStore', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('ev-telemetry-test');
    });

    tearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    TelemetryHistoryStore storeAt(DateTime now) => TelemetryHistoryStore(
      directoryResolver: () async => directory.path,
      clock: () => now,
    );

    test('appends one JSON line per sample to a daily file', () async {
      final store = storeAt(DateTime(2027, 1, 2, 17, 30));
      final first = TelemetrySample(
        time: DateTime(2027, 1, 2, 9, 30, 15),
        powerW: 100,
        busCurrentA: 1.5,
        altitudeM: 10,
      );
      final second = TelemetrySample(
        time: DateTime(2027, 1, 2, 9, 30, 16),
        powerW: 200,
        busCurrentA: 2.5,
        altitudeM: 11,
      );
      final nextDay = TelemetrySample(
        time: DateTime(2027, 1, 3, 0, 0, 0),
        powerW: 300,
      );

      await store.append(first);
      await store.append(second);
      await store.append(nextDay);

      final names =
          directory
              .listSync()
              .whereType<File>()
              .map((file) => file.uri.pathSegments.last)
              .toList()
            ..sort();
      expect(names, <String>[
        'ev-readonly-telemetry-2027-01-02.jsonl',
        'ev-readonly-telemetry-2027-01-03.jsonl',
      ]);

      final dayFile = File(
        '${directory.path}/ev-readonly-telemetry-2027-01-02.jsonl',
      );
      final lines = (await dayFile.readAsString()).split('\n');
      expect(lines.where((line) => line.trim().isNotEmpty), hasLength(2));
      expect(jsonDecode(lines[0])['powerW'], 100.0);

      final loaded = await store.loadDay(DateTime(2027, 1, 2, 12));
      expect(loaded.map((sample) => sample.powerW), <double>[100, 200]);
      expect(loaded.first.altitudeM, 10);
      expect(loaded.last.busCurrentA, 2.5);
      // JSON stores UTC instants; compare them in the local zone.
      expect(loaded.first.time.toLocal(), DateTime(2027, 1, 2, 9, 30, 15));
    });

    test('loadDay defaults to the injected clock and returns [] when missing', () async {
      final store = storeAt(DateTime(2027, 1, 2, 23, 59));
      await store.append(
        TelemetrySample(
          time: DateTime(2027, 1, 2, 23, 58),
          powerW: 42,
        ),
      );

      final today = await store.loadDay();
      expect(today.map((sample) => sample.powerW), <double>[42]);
      expect(await store.loadDay(DateTime(2027, 1, 4)), isEmpty);
    });

    test('skips blank, malformed and time-less lines', () async {
      final store = storeAt(DateTime(2027, 1, 2, 12));
      final file = File(
        '${directory.path}/ev-readonly-telemetry-2027-01-02.jsonl',
      );
      await file.writeAsString(
        <String>[
          '{"time":"2027-01-02T09:00:00.000Z","powerW":100}',
          'not json at all',
          '',
          '   ',
          '{"time":"broken"}',
          '{"powerW":999}',
          '[1,2,3]',
          '{"time":"2027-01-02T09:00:01.000Z","powerW":"oops"}',
          '{"time":"2027-01-02T09:00:02.000Z","powerW":300,"busCurrentA":5.5}',
        ].join('\n'),
      );

      final loaded = await store.loadDay(DateTime(2027, 1, 2));
      expect(loaded, hasLength(3));
      expect(loaded.map((sample) => sample.powerW), <double?>[100, null, 300]);
      expect(loaded.last.busCurrentA, 5.5);
    });

    test('loadRange filters an inclusive start / exclusive end across days', () async {
      final store = storeAt(DateTime(2027, 1, 3, 12));
      final times = <DateTime>[
        DateTime(2027, 1, 2, 23, 59, 59),
        DateTime(2027, 1, 3, 0, 0, 0),
        DateTime(2027, 1, 3, 0, 0, 1),
        DateTime(2027, 1, 3, 0, 0, 2),
        DateTime(2027, 1, 3, 0, 0, 3),
      ];
      for (var i = 0; i < times.length; i++) {
        await store.append(
          TelemetrySample(time: times[i], powerW: i * 100.0),
        );
      }

      final window = await store.loadRange(
        DateTime(2027, 1, 3),
        DateTime(2027, 1, 3, 0, 0, 3),
      );
      expect(
        window.map((sample) => sample.powerW),
        <double>[100, 200, 300],
      );

      final all = await store.loadRange(
        DateTime(2027, 1, 2, 23, 59, 59),
        DateTime(2027, 1, 4),
      );
      expect(all, hasLength(5));
      expect(
        all.map((sample) => sample.time.toLocal()).toList(),
        times,
      );

      expect(
        await store.loadRange(
          DateTime(2027, 1, 3),
          DateTime(2027, 1, 3),
        ),
        isEmpty,
      );
      expect(
        await store.loadRange(
          DateTime(2027, 1, 4),
          DateTime(2027, 1, 3),
        ),
        isEmpty,
      );
    });

    test('is a quiet no-op when no directory is available', () async {
      final store = TelemetryHistoryStore(
        directoryResolver: () async => null,
        clock: () => DateTime(2027, 1, 2),
      );
      await store.append(
        TelemetrySample(time: DateTime(2027, 1, 2, 9), powerW: 1),
      );
      expect(await store.loadDay(), isEmpty);
      expect(
        await store.loadRange(DateTime(2027, 1, 1), DateTime(2027, 1, 3)),
        isEmpty,
      );
    });

    test('is a quiet no-op when the directory is blank', () async {
      final store = TelemetryHistoryStore(
        directoryResolver: () async => '   ',
        clock: () => DateTime(2027, 1, 2),
      );
      await store.append(
        TelemetrySample(time: DateTime(2027, 1, 2, 9), powerW: 1),
      );
      expect(await store.loadDay(), isEmpty);
    });
  });

  group('TelemetryRecorder', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp(
        'ev-telemetry-recorder',
      );
    });

    tearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    test('manual tick samples once per second and persists to the store', () async {
      var now = DateTime(2027, 1, 2, 10, 0, 0);
      final store = TelemetryHistoryStore(
        directoryResolver: () async => directory.path,
        clock: () => now,
      );
      final ble = FakeCarBle(
        bms: sampleBms(updatedAt: now),
        controller: sampleController(updatedAt: now),
      );
      final recorder = TelemetryRecorder(
        telemetryProvider: () => CarTelemetry.from(
          ble: ble,
          wheelCircumferenceMm: 1402,
          now: now,
        ),
        altitudeProvider: () => 21.5,
        store: store,
        autoTick: false,
        clock: () => now,
      );
      addTearDown(recorder.dispose);
      await recorder.start();

      final ticks = <DateTime>[];
      for (var i = 0; i < 5; i++) {
        now = now.add(const Duration(seconds: 1));
        ble.bmsValue = sampleBms(updatedAt: now);
        ble.controllerValue = sampleController(updatedAt: now);
        await recorder.tick();
        ticks.add(now);
      }

      expect(recorder.todaySamples, hasLength(5));
      expect(
        recorder.todaySamples.map((sample) => sample.time).toList(),
        ticks,
      );
      final first = recorder.todaySamples.first;
      // 78.5 V × 10 A from the fresh BMS → 785 W.
      expect(first.powerW, closeTo(785, 0.001));
      expect(first.busCurrentA, 5);
      expect(first.busVoltageV, 78.2);
      expect(first.speedKmh, closeTo(84.12, 0.02));
      expect(first.socPercent, 63);
      expect(first.bmsCurrentA, 10);
      expect(first.altitudeM, 21.5);
      expect(first.controllerTempC, 30);
      expect(first.motorTempC, 35);
      expect(first.rpm, 1000);

      final loaded = await store.loadDay(DateTime(2027, 1, 2));
      expect(loaded, hasLength(5));
      expect(loaded.last.powerW, closeTo(785, 0.001));
      expect(loaded.last.altitudeM, 21.5);
    });

    test('records null fields when links have no fresh data', () async {
      var now = DateTime(2027, 1, 2, 10, 0, 0);
      final ble = FakeCarBle();
      final recorder = TelemetryRecorder(
        telemetryProvider: () => CarTelemetry.from(
          ble: ble,
          wheelCircumferenceMm: 1402,
          now: now,
        ),
        store: TelemetryHistoryStore(directoryResolver: () async => null),
        autoTick: false,
        clock: () => now,
      );
      addTearDown(recorder.dispose);
      await recorder.start();
      now = now.add(const Duration(seconds: 1));
      await recorder.tick();

      final sample = recorder.todaySamples.single;
      expect(sample.time, now);
      expect(sample.powerW, isNull);
      expect(sample.busCurrentA, isNull);
      expect(sample.busVoltageV, isNull);
      expect(sample.speedKmh, isNull);
      expect(sample.socPercent, isNull);
      expect(sample.bmsCurrentA, isNull);
      expect(sample.altitudeM, isNull);
      expect(sample.controllerTempC, isNull);
      expect(sample.motorTempC, isNull);
      expect(sample.rpm, isNull);
    });

    test('the default store degrades quietly without a Documents channel', () async {
      var now = DateTime(2027, 1, 2, 10, 0, 0);
      final recorder = TelemetryRecorder(
        telemetryProvider: () => CarTelemetry.from(
          ble: FakeCarBle(),
          wheelCircumferenceMm: 1402,
          now: now,
        ),
        autoTick: false,
        clock: () => now,
      );
      addTearDown(recorder.dispose);

      // No platform handler is registered in unit/widget tests, so the
      // Documents lookup fails; recording must still work in memory.
      await recorder.start();
      now = now.add(const Duration(seconds: 1));
      await recorder.tick();

      expect(recorder.todaySamples, hasLength(1));
      expect(await recorder.store.loadDay(DateTime(2027, 1, 2)), isEmpty);
    });

    test('loads today from the store and resets memory at midnight', () async {
      var now = DateTime(2027, 1, 2, 23, 59, 59);
      final store = TelemetryHistoryStore(
        directoryResolver: () async => directory.path,
        clock: () => now,
      );
      await store.append(
        TelemetrySample(
          time: DateTime(2027, 1, 1, 23, 59, 59),
          powerW: 111,
        ),
      );
      await store.append(
        TelemetrySample(
          time: DateTime(2027, 1, 2, 0, 0, 0),
          powerW: 222,
        ),
      );
      final ble = FakeCarBle(
        bms: sampleBms(updatedAt: now, current: 1),
        controller: sampleController(updatedAt: now),
      );
      final recorder = TelemetryRecorder(
        telemetryProvider: () => CarTelemetry.from(
          ble: ble,
          wheelCircumferenceMm: 1402,
          now: now,
        ),
        store: store,
        autoTick: false,
        clock: () => now,
      );
      addTearDown(recorder.dispose);
      await recorder.start();

      // Only today's persisted sample is loaded; yesterday stays on disk.
      expect(
        recorder.todaySamples.map((sample) => sample.powerW),
        <double?>[222],
      );

      await recorder.tick();
      expect(recorder.todaySamples, hasLength(2));

      now = DateTime(2027, 1, 3, 0, 0, 1);
      ble.bmsValue = sampleBms(updatedAt: now, current: 1);
      ble.controllerValue = sampleController(updatedAt: now);
      await recorder.tick();

      expect(recorder.todaySamples, hasLength(1));
      expect(recorder.todaySamples.single.time, now);
      expect(recorder.todaySamples.single.powerW, closeTo(78.5, 0.001));

      final yesterday = await store.loadDay(DateTime(2027, 1, 2));
      expect(yesterday, hasLength(2));
      final today = await store.loadDay(DateTime(2027, 1, 3));
      expect(today, hasLength(1));
      expect(today.single.time.toLocal(), now);
    });

    test('start is idempotent and does not duplicate persisted samples', () async {
      final now = DateTime(2027, 1, 2, 10, 0, 0);
      final store = TelemetryHistoryStore(
        directoryResolver: () async => directory.path,
        clock: () => now,
      );
      await store.append(
        TelemetrySample(time: DateTime(2027, 1, 2, 9, 59, 59), powerW: 55),
      );
      final recorder = TelemetryRecorder(
        telemetryProvider: () => CarTelemetry.from(
          ble: FakeCarBle(),
          wheelCircumferenceMm: 1402,
          now: now,
        ),
        store: store,
        autoTick: false,
        clock: () => now,
      );
      addTearDown(recorder.dispose);

      await recorder.start();
      await recorder.start();

      expect(recorder.todaySamples, hasLength(1));
      expect(recorder.todaySamples.single.powerW, 55);
    });

    test('a throwing altitude provider does not break sampling', () async {
      final now = DateTime(2027, 1, 2, 10, 0, 0);
      final recorder = TelemetryRecorder(
        telemetryProvider: () => CarTelemetry.from(
          ble: FakeCarBle(),
          wheelCircumferenceMm: 1402,
          now: now,
        ),
        altitudeProvider: () => throw StateError('no GPS'),
        store: TelemetryHistoryStore(directoryResolver: () async => null),
        autoTick: false,
        clock: () => now,
      );
      addTearDown(recorder.dispose);
      await recorder.start();
      await recorder.tick();

      expect(recorder.todaySamples, hasLength(1));
      expect(recorder.todaySamples.single.altitudeM, isNull);
    });

    test('notifies listeners for each sample', () async {
      var now = DateTime(2027, 1, 2, 10, 0, 0);
      final recorder = TelemetryRecorder(
        telemetryProvider: () => CarTelemetry.from(
          ble: FakeCarBle(),
          wheelCircumferenceMm: 1402,
          now: now,
        ),
        store: TelemetryHistoryStore(directoryResolver: () async => null),
        autoTick: false,
        clock: () => now,
      );
      addTearDown(recorder.dispose);
      var notifications = 0;
      recorder.addListener(() => notifications++);
      await recorder.start();
      final afterStart = notifications;

      now = now.add(const Duration(seconds: 1));
      await recorder.tick();
      now = now.add(const Duration(seconds: 1));
      await recorder.tick();

      expect(notifications - afterStart, 2);
    });

    testWidgets(
      'autoTick samples at 1 Hz and dispose stops the timer',
      (tester) async {
        var now = DateTime(2027, 1, 2, 10, 0, 0);
        final ble = FakeCarBle(
          bms: sampleBms(updatedAt: now),
          controller: sampleController(updatedAt: now),
        );
        final recorder = TelemetryRecorder(
          telemetryProvider: () => CarTelemetry.from(
            ble: ble,
            wheelCircumferenceMm: 1402,
            now: now,
          ),
          altitudeProvider: () => 12.5,
          store: TelemetryHistoryStore(
            directoryResolver: () async => null,
            clock: () => now,
          ),
          clock: () => now,
        );
        addTearDown(recorder.dispose);

        unawaited(recorder.start());
        await tester.pump();
        expect(recorder.todaySamples, isEmpty);

        for (var i = 0; i < 3; i++) {
          now = now.add(const Duration(seconds: 1));
          ble.bmsValue = sampleBms(updatedAt: now);
          ble.controllerValue = sampleController(updatedAt: now);
          await tester.pump(const Duration(seconds: 1));
        }

        expect(recorder.todaySamples, hasLength(3));
        expect(
          recorder.todaySamples.map((sample) => sample.altitudeM),
          everyElement(12.5),
        );
        expect(
          recorder.todaySamples.map((sample) => sample.time).toList(),
          <DateTime>[
            DateTime(2027, 1, 2, 10, 0, 1),
            DateTime(2027, 1, 2, 10, 0, 2),
            DateTime(2027, 1, 2, 10, 0, 3),
          ],
        );

        recorder.dispose();
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(recorder.todaySamples, hasLength(3));
      },
    );
  });
}
