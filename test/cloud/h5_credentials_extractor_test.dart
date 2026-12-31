import 'package:evreadonly/cloud/h5_credentials_extractor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Encodes ASCII text as 16-bit binary groups: high byte = ASCII code, low
/// byte = 0, groups separated by a space. Synthetic test values only.
String binaryGroups(String plain) {
  return plain.codeUnits
      .map((unit) => (unit << 8).toRadixString(2).padLeft(16, '0'))
      .join(' ');
}

/// Same encoding without any separator between groups.
String binaryGroupsCompact(String plain) {
  return plain.codeUnits
      .map((unit) => (unit << 8).toRadixString(2).padLeft(16, '0'))
      .join();
}

/// Same encoding with literal `\x20` separators (JS escape for a space).
String binaryGroupsHexSpace(String plain) {
  return plain.codeUnits
      .map((unit) => (unit << 8).toRadixString(2).padLeft(16, '0'))
      .join(r'\x20');
}

void main() {
  // Synthetic credentials: clearly not production values.
  const prodId = 'ProdApp1';
  const prodSecret40 = '0123456789abcdef0123456789abcdef01234567';
  const prodSecret32 = '0123456789abcdef0123456789abcdef';
  const testId = 'TestApp1';
  const testSecret = 'fedcba9876543210fedcba9876543210fedcba98';
  const releaseId = 'RelApp01';
  const releaseSecret = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

  group('parseProductionH5Credentials', () {
    test(
      'picks the PRODUCTION block and ignores TEST / RELEASE decoys before it',
      () {
        final js =
            'window.__APP__={'
            '"VUE_APP_TEST_CONFIG":{"i1":"${binaryGroups(testId)}",'
            '"s1":"${binaryGroups(testSecret)}"},'
            '"VUE_APP_RELEASE_CONFIG":{"i1":"${binaryGroups(releaseId)}",'
            '"s1":"${binaryGroups(releaseSecret)}"},'
            '"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups(prodId)}",'
            '"s1":"${binaryGroups(prodSecret40)}"}'
            '};';
        final credentials = parseProductionH5Credentials(js);
        expect(credentials, isNotNull);
        expect(credentials!.appId, prodId);
        expect(credentials.appSecret, prodSecret40);
        expect(credentials.appId, isNot(testId));
        expect(credentials.appId, isNot(releaseId));
        expect(credentials.appSecret, isNot(testSecret));
        expect(credentials.appSecret, isNot(releaseSecret));
      },
    );

    test('accepts legacy appId / appSecret names and a 32-char secret', () {
      final js =
          'var cfg={"VUE_APP_PRODUCTION_CONFIG":{"appId":"'
          '${binaryGroups(prodId)}","appSecret":"${binaryGroups(prodSecret32)}"}};';
      final credentials = parseProductionH5Credentials(js);
      expect(credentials, isNotNull);
      expect(credentials!.appId, prodId);
      expect(credentials.appSecret, prodSecret32);
    });

    test('accepts mixed new and legacy field names in one block', () {
      final js =
          '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups(prodId)}",'
          '"appSecret":"${binaryGroups(prodSecret40)}"}}';
      final credentials = parseProductionH5Credentials(js);
      expect(credentials, isNotNull);
      expect(credentials!.appId, prodId);
      expect(credentials.appSecret, prodSecret40);
    });

    test('production block before decoys still yields production', () {
      final js =
          '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups(prodId)}",'
          '"s1":"${binaryGroups(prodSecret40)}"},'
          '"VUE_APP_TEST_CONFIG":{"i1":"${binaryGroups(testId)}",'
          '"s1":"${binaryGroups(testSecret)}"}}';
      final credentials = parseProductionH5Credentials(js);
      expect(credentials!.appId, prodId);
      expect(credentials.appSecret, prodSecret40);
    });

    test('handles a config stored as a JSON string with escaped quotes', () {
      final jsonText =
          '{"appId":"${binaryGroups(prodId)}",'
          '"appSecret":"${binaryGroups(prodSecret40)}"}';
      final escaped = jsonText.replaceAll('"', r'\"');
      final js = 'window.__CFG__={"VUE_APP_PRODUCTION_CONFIG":"$escaped"};';
      final credentials = parseProductionH5Credentials(js);
      expect(credentials, isNotNull);
      expect(credentials!.appId, prodId);
      expect(credentials.appSecret, prodSecret40);
    });

    test(r'handles \x20 escapes between binary groups', () {
      final js =
          'window.__CFG__={"VUE_APP_PRODUCTION_CONFIG":{"i1":"'
          '${binaryGroupsHexSpace(prodId)}","s1":"${binaryGroupsHexSpace(prodSecret40)}"}};';
      final credentials = parseProductionH5Credentials(js);
      expect(credentials, isNotNull);
      expect(credentials!.appId, prodId);
      expect(credentials.appSecret, prodSecret40);
    });

    test(r'handles fully escaped blocks (\x22, \x7b, \x7d, \x3a, \x20)', () {
      final rawConfig =
          '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"'
          '${binaryGroupsHexSpace(prodId)}","s1":"${binaryGroupsHexSpace(prodSecret40)}"}}';
      final escaped = rawConfig
          .replaceAll('{', r'\x7b')
          .replaceAll('}', r'\x7d')
          .replaceAll('"', r'\x22')
          .replaceAll(':', r'\x3a');
      final js = 'var s="$escaped";';
      final credentials = parseProductionH5Credentials(js);
      expect(credentials, isNotNull);
      expect(credentials!.appId, prodId);
      expect(credentials.appSecret, prodSecret40);
    });

    test('handles minified layout with no whitespace and unquoted keys', () {
      final js =
          'var a={VUE_APP_TEST_CONFIG:{i1:"${binaryGroupsCompact(testId)}",'
          's1:"${binaryGroupsCompact(testSecret)}"},'
          'VUE_APP_PRODUCTION_CONFIG:{i1:"${binaryGroupsCompact(prodId)}",'
          's1:"${binaryGroupsCompact(prodSecret40)}"}};';
      final credentials = parseProductionH5Credentials(js);
      expect(credentials, isNotNull);
      expect(credentials!.appId, prodId);
      expect(credentials.appSecret, prodSecret40);
    });

    test('ignores an invalid earlier production occurrence and uses a valid later one', () {
      final js =
          'VUE_APP_PRODUCTION_CONFIG = someVariable;'
          'VUE_APP_PRODUCTION_CONFIG:{"i1":"${binaryGroups(prodId)}",'
          '"s1":"${binaryGroups(prodSecret40)}"}';
      final credentials = parseProductionH5Credentials(js);
      expect(credentials, isNotNull);
      expect(credentials!.appId, prodId);
    });

    test('uses the value assignment form with "="', () {
      const js = 'VUE_APP_PRODUCTION_CONFIG = {"i1":"x","s1":"y"};';
      expect(parseProductionH5Credentials(js), isNull); // invalid values
      final valid =
          'VUE_APP_PRODUCTION_CONFIG = {"i1":"${binaryGroups(prodId)}",'
          '"s1":"${binaryGroups(prodSecret40)}"};';
      expect(parseProductionH5Credentials(valid)!.appId, prodId);
    });

    test('returns null for empty or unrelated input', () {
      expect(parseProductionH5Credentials(''), isNull);
      expect(parseProductionH5Credentials('var x = 1;'), isNull);
      expect(parseProductionH5Credentials('VUE_APP_PRODUCTION_CONFIG'), isNull);
    });

    test('returns null when only TEST / RELEASE blocks exist', () {
      final js =
          '{"VUE_APP_TEST_CONFIG":{"i1":"${binaryGroups(testId)}",'
          '"s1":"${binaryGroups(testSecret)}"},'
          '"VUE_APP_RELEASE_CONFIG":{"i1":"${binaryGroups(releaseId)}",'
          '"s1":"${binaryGroups(releaseSecret)}"}}';
      expect(parseProductionH5Credentials(js), isNull);
    });

    test('returns null for wrong appId or secret lengths', () {
      final shortId =
          '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups('ShortId')}",'
          '"s1":"${binaryGroups(prodSecret40)}"}}';
      expect(parseProductionH5Credentials(shortId), isNull);

      final longId =
          '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups('ToolongId')}",'
          '"s1":"${binaryGroups(prodSecret40)}"}}';
      expect(parseProductionH5Credentials(longId), isNull);

      final shortSecret =
          '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups(prodId)}",'
          '"s1":"${binaryGroups('abcd1234')}"}}';
      expect(parseProductionH5Credentials(shortSecret), isNull);

      final wrongCharacters =
          '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups('Prod_pp1')}",'
          '"s1":"${binaryGroups(prodSecret40)}"}}';
      expect(parseProductionH5Credentials(wrongCharacters), isNull);
    });

    test('returns null for malformed binary groups', () {
      // A group whose low byte is not zero is not valid 16-bit ASCII encoding.
      final badGroup = '0100000100000001';
      final validId = binaryGroups(prodId);
      final validSecret = binaryGroups(prodSecret40).split(' ').toList();
      validSecret[3] = badGroup;
      final js =
          '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"$validId",'
          '"s1":"${validSecret.join(' ')}"}}';
      expect(parseProductionH5Credentials(js), isNull);

      final notBinary =
          '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"abc",'
          '"s1":"${binaryGroups(prodSecret40)}"}}';
      expect(parseProductionH5Credentials(notBinary), isNull);
    });

    test(
      'returns null when a field is missing or the block is unterminated',
      () {
        final missingSecret =
            '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups(prodId)}"}}';
        expect(parseProductionH5Credentials(missingSecret), isNull);

        final unterminated =
            '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups(prodId)}",'
            '"s1":"${binaryGroups(prodSecret40)}"';
        expect(parseProductionH5Credentials(unterminated), isNull);
      },
    );

    test('returns null when the production block carries conflicting values', () {
      final conflicting =
          '{"VUE_APP_PRODUCTION_CONFIG":{'
          '"i1":"${binaryGroups(prodId)}",'
          '"i1":"${binaryGroups('OtherAp1')}",'
          '"s1":"${binaryGroups(prodSecret40)}"}}';
      expect(parseProductionH5Credentials(conflicting), isNull);

      // The same value repeated (aliases or duplicated bundle chunks) is fine.
      final duplicate =
          '{"VUE_APP_PRODUCTION_CONFIG":{'
          '"i1":"${binaryGroups(prodId)}",'
          '"appId":"${binaryGroups(prodId)}",'
          '"s1":"${binaryGroups(prodSecret40)}"}}';
      final credentials = parseProductionH5Credentials(duplicate);
      expect(credentials, isNotNull);
      expect(credentials!.appId, prodId);
    });

    test('toString never reveals the credentials', () {
      final credentials = parseProductionH5Credentials(
        '{"VUE_APP_PRODUCTION_CONFIG":{"i1":"${binaryGroups(prodId)}",'
        '"s1":"${binaryGroups(prodSecret40)}"}}',
      )!;
      final text = credentials.toString();
      expect(text.contains(prodId), isFalse);
      expect(text.contains(prodSecret40), isFalse);
      expect(text, contains('<redacted>'));
      final equal = ExtractedH5Credentials(
        appId: prodId,
        appSecret: prodSecret40,
      );
      expect(credentials, equal);
      expect(credentials.hashCode, equal.hashCode);
    });
  });

  group('pickH5AppScriptUrl', () {
    test('picks the hashed app bundle and skips non-bundle scripts', () {
      const html = '''
<html><head>
<script src="/static/js/app.js"></script>
<script src="/static/js/app.config.js"></script>
<script src="https://oss-cfmoto.zeehoev.com/codes/zeehoev-h5/static/2.94.20/js/app.3f9a1c2b.js"></script>
<script src="https://cdn.example.test/chunk-vendors.abc12345.js"></script>
<script src="https://cdn.example.test/main.abc12345.js"></script>
</head></html>
''';
      expect(
        pickH5AppScriptUrl(html),
        'https://oss-cfmoto.zeehoev.com/codes/zeehoev-h5/static/2.94.20/js/app.3f9a1c2b.js',
      );
    });

    test('resolves protocol-relative URLs against the scheme', () {
      const html =
          '<script src="//oss.example.test/codes/app.abc12345.js"></script>';
      expect(
        pickH5AppScriptUrl(
          html,
          pageUrl: 'https://h5.zeehoev.com/activity/signin',
        ),
        'https://oss.example.test/codes/app.abc12345.js',
      );
      expect(
        pickH5AppScriptUrl(html),
        'https://oss.example.test/codes/app.abc12345.js',
      );
    });

    test('resolves relative URLs against pageUrl or returns them as written', () {
      const html =
          '<script src="/codes/zeehoev-h5/static/2.94.20/js/app.abcdef12.js"></script>';
      expect(
        pickH5AppScriptUrl(
          html,
          pageUrl: 'https://h5.zeehoev.com/activity/signin',
        ),
        'https://h5.zeehoev.com/codes/zeehoev-h5/static/2.94.20/js/app.abcdef12.js',
      );
      expect(
        pickH5AppScriptUrl(html),
        '/codes/zeehoev-h5/static/2.94.20/js/app.abcdef12.js',
      );
    });

    test('resolves a page-relative "js/app.<hash>.js" against pageUrl', () {
      const html = '<script src="js/app.abcdef12.js"></script>';
      expect(
        pickH5AppScriptUrl(
          html,
          pageUrl: 'https://h5.zeehoev.com/activity/signin',
        ),
        'https://h5.zeehoev.com/activity/js/app.abcdef12.js',
      );
    });

    test('decodes &amp; in the query string', () {
      const html =
          '<script src="https://static.example.test/js/app.abc12345.js?v=1&amp;t=2"></script>';
      expect(
        pickH5AppScriptUrl(html),
        'https://static.example.test/js/app.abc12345.js?v=1&t=2',
      );
    });

    test('finds a bare bundle name in an inline script', () {
      expect(pickH5AppScriptUrl('var u="app.abc12345.js";'), 'app.abc12345.js');
    });

    test('handles escaped slashes in embedded JSON', () {
      const html =
          r'{"entry":"https:\/\/oss.example.test\/codes\/app.abc12345.js"}';
      expect(
        pickH5AppScriptUrl(html),
        'https://oss.example.test/codes/app.abc12345.js',
      );
    });

    test('returns null when there is no hashed app bundle', () {
      expect(pickH5AppScriptUrl(''), isNull);
      expect(pickH5AppScriptUrl('   '), isNull);
      expect(
        pickH5AppScriptUrl(
          '<script src="/js/app.js"></script>'
          '<script src="/js/app.config.js"></script>'
          '<script src="/js/chunk-vendors.abcdef12.js"></script>'
          '<script src="/js/main.abcdef12.js"></script>',
        ),
        isNull,
      );
    });
  });
}
