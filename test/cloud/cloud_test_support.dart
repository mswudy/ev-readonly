import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:evreadonly/cloud/zeeho_api.dart';
import 'package:evreadonly/cloud/zeeho_signature.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Synthetic, non-production credentials used by every test.
const String testAppId = 'test-app-id';
const String testAppSecret = 'test-secret';
const String testBasic = 'dGhpcy1pcy1hLXN5bnRoZXRpYy1iYXNpYy12YWx1ZQ==';
const String testH5AppId = 'h5testap';
const String testH5Secret = '0123456789abcdef0123456789abcdef01234567';
const String accessToken = 'synthetic-access-token-0001';
const String testUserId = 'user-42';

/// Fixed wall clock for deterministic timestamps and calendars.
final DateTime fixedNow = DateTime(2026, 10, 23, 12, 0, 0);

/// A request as seen by the mock transport.
class CapturedRequest {
  CapturedRequest(this.method, this.url, this.headers, this.bodyBytes);

  factory CapturedRequest.from(http.Request request) {
    return CapturedRequest(
      request.method,
      request.url,
      Map<String, String>.from(request.headers),
      List<int>.unmodifiable(request.bodyBytes),
    );
  }

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final List<int> bodyBytes;

  String get body => utf8.decode(bodyBytes, allowMalformed: true);

  Map<String, String> get queryParameters => url.queryParameters;
}

/// Builds a mock client that records every request and answers via [respond].
MockClient mockClient(
  List<CapturedRequest> captured,
  Future<http.Response> Function(http.Request request) respond,
) {
  return MockClient((request) async {
    captured.add(CapturedRequest.from(request));
    return respond(request);
  });
}

/// UTF-8 JSON response (independent of the charset header).
http.Response jsonResponse(Object? body, {int status = 200}) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
  );
}

/// Successful business envelope.
http.Response okResponse([Object? data]) {
  return jsonResponse(<String, Object?>{
    'code': '10000',
    'message': 'ok',
    'data': data,
  });
}

/// The real hash construction, implemented independently in the test from the
/// protocol description: md5Hex(sha1Hex(preimage + param + secret)).
String referenceSign({
  required String preimage,
  required String appId,
  required String nonce,
  required String timestamp,
  required String appSecret,
}) {
  final param = 'appId=$appId&nonce=$nonce&timestamp=$timestamp';
  final inner = sha1
      .convert(utf8.encode('$preimage$param$appSecret'))
      .toString();
  return md5.convert(utf8.encode(inner)).toString();
}

String appStylePreimage(CapturedRequest request) {
  final query = const ZeehoSigner().canonicalQuery(request.url.query);
  if (request.method == 'GET') {
    return '${request.url.origin}${request.url.path}'
        '${query.isEmpty ? '' : '?$query'}';
  }
  return '$query${request.body}';
}

String h5StylePreimage(CapturedRequest request) {
  return '${const ZeehoSigner().canonicalQuery(request.url.query)}${request.body}';
}

/// Creates a client wired to [client] with synthetic credentials and with the
/// clock and random source pinned.
ZeehoApi makeApi(
  http.Client client, {
  ZeehoH5Credentials? h5,
  ZeehoSession? session,
  String appId = testAppId,
  String appSecret = testAppSecret,
  String? basic = testBasic,
  DateTime? now,
  Random? random,
  Duration timeout = const Duration(seconds: 5),
}) {
  return ZeehoApi(
    client: client,
    credentials: ZeehoCredentials(
      appId: appId,
      appSecret: appSecret,
      basic: basic,
    ),
    h5Credentials: h5,
    session: session,
    clock: () => now ?? fixedNow,
    random: random ?? Random(11),
    timeout: timeout,
  );
}

/// Session used by read-endpoint tests.
ZeehoSession loggedInSession({String? uid = testUserId}) {
  return ZeehoSession(token: accessToken, userId: uid);
}

