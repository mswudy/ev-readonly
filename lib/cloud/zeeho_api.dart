// Named constructor parameters map to private fields on purpose: the public
// API is `client:` / `credentials:` while the client, credentials and session
// stay private to this class.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'zeeho_models.dart';
import 'zeeho_signature.dart';

export 'zeeho_models.dart';

/// Fixed gateway origin for the native App endpoints.
const String _gatewayOrigin = 'https://tapi.zeehoev.com';

/// Fixed origin serving the H5 sign-in page and its APIs.
const String _h5Origin = 'https://h5.zeehoev.com';

/// Native App 3.0.6 business prefixes.
const String _appPrefix = '/v1.0/app/cfmotoserverapp/';
const String _minePrefix = '/v1.0/mine/cfmotoservermine/';

/// Prefix of the H5 sign-in APIs (no `/v1.0` segment).
const String _h5MinePrefix = '/cfmotoservermine/';

// ---------------------------------------------------------------------------
// Errors
// ---------------------------------------------------------------------------

/// Base class of every error raised by the ZEEHO cloud client.
///
/// [message] is safe to show to the user. Errors carry the business [code]
/// and HTTP [httpStatus] when known, and never contain credentials, tokens,
/// phone numbers, VINs or raw response bodies.
sealed class ZeehoException implements Exception {
  const ZeehoException(this.message, {this.code, this.httpStatus});

  final String message;
  final String? code;
  final int? httpStatus;

  @override
  String toString() {
    final parts = <String>[
      if (code != null) 'code: $code',
      if (httpStatus != null) 'httpStatus: $httpStatus',
      'message: $message',
    ];
    return '$runtimeType(${parts.join(', ')})';
  }
}

/// The session token is missing, expired or rejected (HTTP 401/403, or a
/// business `code` of `401`).
final class ZeehoAuthException extends ZeehoException {
  const ZeehoAuthException(super.message, {super.code, super.httpStatus});
}

/// The gateway answered with a business code other than success.
final class ZeehoBusinessException extends ZeehoException {
  const ZeehoBusinessException(super.message, {super.code, super.httpStatus});
}

/// A non-2xx HTTP response that did not carry a usable business envelope.
final class ZeehoHttpException extends ZeehoException {
  const ZeehoHttpException(super.message, {super.code, super.httpStatus});
}

/// The response was not the expected JSON envelope or lacked required fields.
final class ZeehoFormatException extends ZeehoException {
  const ZeehoFormatException(super.message, {super.code, super.httpStatus});
}

/// Kind of transport failure, for retry UX.
enum ZeehoTransportKind { network, timeout }

/// The request never produced a response (connection error or timeout).
final class ZeehoTransportException extends ZeehoException {
  const ZeehoTransportException(
    super.message, {
    this.kind = ZeehoTransportKind.network,
    super.httpStatus,
  });

  final ZeehoTransportKind kind;
}

/// Required configuration (credentials, session, userId, arguments) is
/// missing; no request was sent.
final class ZeehoConfigurationException extends ZeehoException {
  const ZeehoConfigurationException(
    super.message, {
    super.code,
    super.httpStatus,
  });
}

// ---------------------------------------------------------------------------
// Credentials and session
// ---------------------------------------------------------------------------

/// Native App credentials. They are supplied by the user at runtime and are
/// never embedded in this library.
class ZeehoCredentials {
  const ZeehoCredentials({
    required this.appId,
    required this.appSecret,
    this.basic,
  });

  final String appId;
  final String appSecret;

  /// Login-only `Basic` credential. Accepts the bare base64 value or a value
  /// that already starts with `Basic `.
  final String? basic;

  bool get hasSigningCredentials =>
      appId.trim().isNotEmpty && appSecret.trim().isNotEmpty;

  bool get hasBasic => (basic ?? '').trim().isNotEmpty;

  /// Ready-to-send `Authorization` value for the login request, or `null` when
  /// no Basic credential was supplied. A `Basic ` prefix already present in
  /// [basic] is kept verbatim and is not added twice.
  String? get basicAuthorization {
    final value = basic;
    if (value == null || value.trim().isEmpty) {
      return null;
    }
    return RegExp(r'^Basic\s+', caseSensitive: false).hasMatch(value)
        ? value
        : 'Basic $value';
  }

  @override
  String toString() =>
      'ZeehoCredentials(appId: <redacted>, appSecret: <redacted>, '
      'basic: ${hasBasic ? '<set>' : '<unset>'})';
}

