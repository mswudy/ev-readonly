import 'dart:math';

import 'package:evreadonly/cloud/zeeho_signature.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cloud_test_support.dart';

void main() {
  const signer = ZeehoSigner();
  const appId = 'test-app-id';
  const appSecret = 'test-secret';
  const nonce = 'ABCDEFGHIJKLMNOP';
  const timestamp = '1792770000000';
  const param =
      'appId=test-app-id&nonce=ABCDEFGHIJKLMNOP&timestamp=1792770000000';

  group('param', () {
    test('builds appId / nonce / timestamp in that order', () {
      expect(
        signer.buildParam(appId: appId, nonce: nonce, timestamp: timestamp),
        param,
      );
    });
  });

  group('canonicalQuery', () {
    test(
      'contract example: sorts keys, keeps empty value, RFC 3986 encodes',
      () {
        expect(
          signer.canonicalQuery(
            'b=2&a=1&empty=&sp=a%20b&cn=%E4%B8%AD%E6%96%87',
          ),
          'a=1&b=2&cn=%E4%B8%AD%E6%96%87&empty=&sp=a%20b',
        );
      },
    );

    test('contract example: duplicate keys sorted by value', () {
      expect(signer.canonicalQuery('a=2&a=1'), 'a=1&a=2');
    });

    test('accepts a leading question mark, empty input and odd keys', () {
      expect(signer.canonicalQuery('?z=1&a=2'), 'a=2&z=1');
      expect(signer.canonicalQuery(''), '');
      expect(signer.canonicalQuery('?'), '');
      expect(signer.canonicalQuery('flag&x=1'), 'flag=&x=1');
      expect(signer.canonicalQuery('a=10&a=2&a=1'), 'a=1&a=10&a=2');
    });

    test('decodes then re-encodes raw UTF-8, "+" and spaces', () {
      expect(
        signer.canonicalQuery('q=中文 空格&r=a b'),
        'q=%E4%B8%AD%E6%96%87%20%E7%A9%BA%E6%A0%BC&r=a%20b',
      );
      expect(signer.canonicalQuery('sp=a+b'), 'sp=a%20b');
      expect(signer.canonicalQuery('cn=%e4%b8%ad'), 'cn=%E4%B8%AD');
    });

    test('RFC 3986 encoding leaves only unreserved characters literal', () {
      expect(ZeehoSigner.encode("a b!'()*~-._"), 'a%20b%21%27%28%29%2A~-._');
      expect(ZeehoSigner.encode('AZaz09-._~'), 'AZaz09-._~');
      expect(ZeehoSigner.encode('中文'), '%E4%B8%AD%E6%96%87');
      expect(ZeehoSigner.encode('a+b&c=d'), 'a%2Bb%26c%3Dd');
    });
  });

  group('KAT vectors (test-app-id / test-secret)', () {
    test('GET without query', () {
      final actual = signer.sign(
        method: 'GET',
        url: Uri.parse(
          'https://tapi.zeehoev.com/v1.0/app/cfmotoserverapp/vehicle/list',
        ),
        body: '',
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
      );
      expect(actual, 'd7a31b4e438521b96186d6d67e99c85b');
    });

    test('GET with query', () {
      final actual = signer.sign(
        method: 'GET',
        url: Uri.parse(
          'https://tapi.zeehoev.com/v1.0/app/cfmotoserverapp/ota/mmi/info/v2'
          '?vinNo=TESTVIN0000000001',
        ),
        body: '',
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
      );
      expect(actual, '6c3fdd757be5e2e7b67c6563cfca6534');
    });

    test(
      'POST with JSON body (scheme / host / path are not part of preimage)',
      () {
        final actual = signer.sign(
          method: 'POST',
          url: Uri.parse(
            'https://tapi.zeehoev.com/v1.0/mine/cfmotoservermine/user/loginByPhone',
          ),
          body: '{"phone":"10000000000","authCode":"123456"}',
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        );
        expect(actual, '2e8d503f39ae095fbe06c64f7d33c5ac');
      },
    );

    test('all three KAT values match an independent crypto computation', () {
      // The same vectors with the preimages spelled out from the protocol.
      final expectations = <String, String>{
        'https://tapi.zeehoev.com/v1.0/app/cfmotoserverapp/vehicle/list':
            'd7a31b4e438521b96186d6d67e99c85b',
        'https://tapi.zeehoev.com/v1.0/app/cfmotoserverapp/ota/mmi/info/v2'
                '?vinNo=TESTVIN0000000001':
            '6c3fdd757be5e2e7b67c6563cfca6534',
        '{"phone":"10000000000","authCode":"123456"}':
            '2e8d503f39ae095fbe06c64f7d33c5ac',
      };
      expectations.forEach((preimage, expected) {
        expect(
          referenceSign(
            preimage: preimage,
            appId: appId,
            nonce: nonce,
            timestamp: timestamp,
            appSecret: appSecret,
          ),
          expected,
          reason: preimage,
        );
      });
    });
  });

  group('sign semantics', () {
    test('output is 32 lowercase hex characters', () {
      final signature = signer.sign(
        method: 'GET',
        url: Uri.parse('https://tapi.zeehoev.com/v1.0/app/x'),
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
      );
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(signature), isTrue);
    });

    test('GET preimage includes the canonical query exactly once', () {
      final url = Uri.parse(
        'https://tapi.zeehoev.com/v1.0/app/x?b=2&a=1&a=0&empty=',
      );
      final expected = referenceSign(
        preimage: 'https://tapi.zeehoev.com/v1.0/app/x?a=0&a=1&b=2&empty=',
        appId: appId,
        nonce: nonce,
        timestamp: timestamp,
        appSecret: appSecret,
      );
      expect(
        signer.sign(
          method: 'GET',
          url: url,
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        expected,
      );
      // Raw query order does not matter: the query is re-canonicalized.
      final reordered = Uri.parse(
        'https://tapi.zeehoev.com/v1.0/app/x?empty=&a=1&b=2&a=0',
      );
      expect(
        signer.sign(
          method: 'GET',
          url: reordered,
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        expected,
      );
    });

    test('GET is bound to origin, path and query', () {
      final base = signer.sign(
        method: 'GET',
        url: Uri.parse('https://tapi.zeehoev.com/a/b?x=1'),
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
      );
      expect(
        signer.sign(
          method: 'GET',
          url: Uri.parse('https://tapi.zeehoev.com/a/c?x=1'),
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        isNot(base),
      );
      expect(
        signer.sign(
          method: 'GET',
          url: Uri.parse('https://tapi.zeehoev.com/a/b?x=2'),
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        isNot(base),
      );
      expect(
        signer.sign(
          method: 'GET',
          url: Uri.parse('https://h5.zeehoev.com/a/b?x=1'),
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        isNot(base),
      );
    });

    test('POST / PUT / DELETE preimage is query + body only', () {
      final url = Uri.parse('https://tapi.zeehoev.com/anything?b=2&a=1');
      final expected = referenceSign(
        preimage: 'a=1&b=2{"k":"v"}',
        appId: appId,
        nonce: nonce,
        timestamp: timestamp,
        appSecret: appSecret,
      );
      for (final method in const ['POST', 'post', 'PUT', 'DELETE']) {
        expect(
          signer.sign(
            method: method,
            url: url,
            body: '{"k":"v"}',
            appId: appId,
            appSecret: appSecret,
            nonce: nonce,
            timestamp: timestamp,
          ),
          expected,
          reason: method,
        );
      }
      expect(
        signer.sign(
          method: 'POST',
          url: Uri.parse('https://other.example/elsewhere?b=2&a=1'),
          body: '{"k":"v"}',
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        expected,
      );
    });

    test('body bytes are part of the signature; whitespace matters', () {
      final url = Uri.parse('https://tapi.zeehoev.com/x');
      expect(
        signer.sign(
          method: 'POST',
          url: url,
          body: '{}',
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        isNot(
          signer.sign(
            method: 'POST',
            url: url,
            body: '{ }',
            appId: appId,
            appSecret: appSecret,
            nonce: nonce,
            timestamp: timestamp,
          ),
        ),
      );
    });

    test('app secret and nonce / timestamp / appId all affect the result', () {
      final url = Uri.parse('https://tapi.zeehoev.com/x');
      String run({
        String secret = appSecret,
        String nonceValue = nonce,
        String ts = timestamp,
        String id = appId,
      }) {
        return signer.sign(
          method: 'GET',
          url: url,
          appId: id,
          appSecret: secret,
          nonce: nonceValue,
          timestamp: ts,
        );
      }

      final base = run();
      expect(run(secret: 'other-secret'), isNot(base));
      expect(run(nonceValue: 'ABCDEFGHIJKLMNOQ'), isNot(base));
      expect(run(ts: '1792770000001'), isNot(base));
      expect(run(id: 'test-app-i2'), isNot(base));
    });
  });

  group('signQueryOnly (H5 style)', () {
    test('GET signs query + body without origin, host or path', () {
      final url = Uri.parse(
        'https://h5.zeehoev.com/cfmotoservermine/H5/signin/info?month=2026-9',
      );
      final expected = referenceSign(
        preimage: 'month=2026-9',
        appId: appId,
        nonce: nonce,
        timestamp: timestamp,
        appSecret: appSecret,
      );
      expect(
        signer.signQueryOnly(
          url: url,
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        expected,
      );
    });

    test('POST signs canonical query + body (the "{}" body matters)', () {
      final url = Uri.parse(
        'https://h5.zeehoev.com/cfmotoservermine/H5/signin',
      );
      expect(
        signer.signQueryOnly(
          url: url,
          body: '{}',
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        referenceSign(
          preimage: '{}',
          appId: appId,
          nonce: nonce,
          timestamp: timestamp,
          appSecret: appSecret,
        ),
      );
      expect(
        signer.signQueryOnly(
          url: url,
          body: '',
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        isNot(
          signer.signQueryOnly(
            url: url,
            body: '{}',
            appId: appId,
            appSecret: appSecret,
            nonce: nonce,
            timestamp: timestamp,
          ),
        ),
      );
    });

    test('SMART style: query + empty body for GET and POST', () {
      final url = Uri.parse(
        'https://h5.zeehoev.com/cfmotoservermine/signin?server_name=SMART',
      );
      final expected = referenceSign(
        preimage: 'server_name=SMART',
        appId: appId,
        nonce: nonce,
        timestamp: timestamp,
        appSecret: appSecret,
      );
      expect(
        signer.signQueryOnly(
          url: url,
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        expected,
      );
      expect(
        signer.signQueryOnly(
          url: url,
          body: '',
          appId: appId,
          appSecret: appSecret,
          nonce: nonce,
          timestamp: timestamp,
        ),
        expected,
      );
    });

    test('differs from the native App style for GET requests', () {
      final url = Uri.parse(
        'https://h5.zeehoev.com/cfmotoservermine/H5/signin/info?month=2026-9',
      );
      final native = signer.sign(
        method: 'GET',
        url: url,
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
      );
      final h5 = signer.signQueryOnly(
        url: url,
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
      );
      expect(h5, isNot(native));
    });
  });

  group('nonce', () {
    test('16 random alphanumerics followed by the timestamp (29 chars)', () {
      final generated = ZeehoSigner.generateNonce(
        timestamp: timestamp,
        random: Random(42),
      );
      expect(generated.length, 29);
      expect(generated.endsWith(timestamp), isTrue);
      expect(
        RegExp(r'^[A-Za-z0-9]{16}$').hasMatch(generated.substring(0, 16)),
        isTrue,
      );
    });

    test(
      'is deterministic for an injected Random and varies with the seed',
      () {
        final first = ZeehoSigner.generateNonce(
          timestamp: timestamp,
          random: Random(1),
        );
        final again = ZeehoSigner.generateNonce(
          timestamp: timestamp,
          random: Random(1),
        );
        final other = ZeehoSigner.generateNonce(
          timestamp: timestamp,
          random: Random(2),
        );
        expect(first, again);
        expect(first, isNot(other));
      },
    );

    test('timestamp part changes with the timestamp', () {
      final early = ZeehoSigner.generateNonce(
        timestamp: '1700000000000',
        random: Random(5),
      );
      final late = ZeehoSigner.generateNonce(
        timestamp: '1792770000000',
        random: Random(5),
      );
      // Same random seed -> identical random prefix, different timestamp suffix.
      expect(early.substring(0, 16), late.substring(0, 16));
      expect(early.substring(16), '1700000000000');
      expect(late.substring(16), '1792770000000');
    });
  });

  group('buildHeaders', () {
    final url = Uri.parse(
      'https://tapi.zeehoev.com/v1.0/app/cfmotoserverapp/vehicle/list',
    );

    test('produces the complete signed header set without Authorization by default', () {
      final headers = signer.buildHeaders(
        method: 'GET',
        url: url,
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
      );
      expect(headers['Content-Type'], 'application/json;charset=UTF-8');
      expect(headers['User-Agent'], 'okhttp/4.9.2');
      expect(headers['appId'], appId);
      expect(headers['nonce'], nonce);
      expect(headers['timestamp'], timestamp);
      expect(headers['Cfmoto-X-Param'], param);
      expect(headers['Cfmoto-X-Sign-Type'], '0');
      expect(headers['Cfmoto-X-Sign'], 'd7a31b4e438521b96186d6d67e99c85b');
      expect(headers['signature'], 'd7a31b4e438521b96186d6d67e99c85b');
      expect(headers.containsKey('Authorization'), isFalse);
      for (final value in headers.values) {
        expect(value.contains(appSecret), isFalse);
      }
      expect(
        headers.keys.any((key) => key.toLowerCase().contains('secret')),
        isFalse,
      );
    });

    test('adds the given Authorization value and skips an empty one', () {
      final withToken = signer.buildHeaders(
        method: 'GET',
        url: url,
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
        authorization: 'Bearer synthetic',
      );
      expect(withToken['Authorization'], 'Bearer synthetic');
      final empty = signer.buildHeaders(
        method: 'GET',
        url: url,
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
        authorization: '',
      );
      expect(empty.containsKey('Authorization'), isFalse);
    });

    test('queryOnly switches to the H5 signature and allows a custom UA', () {
      final h5Url = Uri.parse(
        'https://h5.zeehoev.com/cfmotoservermine/H5/signin/info?month=2026-9',
      );
      final headers = signer.buildHeaders(
        method: 'GET',
        url: h5Url,
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
        queryOnly: true,
        userAgent: 'CustomUA/2.0',
      );
      expect(headers['User-Agent'], 'CustomUA/2.0');
      expect(
        headers['Cfmoto-X-Sign'],
        referenceSign(
          preimage: 'month=2026-9',
          appId: appId,
          nonce: nonce,
          timestamp: timestamp,
          appSecret: appSecret,
        ),
      );
    });

    test('is pure: two calls return equal, independent maps', () {
      Map<String, String> run() => signer.buildHeaders(
        method: 'GET',
        url: url,
        appId: appId,
        appSecret: appSecret,
        nonce: nonce,
        timestamp: timestamp,
      );
      final first = run();
      final second = run();
      expect(first, second);
      first['extra'] = 'mutated';
      expect(second.containsKey('extra'), isFalse);
    });
  });
}
