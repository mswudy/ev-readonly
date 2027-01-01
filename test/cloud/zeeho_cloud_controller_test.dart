import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:evreadonly/cloud/zeeho_cloud_controller.dart';

import 'cloud_test_support.dart';

const String _kAppId = 'zeeho_app_id';
const String _kAppSecret = 'zeeho_app_secret';
const String _kBasic = 'zeeho_basic';
const String _kToken = 'zeeho_token';
const String _kUserId = 'zeeho_user_id';
const String _phone = '13800138000';
const String _vin = 'TESTVIN0000000001';

String _localTimestamp(DateTime value) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';
}

/// Simulates the subset of the gateway the controller uses. Any unexpected
/// request is recorded and fails the test through a 500 + assertion.
MockClient _gateway({
  required List<http.Request> captured,
  required Map<String, Object?> Function() homeData,
  bool unauthorized = false,
  Map<String, Object?> Function()? signStatus,
  Set<String> failSuffixes = const <String>{},
}) {
  return MockClient((request) async {
    captured.add(request);
    if (unauthorized) {
      return http.Response.bytes(
        utf8.encode(
          '<InvalidTokenException><error>invalid_token</error></InvalidTokenException>',
        ),
        401,
      );
    }
    final path = request.url.path;
    if (failSuffixes.any(path.endsWith)) {
      return http.Response('simulated failure for $path', 500);
    }
    if (path.endsWith('/authCode/$_phone')) return okResponse(null);
    if (path.endsWith('/user/loginByPhone')) {
      return okResponse(<String, Object?>{
        'tokenInfo': <String, Object?>{
          'access_token': accessToken,
          'refresh_token': 'synthetic-refresh',
        },
      });
    }
    if (path.endsWith('/vehicle/list')) {
      return okResponse(<Object?>[
        <String, Object?>{'vinNo': _vin, 'vehicleName': 'Test Bike'},
      ]);
    }
    if (path.endsWith('/vehicleHomePageV2/$_vin')) {
      return okResponse(homeData());
    }
    if (path.endsWith('/vehicle/widgets/$_vin')) {
      return okResponse(<String, Object?>{
        'bmssoc': '69',
        'batteryLevel': '100',
        'hmiRidableMile': 11,
        'voltage': 79.1,
        'address': '测试地址',
        'vehicleName': 'Test Bike',
        'vehicleScalePicUrl': 'https://example.test/pic.png',
        'batteryPullOutFlag': '0',
        'headLockState': '1',
        'location': <String, Object?>{
          'latitude': '30.25',
          'longitude': 120.1,
          'locationTime': '2026-10-23 21:00:00',
        },
      });
    }
    if (path.endsWith('/batteryInfo/$_vin')) {
      return okResponse(<String, Object?>{
        'chargeStateStr': '充电中',
        'voltage': 79.14,
        'current': 5.5,
        'batteryTemp': 28,
        'bmssoc': 64,
        'hmiRidableMile': 55,
        'powerUseToday': '1.2',
        'powerUseMonth': 23.4,
        'chargeCount': '12',
      });
    }
    if (path.endsWith('/app/vehicle/tire/monitoring')) {
      return okResponse(<String, Object?>{
        'realTimeData': <Object?>[
          <String, Object?>{
            'sensorPosition': 1,
            'tirePressure': '2.2',
            'tireTemp': '31.5',
            'warningType': 0,
          },
          <String, Object?>{
            'sensorPosition': 2,
            'tirePressure': '2.6',
            'tireTemp': '36',
            'warningType': 0,
          },
        ],
      });
    }
    if (path.endsWith('/signin/count')) {
      return okResponse(
        signStatus?.call() ?? <String, Object?>{'count': 5, 'signStatus': 1},
      );
    }
    if (path.endsWith('/app/Message/allUnRead')) return okResponse(2);
    if (path.endsWith('/app/Message/list_v2')) {
      return okResponse(<String, Object?>{
        'records': <Object?>[
          <String, Object?>{
            'id': 'm1',
            'title': 'Hello',
            'content': 'World',
            'createTime': '2026-10-23 10:00:00',
            'isRead': 0,
          },
        ],
        'total': 1,
      });
    }
    if (path.endsWith('/integral/totalIntegral')) return okResponse(120);
    if (path.endsWith('/integral/getByUserId')) {
      return okResponse(<Object?>[
        <String, Object?>{
          'code': '1023',
          'remark': '每日首次发帖',
          'integralNumber': 1,
        },
      ]);
    }
    if (path.endsWith('/setting/other/U42')) {
      return okResponse(<String, Object?>{
        'uid': 'U42',
        'nickname': 'Tester',
        'score': 120,
      });
    }
    if (path.endsWith('/homeRideInfo')) {
      return okResponse(<String, Object?>{
        'rideMileageDay': '12.5',
        'ridingTimeDayUnitMinute': 30,
        'rideMileageTotal': 400,
      });
    }
    if (path.endsWith('/myRideInfo')) {
      return okResponse(<String, Object?>{
        'rideMileageTotal': 123.4,
        'ridingTimeTotalUnitMinute': 300,
        'rideRecordList': <Object?>[
          <String, Object?>{
            'date': '2026.10.01',
            'rideMileage': '12.5',
            'ridingTimeDayUnitMinute': 30,
            'maxSpeed': 45,
          },
        ],
      });
    }
    return http.Response('unhandled ${request.method} $path', 500);
  });
}

