import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:evreadonly/car/diagnostic_uploader.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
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
      expect(body['device'], 'android-car');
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