/// H5 credentials and client identifiers used by the H5 sign-in APIs.
///
/// The defaults are generic placeholders (a stock Android WebView user agent
/// and a plain `ZEEHO_APP` identifier). If the gateway rejects them, supply
/// the user agent strings captured from the user's own device.
class ZeehoH5Credentials {
  const ZeehoH5Credentials({
    required this.appId,
    required this.appSecret,
    this.userAgent,
    this.zeehoUserAgent,
  });

  final String appId;
  final String appSecret;

  /// `User-Agent` header for H5 requests; `null` uses [defaultUserAgent].
  final String? userAgent;

  /// `Zeeho-User-Agent` header for H5 requests; `null` uses
  /// [defaultZeehoUserAgent].
  final String? zeehoUserAgent;

  static const String defaultUserAgent =
      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36 '
      'Zeeho/3.0.6';

  static const String defaultZeehoUserAgent =
      'MOBILE|Android|13|ZEEHO_APP|3.0.6';

  String get effectiveUserAgent =>
      (userAgent == null || userAgent!.trim().isEmpty)
      ? defaultUserAgent
      : userAgent!;

  String get effectiveZeehoUserAgent =>
      (zeehoUserAgent == null || zeehoUserAgent!.trim().isEmpty)
      ? defaultZeehoUserAgent
      : zeehoUserAgent!;

  bool get hasSigningCredentials =>
      appId.trim().isNotEmpty && appSecret.trim().isNotEmpty;

  @override
  String toString() =>
      'ZeehoH5Credentials(appId: <redacted>, appSecret: <redacted>, '
      'userAgent: ${userAgent == null ? '<default>' : '<set>'}, '
      'zeehoUserAgent: ${zeehoUserAgent == null ? '<default>' : '<set>'})';
}

/// The active account session.
class ZeehoSession {
  const ZeehoSession({
    required this.token,
    this.userId,
    this.refreshToken,
    this.expiresAt,
  });

  /// Bearer access token from `data.tokenInfo.access_token`.
  final String token;

  /// Account id used by message, points and profile endpoints.
  final String? userId;

  /// Refresh token from the login response when the server includes one; this
  /// client never attempts to refresh it.
  final String? refreshToken;

  /// Expiry derived from the login response when present.
  final DateTime? expiresAt;

  /// Returns a copy with the given fields overridden. The token is unchanged.
  ZeehoSession copyWith({
    String? userId,
    String? refreshToken,
    DateTime? expiresAt,
  }) {
    return ZeehoSession(
      token: token,
      userId: userId ?? this.userId,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAt: expiresAt ?? this.expiresAt,
    );
  }

  @override
  String toString() =>
      'ZeehoSession(token: <redacted>, userId: ${userId == null ? '<unset>' : '<set>'}, '
      'refreshToken: ${refreshToken == null ? '<unset>' : '<set>'}, expiresAt: $expiresAt)';
}

/// Result of a successful phone login. Also stored on the client as the active
/// session.
class ZeehoLoginResult {
  const ZeehoLoginResult({
    required this.session,
    this.raw = const <String, dynamic>{},
  });

  final ZeehoSession session;

  /// The `data` object of the login response.
  final Map<String, dynamic> raw;

  String get token => session.token;
  String? get refreshToken => session.refreshToken;
  String? get userId => session.userId;
  DateTime? get expiresAt => session.expiresAt;

  @override
  String toString() => 'ZeehoLoginResult(session: $session)';
}

enum _Auth { bearer, basic, none }

class _Envelope {
  const _Envelope({
    required this.code,
    required this.message,
    required this.data,
    required this.httpStatus,
  });

  final String code;
  final String? message;
  final Object? data;
  final int httpStatus;
}

// ---------------------------------------------------------------------------
// Client
// ---------------------------------------------------------------------------

/// Read-only ZEEHO cloud client.
///
/// Only account and read endpoints are implemented. The only state-changing
/// calls are sending a login SMS, logging in and signing in (the daily check-in
/// write). Endpoint paths are fixed constants; there is no generic
/// "call any endpoint" method.
///
/// The client owns no logs and no persistence. [http.Client], clock, random
/// source and signer are injected so behavior is deterministic in tests.
class ZeehoApi {
  ZeehoApi({
    required http.Client client,
    required ZeehoCredentials credentials,
    ZeehoH5Credentials? h5Credentials,
    ZeehoSession? session,
    DateTime Function()? clock,
    Random? random,
    ZeehoSigner signer = const ZeehoSigner(),
    Duration timeout = const Duration(seconds: 20),
  }) : _client = client,
       _credentials = credentials,
       _h5Credentials = h5Credentials,
       _session = session,
       _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure(),
       _signer = signer,
       _timeout = timeout,
       assert(timeout > Duration.zero, 'timeout must be positive');

