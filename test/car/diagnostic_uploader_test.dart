import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/car/diagnostic_uploader.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ev_diag_device_code': 'k7m2',
    });
    await TestLog.instance.clear();
  });

  tearDown(() async {
    await TestLog.instance.clear();
  });

  test(
    'uploads test diary as authenticated JSON and skips unchanged text',
    () async {
      TestLog.instance.add('ble', 'connect failed: test line');
      final captured = <http.Request>[];
      final client = MockClient((request) async {
        captured.add(request);
        return http.Response(
          jsonEncode(<String, Object>{'ok': true}),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });
      final uploader = DiagnosticUploader(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'test-secret-token',
        client: client,
      );
      addTearDown(uploader.dispose);

      expect(uploader.configured, isTrue);
      expect(await uploader.uploadNow(force: true), isTrue);
      expect(captured, hasLength(1));
      expect(
        captured.single.url.toString(),
        'https://pc.tajiaozaizai.top/evlogs/upload',
      );
      expect(
        captured.single.headers['Authorization'],
        'Bearer test-secret-token',
      );
      expect(
        captured.single.headers['Content-Type'],
        contains('application/json'),
      );
      final body = jsonDecode(captured.single.body) as Map<String, dynamic>;
      expect(body['device'], 'android-car-k7m2');
      expect(uploader.deviceLabel, 'android-car-k7m2');
      expect(body['log'], contains('connect failed: test line'));
      expect(uploader.status, startsWith('已上传'));
      expect(uploader.lastUploadAt, isNotNull);
      expect(TestLog.instance.allText, isNot(contains('test-secret-token')));

      // Same text without force: no extra request.
      expect(await uploader.uploadNow(), isTrue);
      expect(captured, hasLength(1));

      // New log content triggers another upload.
      TestLog.instance.add('ble', 'second line');
      expect(await uploader.uploadNow(), isTrue);
      expect(captured, hasLength(2));
    },
  );

  test('unconfigured uploader never touches the network', () async {
    TestLog.instance.add('ble', 'a local line');
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{"ok":true}', 200);
    });
    final uploader = DiagnosticUploader(
      endpoint: 'https://pc.tajiaozaizai.top/evlogs',
      token: '',
      client: client,
    );
    addTearDown(uploader.dispose);

    expect(uploader.configured, isFalse);
    expect(await uploader.uploadNow(force: true), isFalse);
    expect(calls, 0);
    expect(uploader.status, contains('未配置'));
  });

  test(
    'a per-install device code is generated, persisted and reused',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      TestLog.instance.add('ble', 'a local line');
      final client = MockClient(
        (request) async => http.Response('{"ok":true}', 200),
      );
      final first = DiagnosticUploader(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 't',
        client: client,
      );
      addTearDown(first.dispose);
      expect(await first.uploadNow(force: true), isTrue);
      expect(first.deviceCode, matches(RegExp(r'^[a-z0-9]{4}$')));
      expect(first.deviceLabel, 'android-car-${first.deviceCode}');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ev_diag_device_code'), first.deviceCode);

      final second = DiagnosticUploader(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 't',
        client: client,
      );
      addTearDown(second.dispose);
      expect(await second.uploadNow(force: true), isTrue);
      expect(second.deviceCode, first.deviceCode);
      expect(second.deviceLabel, first.deviceLabel);
    },
  );

  test(
    'uses the phone model and Android ID suffix as the device label',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const channel = MethodChannel('evreadonly/diagnostics');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'deviceIdentity') {
          return <String, Object>{
            'androidId': 'abcdef1234567890',
            'model': 'M2010J19SG',
            'manufacturer': 'Xiaomi',
            'sdkInt': 34,
          };
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      TestLog.instance.add('ble', 'a local line');
      final uploader = DiagnosticUploader(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 't',
        client: MockClient(
          (request) async => http.Response('{"ok":true}', 200),
        ),
      );
      addTearDown(uploader.dispose);
      expect(await uploader.uploadNow(force: true), isTrue);
      expect(uploader.deviceLabel, 'android-car-M2010J19SG-567890');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ev_diag_device_code'), 'M2010J19SG-567890');
    },
  );

  test(
    'failed upload reports HTTP status and does not record success',
    () async {
      TestLog.instance.add('ble', 'a local line');
      final client = MockClient((request) async => http.Response('oops', 500));
      final uploader = DiagnosticUploader(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs/',
        token: 't',
        client: client,
      );
      addTearDown(uploader.dispose);

      expect(await uploader.uploadNow(force: true), isFalse);
      expect(uploader.status, contains('HTTP 500'));
      expect(uploader.lastUploadAt, isNull);
      expect(TestLog.instance.allText, contains('a local line'));
    },
  );
}
