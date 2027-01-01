import 'dart:convert';

import 'package:evreadonly/cloud/zeeho_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'cloud_test_support.dart';

const String gateway = 'https://tapi.zeehoev.com';
const String h5Base = 'https://h5.zeehoev.com';
const String testVin = 'TESTVIN0000000001';
const String minePath = '/v1.0/mine/cfmotoservermine/';
const String appPath = '/v1.0/app/cfmotoserverapp/';

Future<ZeehoException> captureZeehoError(
  Future<Object?> Function() action,
) async {
  try {
    await action();
  } on ZeehoException catch (error) {
    return error;
  }
  fail('expected a ZeehoException');
}

void expectNoSecretInText(String text) {
  expect(text.contains(testAppSecret), isFalse, reason: 'appSecret leaked');
  expect(text.contains(testH5Secret), isFalse, reason: 'H5 secret leaked');
  expect(text.contains(testBasic), isFalse, reason: 'Basic leaked');
  expect(text.contains(accessToken), isFalse, reason: 'token leaked');
  expect(text.contains(testVin), isFalse, reason: 'VIN leaked');
}

void main() {
  group('sendSmsCode', () {
    test('GET authCode/{phone}, anonymous, native signature', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
      );
      await api.sendSmsCode('10000000000');

      final request = captured.single;
      expect(request.method, 'GET');
      expect(request.url.toString(), '$gateway${minePath}authCode/10000000000');
      expect(request.headers.containsKey('Authorization'), isFalse);
      expect(request.headers['Cookie'], isNull);
      expectAppSigned(request);
    });

    test('encodes the phone in the path and trims whitespace', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
      );
      await api.sendSmsCode(' 10000000000 ');
      expect(captured.single.url.path, '${minePath}authCode/10000000000');
      expect(captured.single.url.query, isEmpty);
    });

    test('30121 permit error becomes a typed business error', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': '30121',
            'message': 'permit error',
            'data': null,
          }),
        ),
      );
      final error = await captureZeehoError(
        () => api.sendSmsCode('10000000000'),
      );
      expect(error, isA<ZeehoBusinessException>());
      expect(error.code, '30121');
      expect(error.httpStatus, 200);
      expect(error.message, 'permit error');
      expectNoSecretInText(error.toString());
    });

    test('empty phone fails before any request is sent', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
      );
      await expectLater(
        api.sendSmsCode('   '),
        throwsA(isA<ZeehoConfigurationException>()),
      );
      expect(captured, isEmpty);
    });
  });

  group('loginByPhone', () {
    test(
      'request shape: URL, method, Basic auth, headers, exact body, signature',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => jsonResponse(<String, Object?>{
              'code': '10000',
              'message': 'ok',
              'data': <String, Object?>{
                'tokenInfo': <String, Object?>{
                  'access_token': accessToken,
                  'refresh_token': 'synthetic-refresh-0002',
                  'expires_in': 3600,
                  'userId': testUserId,
                },
              },
            }),
          ),
          basic: testBasic,
        );
        final result = await api.loginByPhone(
          phone: '10000000000',
          authCode: '123456',
        );

        final request = captured.single;
        expect(request.method, 'POST');
        expect(request.url.toString(), '$gateway${minePath}user/loginByPhone');
        expect(request.headers['Authorization'], 'Basic $testBasic');
        expect(
          request.headers['Content-Type'],
          'application/json;charset=UTF-8',
        );
        expect(request.headers['User-Agent'], 'okhttp/4.9.2');
        expect(request.body, '{"phone":"10000000000","authCode":"123456"}');
        expectAppSigned(request);

        // The body signs with the KAT construction: query + body, no URL.
        final nonce = request.headers['nonce']!;
        final timestamp = request.headers['timestamp']!;
        expect(
          request.headers['Cfmoto-X-Sign'],
          referenceSign(
            preimage: request.body,
            appId: testAppId,
            nonce: nonce,
            timestamp: timestamp,
            appSecret: testAppSecret,
          ),
        );

        expect(result.token, accessToken);
        expect(result.refreshToken, 'synthetic-refresh-0002');
        expect(result.userId, testUserId);
        expect(result.expiresAt, fixedNow.add(const Duration(seconds: 3600)));
        expect(api.session, isNotNull);
        expect(api.session!.token, accessToken);
        expect(api.session!.refreshToken, 'synthetic-refresh-0002');
        expect(api.userId, testUserId);
        expectNoSecretInText(result.toString());
      },
    );

    test(
      'uses a stored Basic value verbatim when it already has the prefix',
      () async {
        for (final basic in <String>[
          'Basic $testBasic',
          'basic $testBasic',
          'BASIC   $testBasic',
        ]) {
          final captured = <CapturedRequest>[];
          final api = makeApi(
            mockClient(
              captured,
              (request) async => okResponse(<String, Object?>{
                'tokenInfo': <String, Object?>{'access_token': accessToken},
              }),
            ),
            basic: basic,
          );
          await api.loginByPhone(phone: '10000000000', authCode: '123456');
          expect(captured.single.headers['Authorization'], basic);
        }
      },
    );

    test('login takes userId from data.id when tokenInfo omits it', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'id': '20260825003041623',
            'tokenInfo': <String, Object?>{'access_token': accessToken},
          }),
        ),
      );
      final result = await api.loginByPhone(
        phone: '10000000000',
        authCode: '123456',
      );
      expect(result.userId, '20260825003041623');
      expect(api.userId, '20260825003041623');
      expect(captured.single.headers['Authorization'], 'Basic $testBasic');
    });

    test('missing Basic credential fails before any request is sent', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
        basic: null,
      );
      await expectLater(
        api.loginByPhone(phone: '10000000000', authCode: '123456'),
        throwsA(isA<ZeehoConfigurationException>()),
      );
      expect(captured, isEmpty);
    });

    test('stores no session on business failure (wrong SMS code)', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': '3006CM0002002',
            'message': '验证码有误或已过期',
            'data': null,
          }),
        ),
      );
      final error = await captureZeehoError(
        () => api.loginByPhone(phone: '10000000000', authCode: '000000'),
      );
      expect(error, isA<ZeehoBusinessException>());
      expect(error.code, '3006CM0002002');
      expect(error.message, '验证码有误或已过期');
      expect(api.session, isNull);
      expect(api.userId, isNull);
      expectNoSecretInText(error.toString());
    });

    test('missing access_token in the response is a format error', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async =>
              okResponse(<String, Object?>{'tokenInfo': <String, Object?>{}}),
        ),
      );
      final error = await captureZeehoError(
        () => api.loginByPhone(phone: '10000000000', authCode: '123456'),
      );
      expect(error, isA<ZeehoFormatException>());
      expect(api.session, isNull);
    });

    test('tolerates missing user id / refresh token / expiry', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'tokenInfo': <String, Object?>{'access_token': accessToken},
          }),
        ),
      );
      final result = await api.loginByPhone(
        phone: '10000000000',
        authCode: '123456',
      );
      expect(result.token, accessToken);
      expect(result.userId, isNull);
      expect(result.refreshToken, isNull);
      expect(result.expiresAt, isNull);
      expect(api.session!.userId, isNull);

      // userId can be backfilled from the vehicle home page session.
      api.setSession(result.session.copyWith(userId: 'user-42'));
      expect(api.userId, 'user-42');
      api.clearSession();
      expect(api.session, isNull);
    });

    test('subsequent calls use the stored token as Bearer', () async {
      final captured = <CapturedRequest>[];
      var call = 0;
      final api = makeApi(
        MockClient((request) async {
          captured.add(CapturedRequest.from(request));
          call++;
          if (call == 1) {
            return okResponse(<String, Object?>{
              'tokenInfo': <String, Object?>{'access_token': accessToken},
            });
          }
          return okResponse(<Object?>[
            <String, Object?>{'vinNo': testVin, 'vehicleName': 'Test Bike'},
          ]);
        }),
      );
      await api.loginByPhone(phone: '10000000000', authCode: '123456');
      final vehicles = await api.fetchVehicles();
      expect(vehicles, hasLength(1));
      expect(captured, hasLength(2));
      expect(captured[1].headers['Authorization'], 'Bearer $accessToken');
      expectAppSigned(captured[1]);
    });
  });

  group('error mapping', () {
    test(
      'business code other than 10000 is a ZeehoBusinessException',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => jsonResponse(<String, Object?>{
              'code': '40004',
              'message': '必填项缺失',
              'data': null,
            }),
          ),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(() => api.fetchVehicles());
        expect(error, isA<ZeehoBusinessException>());
        expect(error.code, '40004');
        expect(error.httpStatus, 200);
        expect(error.message, '必填项缺失');
        expect(error.toString(), contains('ZeehoBusinessException'));
        expect(error.toString(), contains('40004'));
        expectNoSecretInText(error.toString());
      },
    );

    test('a numeric code 10000 is accepted as success', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': 10000,
            'message': 'ok',
            'data': <Object?>[],
          }),
        ),
        session: loggedInSession(),
      );
      expect(await api.fetchVehicles(), isEmpty);
    });

    test('a numeric non-success code is reported as a string', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': 40000,
            'message': '',
            'data': null,
          }),
        ),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error, isA<ZeehoBusinessException>());
      expect(error.code, '40000');
      expect(error.message, contains('40000'));
      expect(error.message, isNot(''));
    });

    test(
      'HTTP 401 with XML body is an auth failure, never the raw XML',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => http.Response(
              '<InvalidTokenException><error>invalid_token</error></InvalidTokenException>',
              401,
              headers: const {'content-type': 'application/xml'},
            ),
          ),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(() => api.fetchVehicles());
        expect(error, isA<ZeehoAuthException>());
        expect(error.httpStatus, 401);
        expect(error.code, isNull);
        expect(error.message, '登录状态已失效，请重新登录。');
        expect(error.toString(), isNot(contains('InvalidTokenException')));
        expect(error.toString(), isNot(contains('invalid_token')));
        expectNoSecretInText(error.toString());
      },
    );

    test('HTTP 403 is also an auth failure', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => http.Response('forbidden', 403),
        ),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error, isA<ZeehoAuthException>());
      expect(error.httpStatus, 403);
    });

    test('business code 401 is an auth failure', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': '401',
            'message': 'unauthorized',
            'data': null,
          }),
        ),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error, isA<ZeehoAuthException>());
      expect(error.code, '401');
      expect(error.httpStatus, 200);
    });

    test(
      'HTTP 430 permit error with JSON is a business error carrying status',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => jsonResponse(<String, Object?>{
              'code': '30000',
              'message': 'permit error',
            }, status: 430),
          ),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(() => api.fetchVehicles());
        expect(error, isA<ZeehoBusinessException>());
        expect(error.code, '30000');
        expect(error.httpStatus, 430);
      },
    );

    test('HTTP 30121 permit error on HTTP 200 is a business error', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': '30121',
            'message': 'permit error',
          }),
        ),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(
        () => api.fetchVehicleHome(testVin),
      );
      expect(error, isA<ZeehoBusinessException>());
      expect(error.code, '30121');
      expect(error.httpStatus, 200);
    });

    test('non-2xx without JSON is ZeehoHttpException', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => http.Response('<html>bad gateway</html>', 502),
        ),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error, isA<ZeehoHttpException>());
      expect(error.httpStatus, 502);
      expect(error.toString(), isNot(contains('<html>')));
    });

    test('2xx with non-JSON body is ZeehoFormatException', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => http.Response('not json', 200)),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error, isA<ZeehoFormatException>());
      expect(error.httpStatus, 200);
    });

    test('2xx JSON without code is ZeehoFormatException', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{'message': 'ok'}),
        ),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error, isA<ZeehoFormatException>());
    });

    test('2xx JSON list (not the envelope) is ZeehoFormatException', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<Object?>[1, 2, 3]),
        ),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error, isA<ZeehoFormatException>());
    });

    test(
      'server message is decoded as UTF-8 even without a charset header',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => http.Response.bytes(
              utf8Bytes('{"code":"40000","message":"网络开小差了","data":null}'),
              200,
              headers: const {'content-type': 'application/json'},
            ),
          ),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(() => api.fetchVehicles());
        expect(error.message, '网络开小差了');
      },
    );

    test('server messages echoing client secrets are scrubbed', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': '40000',
            'message':
                'bad secret $testAppSecret basic $testBasic token $accessToken end',
            'data': null,
          }),
        ),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error.message, isNot(contains(testAppSecret)));
      expect(error.message, isNot(contains(testBasic)));
      expect(error.message, isNot(contains(accessToken)));
      expect(error.message, contains('***'));
      expectNoSecretInText(error.toString());
    });

    test('overlong server messages are truncated', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': '40000',
            'message': 'x' * 600,
            'data': null,
          }),
        ),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error.message.length, 301);
      expect(error.message.endsWith('…'), isTrue);
    });

    test(
      'network failure is a transport error without the underlying text',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          MockClient((request) async {
            captured.add(CapturedRequest.from(request));
            throw http.ClientException(
              'socket failed for $accessToken $testAppSecret',
            );
          }),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(() => api.fetchVehicles());
        expect(error, isA<ZeehoTransportException>());
        expect(
          (error as ZeehoTransportException).kind,
          ZeehoTransportKind.network,
        );
        expect(error.httpStatus, isNull);
        expectNoSecretInText(error.toString());
        expect(error.toString(), isNot(contains('socket failed')));
      },
    );

    test('a slow response times out as a transport error', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        MockClient((request) async {
          captured.add(CapturedRequest.from(request));
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return okResponse(null);
        }),
        session: loggedInSession(),
        timeout: const Duration(milliseconds: 5),
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error, isA<ZeehoTransportException>());
      expect(
        (error as ZeehoTransportException).kind,
        ZeehoTransportKind.timeout,
      );
      expect(error.message, contains('超时'));
    });

    test(
      'calling a read endpoint without a session fails before any request',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(captured, (request) async => okResponse(null)),
        );
        for (final call in <Future<Object?> Function()>[
          () => api.fetchVehicles(),
          () => api.fetchVehicleHome(testVin),
          () => api.fetchSigninStatus(),
          () => api.fetchUnreadMessageCount(),
          () => api.fetchTotalPoints(),
          () => api.fetchHomeRideInfo(testVin),
        ]) {
          final error = await captureZeehoError(call);
          expect(error, isA<ZeehoConfigurationException>());
        }
        expect(captured, isEmpty);
      },
    );

    test('missing app credentials fail before any request', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
        session: loggedInSession(),
        appId: '',
      );
      final error = await captureZeehoError(() => api.fetchVehicles());
      expect(error, isA<ZeehoConfigurationException>());
      expect(captured, isEmpty);
    });
  });

  group('vehicles', () {
    test(
      'vehicle/list parses items and never logs the VIN in toString',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => okResponse(<Object?>[
              <String, Object?>{
                'vinNo': testVin,
                'vehicleName': 'Test Bike',
                'vehicleType': 'AE4',
                'virtualFlag': '0',
                'sharedFlag': 1,
              },
              <String, Object?>{
                'vinNo': 'TESTVIN0000000002',
                'vehicleName': 'Second Bike',
                'virtualFlag': 0,
                'sharedFlag': 'false',
              },
            ]),
          ),
          session: loggedInSession(),
        );
        final vehicles = await api.fetchVehicles();
        expect(vehicles, hasLength(2));
        final first = vehicles.first;
        expect(first.vinNo, testVin);
        expect(first.vehicleName, 'Test Bike');
        expect(first.vehicleType, 'AE4');
        expect(first.virtualFlag, isFalse);
        expect(first.sharedFlag, isTrue);
        expect(vehicles[1].vehicleName, 'Second Bike');
        expect(vehicles[1].virtualFlag, isFalse);
        expect(vehicles[1].sharedFlag, isFalse);
        expect(first.raw['vinNo'], testVin);

        final text = vehicles.map((vehicle) => vehicle.toString()).join('\n');
        expect(text, isNot(contains(testVin)));
        expect(text, isNot(contains('TESTVIN0000000002')));
        expect(text, contains('Test Bike'));

        final request = captured.single;
        expect(request.method, 'GET');
        expect(request.url.toString(), '$gateway${appPath}vehicle/list');
        expect(request.headers['Authorization'], 'Bearer $accessToken');
        expectAppSigned(request);
      },
    );

    test('vehicle/list accepts a wrapped list and an empty list', () async {
      final captured = <CapturedRequest>[];
      var call = 0;
      final api = makeApi(
        MockClient((request) async {
          captured.add(CapturedRequest.from(request));
          call++;
          return okResponse(
            call == 1
                ? <String, Object?>{
                    'list': <Object?>[
                      <String, Object?>{
                        'vinNo': testVin,
                        'vehicleName': 'Wrapped',
                      },
                    ],
                  }
                : <Object?>[],
          );
        }),
        session: loggedInSession(),
      );
      final wrapped = await api.fetchVehicles();
      expect(wrapped.single.vehicleName, 'Wrapped');
      expect(await api.fetchVehicles(), isEmpty);
    });

    test('vehicle/list rejects an unusable payload', () async {
      for (final data in <Object?>[
        null,
        'nope',
        <String, Object?>{'unexpected': <Object?>[]},
      ]) {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(captured, (request) async => okResponse(data)),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(() => api.fetchVehicles());
        expect(error, isA<ZeehoFormatException>(), reason: 'data=$data');
      }
    });

    test('vehicleHomePageV2 returns raw map and typed snapshot', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'vinNo': testVin,
            'vehicleName': 'Test Bike',
            'bindingUserId': testUserId,
            'bmssoc': '69',
            'hmiRidableMile': 11,
            'onlineStatus': '1',
            'totalRideMile': 128.5,
            'whetherChargeState': '0',
            'chargeState': 2,
            'seatLockState': 1,
            'location': <String, Object?>{'lat': '30.25', 'lng': 120.1},
            'refreshTime': '2026-10-23 21:00:00',
            'someFutureField': <String, Object?>{'nested': true},
          }),
        ),
        session: loggedInSession(),
      );
      final home = await api.fetchVehicleHome(testVin);
      final snapshot = home.snapshot;

      expect(snapshot.vinNo, testVin);
      expect(snapshot.vehicleName, 'Test Bike');
      expect(snapshot.bindingUserId, testUserId);
      expect(home.bindingUserId, testUserId);
      expect(snapshot.soc, 69);
      expect(snapshot.rangeKm, 11);
      expect(snapshot.online, isTrue);
      expect(snapshot.mileageKm, 128.5);
      expect(snapshot.charging, isFalse);
      expect(snapshot.chargeState, 2);
      expect(snapshot.lockState, 1);
      expect(snapshot.latitude, 30.25);
      expect(snapshot.longitude, 120.1);
      expect(snapshot.updatedAt, DateTime(2026, 10, 23, 21, 0, 0));

      // The raw payload stays complete for fields the UI needs.
      expect(home.raw['someFutureField'], <String, Object?>{'nested': true});
      expect(home.raw['refreshTime'], '2026-10-23 21:00:00');

      final text = '${home.snapshot} $home';
      expect(text, isNot(contains(testVin)));
      expect(text, isNot(contains('30.25')));
      expect(text, isNot(contains('120.1')));

      final request = captured.single;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        '$gateway${appPath}vehicleHomePageV2/$testVin',
      );
      expect(request.queryParameters, isEmpty);
      expectAppSigned(request);
    });

    test('missing fields stay null (nothing fabricated)', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{'vinNo': testVin}),
        ),
        session: loggedInSession(),
      );
      final snapshot = (await api.fetchVehicleHome(testVin)).snapshot;
      expect(snapshot.vinNo, testVin);
      expect(snapshot.vehicleName, isNull);
      expect(snapshot.bindingUserId, isNull);
      expect(snapshot.soc, isNull);
      expect(snapshot.rangeKm, isNull);
      expect(snapshot.online, isNull);
      expect(snapshot.mileageKm, isNull);
      expect(snapshot.charging, isNull);
      expect(snapshot.chargeState, isNull);
      expect(snapshot.lockState, isNull);
      expect(snapshot.latitude, isNull);
      expect(snapshot.longitude, isNull);
      expect(snapshot.updatedAt, isNull);
    });

    test(
      'empty strings and out-of-range values become null, not zero',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => okResponse(<String, Object?>{
              'vinNo': testVin,
              'bmssoc': '',
              'hmiRidableMile': '',
              'onlineStatus': 'OFFLINE',
              'whetherChargeState': '0',
              'totalRideMile': '--',
              'location': <String, Object?>{'lat': '999', 'lng': '999'},
            }),
          ),
          session: loggedInSession(),
        );
        final snapshot = (await api.fetchVehicleHome(testVin)).snapshot;
        expect(snapshot.soc, isNull);
        expect(snapshot.rangeKm, isNull);
        expect(snapshot.online, isFalse);
        expect(snapshot.charging, isFalse);
        expect(snapshot.mileageKm, isNull);
        expect(snapshot.latitude, isNull);
        expect(snapshot.longitude, isNull);
      },
    );

    test(
      'vehicle home rejects non-map data and empty VIN without a request',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(captured, (request) async => okResponse(<Object?>[])),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(
          () => api.fetchVehicleHome(testVin),
        );
        expect(error, isA<ZeehoFormatException>());

        final emptyVinError = await captureZeehoError(
          () => api.fetchVehicleHome('  '),
        );
        expect(emptyVinError, isA<ZeehoConfigurationException>());
        expect(captured, hasLength(1));
      },
    );
  });

  group('sign-in status (read)', () {
    test('signin/count parses count and signStatus', () async {
      final captured = <CapturedRequest>[];
      var call = 0;
      final api = makeApi(
        MockClient((request) async {
          captured.add(CapturedRequest.from(request));
          call++;
          final payloads = <Map<String, Object?>>[
            <String, Object?>{'count': 4, 'signStatus': 1},
            <String, Object?>{'count': '9', 'signStatus': '0'},
            <String, Object?>{'count': 3, 'signStatus': 2},
            <String, Object?>{},
          ];
          return okResponse(payloads[call - 1]);
        }),
        session: loggedInSession(),
      );

      final signed = await api.fetchSigninStatus();
      expect(signed.consecutiveDays, 4);
      expect(signed.signedToday, isTrue);

      final notSigned = await api.fetchSigninStatus();
      expect(notSigned.consecutiveDays, 9);
      expect(notSigned.signedToday, isFalse);

      final unknown = await api.fetchSigninStatus();
      expect(unknown.consecutiveDays, 3);
      expect(unknown.signedToday, isNull);

      final missing = await api.fetchSigninStatus();
      expect(missing.consecutiveDays, isNull);
      expect(missing.signedToday, isNull);

      final request = captured.first;
      expect(request.method, 'GET');
      expect(request.url.toString(), '$gateway${minePath}signin/count');
      expect(request.headers['Authorization'], 'Bearer $accessToken');
      expectAppSigned(request);
    });

    test('historical SMART calendar uses the /cfmotoservermine path without /v1.0', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'signCount': 3,
            'nowSignDetailVos': <Object?>[
              <String, Object?>{
                'createDate': '2026-09-01',
                'signStatue': 3,
                'integralScore': 1,
              },
              <String, Object?>{'createDate': '2026-09-02', 'signStatue': 4},
            ],
          }),
        ),
        session: loggedInSession(),
      );
      final calendar = await api.fetchSmartSigninCalendar(year: 2026, month: 9);

      final request = captured.single;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        '$gateway/cfmotoservermine/signin/info?month=2026-09&server_name=SMART',
      );
      expect(request.url.path, '/cfmotoservermine/signin/info');
      // Native App signing rules: GET preimage includes origin + path + query.
      expectAppSigned(request);

      expect(calendar.progressCount, 3);
      expect(calendar.days, hasLength(2));
      expect(calendar.days.first.status, ZeehoSigninDayStatus.signed);
      expect(calendar.days.first.integralScore, 1);
      expect(calendar.days[1].status, ZeehoSigninDayStatus.missed);
    });

    test('month zero-padding always has two digits', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{}),
        ),
        session: loggedInSession(),
      );
      await api.fetchSmartSigninCalendar(year: 2026, month: 12);
      expect(captured.single.url.queryParameters['month'], '2026-12');
    });

    test('invalid month fails before any request', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
        session: loggedInSession(),
      );
      await expectLater(
        api.fetchSmartSigninCalendar(year: 2026, month: 0),
        throwsA(isA<RangeError>()),
      );
      await expectLater(
        api.fetchSmartSigninCalendar(year: 2026, month: 13),
        throwsA(isA<RangeError>()),
      );
      expect(captured, isEmpty);
    });
  });

  group('messages (read-only)', () {
    test('allUnRead parses a number, numeric string and maps', () async {
      final captured = <CapturedRequest>[];
      var call = 0;
      final api = makeApi(
        MockClient((request) async {
          captured.add(CapturedRequest.from(request));
          call++;
          final payloads = <Object?>[
            15,
            '7',
            <String, Object?>{'count': '7'},
            <String, Object?>{'unreadCount': 3},
            <String, Object?>{
              'unread': {'nested': 1},
              'total': 9,
            },
          ];
          return okResponse(payloads[call - 1]);
        }),
        session: loggedInSession(),
      );
      expect(await api.fetchUnreadMessageCount(), 15);
      expect(await api.fetchUnreadMessageCount(), 7);
      expect(await api.fetchUnreadMessageCount(), 7);
      expect(await api.fetchUnreadMessageCount(), 3);
      expect(await api.fetchUnreadMessageCount(), 9);

      final request = captured.first;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        '$gateway${minePath}app/Message/allUnRead',
      );
      expectAppSigned(request);
    });

    test('unparseable unread count is a format error', () async {
      for (final data in <Object?>[
        null,
        'many',
        <String, Object?>{
          'nested': {'x': 1},
        },
      ]) {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(captured, (request) async => okResponse(data)),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(
          () => api.fetchUnreadMessageCount(),
        );
        expect(error, isA<ZeehoFormatException>(), reason: 'data=$data');
      }
    });

    test(
      'list_v2 sends the read-only query and parses a wrapped page',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => okResponse(<String, Object?>{
              'records': <Object?>[
                <String, Object?>{
                  'id': 'm1',
                  'title': 'Hello',
                  'content': 'World',
                  'createTime': '2026-10-23 10:00:00',
                  'isRead': 0,
                  'messageKind': 3,
                },
                <String, Object?>{
                  'messageId': 22,
                  'msgTitle': 'Second',
                  'msgContent': 'Body 2',
                  'sendTime': 1792770000000,
                  'readFlag': '1',
                  'type': '3',
                },
              ],
              'total': '25',
              'current': 2,
            }),
          ),
          session: loggedInSession(),
        );
        final page = await api.fetchMessages(page: 2, pageSize: 10);

        final request = captured.single;
        expect(request.method, 'GET');
        expect(
          request.url.toString(),
          '$gateway${minePath}app/Message/list_v2'
          '?messageKind=3&page=2&pageSize=10&userId=$testUserId',
        );
        expect(request.headers['Authorization'], 'Bearer $accessToken');
        expectAppSigned(request);
        // Read-only: the request is a GET with no extra action parameter.
        expect(request.body, isEmpty);

        expect(page.items, hasLength(2));
        expect(page.total, 25);
        expect(page.page, 2);
        expect(page.pageSize, 10);
        expect(page.hasMore, isTrue); // 2 * 10 < 25
        final first = page.items.first;
        expect(first.id, 'm1');
        expect(first.title, 'Hello');
        expect(first.content, 'World');
        expect(first.createdAt, DateTime(2026, 10, 23, 10, 0, 0));
        expect(first.isRead, isFalse);
        expect(first.kind, 3);
        final second = page.items[1];
        expect(second.id, '22');
        expect(second.title, 'Second');
        expect(second.content, 'Body 2');
        expect(
          second.createdAt,
          DateTime.fromMillisecondsSinceEpoch(1792770000000),
        );
        expect(second.isRead, isTrue);
        expect(second.kind, 3);
      },
    );

    test('defaults are page=1, pageSize=20, messageKind=3', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<Object?>[
            <String, Object?>{'id': 'm1', 'title': 'Only'},
          ]),
        ),
        session: loggedInSession(),
      );
      final page = await api.fetchMessages();
      expect(
        captured.single.url.query,
        'messageKind=3&page=1&pageSize=20&userId=$testUserId',
      );
      expect(page.items, hasLength(1));
      expect(page.page, 1);
      expect(page.pageSize, 20);
      expect(page.total, isNull);
      expect(page.hasMore, isNull);
      expect(page.raw, isNull);
    });

    test(
      'hasMore is derived from total and page size, or the item count',
      () async {
        final captured = <CapturedRequest>[];
        var call = 0;
        final api = makeApi(
          MockClient((request) async {
            captured.add(CapturedRequest.from(request));
            call++;
            if (call == 1) {
              return okResponse(<String, Object?>{
                'list': <Object?>[
                  <String, Object?>{'id': '1'},
                ],
                'total': 1,
              });
            }
            return okResponse(<String, Object?>{
              'list': <Object?>[
                <String, Object?>{'id': '1'},
                <String, Object?>{'id': '2'},
              ],
            });
          }),
          session: loggedInSession(),
        );
        final full = await api.fetchMessages(page: 1, pageSize: 20);
        expect(full.hasMore, isFalse);
        final short = await api.fetchMessages(page: 1, pageSize: 2);
        expect(
          short.hasMore,
          isNull,
        ); // exactly pageSize items, no total -> unknown
      },
    );

    test('needs a userId; invalid paging fails before any request', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(<Object?>[])),
        session: loggedInSession(uid: null),
      );
      final error = await captureZeehoError(() => api.fetchMessages());
      expect(error, isA<ZeehoConfigurationException>());
      await expectLater(api.fetchMessages(page: 0), throwsA(isA<RangeError>()));
      await expectLater(
        api.fetchMessages(pageSize: 0),
        throwsA(isA<RangeError>()),
      );

      final apiWithUid = makeApi(
        mockClient(captured, (request) async => okResponse(<Object?>[])),
        session: loggedInSession(),
      );
      await expectLater(
        apiWithUid.fetchMessages(page: 0),
        throwsA(isA<RangeError>()),
      );
      await expectLater(
        apiWithUid.fetchMessages(pageSize: 0),
        throwsA(isA<RangeError>()),
      );
      expect(captured, isEmpty);
    });

    test('an unusable message payload is a format error', () async {
      for (final data in <Object?>[
        'nope',
        <String, Object?>{'total': 3},
      ]) {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(captured, (request) async => okResponse(data)),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(() => api.fetchMessages());
        expect(error, isA<ZeehoFormatException>(), reason: 'data=$data');
      }
    });
  });

  group('points and profile', () {
    test('totalIntegral parses number, string and map', () async {
      final captured = <CapturedRequest>[];
      var call = 0;
      final api = makeApi(
        MockClient((request) async {
          captured.add(CapturedRequest.from(request));
          call++;
          final payloads = <Object?>[
            208,
            '99',
            <String, Object?>{'totalIntegral': 150},
          ];
          return okResponse(payloads[call - 1]);
        }),
        session: loggedInSession(),
      );
      expect(await api.fetchTotalPoints(), 208);
      expect(await api.fetchTotalPoints(), 99);
      expect(await api.fetchTotalPoints(), 150);
      final request = captured.first;
      expect(
        request.url.toString(),
        '$gateway${minePath}integral/totalIntegral',
      );
      expectAppSigned(request);
    });

    test('totalIntegral rejects unusable data', () async {
      for (final data in <Object?>[
        null,
        'lots',
        <String, Object?>{'x': 'y'},
      ]) {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(captured, (request) async => okResponse(data)),
          session: loggedInSession(),
        );
        final error = await captureZeehoError(() => api.fetchTotalPoints());
        expect(error, isA<ZeehoFormatException>(), reason: 'data=$data');
      }
    });

    test('integral/getByUserId sends userId and parses task rows', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<Object?>[
            <String, Object?>{
              'code': '1023',
              'remark': '每日首次发帖',
              'integralNumber': 1,
              'createDate': '2026-10-23 08:30:00',
            },
            <String, Object?>{'name': '点赞内容', 'integral': '2'},
          ]),
        ),
        session: loggedInSession(),
      );
      final tasks = await api.fetchPointsTasks();
      final request = captured.single;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        '$gateway${minePath}integral/getByUserId?userId=$testUserId',
      );
      expectAppSigned(request);

      expect(tasks, hasLength(2));
      expect(tasks.first.code, '1023');
      expect(tasks.first.name, '每日首次发帖');
      expect(tasks.first.rewardPoints, 1);
      expect(tasks.first.lastCompletedAt, DateTime(2026, 10, 23, 8, 30, 0));
      expect(tasks.first.remark, '每日首次发帖');
      expect(tasks[1].name, '点赞内容');
      expect(tasks[1].rewardPoints, 2);
    });

    test('points tasks accept a wrapped list and reject junk', () async {
      final captured = <CapturedRequest>[];
      var call = 0;
      final api = makeApi(
        MockClient((request) async {
          captured.add(CapturedRequest.from(request));
          call++;
          return okResponse(
            call == 1
                ? <String, Object?>{
                    'list': <Object?>[
                      <String, Object?>{'name': '任务'},
                    ],
                  }
                : 'junk',
          );
        }),
        session: loggedInSession(),
      );
      final tasks = await api.fetchPointsTasks();
      expect(tasks.single.name, '任务');
      final error = await captureZeehoError(() => api.fetchPointsTasks());
      expect(error, isA<ZeehoFormatException>());
    });

    test('points tasks need a userId', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(<Object?>[])),
        session: loggedInSession(uid: null),
      );
      final error = await captureZeehoError(() => api.fetchPointsTasks());
      expect(error, isA<ZeehoConfigurationException>());
      expect(captured, isEmpty);
    });

    test('profile is read from setting/other/{uid}', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'uid': testUserId,
            'nickname': 'Tester',
            'avatarUrl': 'https://example.test/avatar.png',
            'score': '208',
            'unknownField': 'kept in raw',
          }),
        ),
        session: loggedInSession(),
      );
      final profile = await api.fetchProfile();
      expect(profile.uid, testUserId);
      expect(profile.nickname, 'Tester');
      expect(profile.avatarUrl, 'https://example.test/avatar.png');
      expect(profile.score, 208);
      expect(profile.raw['unknownField'], 'kept in raw');
      expect(
        captured.single.url.toString(),
        '$gateway${minePath}setting/other/$testUserId',
      );
      expect(captured.single.method, 'GET');
      expectAppSigned(captured.single);
    });

    test('profile needs a userId', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{}),
        ),
        session: loggedInSession(uid: null),
      );
      final error = await captureZeehoError(() => api.fetchProfile());
      expect(error, isA<ZeehoConfigurationException>());
      expect(captured, isEmpty);
    });
  });

  group('vehicle widgets and battery info (read-only extras)', () {
    test('vehicle/widgets parses range, voltage, address and location; SOC comes from bmssoc', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'bmssoc': '76',
            'batteryLevel': '100',
            'hmiRidableMile': 68,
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
          }),
        ),
        session: loggedInSession(),
      );
      final widgets = await api.fetchVehicleWidgets(testVin);
      final request = captured.single;
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        '$gateway${appPath}vehicle/widgets/$testVin',
      );
      expectAppSigned(request);
      expect(widgets.socPercent, 76);
      expect(widgets.rangeKm, 68);
      expect(widgets.voltageVolts, 79.1);
      expect(widgets.address, '测试地址');
      expect(widgets.vehicleName, 'Test Bike');
      expect(widgets.imageUrl, 'https://example.test/pic.png');
      expect(widgets.batteryPulledOut, isFalse);
      expect(widgets.headLockState, '1');
      expect(widgets.latitude, 30.25);
      expect(widgets.longitude, 120.1);
      expect(widgets.locationTime, DateTime(2026, 10, 23, 21, 0, 0));
    });

    test(
      'batteryInfo parses charging state, voltage, temperature and usage',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => okResponse(<String, Object?>{
              'chargeStateStr': '充电中',
              'voltage': 79.14,
              'current': 5.5,
              'batteryTemp': 28,
              'soc': '',
              'bmssoc': 64,
              'batteryLevel': '100',
              'hmiRidableMile': 55,
              'powerUseToday': '1.2',
              'powerUseMonth': 23.4,
              'powerChargeMonth': '30',
              'chargeCount': '12',
            }),
          ),
          session: loggedInSession(),
        );
        final battery = await api.fetchBatteryInfo(testVin);
        final request = captured.single;
        expect(request.method, 'GET');
        expect(
          request.url.toString(),
          '$gateway${appPath}batteryInfo/$testVin',
        );
        expectAppSigned(request);
        expect(battery.chargeStateText, '充电中');
        expect(battery.charging, isTrue);
        expect(battery.voltageVolts, 79.14);
        expect(battery.currentAmps, 5.5);
        expect(battery.batteryTempC, 28);
        expect(battery.socPercent, 64);
        expect(battery.rangeKm, 55);
        expect(battery.powerUseToday, 1.2);
        expect(battery.powerUseMonth, 23.4);
        expect(battery.powerChargeMonth, 30);
        expect(battery.chargeCount, 12);
      },
    );

    test('batteryLevel alone is never used as SOC', () async {
      final api = makeApi(
        mockClient(
          <CapturedRequest>[],
          (request) async =>
              okResponse(<String, Object?>{'batteryLevel': '100'}),
        ),
        session: loggedInSession(),
      );
      expect((await api.fetchVehicleWidgets(testVin)).socPercent, isNull);
      expect((await api.fetchBatteryInfo(testVin)).socPercent, isNull);
    });

    test('未充电 is not treated as charging', () async {
      final api = makeApi(
        mockClient(
          <CapturedRequest>[],
          (request) async => okResponse(<String, Object?>{
            'chargeStateStr': '未充电',
            'bmssoc': 30,
          }),
        ),
        session: loggedInSession(),
      );
      final battery = await api.fetchBatteryInfo(testVin);
      expect(battery.chargeStateText, '未充电');
      expect(battery.charging, isFalse);
      expect(battery.socPercent, 30);
    });

    test('extras tolerate missing fields and need a VIN', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{}),
        ),
        session: loggedInSession(),
      );
      final widgets = await api.fetchVehicleWidgets(testVin);
      expect(widgets.socPercent, isNull);
      expect(widgets.voltageVolts, isNull);
      expect(widgets.address, isNull);
      expect(widgets.batteryPulledOut, isNull);
      final battery = await api.fetchBatteryInfo(testVin);
      expect(battery.socPercent, isNull);
      expect(battery.charging, isNull);
      expect(battery.chargeStateText, isNull);
      expect(captured, hasLength(2));
      final error = await captureZeehoError(() => api.fetchVehicleWidgets(' '));
      expect(error, isA<ZeehoConfigurationException>());
      expect(captured, hasLength(2));
    });
  });

  group('tire pressure (read-only extra)', () {
    test(
      'maps front/rear by sensor position and sends vinNo + period',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => okResponse(<String, Object?>{
              'realTimeData': <Object?>[
                <String, Object?>{
                  'sensorPosition': 2,
                  'tirePressure': '2.6',
                  'tireTemp': '36',
                  'warningType': 0,
                },
                <String, Object?>{
                  'sensorPosition': 1,
                  'tirePressure': '2.2',
                  'tireTemp': '31.5',
                  'warningType': 0,
                },
              ],
            }),
          ),
          session: loggedInSession(),
        );
        final tire = await api.fetchTirePressure(testVin);
        final request = captured.single;
        expect(request.method, 'GET');
        expect(request.url.path, '${appPath}app/vehicle/tire/monitoring');
        expect(request.url.host, 'tapi.zeehoev.com');
        expect(request.queryParameters, <String, String>{
          'vinNo': testVin,
          'timePeriodType': '1',
        });
        expectAppSigned(request);
        expect(tire.front!.pressureBar, 2.2);
        expect(tire.front!.tempC, 31.5);
        expect(tire.rear!.pressureBar, 2.6);
        expect(tire.rear!.tempC, 36);
      },
    );

    test('unbound sensors (warningType != 0) expose no readings', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'realTimeData': <Object?>[
              <String, Object?>{
                'sensorPosition': 1,
                'tirePressure': '0',
                'tireTemp': '0',
                'warningType': 1,
              },
              <String, Object?>{
                'sensorPosition': 2,
                'tirePressure': '2.5',
                'warningType': 0,
              },
            ],
          }),
        ),
        session: loggedInSession(),
      );
      final tire = await api.fetchTirePressure(testVin);
      expect(tire.front!.pressureBar, isNull);
      expect(tire.front!.tempC, isNull);
      expect(tire.front!.warningType, 1);
      expect(tire.rear!.pressureBar, 2.5);
      expect(tire.rear!.tempC, isNull);
    });

    test('tolerates an empty payload and requires a VIN', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{}),
        ),
        session: loggedInSession(),
      );
      final tire = await api.fetchTirePressure(testVin);
      expect(tire.front, isNull);
      expect(tire.rear, isNull);
      final error = await captureZeehoError(() => api.fetchTirePressure('  '));
      expect(error, isA<ZeehoConfigurationException>());
      expect(captured, hasLength(1));
    });
  });

  group('riding summaries', () {
    test('homeRideInfo parses summary fields and sends vinNo', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'rideMileageDay': '12.5',
            'ridingTimeDayUnitMinute': 30,
            'lastRideMileage': 3,
            'lastRidingTimeUnitMinute': '15',
            'rideMileageTotal': 400,
          }),
        ),
        session: loggedInSession(),
      );
      final summary = await api.fetchHomeRideInfo(testVin);
      expect(summary.todayMileageKm, 12.5);
      expect(summary.todayDurationMinutes, 30);
      expect(summary.lastRideMileageKm, 3);
      expect(summary.lastRideDurationMinutes, 15);
      expect(captured.single.method, 'GET');
      expect(
        captured.single.url.toString(),
        '$gateway${appPath}homeRideInfo?vinNo=$testVin',
      );
      expectAppSigned(captured.single);
    });

    test('homeRideInfo tolerates null data and rejects junk', () async {
      final captured = <CapturedRequest>[];
      var call = 0;
      final api = makeApi(
        MockClient((request) async {
          captured.add(CapturedRequest.from(request));
          call++;
          return okResponse(call == 1 ? null : 'junk');
        }),
        session: loggedInSession(),
      );
      final empty = await api.fetchHomeRideInfo(testVin);
      expect(empty.todayMileageKm, isNull);
      expect(empty.raw, isEmpty);
      final error = await captureZeehoError(
        () => api.fetchHomeRideInfo(testVin),
      );
      expect(error, isA<ZeehoFormatException>());
    });

    test('myRideInfo uses month=YYYY.MM; monthly totals come from daily rows, not all-time totals', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'rideMileageTotal': 123.4,
            'ridingTimeTotalUnitMinute': 300,
            'rideRecordList': <Object?>[
              <String, Object?>{
                'date': '2026.10.01',
                'rideMileage': '12.5',
                'ridingTimeDayUnitMinute': 30,
                'maxSpeed': 45,
                'avgSpeed': '30.5',
              },
              <String, Object?>{
                'date': '2026.10.02',
                'rideMileage': 0,
                'ridingTimeDayUnitMinute': 0,
                'maxSpeed': '0',
              },
            ],
          }),
        ),
        session: loggedInSession(),
      );
      final month = await api.fetchMyRideInfo(
        vin: testVin,
        year: 2026,
        month: 10,
      );
      expect(
        captured.single.url.toString(),
        '$gateway${appPath}myRideInfo?month=2026.10&vinNo=$testVin',
      );
      expectAppSigned(captured.single);
      // 123.4 / 300 are the vehicle's all-time totals and must not be shown
      // as this month's totals.
      expect(month.totalMileageKm, 12.5);
      expect(month.totalDurationMinutes, 30);
      expect(month.days, hasLength(2));
      final first = month.days.first;
      expect(first.date, '2026.10.01');
      expect(first.day, DateTime(2026, 10, 1));
      expect(first.mileageKm, 12.5);
      expect(first.durationMinutes, 30);
      expect(first.maxSpeedKmh, 45);
      expect(first.avgSpeedKmh, 30.5);
      expect(month.days[1].mileageKm, 0);
      expect(month.days[1].maxSpeedKmh, 0);
    });

    test('myRideInfo zero-pads the month with a dot', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
        session: loggedInSession(),
      );
      final month = await api.fetchMyRideInfo(
        vin: testVin,
        year: 2026,
        month: 3,
      );
      expect(captured.single.url.queryParameters['month'], '2026.03');
      expect(month.days, isEmpty);
      expect(month.totalMileageKm, isNull);
    });

    test('invalid month or VIN fails before any request', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
        session: loggedInSession(),
      );
      await expectLater(
        api.fetchMyRideInfo(vin: testVin, year: 2026, month: 13),
        throwsA(isA<RangeError>()),
      );
      await expectLater(
        api.fetchHomeRideInfo('   '),
        throwsA(isA<ZeehoConfigurationException>()),
      );
      expect(captured, isEmpty);
    });
  });

  group('H5 calendar and H5 check-in', () {
    test('H5 signin/info uses H5 credentials, H5 headers and query-only signing', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{
            'signCount': 7,
            'integralScore': 1,
            'nowSignDetailVos': <Object?>[
              <String, Object?>{
                'createDate': '2026-09-01',
                'signStatue': 3,
                'integralScore': 1,
              },
              <String, Object?>{'createDate': '2026-09-02', 'signStatue': '4'},
              <String, Object?>{'createDate': '2026-09-03', 'signStatue': 5},
              <String, Object?>{'createDate': '2026-09-04', 'signStatue': 0},
              <String, Object?>{'createDate': '2026-09-05', 'signStatue': 2},
              <String, Object?>{'createDate': '2026-09-06', 'signStatue': 9},
            ],
          }),
        ),
        h5: h5Credentials(),
        session: loggedInSession(),
      );
      final calendar = await api.fetchH5SigninCalendar(year: 2026, month: 9);

      final request = captured.single;
      expect(request.method, 'GET');
      // H5 page month is NOT zero-padded.
      expect(
        request.url.toString(),
        '$h5Base/cfmotoservermine/H5/signin/info?month=2026-9&server_name=SMART',
      );
      expectH5Signed(
        request,
        appId: testH5AppId,
        appSecret: testH5Secret,
        userId: testUserId,
        userAgent: 'TestUA/1.0',
        zeehoUserAgent: 'MOBILE|TEST|ZEEHO_APP',
        uuidNonce: true,
      );
      // The H5 signature is query-only, so it differs from the native style.
      expect(
        request.headers['Cfmoto-X-Sign'],
        isNot(
          referenceSign(
            preimage:
                '$h5Base${request.url.path}?month=2026-9&server_name=SMART',
            appId: testH5AppId,
            nonce: request.headers['nonce']!,
            timestamp: request.headers['timestamp']!,
            appSecret: testH5Secret,
          ),
        ),
      );
      expect(request.headers.containsKey('Cookie'), isFalse);

      expect(calendar.progressCount, 7);
      expect(calendar.integralScore, 1);
      expect(calendar.days, hasLength(6));
      expect(
        calendar.days.map((day) => day.status).toList(),
        <ZeehoSigninDayStatus>[
          ZeehoSigninDayStatus.signed,
          ZeehoSigninDayStatus.missed,
          ZeehoSigninDayStatus.signed,
          ZeehoSigninDayStatus.signed,
          ZeehoSigninDayStatus.future,
          ZeehoSigninDayStatus.unknown,
        ],
      );
      expect(calendar.days.first.day, DateTime(2026, 9, 1));
      expect(calendar.days.first.integralScore, 1);
      expect(calendar.days[1].statusCode, 4);
      expect(
        calendar.dayOn(DateTime(2026, 9, 2))!.status,
        ZeehoSigninDayStatus.missed,
      );
      expect(calendar.dayOn(DateTime(2026, 9, 7)), isNull);
    });

    test('H5 default user agents are sent when not configured', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => okResponse(<String, Object?>{}),
        ),
        h5: h5Credentials(userAgent: null, zeehoUserAgent: null),
        session: loggedInSession(),
      );
      await api.fetchH5SigninCalendar(year: 2026, month: 12);
      final request = captured.single;
      expect(request.url.queryParameters['month'], '2026-12');
      expect(request.url.queryParameters['server_name'], 'SMART');
      expect(
        request.headers['User-Agent'],
        ZeehoH5Credentials.defaultUserAgent,
      );
      expect(
        request.headers['Zeeho-User-Agent'],
        ZeehoH5Credentials.defaultZeehoUserAgent,
      );
      expectH5Signed(
        request,
        appId: testH5AppId,
        appSecret: testH5Secret,
        userId: testUserId,
        userAgent: ZeehoH5Credentials.defaultUserAgent,
        zeehoUserAgent: ZeehoH5Credentials.defaultZeehoUserAgent,
        uuidNonce: true,
      );
    });

    test(
      'H5 calendar requires H5 credentials and a userId, without sending',
      () async {
        final captured = <CapturedRequest>[];
        final withoutH5 = makeApi(
          mockClient(captured, (request) async => okResponse(null)),
          session: loggedInSession(),
        );
        final noH5Error = await captureZeehoError(
          () => withoutH5.fetchH5SigninCalendar(year: 2026, month: 9),
        );
        expect(noH5Error, isA<ZeehoConfigurationException>());

        final withoutUid = makeApi(
          mockClient(captured, (request) async => okResponse(null)),
          h5: h5Credentials(),
          session: loggedInSession(uid: null),
        );
        final noUidError = await captureZeehoError(
          () => withoutUid.fetchH5SigninCalendar(year: 2026, month: 9),
        );
        expect(noUidError, isA<ZeehoConfigurationException>());

        final noUidForSignin = await captureZeehoError(withoutUid.h5Signin);
        expect(noUidForSignin, isA<ZeehoConfigurationException>());
        expect(captured, isEmpty);
      },
    );

    test(
      'H5 sign-in POSTs an empty body to ?server_name=SMART with a UUID nonce',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => jsonResponse(<String, Object?>{
              'code': '10000',
              'message': 'ok',
              'data': <String, Object?>{'integralScore': 5},
            }),
          ),
          h5: h5Credentials(),
          session: loggedInSession(),
        );
        final result = await api.h5Signin();
        final request = captured.single;
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          '$h5Base/cfmotoservermine/H5/signin?server_name=SMART',
        );
        expect(request.body, isEmpty);
        expect(request.bodyBytes, isEmpty);
        expectH5Signed(
          request,
          appId: testH5AppId,
          appSecret: testH5Secret,
          userId: testUserId,
          userAgent: 'TestUA/1.0',
          zeehoUserAgent: 'MOBILE|TEST|ZEEHO_APP',
          uuidNonce: true,
        );
        // Independent check: the signed preimage is exactly the query string
        // (the H5 flow sends no body and signs no body).
        expect(
          request.headers['Cfmoto-X-Sign'],
          referenceSign(
            preimage: 'server_name=SMART',
            appId: testH5AppId,
            nonce: request.headers['nonce']!,
            timestamp: request.headers['timestamp']!,
            appSecret: testH5Secret,
          ),
        );
        expect(result.newlySigned, isTrue);
        expect(result.integralScore, 5);
        expect(result.data['integralScore'], 5);
      },
    );

    test('H5 sign-in treats repeatedly_operation as already signed', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': 'repeatedly_operation',
            'message': '请勿重复操作',
            'data': null,
          }),
        ),
        h5: h5Credentials(),
        session: loggedInSession(),
      );
      final result = await api.h5Signin();
      expect(result.newlySigned, isFalse);
      expect(result.integralScore, isNull);
      expect(result.data, isEmpty);
    });

    test('H5 sign-in still reports other business errors', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': '30125',
            'message': 'permit error',
          }),
        ),
        h5: h5Credentials(),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(api.h5Signin);
      expect(error, isA<ZeehoBusinessException>());
      expect(error.code, '30125');
      expect(error.httpStatus, 200);
    });

    test('H5 sign-in without H5 credentials never sends a request', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
        session: loggedInSession(),
      );
      final error = await captureZeehoError(api.h5Signin);
      expect(error, isA<ZeehoConfigurationException>());
      expect(captured, isEmpty);
    });
  });

  group('SMART sign-in', () {
    test(
      'status is a GET on the H5 origin signed with App credentials',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => okResponse(<String, Object?>{
              'lastTime': '2026-10-23 08:00:00',
              'continueDays': '6',
            }),
          ),
          h5: h5Credentials(),
          session: loggedInSession(),
        );
        final status = await api.fetchSmartSigninStatus();
        final request = captured.single;
        expect(request.method, 'GET');
        expect(
          request.url.toString(),
          '$h5Base/cfmotoservermine/signin?server_name=SMART',
        );
        // Signed with the native App appId / appSecret, H5 style preimage.
        expectH5Signed(
          request,
          appId: testAppId,
          appSecret: testAppSecret,
          userId: testUserId,
          userAgent: 'TestUA/1.0',
          zeehoUserAgent: 'MOBILE|TEST|ZEEHO_APP',
        );
        expect(request.headers['appId'], testAppId);
        expect(request.headers['appId'], isNot(testH5AppId));
        expect(status.lastTime, '2026-10-23 08:00:00');
        expect(status.lastTimeAt, DateTime(2026, 10, 23, 8, 0, 0));
        expect(status.consecutiveDays, 6);
        expect(status.signedToday, isTrue);
      },
    );

    test(
      'status works without H5 credentials using default H5 user agents',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => okResponse(<String, Object?>{
              'lastTime': '2026-10-22 23:59:59',
              'continueDays': 2,
            }),
          ),
          session: loggedInSession(),
        );
        final status = await api.fetchSmartSigninStatus();
        final request = captured.single;
        expectH5Signed(
          request,
          appId: testAppId,
          appSecret: testAppSecret,
          userId: testUserId,
          userAgent: ZeehoH5Credentials.defaultUserAgent,
          zeehoUserAgent: ZeehoH5Credentials.defaultZeehoUserAgent,
        );
        expect(status.signedToday, isFalse);
        expect(status.consecutiveDays, 2);
      },
    );

    test('status signedToday is null for an unparseable lastTime, false when absent', () async {
      final captured = <CapturedRequest>[];
      var call = 0;
      final api = makeApi(
        MockClient((request) async {
          captured.add(CapturedRequest.from(request));
          call++;
          final payloads = <Object?>[
            <String, Object?>{'lastTime': 'yesterday-ish', 'continueDays': 1},
            null,
            <String, Object?>{
              'lastTime': DateTime(2026, 10, 23, 9).millisecondsSinceEpoch,
              'continueDays': 4,
            },
          ];
          return okResponse(payloads[call - 1]);
        }),
        session: loggedInSession(),
      );

      final unclear = await api.fetchSmartSigninStatus();
      expect(unclear.signedToday, isNull);
      expect(unclear.lastTimeAt, isNull);
      expect(unclear.lastTime, 'yesterday-ish');

      final never = await api.fetchSmartSigninStatus();
      expect(never.signedToday, isFalse);
      expect(never.lastTime, isNull);
      expect(never.consecutiveDays, isNull);

      final epoch = await api.fetchSmartSigninStatus();
      expect(epoch.signedToday, isTrue);
      expect(epoch.lastTimeAt, DateTime(2026, 10, 23, 9));
    });

    test('SMART check-in POSTs an empty body to the same URL', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(
          captured,
          (request) async => jsonResponse(<String, Object?>{
            'code': '10000',
            'message': 'ok',
            'data': <String, Object?>{'integralScore': 2},
          }),
        ),
        session: loggedInSession(),
      );
      final result = await api.smartSignin();
      final request = captured.single;
      expect(request.method, 'POST');
      expect(
        request.url.toString(),
        '$h5Base/cfmotoservermine/signin?server_name=SMART',
      );
      expect(request.bodyBytes, isEmpty);
      expectH5Signed(
        request,
        appId: testAppId,
        appSecret: testAppSecret,
        userId: testUserId,
        userAgent: ZeehoH5Credentials.defaultUserAgent,
        zeehoUserAgent: ZeehoH5Credentials.defaultZeehoUserAgent,
      );
      // Preimage is the canonical query plus the empty body.
      expect(
        request.headers['Cfmoto-X-Sign'],
        referenceSign(
          preimage: 'server_name=SMART',
          appId: testAppId,
          nonce: request.headers['nonce']!,
          timestamp: request.headers['timestamp']!,
          appSecret: testAppSecret,
        ),
      );
      expect(result.newlySigned, isTrue);
      expect(result.integralScore, 2);
    });

    test(
      'SMART check-in treats repeatedly_operation as already signed',
      () async {
        final captured = <CapturedRequest>[];
        final api = makeApi(
          mockClient(
            captured,
            (request) async => jsonResponse(<String, Object?>{
              'code': 'repeatedly_operation',
              'message': '重复操作',
              'data': null,
            }),
          ),
          session: loggedInSession(),
        );
        final result = await api.smartSignin();
        expect(result.newlySigned, isFalse);
        expect(result.integralScore, isNull);
      },
    );

    test('SMART endpoints need a userId and never send without one', () async {
      final captured = <CapturedRequest>[];
      final api = makeApi(
        mockClient(captured, (request) async => okResponse(null)),
        session: loggedInSession(uid: null),
      );
      expect(
        await captureZeehoError(api.fetchSmartSigninStatus),
        isA<ZeehoConfigurationException>(),
      );
      expect(
        await captureZeehoError(api.smartSignin),
        isA<ZeehoConfigurationException>(),
      );
      expect(captured, isEmpty);
    });
  });

  group('credential redaction', () {
    test('ZeehoCredentials.toString hides every value', () {
      const credentials = ZeehoCredentials(
        appId: testAppId,
        appSecret: testAppSecret,
        basic: testBasic,
      );
      final text = credentials.toString();
      expect(text.contains(testAppId), isFalse);
      expect(text.contains(testAppSecret), isFalse);
      expect(text.contains(testBasic), isFalse);
      expect(text, contains('<redacted>'));
      expect(text, contains('basic: <set>'));

      const withoutBasic = ZeehoCredentials(
        appId: testAppId,
        appSecret: testAppSecret,
      );
      expect(withoutBasic.toString(), contains('basic: <unset>'));
      expect(withoutBasic.basicAuthorization, isNull);
      expect(withoutBasic.hasBasic, isFalse);
    });

    test(
      'basicAuthorization adds the prefix once and tolerates empty input',
      () {
        expect(
          const ZeehoCredentials(
            appId: 'a',
            appSecret: 'b',
            basic: 'abc',
          ).basicAuthorization,
          'Basic abc',
        );
        expect(
          const ZeehoCredentials(
            appId: 'a',
            appSecret: 'b',
            basic: 'Basic abc',
          ).basicAuthorization,
          'Basic abc',
        );
        expect(
          const ZeehoCredentials(
            appId: 'a',
            appSecret: 'b',
            basic: '   ',
          ).basicAuthorization,
          isNull,
        );
      },
    );

    test('ZeehoH5Credentials.toString hides values', () {
      final credentials = h5Credentials();
      final text = credentials.toString();
      expect(text.contains(testH5AppId), isFalse);
      expect(text.contains(testH5Secret), isFalse);
      expect(text, contains('<redacted>'));
      expect(text, contains('userAgent: <set>'));
      final defaults = h5Credentials(userAgent: null, zeehoUserAgent: null);
      expect(defaults.toString(), contains('userAgent: <default>'));
    });

    test('ZeehoSession and ZeehoLoginResult toString hide tokens', () {
      const session = ZeehoSession(
        token: accessToken,
        userId: testUserId,
        refreshToken: 'synthetic-refresh-0002',
      );
      final sessionText = session.toString();
      expect(sessionText.contains(accessToken), isFalse);
      expect(sessionText.contains('synthetic-refresh-0002'), isFalse);
      expect(sessionText.contains(testUserId), isFalse);
      expect(sessionText, contains('<redacted>'));

      const result = ZeehoLoginResult(session: session);
      expect(result.toString().contains(accessToken), isFalse);
      expect(result.token, accessToken);
      session.copyWith(userId: 'other');
      expect(session.userId, testUserId);
    });
  });
}

List<int> utf8Bytes(String text) => utf8.encode(text);
