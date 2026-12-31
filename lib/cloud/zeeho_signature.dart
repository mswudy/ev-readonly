import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Pure implementation of the ZEEHO (极核) request signature.
///
/// Two signing variants are needed:
///
/// * Native App 3.0.6 style (default): `GET` signs `origin + path (+ ?query)`,
///   while `POST` signs `query + body` without scheme, host or path.
/// * H5 style ([signQueryOnly]): every method signs `query + body`.
///
/// In both variants the final value is
/// `md5Hex(sha1Hex(preimage + param + appSecret))`, where
/// `param = "appId=<appId>&nonce=<nonce>&timestamp=<timestamp>"`.
///
/// The class is stateless and const-constructible; every method is pure.
class ZeehoSigner {
  const ZeehoSigner();

  /// Characters the first (random) part of a nonce is drawn from.
  static const String nonceAlphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

  /// Number of random characters in front of the millisecond timestamp.
  static const int nonceRandomLength = 16;

  /// Content type the gateway expects (the `charset` suffix is significant).
  static const String contentType = 'application/json;charset=UTF-8';

  /// User-Agent the App 3.0.6 sends; several endpoints check it.
  static const String appUserAgent = 'okhttp/4.9.2';

  /// Fixed value of the `Cfmoto-X-Sign-Type` header.
  static const String signType = '0';

  /// `appId=<appId>&nonce=<nonce>&timestamp=<timestamp>`.
  String buildParam({
    required String appId,
    required String nonce,
    required String timestamp,
  }) {
    return 'appId=$appId&nonce=$nonce&timestamp=$timestamp';
  }