  final http.Client _client;
  final ZeehoCredentials _credentials;
  final ZeehoH5Credentials? _h5Credentials;
  final ZeehoSigner _signer;
  final DateTime Function() _clock;
  final Random _random;
  final Duration _timeout;
  ZeehoSession? _session;

  /// The active session, or `null` when logged out.
  ZeehoSession? get session => _session;

  /// Account id of the active session, when known.
  String? get userId => _session?.userId;

  /// Replaces the active session; pass `null` to log out.
  void setSession(ZeehoSession? session) {
    _session = session;
  }

  /// Clears the active session.
  void clearSession() {
    _session = null;
  }

  // -------------------------------------------------------------------------
  // Account
  // -------------------------------------------------------------------------

  /// Sends the SMS login code (`GET authCode/{phone}`). No Authorization
  /// header is sent for this request.
  Future<void> sendSmsCode(String phone) async {
    final normalized = phone.trim();
    if (normalized.isEmpty) {
      throw const ZeehoConfigurationException('手机号不能为空。');
    }
    await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_minePrefix'
          'authCode/${Uri.encodeComponent(normalized)}',
      auth: _Auth.none,
    );
  }

  /// Logs in with phone + SMS code (`POST user/loginByPhone`, Basic auth) and
  /// stores the returned session on this client.
  ///
  /// The login response carries `data.tokenInfo.access_token`; a refresh token
  /// and expiry are kept when present. When the response has no user id, set
  /// it later from [ZeehoVehicleHome.bindingUserId] via [setSession].
  Future<ZeehoLoginResult> loginByPhone({
    required String phone,
    required String authCode,
  }) async {
    final body = jsonEncode(<String, String>{
      'phone': phone.trim(),
      'authCode': authCode.trim(),
    });
    final envelope = await _send(
      method: 'POST',
      origin: _gatewayOrigin,
      path:
          '$_minePrefix'
          'user/loginByPhone',
      body: body,
      auth: _Auth.basic,
    );
    final data = _requireMap(envelope.data);
    final tokenInfo =
        ZeehoParse.toMap(data['tokenInfo']) ?? const <String, dynamic>{};
    final token = ZeehoParse.toText(
      tokenInfo['access_token'] ??
          tokenInfo['accessToken'] ??
          data['access_token'] ??
          data['accessToken'] ??
          data['token'],
    );
    if (token == null) {
      throw const ZeehoFormatException('登录响应中缺少访问令牌。');
    }
    final refreshToken = ZeehoParse.toText(
      tokenInfo['refresh_token'] ??
          tokenInfo['refreshToken'] ??
          data['refresh_token'] ??
          data['refreshToken'],
    );
    final userInfo = ZeehoParse.toMap(data['userInfo']);
    final user = ZeehoParse.toMap(data['user']);
    final userId = ZeehoParse.toText(
      tokenInfo['userId'] ??
          tokenInfo['user_id'] ??
          tokenInfo['uid'] ??
          data['userId'] ??
          data['user_id'] ??
          data['uid'] ??
          data['id'] ??
          userInfo?['id'] ??
          userInfo?['userId'] ??
          userInfo?['uid'] ??
          user?['id'] ??
          user?['userId'] ??
          user?['uid'],
    );
    DateTime? expiresAt;
    final absoluteExpiry = ZeehoParse.toDateTime(
      tokenInfo['expiresAt'] ??
          tokenInfo['expires_at'] ??
          tokenInfo['expireTime'] ??
          tokenInfo['expire_time'] ??
          data['expiresAt'] ??
          data['expires_at'],
    );
    if (absoluteExpiry != null) {
      expiresAt = absoluteExpiry;
    } else {
      final seconds = ZeehoParse.toInt(
        tokenInfo['expires_in'] ??
            tokenInfo['expiresIn'] ??
            tokenInfo['expireIn'] ??
            data['expires_in'] ??
            data['expiresIn'],
      );
      if (seconds != null && seconds > 0) {
        expiresAt = _clock().add(Duration(seconds: seconds));
      }
    }
    final session = ZeehoSession(
      token: token,
      userId: userId,
      refreshToken: refreshToken,
      expiresAt: expiresAt,
    );
    _session = session;
    return ZeehoLoginResult(session: session, raw: data);
  }

  // -------------------------------------------------------------------------
  // Vehicles
  // -------------------------------------------------------------------------

  /// Lists the vehicles bound to the account (`GET vehicle/list`).
  Future<List<ZeehoVehicle>> fetchVehicles() async {
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_appPrefix'
          'vehicle/list',
    );
    final items = _requireListOfMaps(envelope.data, const [
      'list',
      'vehicleList',
      'records',
      'vehicles',
    ]);
    return items.map(ZeehoVehicle.fromMap).toList(growable: false);
  }

  /// Reads the full vehicle home page (`GET vehicleHomePageV2/{vin}`).
  ///
  /// Returns the untouched 140+ field payload in [ZeehoVehicleHome.raw] plus a
  /// typed [ZeehoVehicleHome.snapshot] whose missing fields are `null`.
  Future<ZeehoVehicleHome> fetchVehicleHome(String vin) async {
    final normalized = _requireVin(vin);
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_appPrefix'
          'vehicleHomePageV2/${Uri.encodeComponent(normalized)}',
    );
    final data = _requireMap(envelope.data);
    return ZeehoVehicleHome(
      raw: data,
      snapshot: ZeehoVehicleSnapshot.fromMap(data),
    );
  }

  /// Reads the widget-oriented vehicle summary
  /// (`GET vehicle/widgets/{vinNo}`): SOC (`bmssoc`), range, voltage, address,
  /// location and vehicle name/image. Read-only.
  Future<ZeehoVehicleWidgets> fetchVehicleWidgets(String vin) async {
    final normalized = _requireVin(vin);
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_appPrefix'
          'vehicle/widgets/${Uri.encodeComponent(normalized)}',
    );
    return ZeehoVehicleWidgets.fromMap(_requireMap(envelope.data));
  }

  /// Reads cloud battery/charging telemetry (`GET batteryInfo/{vinNo}`):
  /// charging state, voltage, current, temperature, SOC, range and energy
  /// usage. Read-only.
  Future<ZeehoBatteryInfo> fetchBatteryInfo(String vin) async {
    final normalized = _requireVin(vin);
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_appPrefix'
          'batteryInfo/${Uri.encodeComponent(normalized)}',
    );
    return ZeehoBatteryInfo.fromMap(_requireMap(envelope.data));
  }

  /// Reads the optional cloud TPMS data
  /// (`GET app/vehicle/tire/monitoring?vinNo=&timePeriodType=1`). Read-only;
  /// vehicles without a bound sensor simply return no readings.
  Future<ZeehoTirePressure> fetchTirePressure(String vin) async {
    final normalized = _requireVin(vin);
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_appPrefix'
          'app/vehicle/tire/monitoring',
      query: <String, String>{'vinNo': normalized, 'timePeriodType': '1'},
    );
    final map = ZeehoParse.toMap(envelope.data);
    if (map == null) return const ZeehoTirePressure();
    return ZeehoTirePressure.fromMap(map);
  }

  // -------------------------------------------------------------------------
  // Sign-in (read status + the daily sign-in write)
  // -------------------------------------------------------------------------

  /// Reads consecutive days and today's sign-in state (`GET signin/count`).
  Future<ZeehoSigninStatus> fetchSigninStatus() async {
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_minePrefix'
          'signin/count',
    );
    return ZeehoSigninStatus.fromMap(_requireMap(envelope.data));
  }

  /// Reads the historical SMART sign-in calendar through the native gateway
  /// (`GET /cfmotoservermine/signin/info?month=YYYY-MM&server_name=SMART`).
  ///
  /// This path has no `/v1.0` segment and is signed with the native App rules
  /// and credentials. The month is zero-padded (`2026-09`).
  Future<ZeehoSigninCalendar> fetchSmartSigninCalendar({
    required int year,
    required int month,
  }) async {
    _checkMonth(month);
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path: '/cfmotoservermine/signin/info',
      query: <String, String>{
        'month': '$year-${_twoDigits(month)}',
        'server_name': 'SMART',
      },
    );
    return ZeehoSigninCalendar.fromData(envelope.data);
  }

  // -------------------------------------------------------------------------
  // Messages (read-only)
  // -------------------------------------------------------------------------

  /// Reads the unread message count (`GET app/Message/allUnRead`).
  Future<int> fetchUnreadMessageCount() async {
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_minePrefix'
          'app/Message/allUnRead',
    );
    final count = ZeehoParse.unreadCount(envelope.data);
    if (count == null || count < 0) {
      throw const ZeehoFormatException('未读消息数无法解析。');
    }
    return count;
  }

  /// Reads one page of the message list (`GET app/Message/list_v2`).
  ///
  /// Read-only: this client has no message state-changing call at all. Needs
  /// [ZeehoSession.userId] (from login or [ZeehoVehicleHome.bindingUserId]).
  Future<ZeehoMessagePage> fetchMessages({
    int page = 1,
    int pageSize = 20,
    int messageKind = 3,
  }) async {
    if (page < 1) {
      throw RangeError.value(page, 'page', '页码必须大于等于 1');
    }
    if (pageSize < 1) {
      throw RangeError.value(pageSize, 'pageSize', '每页数量必须大于等于 1');
    }
    final uid = _requireUserId();
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_minePrefix'
          'app/Message/list_v2',
      query: <String, String>{
        'userId': uid,
        'page': '$page',
        'pageSize': '$pageSize',
        'messageKind': '$messageKind',
      },
    );
    try {
      return ZeehoMessagePage.fromData(
        envelope.data,
        page: page,
        pageSize: pageSize,
      );
    } on FormatException {
      throw ZeehoFormatException(
        '消息列表数据无法解析（${_payloadShape(envelope.data)}）。',
      );
    }
  }

  // -------------------------------------------------------------------------
  // Points and profile
  // -------------------------------------------------------------------------

  /// Reads the total points (`GET integral/totalIntegral`).
  Future<int> fetchTotalPoints() async {
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_minePrefix'
          'integral/totalIntegral',
    );
    final total = ZeehoParse.totalIntegral(envelope.data);
    if (total == null || total < 0) {
      throw const ZeehoFormatException('积分数据无法解析。');
    }
    return total;
  }

  /// Reads the points task list (`GET integral/getByUserId?userId=`).
  /// Needs [ZeehoSession.userId].
  Future<List<ZeehoPointsTask>> fetchPointsTasks() async {
    final uid = _requireUserId();
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_minePrefix'
          'integral/getByUserId',
      query: <String, String>{'userId': uid},
    );
    try {
      return ZeehoPointsTask.listFromData(envelope.data);
    } on FormatException {
      throw const ZeehoFormatException('积分任务数据无法解析。');
    }
  }

  /// Reads the account profile (`GET setting/other/{uid}`).
  /// Needs [ZeehoSession.userId].
  Future<ZeehoProfile> fetchProfile() async {
    final uid = _requireUserId();
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_minePrefix'
          'setting/other/${Uri.encodeComponent(uid)}',
    );
    return ZeehoProfile.fromMap(_requireMap(envelope.data));
  }

  // -------------------------------------------------------------------------
  // Riding summaries
  // -------------------------------------------------------------------------

  /// Reads the recent riding summary (`GET homeRideInfo?vinNo=`).
  Future<ZeehoRideSummary> fetchHomeRideInfo(String vin) async {
    final normalized = _requireVin(vin);
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_appPrefix'
          'homeRideInfo',
      query: <String, String>{'vinNo': normalized},
    );
    if (envelope.data == null) {
      return const ZeehoRideSummary();
    }
    final map = ZeehoParse.toMap(envelope.data);
    if (map == null) {
      throw const ZeehoFormatException('骑行摘要数据无法解析。');
    }
    return ZeehoRideSummary.fromMap(map);
  }

  /// Reads one month of daily riding records (`GET myRideInfo?vinNo=&month=`).
  ///
  /// The month is sent as `YYYY.MM` (dot separated, zero padded).
  Future<ZeehoMonthRide> fetchMyRideInfo({
    required String vin,
    required int year,
    required int month,
  }) async {
    final normalized = _requireVin(vin);
    _checkMonth(month);
    final envelope = await _send(
      method: 'GET',
      origin: _gatewayOrigin,
      path:
          '$_appPrefix'
          'myRideInfo',
      query: <String, String>{
        'vinNo': normalized,
        'month': '$year.${_twoDigits(month)}',
      },
    );
    if (envelope.data == null) {
      return const ZeehoMonthRide();
    }
    final map = ZeehoParse.toMap(envelope.data);
    if (map == null) {
      throw const ZeehoFormatException('月度骑行数据无法解析。');
    }
    return ZeehoMonthRide.fromMap(map);
  }

  // -------------------------------------------------------------------------
  // H5 sign-in calendar and H5 check-in
  // -------------------------------------------------------------------------

  /// Reads the H5 sign-in calendar
  /// (`GET https://h5.zeehoev.com/cfmotoservermine/H5/signin/info?month=YYYY-M&server_name=SMART`).
  ///
  /// Signed with the H5 credentials (query-only preimage and a UUID nonce, as
  /// used by the current H5 sign-in page), sends the H5 headers including
  /// `user_id`, and expects the month as `YYYY-M` (not zero-padded). Needs
  /// [ZeehoSession.userId].
  Future<ZeehoSigninCalendar> fetchH5SigninCalendar({
    required int year,
    required int month,
  }) async {
    _checkMonth(month);
    final h5 = _requireH5();
    final envelope = await _send(
      method: 'GET',
      origin: _h5Origin,
      path:
          '$_h5MinePrefix'
          'H5/signin/info',
      query: <String, String>{'month': '$year-$month', 'server_name': 'SMART'},
      signingCredentials: ZeehoCredentials(
        appId: h5.appId,
        appSecret: h5.appSecret,
      ),
      queryOnlySigning: true,
      uuidNonce: true,
      h5Headers: true,
    );
    return ZeehoSigninCalendar.fromData(envelope.data);
  }

  /// Performs the H5 daily check-in
  /// (`POST https://h5.zeehoev.com/cfmotoservermine/H5/signin?server_name=SMART`,
  /// empty body).
  ///
  /// Signed with the H5 credentials over the query string only, with a UUID
  /// nonce. `code == "10000"` yields `newlySigned: true`;
  /// `repeatedly_operation` yields `newlySigned: false` (already signed).
  Future<ZeehoSigninResult> h5Signin() async {
    final h5 = _requireH5();
    final envelope = await _send(
      method: 'POST',
      origin: _h5Origin,
      path:
          '$_h5MinePrefix'
          'H5/signin',
      query: const <String, String>{'server_name': 'SMART'},
      signingCredentials: ZeehoCredentials(
        appId: h5.appId,
        appSecret: h5.appSecret,
      ),
      queryOnlySigning: true,
      uuidNonce: true,
      h5Headers: true,
      successCodes: const <String>{'10000', 'repeatedly_operation'},
    );
    return _signinResultFrom(envelope);
  }

  // -------------------------------------------------------------------------
  // SMART sign-in (H5 origin, native App credentials)
  // -------------------------------------------------------------------------

  /// Reads the SMART sign-in status
  /// (`GET https://h5.zeehoev.com/cfmotoservermine/signin?server_name=SMART`).
  ///
  /// Uses the native App credentials for signing, query + empty body as the
  /// preimage, and the H5 user agent headers. Needs [ZeehoSession.userId].
  Future<ZeehoSmartSigninStatus> fetchSmartSigninStatus() async {
    final envelope = await _send(
      method: 'GET',
      origin: _h5Origin,
      path:
          '$_h5MinePrefix'
          'signin',
      query: const <String, String>{'server_name': 'SMART'},
      queryOnlySigning: true,
      h5Headers: true,
    );
    return ZeehoSmartSigninStatus.fromData(envelope.data, now: _clock());
  }

  /// Performs the SMART daily check-in
  /// (`POST https://h5.zeehoev.com/cfmotoservermine/signin?server_name=SMART`,
  /// empty body).
  ///
  /// Uses the native App credentials for signing. `code == "10000"` yields
  /// `newlySigned: true`; `repeatedly_operation` yields `newlySigned: false`.
  /// Call [fetchSmartSigninStatus] afterwards to confirm.
  Future<ZeehoSigninResult> smartSignin() async {
    final envelope = await _send(
      method: 'POST',
      origin: _h5Origin,
      path:
          '$_h5MinePrefix'
          'signin',
      query: const <String, String>{'server_name': 'SMART'},
      queryOnlySigning: true,
      h5Headers: true,
      successCodes: const <String>{'10000', 'repeatedly_operation'},
    );
    return _signinResultFrom(envelope);
  }

  // -------------------------------------------------------------------------
  // Internals
  // -------------------------------------------------------------------------

  ZeehoSigninResult _signinResultFrom(_Envelope envelope) {
    final data = ZeehoParse.toMap(envelope.data) ?? const <String, dynamic>{};
    final points = ZeehoParse.toInt(
      data['integralScore'] ?? data['integral'] ?? data['score'],
    );
    return ZeehoSigninResult(
      newlySigned: envelope.code == '10000',
      integralScore: points,
      data: data,
    );
  }

  ZeehoH5Credentials _requireH5() {
    final h5 = _h5Credentials;
    if (h5 == null || !h5.hasSigningCredentials) {
      throw const ZeehoConfigurationException(
        '缺少 H5 appId / appSecret 凭据，无法请求 H5 接口。',
      );
    }
    return h5;
  }

  String _requireUserId() {
    final uid = _session?.userId;
    if (uid == null || uid.isEmpty) {
      throw const ZeehoConfigurationException(
        '缺少用户 ID（userId），请重新登录或从车辆主页补齐会话。',
      );
    }
    return uid;
  }

  String _requireVin(String vin) {
    final normalized = vin.trim();
    if (normalized.isEmpty) {
      throw const ZeehoConfigurationException('VIN 不能为空。');
    }
    return normalized;
  }

  void _checkMonth(int month) {
    if (month < 1 || month > 12) {
      throw RangeError.range(month, 1, 12, 'month');
    }
  }

  String _twoDigits(int value) => value.toString().padLeft(2, '0');

  /// Describes only the *shape* of an unusable payload (field names, never
  /// values) so a format error stays diagnosable without leaking content.
  String _payloadShape(Object? data) {
    if (data == null) return '空';
    if (data is List) return '列表(${data.length})';
    final map = ZeehoParse.toMap(data);
    if (map != null) {
      if (map.isEmpty) return '空对象';
      final keys = map.keys.take(6).join(', ');
      return '对象字段[$keys]';
    }
    return data.runtimeType.toString();
  }

  Map<String, dynamic> _requireMap(Object? data) {
    final map = ZeehoParse.toMap(data);
    if (map == null) {
      throw const ZeehoFormatException('服务返回的数据格式无法识别。');
    }
    return map;
  }

  List<Map<String, dynamic>> _requireListOfMaps(
    Object? data,
    List<String> wrapperKeys,
  ) {
    if (data is List) {
      return ZeehoParse.toMapList(data);
    }
    final map = ZeehoParse.toMap(data);
    if (map != null) {
      for (final key in wrapperKeys) {
        final value = map[key];
        if (value is List) {
          return ZeehoParse.toMapList(value);
        }
      }
    }
    throw const ZeehoFormatException('服务返回的列表数据无法识别。');
  }

  Future<_Envelope> _send({
    required String method,
    required String origin,
    required String path,
    Map<String, String> query = const <String, String>{},
    String body = '',
    _Auth auth = _Auth.bearer,
    bool queryOnlySigning = false,
    bool uuidNonce = false,
    ZeehoCredentials? signingCredentials,
    bool h5Headers = false,
    Set<String> successCodes = const <String>{'10000'},
  }) async {
    final credentials = signingCredentials ?? _credentials;
    if (!credentials.hasSigningCredentials) {
      throw const ZeehoConfigurationException('缺少 appId / appSecret 凭据。');
    }
    final session = _session;
    final token = session?.token;
    if (auth == _Auth.bearer && (token == null || token.isEmpty)) {
      throw const ZeehoConfigurationException('尚未登录，请先完成手机号登录。');
    }
    if (auth == _Auth.basic && !credentials.hasBasic) {
      throw const ZeehoConfigurationException('缺少 Basic 凭据，无法登录。');
    }
    String? userId;
    if (h5Headers) {
      userId = session?.userId;
      if (userId == null || userId.isEmpty) {
        throw const ZeehoConfigurationException('缺少用户 ID（userId），无法请求 H5 接口。');
      }
    }

    // The URL query uses the same canonical form as the signature preimage, so
    // the bytes on the wire and the signed string can never disagree.
    final queryText = ZeehoSigner.canonicalizePairs(query.entries);
    final uri = Uri.parse(
      '$origin$path${queryText.isEmpty ? '' : '?$queryText'}',
    );
    final upperMethod = method.toUpperCase();
    if (upperMethod != 'GET' && upperMethod != 'POST') {
      // Unreachable from the public API: every method uses a fixed GET or
      // POST endpoint. Guards against a future edit widening the transport.
      throw const ZeehoConfigurationException('不支持此请求方法。');
    }
    final timestamp = _clock().millisecondsSinceEpoch.toString();
    final nonce = uuidNonce
        ? ZeehoSigner.generateUuidNonce(random: _random)
        : ZeehoSigner.generateNonce(timestamp: timestamp, random: _random);

    final String? authorization;
    switch (auth) {
      case _Auth.bearer:
        authorization = 'Bearer $token';
      case _Auth.basic:
        authorization = credentials.basicAuthorization;
      case _Auth.none:
        authorization = null;
    }

    final headers = _signer.buildHeaders(
      method: upperMethod,
      url: uri,
      body: body,
      appId: credentials.appId,
      appSecret: credentials.appSecret,
      nonce: nonce,
      timestamp: timestamp,
      authorization: authorization,
      queryOnly: queryOnlySigning,
    );
    if (h5Headers) {
      final h5 = _h5Credentials;
      headers['User-Agent'] =
          h5?.effectiveUserAgent ?? ZeehoH5Credentials.defaultUserAgent;
      headers['Zeeho-User-Agent'] =
          h5?.effectiveZeehoUserAgent ??
          ZeehoH5Credentials.defaultZeehoUserAgent;
      headers['user_id'] = userId!;
    }

    http.Response response;
    try {
      Future<http.Response> run() async {
        final request = http.Request(upperMethod, uri)..headers.addAll(headers);
        if (upperMethod != 'GET') {
          // Assign raw UTF-8 bytes instead of using the `body` setter: the
          // convenience setters re-serialize Content-Type and would change the
          // exact `application/json;charset=UTF-8` value the gateway expects.
          request.bodyBytes = utf8.encode(body);
        }
        final streamed = await _client.send(request);
        return http.Response.fromStream(streamed);
      }

      response = await run().timeout(_timeout);
    } on TimeoutException {
      throw const ZeehoTransportException(
        '请求超时，请稍后重试。',
        kind: ZeehoTransportKind.timeout,
      );
    } catch (_) {
      throw const ZeehoTransportException('网络请求失败，请检查网络后重试。');
    }

    final status = response.statusCode;
    // Decode as UTF-8 explicitly: the http package falls back to latin1 for
    // responses without a charset, which would garble Chinese messages.
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    Map<String, dynamic>? envelopeMap;
    if (text.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map) {
          envelopeMap = <String, dynamic>{
            for (final entry in decoded.entries)
              entry.key.toString(): entry.value,
          };
        }
      } on FormatException {
        envelopeMap = null;
      }
    }
    final code = envelopeMap == null ? null : _codeOf(envelopeMap['code']);
    final serverMessage = envelopeMap == null
        ? null
        : _safeMessage(
            ZeehoParse.toText(envelopeMap['message'] ?? envelopeMap['msg']),
            <String>{
              credentials.appSecret,
              _credentials.appSecret,
              _h5Credentials?.appSecret ?? '',
              _credentials.basic ?? '',
              _credentials.basicAuthorization ?? '',
              ?token,
              ?session?.refreshToken,
            },
          );

    if (status == 401 || status == 403) {
      // The gateway answers with XML on an invalid token; never surface it.
      throw ZeehoAuthException(
        '登录状态已失效，请重新登录。',
        code: code,
        httpStatus: status,
      );
    }
    if (envelopeMap == null) {
      if (status < 200 || status >= 300) {
        throw ZeehoHttpException('请求失败（HTTP $status）。', httpStatus: status);
      }
      throw ZeehoFormatException('服务返回的数据格式无法识别。', httpStatus: status);
    }
    if (code == null) {
      if (status < 200 || status >= 300) {
        throw ZeehoHttpException('请求失败（HTTP $status）。', httpStatus: status);
      }
      throw ZeehoFormatException('服务返回的数据缺少 code 字段。', httpStatus: status);
    }
    if (successCodes.contains(code) && status >= 200 && status < 300) {
      return _Envelope(
        code: code,
        message: serverMessage,
        data: envelopeMap['data'],
        httpStatus: status,
      );
    }
    if (code == '401') {
      throw ZeehoAuthException(
        '登录状态已失效，请重新登录。',
        code: code,
        httpStatus: status,
      );
    }
    if (!successCodes.contains(code)) {
      throw ZeehoBusinessException(
        serverMessage ?? '服务返回错误（code: $code）。',
        code: code,
        httpStatus: status,
      );
    }
    throw ZeehoHttpException(
      '请求失败（HTTP $status）。',
      code: code,
      httpStatus: status,
    );
  }

  static String? _codeOf(Object? value) {
    if (value == null) {
      return null;
    }
    if (value is String) {
      final text = value.trim();
      return text.isEmpty ? null : text;
    }
    if (value is num) {
      return value.isFinite ? value.truncate().toString() : null;
    }
    return null;
  }

  /// Normalizes a server-provided message and scrubs any client secret that
  /// the server might have echoed back.
  static String? _safeMessage(String? message, Iterable<String> secrets) {
    if (message == null) {
      return null;
    }
    var cleaned = message.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) {
      return null;
    }
    final ordered =
        secrets.where((secret) => secret.length >= 4).toSet().toList()
          ..sort((left, right) => right.length.compareTo(left.length));
    for (final secret in ordered) {
      cleaned = cleaned.replaceAll(secret, '***');
    }
    return cleaned.length > 300 ? '${cleaned.substring(0, 300)}…' : cleaned;
  }
}
