import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/cloud/zeeho_cloud_controller.dart';

import 'cloud_test_support.dart';

const String _kAppId = 'zeeho_app_id';
const String _kAppSecret = 'zeeho_app_secret';
const String _kBasic = 'zeeho_basic';
const String _kToken = 'zeeho_token';
const String _kUserId = 'zeeho_user_id';

MockClient _statusGateway(List<http.Request> captured, {bool signed = true}) {
  return MockClient((request) async {
    captured.add(request);
    final path = request.url.path;
    if (path.endsWith('/signin/count')) {
      return okResponse(<String, Object?>{
        'count': 5,
        'signStatus': signed ? 1 : 0,
      });
    }
    if (path.endsWith('/vehicle/list')) return okResponse(<Object?>[]);
    return http.Response(
      '{"code":"500","message":"simulated"}',
      500,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test(
    'cloud preferences default on / 5 minutes, persist and validate',
    () async {
      final controller = ZeehoCloudController(
        httpClient: MockClient((request) async => http.Response('x', 500)),
      );
      addTearDown(controller.dispose);
      expect(controller.autoSignin, isTrue);
      expect(controller.autoRefreshMinutes, 5);
      expect(controller.autoRefreshLabel, '每 5 分钟');

      await controller.setAutoSignin(false);
      await controller.setAutoRefreshMinutes(15);
      final prefs = await SharedPreferences.getInstance();
      expect(controller.autoSignin, isFalse);
      expect(controller.autoRefreshMinutes, 15);
      expect(controller.autoRefreshLabel, '每 15 分钟');
      expect(prefs.getBool('zeeho_auto_signin'), isFalse);
      expect(prefs.getInt('zeeho_auto_refresh_minutes'), 15);

      // Unsupported intervals are ignored; 0 means off.
      await controller.setAutoRefreshMinutes(2);
      expect(controller.autoRefreshMinutes, 15);
      await controller.setAutoRefreshMinutes(0);
      expect(controller.autoRefreshLabel, '关闭');
    },
  );

  test(
    'foreground refresh timer follows the chosen interval and login state',
    () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        _kAppId: testAppId,
        _kAppSecret: testAppSecret,
        _kBasic: testBasic,
        _kToken: accessToken,
        _kUserId: 'U42',
      });
      SharedPreferences.setMockInitialValues(<String, Object>{
        'zeeho_auto_signin': false,
        'zeeho_auto_refresh_minutes': 0,
      });
      final captured = <http.Request>[];
      final controller = ZeehoCloudController(
        httpClient: _statusGateway(captured),
      );
      addTearDown(controller.dispose);

      await controller.start();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(controller.isLoggedIn, isTrue);
      expect(controller.hasAutoRefreshTimer, isFalse);

      await controller.setAutoRefreshMinutes(5);
      expect(controller.hasAutoRefreshTimer, isTrue);
      await controller.setAutoRefreshMinutes(0);
      expect(controller.hasAutoRefreshTimer, isFalse);
      await controller.setAutoRefreshMinutes(1);
      expect(controller.hasAutoRefreshTimer, isTrue);
      await controller.logout();
      expect(controller.hasAutoRefreshTimer, isFalse);
    },
  );

  test('auto sign-in respects the switch (is skipped when off)', () async {
    Map<String, String> stored() => <String, String>{
      _kAppId: testAppId,
      _kAppSecret: testAppSecret,
      _kBasic: testBasic,
      _kToken: accessToken,
      _kUserId: 'U42',
    };

    // Switch off: signed-today status is still fetched by refreshAll, but the
    // auto sign-in result message must stay untouched.
    FlutterSecureStorage.setMockInitialValues(stored());
    SharedPreferences.setMockInitialValues(<String, Object>{
      'zeeho_auto_signin': false,
      'zeeho_auto_refresh_minutes': 0,
    });
    final offCaptured = <http.Request>[];
    final off = ZeehoCloudController(httpClient: _statusGateway(offCaptured));
    addTearDown(off.dispose);
    await off.start();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(off.isLoggedIn, isTrue);
    expect(off.signinMessage, isNull);

    // Switch on: the same signed-today status produces the auto sign-in message.
    FlutterSecureStorage.setMockInitialValues(stored());
    SharedPreferences.setMockInitialValues(<String, Object>{
      'zeeho_auto_signin': true,
      'zeeho_auto_refresh_minutes': 0,
    });
    final onCaptured = <http.Request>[];
    final on = ZeehoCloudController(httpClient: _statusGateway(onCaptured));
    addTearDown(on.dispose);
    await on.start();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(on.isLoggedIn, isTrue);
    expect(on.signinMessage, isNotNull);
  });
}