/// H5 credentials with explicit user agents so header assertions are exact.
ZeehoH5Credentials h5Credentials({
  String? userAgent = 'TestUA/1.0',
  String? zeehoUserAgent = 'MOBILE|TEST|ZEEHO_APP',
}) {
  return ZeehoH5Credentials(
    appId: testH5AppId,
    appSecret: testH5Secret,
    userAgent: userAgent,
    zeehoUserAgent: zeehoUserAgent,
  );
}

/// Asserts that [request] carries a complete, valid native App signature and
/// the fixed protocol headers.
void expectAppSigned(
  CapturedRequest request, {
  String appId = testAppId,
  String appSecret = testAppSecret,
}) {
  final nonce = request.headers['nonce'];
  final timestamp = request.headers['timestamp'];
  expect(nonce, isNotNull, reason: 'missing nonce header');
  expect(timestamp, isNotNull, reason: 'missing timestamp header');
  expect(timestamp, '${fixedNow.millisecondsSinceEpoch}');
  expect(nonce!.length, 29);
  expect(RegExp(r'^[A-Za-z0-9]{16}\d+$').hasMatch(nonce), isTrue);
  expect(nonce.endsWith(timestamp!), isTrue);

  final param = 'appId=$appId&nonce=$nonce&timestamp=$timestamp';
  expect(request.headers['appId'], appId);
  expect(request.headers['Cfmoto-X-Param'], param);
  final expected = referenceSign(
    preimage: appStylePreimage(request),
    appId: appId,
    nonce: nonce,
    timestamp: timestamp,
    appSecret: appSecret,
  );
  expect(request.headers['Cfmoto-X-Sign'], expected);
  expect(request.headers['signature'], expected);
  expect(request.headers['Cfmoto-X-Sign-Type'], '0');
  expect(request.headers['Content-Type'], 'application/json;charset=UTF-8');
  expect(request.headers['User-Agent'], 'okhttp/4.9.2');
  for (final value in request.headers.values) {
    expect(
      value.contains(appSecret),
      isFalse,
      reason: 'secret leaked in a header',
    );
  }
  expect(request.body.contains(appSecret), isFalse);
}

/// Asserts that [request] carries a complete, valid H5 (query + body) signature
/// and the H5 headers.
void expectH5Signed(
  CapturedRequest request, {
  required String appId,
  required String appSecret,
  required String userId,
  required String userAgent,
  required String zeehoUserAgent,
  bool uuidNonce = false,
}) {
  final nonceHeader = request.headers['nonce'];
  final timestampHeader = request.headers['timestamp'];
  expect(nonceHeader, isNotNull, reason: 'missing nonce header');
  expect(timestampHeader, isNotNull, reason: 'missing timestamp header');
  final nonce = nonceHeader!;
  final timestamp = timestampHeader!;
  expect(timestamp, '${fixedNow.millisecondsSinceEpoch}');
  if (uuidNonce) {
    expect(
      RegExp(
        r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-4[0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
      ).hasMatch(nonce),
      isTrue,
      reason: 'H5 nonce must be a v4 UUID',
    );
  } else {
    expect(nonce.length, 29);
    expect(nonce.endsWith(timestamp), isTrue);
  }

  final param = 'appId=$appId&nonce=$nonce&timestamp=$timestamp';
  expect(request.headers['appId'], appId);
  expect(request.headers['Cfmoto-X-Param'], param);
  expect(request.headers['Cfmoto-X-Sign-Type'], '0');
  expect(request.headers['Content-Type'], 'application/json;charset=UTF-8');
  final expected = referenceSign(
    preimage: h5StylePreimage(request),
    appId: appId,
    nonce: nonce,
    timestamp: timestamp,
    appSecret: appSecret,
  );
  expect(request.headers['Cfmoto-X-Sign'], expected);
  expect(request.headers['signature'], expected);
  expect(request.headers['Authorization'], 'Bearer $accessToken');
  expect(request.headers['user_id'], userId);
  expect(request.headers['User-Agent'], userAgent);
  expect(request.headers['Zeeho-User-Agent'], zeehoUserAgent);
  for (final value in request.headers.values) {
    expect(
      value.contains(appSecret),
      isFalse,
      reason: 'secret leaked in a header',
    );
  }
  expect(request.body.contains(appSecret), isFalse);
}