  /// Generates the nonce: 16 random `[A-Za-z0-9]` characters followed by the
  /// millisecond [timestamp] digits (29 characters for a 13 digit timestamp).
  ///
  /// [random] may be injected to make tests deterministic; production callers
  /// should leave it `null` (a secure source is used).
  static String generateNonce({required String timestamp, Random? random}) {
    final rng = random ?? Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < nonceRandomLength; i++) {
      buffer.write(nonceAlphabet[rng.nextInt(nonceAlphabet.length)]);
    }
    buffer.write(timestamp);
    return buffer.toString();
  }

  /// H5 nonce: a lowercase UUID v4 string (the current H5 sign-in flow signs
  /// with a UUID nonce rather than the native `16 random + millisecond` form).
  ///
  /// [random] may be injected to make tests deterministic.
  static String generateUuidNonce({Random? random}) {
    final rng = random ?? Random.secure();
    String hex(int count) {
      final buffer = StringBuffer();
      for (var i = 0; i < count; i++) {
        buffer.write(rng.nextInt(16).toRadixString(16));
      }
      return buffer.toString();
    }

    final variant = '89ab'[rng.nextInt(4)];
    return '${hex(8)}-${hex(4)}-4${hex(3)}-$variant${hex(3)}-${hex(12)}';
  }

  /// RFC 3986 percent-encoding: only `A-Z a-z 0-9 - . _ ~` stay literal,
  /// everything else is UTF-8 percent-encoded (a space becomes `%20`).
  static String encode(String value) {
    return Uri.encodeComponent(value)
        .replaceAll('!', '%21')
        .replaceAll("'", '%27')
        .replaceAll('(', '%28')
        .replaceAll(')', '%29')
        .replaceAll('*', '%2A');
  }

  /// Parses a raw query string (with or without the leading `?`) into decoded
  /// key/value pairs. Empty values and duplicate keys are preserved.
  ///
  /// `+` is decoded as a space and each component is percent-decoded; a
  /// component that is not valid percent-encoding is kept verbatim instead of
  /// throwing.
  static List<MapEntry<String, String>> parseQueryPairs(String rawQuery) {
    var query = rawQuery;
    if (query.startsWith('?')) {
      query = query.substring(1);
    }
    if (query.isEmpty) {
      return const [];
    }
    final pairs = <MapEntry<String, String>>[];
    for (final part in query.split('&')) {
      if (part.isEmpty) {
        continue;
      }
      final separator = part.indexOf('=');
      final rawKey = separator < 0 ? part : part.substring(0, separator);
      final rawValue = separator < 0 ? '' : part.substring(separator + 1);
      pairs.add(MapEntry(_decodeQueryText(rawKey), _decodeQueryText(rawValue)));
    }
    return pairs;
  }

  /// Canonicalizes (key, value) pairs for signing: sort by key then value and
  /// RFC 3986 encode both sides, keeping empty values and duplicates.
  static String canonicalizePairs(Iterable<MapEntry<String, String>> pairs) {
    final sorted = pairs.toList(growable: false)
      ..sort((left, right) {
        final byKey = left.key.compareTo(right.key);
        if (byKey != 0) {
          return byKey;
        }
        return left.value.compareTo(right.value);
      });
    return sorted
        .map((pair) => '${encode(pair.key)}=${encode(pair.value)}')
        .join('&');
  }

  /// Canonical form of a raw query string, as used inside the signature
  /// preimage. The canonical form is also what this client sends on the wire,
  /// so URL and signature always agree.
  String canonicalQuery(String rawQuery) {
    return canonicalizePairs(parseQueryPairs(rawQuery));
  }

  /// Signs a native App 3.0.6 style request.
  ///
  /// [body] must be byte-for-byte identical to what is sent on the wire.
  /// [url]'s query is re-canonicalized before signing.
  String sign({
    required String method,
    required Uri url,
    String body = '',
    required String appId,
    required String appSecret,
    required String nonce,
    required String timestamp,
  }) {
    final upperMethod = method.toUpperCase();
    final query = canonicalQuery(url.query);
    final preimage = upperMethod == 'GET'
        ? '${url.origin}${url.path}${query.isEmpty ? '' : '?$query'}'
        : '$query$body';
    return _digest(
      preimage: preimage,
      param: buildParam(appId: appId, nonce: nonce, timestamp: timestamp),
      appSecret: appSecret,
    );
  }

  /// Signs an H5 style request: the preimage is `canonicalQuery + body` for
  /// every HTTP method (no origin, host or path).
  String signQueryOnly({
    required Uri url,
    String body = '',
    required String appId,
    required String appSecret,
    required String nonce,
    required String timestamp,
  }) {
    final preimage = '${canonicalQuery(url.query)}$body';
    return _digest(
      preimage: preimage,
      param: buildParam(appId: appId, nonce: nonce, timestamp: timestamp),
      appSecret: appSecret,
    );
  }

  /// Builds the complete header set for one request.
  ///
  /// [authorization] is expected to be a ready-to-send value such as
  /// `Bearer <token>` or `Basic <credentials>`; when omitted no
  /// `Authorization` header is produced. The returned map never contains the
  /// app secret.
  ///
  /// Pass [queryOnly] for H5 requests (see [signQueryOnly]). [userAgent]
  /// defaults to the okhttp value the native App sends.
  Map<String, String> buildHeaders({
    required String method,
    required Uri url,
    String body = '',
    required String appId,
    required String appSecret,
    required String nonce,
    required String timestamp,
    String? authorization,
    bool queryOnly = false,
    String userAgent = appUserAgent,
  }) {
    final param = buildParam(appId: appId, nonce: nonce, timestamp: timestamp);
    final signature = queryOnly
        ? signQueryOnly(
            url: url,
            body: body,
            appId: appId,
            appSecret: appSecret,
            nonce: nonce,
            timestamp: timestamp,
          )
        : sign(
            method: method,
            url: url,
            body: body,
            appId: appId,
            appSecret: appSecret,
            nonce: nonce,
            timestamp: timestamp,
          );
    return <String, String>{
      'Content-Type': contentType,
      'User-Agent': userAgent,
      'appId': appId,
      'nonce': nonce,
      'timestamp': timestamp,
      'signature': signature,
      'Cfmoto-X-Param': param,
      'Cfmoto-X-Sign': signature,
      'Cfmoto-X-Sign-Type': signType,
      if (authorization != null && authorization.isNotEmpty)
        'Authorization': authorization,
    };
  }

  static String _digest({
    required String preimage,
    required String param,
    required String appSecret,
  }) {
    final inner = sha1.convert(utf8.encode('$preimage$param$appSecret'));
    return md5.convert(utf8.encode(inner.toString())).toString();
  }

  static String _decodeQueryText(String value) {
    try {
      return Uri.decodeQueryComponent(value);
    } on ArgumentError {
      return value;
    } on FormatException {
      return value;
    }
  }
}
