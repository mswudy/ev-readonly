import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:evreadonly/car/ios_update_checker.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

const String _endpoint = 'https://pc.tajiaozaizai.top/evlogs';
const String _downloadUrl =
    'https://pc.tajiaozaizai.top/evlogs/app/ios/b/ios-test-key';

http.Response _json(Object body, int status) => http.Response(
  jsonEncode(body),
  status,
  headers: <String, String>{'content-type': 'application/json'},
);

Map<String, Object> _metadata({int versionCode = 37}) => <String, Object>{
  'ok': true,
  'versionCode': versionCode,
  'versionName': '0.9.2',
  'notes': '新增 iOS 应用内检查更新',
  'fileName': 'ev-readonly-ios-37.ipa',
  'sha256': 'a' * 64,
  'size': 7340032,
  'publishedAt': '2027-01-02T16:00:00+08:00',
  'downloadUrl': _downloadUrl,
};

IosUpdateChecker _checker(
  http.Client client, {
  int versionCode = 36,
  String versionLabel = '0.9.1+36',
  String endpoint = _endpoint,
  String token = 'test-secret-token',
  Duration timeout = const Duration(seconds: 5),
}) => IosUpdateChecker(
  endpoint: endpoint,
  token: token,
  client: client,
  versionCodeOverride: versionCode,
  versionLabelOverride: versionLabel,
  timeout: timeout,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await TestLog.instance.clear();
  });

  group('IosUpdateInfo.tryParse', () {
    test('accepts the published metadata shape', () {
      final info = IosUpdateInfo.tryParse(_metadata());
      expect(info, isNotNull);
      expect(info!.versionCode, 37);
      expect(info.versionName, '0.9.2');
      expect(info.label, '0.9.2+37');
      expect(info.notes, '新增 iOS 应用内检查更新');
      expect(info.size, 7340032);
      expect(info.downloadUrl, _downloadUrl);
    });

    test('rejects metadata without a secure download link', () {
      for (final bad in <Object?>[
        null,
        'text',
        <String, Object>{},
        <String, Object>{..._metadata(), 'versionCode': 0},
        <String, Object>{
          ..._metadata(),
          'downloadUrl': 'http://pc.tajiaozaizai.top/a.ipa',
        },
        <String, Object>{..._metadata(), 'downloadUrl': ''},
        <String, Object>{..._metadata(), 'downloadUrl': 'javascript:alert(1)'},
      ]) {
        expect(IosUpdateInfo.tryParse(bad), isNull, reason: '$bad');
      }
    });
  });

  group('IosUpdateChecker', () {
    test('a newer build is offered with its notes and download link', () async {
      final captured = <http.Request>[];
      final client = MockClient((request) async {
        captured.add(request);
        return _json(_metadata(), 200);
      });
      final checker = _checker(client);
      addTearDown(checker.dispose);

      await checker.start();
      expect(checker.currentVersionLabel, '0.9.1+36');
      expect(checker.phase, IosUpdatePhase.idle);
      expect(checker.status, '点击检查更新');
      expect(captured, isEmpty);

      await checker.checkForUpdate();
      expect(captured, hasLength(1));
      expect(
        captured.single.url.toString(),
        'https://pc.tajiaozaizai.top/evlogs/app/ios/latest',
      );
      expect(
        captured.single.headers['Authorization'],
        'Bearer test-secret-token',
      );
      expect(checker.phase, IosUpdatePhase.available);
      expect(checker.hasUpdate, isTrue);
      expect(checker.status, '发现新版本 0.9.2+37');
      expect(checker.info!.notes, '新增 iOS 应用内检查更新');
      expect(checker.info!.downloadUrl, _downloadUrl);
      expect(TestLog.instance.allText, contains('检查更新：发现新版本 0.9.2+37'));
      expect(TestLog.instance.allText, isNot(contains('test-secret-token')));
      expect(TestLog.instance.allText, isNot(contains(_downloadUrl)));
      // Checking only reads metadata; the app never downloads the IPA itself.
      expect(captured, hasLength(1));
    });

    test('the same or an older server build is up to date', () async {
      for (final serverCode in <int>[36, 35]) {
        final client = MockClient(
          (request) async => _json(_metadata(versionCode: serverCode), 200),
        );
        final checker = _checker(client);
        addTearDown(checker.dispose);
        await checker.start();
        await checker.checkForUpdate();
        expect(checker.phase, IosUpdatePhase.upToDate, reason: '$serverCode');
        expect(checker.hasUpdate, isFalse);
        expect(checker.status, '已是最新版本（0.9.1+36）');
        expect(TestLog.instance.allText, contains('检查更新：已是最新版本（0.9.1+36）'));
      }
    });

    test('404 means nothing has been published for iOS yet', () async {
      final client = MockClient(
        (request) async => _json(<String, Object>{'ok': false}, 404),
      );
      final checker = _checker(client);
      addTearDown(checker.dispose);
      await checker.checkForUpdate();
      expect(checker.phase, IosUpdatePhase.upToDate);
      expect(checker.hasUpdate, isFalse);
      expect(checker.status, '服务器尚未发布 iOS 版本');
    });

    test(
      'HTTP errors and invalid metadata never look like an update',
      () async {
        final broken = _checker(
          MockClient((request) async => http.Response('oops', 500)),
        );
        addTearDown(broken.dispose);
        await broken.checkForUpdate();
        expect(broken.phase, IosUpdatePhase.error);
        expect(broken.hasUpdate, isFalse);
        expect(broken.status, '检查更新失败：HTTP 500');

        final invalid = _checker(
          MockClient(
            (request) async => _json(<String, Object>{'ok': true}, 200),
          ),
        );
        addTearDown(invalid.dispose);
        await invalid.checkForUpdate();
        expect(invalid.phase, IosUpdatePhase.error);
        expect(invalid.status, '检查更新失败：服务器返回的版本信息无效');

        final offline = _checker(
          MockClient((request) async => throw http.ClientException('offline')),
        );
        addTearDown(offline.dispose);
        await offline.checkForUpdate();
        expect(offline.phase, IosUpdatePhase.error);
        expect(offline.hasUpdate, isFalse);
        expect(offline.status, '检查更新失败：网络或服务器不可用');
      },
    );

    test('a slow server times out instead of hanging the row', () async {
      final client = MockClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return _json(_metadata(), 200);
      });
      final checker = _checker(
        client,
        timeout: const Duration(milliseconds: 20),
      );
      addTearDown(checker.dispose);
      await checker.start();
      await checker.checkForUpdate();
      expect(checker.phase, IosUpdatePhase.error);
      expect(checker.status, '检查更新失败：超时');
      expect(checker.hasUpdate, isFalse);
      expect(TestLog.instance.allText, contains('检查更新失败：超时'));
    });

    test('an unconfigured build never touches the network', () async {
      var requests = 0;
      final checker = _checker(
        MockClient((request) async {
          requests++;
          return _json(_metadata(), 200);
        }),
        token: '',
      );
      addTearDown(checker.dispose);
      expect(checker.configured, isFalse);
      await checker.checkForUpdate();
      expect(requests, 0);
      expect(checker.phase, IosUpdatePhase.unconfigured);
      expect(checker.status, '未配置更新地址或令牌');
      expect(checker.currentVersionLabel, '0.9.1+36');
    });
  });
}
