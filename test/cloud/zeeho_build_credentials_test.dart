import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:evreadonly/cloud/zeeho_build_credentials.dart';
import 'package:evreadonly/cloud/zeeho_cloud_controller.dart';

import 'cloud_test_support.dart';

const String _phone = '13800138000';
const _build = ZeehoBuildCredentials(
  appId: 'builtin-app',
  appSecret: 'builtin-secret',
  basic: 'builtin-basic',
  h5AppId: 'builtinh5',
  h5AppSecret: 'builtin-h5-secret',
);

MockClient _authClient(List<http.Request> captured) {
  return MockClient((request) async {
    captured.add(request);
    if (request.url.path.endsWith('/authCode/$_phone')) {
      return okResponse(null);
    }
    return http.Response(
      'unhandled ${request.method} ${request.url.path}',
      500,
    );
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test('release build defaults are empty unless injected at compile time', () {
    // This repository does not contain app-level credentials. CI injects them
    // with --dart-define from repository secrets when building the IPA.
    expect(ZeehoBuildCredentials.current.hasAppCredentials, isFalse);
    expect(ZeehoBuildCredentials.current.hasH5Credentials, isFalse);
  });

  test(
    'injected app credentials configure cloud access without storing secrets',
    () async {
      final captured = <http.Request>[];
      final cloud = ZeehoCloudController(
        httpClient: _authClient(captured),
        buildCredentials: _build,
      );
      addTearDown(cloud.dispose);

      await cloud.start();
      expect(cloud.isConfigured, isTrue);
      expect(cloud.usingBuiltInAppCredentials, isTrue);
      // Build defaults are never written into the user's Keychain.
      const store = FlutterSecureStorage();
      expect(await store.read(key: 'zeeho_app_id'), isNull);
      expect(await store.read(key: 'zeeho_app_secret'), isNull);
      expect(await store.read(key: 'zeeho_basic'), isNull);

      expect(await cloud.sendSmsCode(_phone), isTrue);
      final request = captured.single;
      expect(request.method, 'GET');
      expect(request.url.path, endsWith('/authCode/$_phone'));
      expect(request.headers['appId'], 'builtin-app');
      expect(request.headers['Authorization'], isNull);
    },
  );

  test('user-saved credentials override build defaults', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'zeeho_app_id': 'custom-id',
      'zeeho_app_secret': 'custom-secret',
      'zeeho_basic': 'custom-basic',
    });
    final captured = <http.Request>[];
    final cloud = ZeehoCloudController(
      httpClient: _authClient(captured),
      buildCredentials: _build,
    );
    addTearDown(cloud.dispose);

    await cloud.start();
    expect(cloud.isConfigured, isTrue);
    expect(cloud.usingBuiltInAppCredentials, isFalse);
    await cloud.sendSmsCode(_phone);
    expect(captured.single.headers['appId'], 'custom-id');
  });

  test(
    'clearing credentials reverts to build defaults when available',
    () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'zeeho_app_id': 'custom-id',
        'zeeho_app_secret': 'custom-secret',
        'zeeho_basic': 'custom-basic',
      });
      final captured = <http.Request>[];
      final cloud = ZeehoCloudController(
        httpClient: _authClient(captured),
        buildCredentials: _build,
      );
      addTearDown(cloud.dispose);
      await cloud.start();
      expect(cloud.usingBuiltInAppCredentials, isFalse);

      await cloud.forgetAppCredentials();

      const store = FlutterSecureStorage();
      expect(cloud.isConfigured, isTrue);
      expect(cloud.usingBuiltInAppCredentials, isTrue);
      expect(await store.read(key: 'zeeho_app_id'), isNull);
      expect(await store.read(key: 'zeeho_app_secret'), isNull);
      expect(await store.read(key: 'zeeho_basic'), isNull);
      // H5 defaults are also available without extraction.
      expect(cloud.hasH5Credentials, isTrue);
      expect(await store.read(key: 'zeeho_h5_app_id'), isNull);

      await cloud.sendSmsCode(_phone);
      expect(captured.single.headers['appId'], 'builtin-app');
    },
  );

  test('build H5 defaults are available even without the app pair', () async {
    const h5Only = ZeehoBuildCredentials(
      h5AppId: 'builtinh5',
      h5AppSecret: 'builtin-h5-secret',
    );
    final cloud = ZeehoCloudController(
      httpClient: _authClient(<http.Request>[]),
      buildCredentials: h5Only,
    );
    addTearDown(cloud.dispose);
    await cloud.start();
    expect(cloud.isConfigured, isFalse);
    expect(cloud.hasH5Credentials, isTrue);
  });
}