Map<String, Object?> _defaultHomeData() => <String, Object?>{
  'vinNo': _vin,
  'vehicleName': 'Test Bike',
  'bindingUserId': 'U42',
  'bmssoc': '69',
  'hmiRidableMile': 11,
  'onlineStatus': '1',
  'totalRideMile': 128.5,
  'whetherChargeState': '0',
  'seatLockState': 1,
  'location': <String, Object?>{'lat': '30.25', 'lng': 120.1},
  'refreshTime': '2026-10-23 21:00:00',
  'encryptInfo': <String, Object?>{'key': 'secret'},
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
  });

  test(
    'credentials validate, save to the secure store and strip Basic prefix',
    () async {
      final captured = <http.Request>[];
      final controller = ZeehoCloudController(
        httpClient: _gateway(captured: captured, homeData: _defaultHomeData),
      );
      addTearDown(controller.dispose);

      expect(
        await controller.saveAppCredentials(
          appId: '',
          appSecret: '',
          basic: '',
        ),
        isFalse,
      );
      expect(controller.error, contains('凭据不完整'));

      expect(
        await controller.saveAppCredentials(
          appId: testAppId,
          appSecret: testAppSecret,
          basic: 'Basic $testBasic',
        ),
        isTrue,
      );
      expect(controller.isConfigured, isTrue);
      const store = FlutterSecureStorage();
      expect(await store.read(key: _kAppId), testAppId);
      expect(await store.read(key: _kAppSecret), testAppSecret);
      expect(await store.read(key: _kBasic), testBasic);
      expect(captured, isEmpty);

      await controller.forgetAppCredentials();
      expect(controller.isConfigured, isFalse);
      expect(await store.read(key: _kAppId), isNull);
      expect(await store.read(key: _kAppSecret), isNull);
      expect(await store.read(key: _kBasic), isNull);
    },
  );

  test(
    'SMS send, login, refresh and snapshot/sections all work end-to-end',
    () async {
      final captured = <http.Request>[];
      final controller = ZeehoCloudController(
        httpClient: _gateway(captured: captured, homeData: _defaultHomeData),
      );
      addTearDown(controller.dispose);
      await controller.saveAppCredentials(
        appId: testAppId,
        appSecret: testAppSecret,
        basic: testBasic,
      );

      expect(await controller.sendSmsCode('138 0013 8000'), isTrue);
      expect(controller.smsSent, isTrue);
      expect(controller.phone, _phone);
      final smsRequest = captured.last;
      expect(smsRequest.method, 'GET');
      expect(smsRequest.url.path, endsWith('/authCode/$_phone'));
      expect(smsRequest.headers['Authorization'], isNull);

      expect(
        await controller.loginWithSms(phone: _phone, code: '123456'),
        isTrue,
      );
      expect(controller.isLoggedIn, isTrue);
      final loginRequest = captured.last;
      expect(loginRequest.method, 'POST');
      expect(loginRequest.url.path, endsWith('/user/loginByPhone'));
      expect(loginRequest.headers['Authorization'], 'Basic $testBasic');
      expect(jsonDecode(loginRequest.body), <String, Object?>{
        'phone': _phone,
        'authCode': '123456',
      });
      expect(await FlutterSecureStorage().read(key: _kToken), accessToken);

      await controller.refreshAll();

      expect(controller.error, isNull);
      expect(controller.sectionErrors, isEmpty);
      expect(controller.vehicles, hasLength(1));
      expect(controller.selectedVin, _vin);
      expect(controller.userId, 'U42'); // backfilled from bindingUserId
      expect(controller.home!.snapshot.soc, 69);
      expect(controller.home!.snapshot.rangeKm, 11);
      expect(controller.home!.snapshot.online, isTrue);
      expect(controller.home!.snapshot.mileageKm, 128.5);
      expect(controller.home!.snapshot.charging, isFalse);
      expect(controller.home!.snapshot.latitude, 30.25);
      expect(controller.unreadCount, 2);
      expect(controller.messages!.items.single.title, 'Hello');
      expect(controller.totalPoints, 120);
      expect(controller.pointsTasks.single.name, '每日首次发帖');
      expect(controller.profile!.nickname, 'Tester');
      expect(controller.rideSummary!.todayMileageKm, 12.5);
      expect(controller.monthRide!.totalMileageKm, 12.5);
      expect(controller.monthRide!.totalDurationMinutes, 30);
      expect(controller.monthRide!.days.single.date, '2026.10.01');
      expect(controller.widgets!.socPercent, 69);
      expect(controller.widgets!.voltageVolts, 79.1);
      expect(controller.widgets!.address, '测试地址');
      expect(controller.widgets!.batteryPulledOut, isFalse);
      expect(controller.batteryInfo!.chargeStateText, '充电中');
      expect(controller.batteryInfo!.charging, isTrue);
      expect(controller.batteryInfo!.voltageVolts, 79.14);
      expect(controller.batteryInfo!.currentAmps, 5.5);
      expect(controller.batteryInfo!.batteryTempC, 28);
      expect(controller.batteryInfo!.socPercent, 64);
      expect(controller.batteryInfo!.powerUseToday, 1.2);
      expect(controller.batteryInfo!.chargeCount, 12);
      expect(controller.tirePressure!.front!.pressureBar, 2.2);
      expect(controller.tirePressure!.front!.tempC, 31.5);
      expect(controller.tirePressure!.rear!.pressureBar, 2.6);
      expect(controller.tirePressure!.rear!.tempC, 36);
      expect(await FlutterSecureStorage().read(key: _kUserId), 'U42');

      // Every business request after login uses the Bearer token, never Basic.
      final bearerRequests = captured.where(
        (r) =>
            !r.url.path.endsWith('/loginByPhone') &&
            !r.url.path.contains('/authCode/'),
      );
      expect(bearerRequests, isNotEmpty);
      for (final request in bearerRequests) {
        expect(request.headers['Authorization'], 'Bearer $accessToken');
      }
      // Read-only guarantee: no write-message or vehicle-control path was hit.
      for (final request in captured) {
        final path = request.url.path;
        expect(path, isNot(contains('/Message/read')));
        expect(path, isNot(contains('/Message/delete')));
        expect(path, isNot(contains('/vehicleInfo/control')));
        expect(path, isNot(contains('/dbpoint/')));
      }
    },
  );

  test('a failing widgets/battery endpoint is isolated and does not blank other data', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      _kAppId: testAppId,
      _kAppSecret: testAppSecret,
      _kBasic: testBasic,
      _kToken: accessToken,
      _kUserId: 'U42',
    });
    final captured = <http.Request>[];
    final cloud = ZeehoCloudController(
      httpClient: _gateway(
        captured: captured,
        homeData: _defaultHomeData,
        failSuffixes: <String>{'/batteryInfo/$_vin'},
      ),
    );
    addTearDown(cloud.dispose);

    await cloud.start();
    for (var i = 0; i < 300 && cloud.isBusy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(cloud.isLoggedIn, isTrue);
    expect(cloud.home, isNotNull);
    expect(cloud.widgets, isNotNull);
    expect(cloud.widgets!.address, '测试地址');
    expect(cloud.batteryInfo, isNull);
    expect(cloud.sectionErrors['battery'], isNotNull);
    expect(cloud.sectionErrors.containsKey('widgets'), isFalse);
    expect(cloud.tirePressure, isNotNull);
    expect(cloud.sectionErrors.containsKey('tires'), isFalse);
    expect(cloud.unreadCount, 2);
    expect(cloud.totalPoints, 120);
    expect(cloud.monthRide, isNotNull);
  });

  test('a failing message list or points task list does not hide counts already fetched', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      _kAppId: testAppId,
      _kAppSecret: testAppSecret,
      _kBasic: testBasic,
      _kToken: accessToken,
      _kUserId: 'U42',
    });
    final captured = <http.Request>[];
    final cloud = ZeehoCloudController(
      httpClient: _gateway(
        captured: captured,
        homeData: _defaultHomeData,
        failSuffixes: <String>{'/app/Message/list_v2', '/integral/getByUserId'},
      ),
    );
    addTearDown(cloud.dispose);

    await cloud.start();
    for (var i = 0; i < 300 && cloud.isBusy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(cloud.unreadCount, 2);
    expect(cloud.totalPoints, 120);
    expect(cloud.sectionErrors.containsKey('messageList'), isTrue);
    expect(cloud.sectionErrors.containsKey('messages'), isFalse);
    expect(cloud.sectionErrors.containsKey('pointsTasks'), isTrue);
    expect(cloud.sectionErrors.containsKey('points'), isFalse);
    expect(cloud.profile, isNotNull);
    expect(cloud.monthRide, isNotNull);
  });

  test('a 401 clears the persisted session and blocks further calls without a token', () async {
    final captured = <http.Request>[];
    final controller = ZeehoCloudController(
      httpClient: _gateway(
        captured: captured,
        homeData: _defaultHomeData,
        unauthorized: true,
      ),
    );
    addTearDown(controller.dispose);
    await controller.saveAppCredentials(
      appId: testAppId,
      appSecret: testAppSecret,
      basic: testBasic,
    );

    // Seed a session directly (as if restored from the Keychain) without
    // going through the network login.
    await FlutterSecureStorage().write(key: _kToken, value: accessToken);
    await FlutterSecureStorage().write(key: _kUserId, value: 'U42');
    final restored = ZeehoCloudController(
      httpClient: _gateway(
        captured: captured,
        homeData: _defaultHomeData,
        unauthorized: true,
      ),
    );
    addTearDown(restored.dispose);
    // load persisted storage without starting the auto-refresh timer
    // (runBackgroundCheckin only performs sign-in; with 401 it aborts).
    final result = await restored.runBackgroundCheckin();
    expect(result, isNot('storage-unavailable'));
    // _handleAuthExpired clears the in-memory token synchronously and persists
    // the cleared state asynchronously; give the mock store a moment.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(restored.isLoggedIn, isFalse);
    expect(restored.error, contains('登录已失效'));
    expect(await FlutterSecureStorage().read(key: _kToken), isNull);
    // The invalid token was never persisted for a next launch.
    expect(controller.isLoggedIn, isFalse);
  });

  test('background sign-in falls back to SMART when H5 is rejected: status, POST, verify, refresh', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      _kAppId: testAppId,
      _kAppSecret: testAppSecret,
      _kBasic: testBasic,
      _kToken: accessToken,
      _kUserId: 'U42',
      'zeeho_h5_app_id': testH5AppId,
      'zeeho_h5_app_secret': testH5Secret,
    });
    final captured = <http.Request>[];
    var countCalls = 0;
    var smartGets = 0;
    final client = MockClient((request) async {
      captured.add(request);
      final path = request.url.path;
      if (request.url.host == 'h5.zeehoev.com' &&
          path == '/cfmotoservermine/H5/signin/info') {
        return jsonResponse(<String, Object?>{
          'code': '30125',
          'message': 'permit error',
        });
      }
      if (request.url.host == 'h5.zeehoev.com' &&
          path == '/cfmotoservermine/signin') {
        if (request.method == 'GET') {
          smartGets++;
          if (smartGets == 1) {
            return okResponse(<String, Object?>{'continueDays': 5});
          }
          return okResponse(<String, Object?>{
            'lastTime': _localTimestamp(DateTime.now()),
            'continueDays': 6,
          });
        }
        if (request.method == 'POST') {
          return okResponse(<String, Object?>{'integralScore': 2});
        }
      }
      if (path.endsWith('/signin/count')) {
        countCalls++;
        return okResponse(
          countCalls == 1
              ? <String, Object?>{'count': 5, 'signStatus': 0}
              : <String, Object?>{'count': 6, 'signStatus': 1},
        );
      }
      return http.Response('unhandled ${request.method} $path', 500);
    });
    final controller = ZeehoCloudController(httpClient: client);
    addTearDown(controller.dispose);

    final result = await controller.runBackgroundCheckin();

    expect(result, '今日已签到，已连续 6 天');
    expect(controller.signinStatus!.signedToday, isTrue);
    expect(controller.signinStatus!.consecutiveDays, 6);
    expect(countCalls, 2);
    expect(smartGets, 2);
    final smartPosts = captured.where((r) => r.method == 'POST').toList();
    expect(smartPosts, hasLength(1));
    expect(smartPosts.single.body, isEmpty);
    expect(
      smartPosts.single.url.toString(),
      'https://h5.zeehoev.com/cfmotoservermine/signin?server_name=SMART',
    );
    expect(smartPosts.single.headers['Authorization'], 'Bearer $accessToken');
    expect(smartPosts.single.headers['user_id'], 'U42');
    // No H5 credential extraction / fallback request was needed.
    expect(
      captured.where((r) => r.url.path.contains('/activity/signin')),
      isEmpty,
    );
  });

  test('background sign-in prefers H5: info, empty-body POST, verification and status refresh', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      _kAppId: testAppId,
      _kAppSecret: testAppSecret,
      _kBasic: testBasic,
      _kToken: accessToken,
      _kUserId: 'U42',
      'zeeho_h5_app_id': testH5AppId,
      'zeeho_h5_app_secret': testH5Secret,
    });
    final captured = <http.Request>[];
    var infoCalls = 0;
    var countCalls = 0;
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final today = '${now.year}-${two(now.month)}-${two(now.day)}';
    final client = MockClient((request) async {
      captured.add(request);
      final path = request.url.path;
      if (request.url.host == 'h5.zeehoev.com' &&
          path == '/cfmotoservermine/H5/signin/info') {
        infoCalls++;
        final signed = infoCalls >= 2;
        return okResponse(<String, Object?>{
          'signCount': signed ? 6 : 5,
          'nowSignDetailVos': <Object?>[
            <String, Object?>{
              'createDate': today,
              'signStatue': signed ? 3 : 4,
              'integralScore': signed ? 1 : 0,
            },
          ],
        });
      }
      if (request.url.host == 'h5.zeehoev.com' &&
          path == '/cfmotoservermine/H5/signin') {
        return okResponse(<String, Object?>{
          'integralScore': 1,
          'continueDays': 6,
        });
      }
      if (path.endsWith('/signin/count')) {
        countCalls++;
        return okResponse(
          countCalls == 1
              ? <String, Object?>{'count': 5, 'signStatus': 0}
              : <String, Object?>{'count': 6, 'signStatus': 1},
        );
      }
      return http.Response('unhandled ${request.method} ${request.url}', 500);
    });
    final controller = ZeehoCloudController(httpClient: client);
    addTearDown(controller.dispose);

    final result = await controller.runBackgroundCheckin();

    expect(result, contains('签到成功'));
    expect(result, contains('连续 6 天'));
    expect(controller.signinStatus!.signedToday, isTrue);
    expect(controller.signinStatus!.consecutiveDays, 6);
    expect(infoCalls, 2);
    expect(countCalls, 2);

    final h5Posts = captured
        .where((r) => r.url.path == '/cfmotoservermine/H5/signin')
        .toList();
    expect(h5Posts, hasLength(1));
    expect(h5Posts.single.method, 'POST');
    expect(
      h5Posts.single.url.toString(),
      'https://h5.zeehoev.com/cfmotoservermine/H5/signin?server_name=SMART',
    );
    expect(h5Posts.single.body, isEmpty);
    expect(h5Posts.single.headers['user_id'], 'U42');
    expect(h5Posts.single.headers['appId'], testH5AppId);
    expect(
      RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
      ).hasMatch(h5Posts.single.headers['nonce'] ?? ''),
      isTrue,
    );
    final h5Info = captured
        .where((r) => r.url.path == '/cfmotoservermine/H5/signin/info')
        .toList();
    expect(h5Info, hasLength(2));
    expect(h5Info.first.url.queryParameters['server_name'], 'SMART');
    expect(
      h5Info.first.url.queryParameters['month'],
      '${now.year}-${now.month}',
    );
    // The legacy SMART /signin path must not be used when H5 succeeds.
    expect(
      captured.where((r) => r.url.path == '/cfmotoservermine/signin'),
      isEmpty,
    );
  });

  test(
    'background sign-in skips the write when already signed today',
    () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        _kAppId: testAppId,
        _kAppSecret: testAppSecret,
        _kBasic: testBasic,
        _kToken: accessToken,
        _kUserId: 'U42',
      });
      final captured = <http.Request>[];
      final controller = ZeehoCloudController(
        httpClient: _gateway(
          captured: captured,
          homeData: _defaultHomeData,
          signStatus: () => <String, Object?>{'count': 7, 'signStatus': 1},
        ),
      );
      addTearDown(controller.dispose);

      final result = await controller.runBackgroundCheckin();

      expect(result, '今日已签到，已连续 7 天');
      expect(captured, hasLength(1));
      expect(captured.single.url.path, endsWith('/signin/count'));
      expect(captured.single.method, 'GET');
    },
  );

  test(
    'background sign-in is a no-op without configured credentials or session',
    () async {
      final captured = <http.Request>[];
      final controller = ZeehoCloudController(
        httpClient: _gateway(captured: captured, homeData: _defaultHomeData),
      );
      addTearDown(controller.dispose);
      expect(await controller.runBackgroundCheckin(), 'skipped');
      expect(captured, isEmpty);
    },
  );

  test(
    'forgetAppCredentials removes session, H5 credentials and phone',
    () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        _kAppId: testAppId,
        _kAppSecret: testAppSecret,
        _kBasic: testBasic,
        _kToken: accessToken,
        _kUserId: 'U42',
        'zeeho_phone': _phone,
        'zeeho_h5_app_id': 'h5testap',
        'zeeho_h5_app_secret': 'synthetic-h5-secret',
      });
      final controller = ZeehoCloudController(
        httpClient: _gateway(captured: [], homeData: _defaultHomeData),
      );
      addTearDown(controller.dispose);
      final backgroundResult = await controller.runBackgroundCheckin();
      expect(backgroundResult, isNotEmpty);
      expect(controller.isConfigured, isTrue);
      expect(controller.isLoggedIn, isTrue);

      await controller.forgetAppCredentials();

      const store = FlutterSecureStorage();
      expect(controller.isConfigured, isFalse);
      expect(controller.isLoggedIn, isFalse);
      expect(controller.phone, isNull);
      expect(controller.hasH5Credentials, isFalse);
      for (final key in <String>[
        _kAppId,
        _kAppSecret,
        _kBasic,
        _kToken,
        _kUserId,
        'zeeho_phone',
        'zeeho_h5_app_id',
        'zeeho_h5_app_secret',
      ]) {
        expect(await store.read(key: key), isNull, reason: key);
      }
    },
  );
}
