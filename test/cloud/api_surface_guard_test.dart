import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source-level guards for the read-only product scope. They complement the
/// behavioral tests: any new public method or endpoint constant has to pass
/// these checks, so a forbidden capability cannot slip in unnoticed.
void main() {
  // The guard covers the four client implementation files. Other files under
  // lib/cloud (for example the app-level controller) are owned by the
  // integrator and legitimately reference unrelated words such as storage
  // deletion; they are out of scope here.
  const clientFiles = <String>[
    'zeeho_api.dart',
    'zeeho_models.dart',
    'zeeho_signature.dart',
    'h5_credentials_extractor.dart',
  ];
  final cloudFiles = <File>[
    for (final name in clientFiles) File('lib/cloud/$name'),
  ];

  late String apiSource;

  setUpAll(() {
    for (final file in cloudFiles) {
      expect(
        file.existsSync(),
        isTrue,
        reason: '${file.path} must exist relative to the package root',
      );
    }
    apiSource = File('lib/cloud/zeeho_api.dart').readAsStringSync();
  });

  group('public method allowlist', () {
    test('ZeehoApi exposes exactly the allowed account/read methods', () {
      final classStart = apiSource.indexOf('class ZeehoApi {');
      expect(classStart, greaterThanOrEqualTo(0));
      final classBody = apiSource.substring(classStart);
      // Non-greedy `.+?` so nested generics such as
      // `Future<List<ZeehoVehicle>>` are matched as a whole.
      final methodPattern = RegExp(
        r'^  (?:Future<.+?>|void|String\??|int|bool|ZeehoSession\??)\s+([a-zA-Z]\w*)\(',
        multiLine: true,
      );
      final names = methodPattern
          .allMatches(classBody)
          .map((match) => match.group(1)!)
          .toSet();

      expect(names, <String>{
        // account
        'sendSmsCode',
        'loginByPhone',
        // vehicles
        'fetchVehicles',
        'fetchVehicleHome',
        // read-only vehicle widgets / battery / TPMS extras
        'fetchVehicleWidgets',
        'fetchBatteryInfo',
        'fetchTirePressure',
        // sign-in status and the daily sign-in write
        'fetchSigninStatus',
        'fetchSmartSigninCalendar',
        // messages (read-only)
        'fetchUnreadMessageCount',
        'fetchMessages',
        // points and profile
        'fetchTotalPoints',
        'fetchPointsTasks',
        'fetchProfile',
        // riding summaries
        'fetchHomeRideInfo',
        'fetchMyRideInfo',
        // H5 sign-in
        'fetchH5SigninCalendar',
        'h5Signin',
        'fetchSmartSigninStatus',
        'smartSignin',
        // session plumbing
        'setSession',
        'clearSession',
      });
    });

    test('no method name contains a forbidden capability word', () {
      final classStart = apiSource.indexOf('class ZeehoApi {');
      final classBody = apiSource.substring(classStart);
      final methodPattern = RegExp(
        r'^  (?:Future<.+?>|void|String\??|int|bool|ZeehoSession\??)\s+([a-zA-Z]\w*)\(',
        multiLine: true,
      );
      final forbiddenWords = <String>{
        'unlock',
        'lock',
        'control',
        'delete',
        'remove',
        'read',
        'share',
        'like',
        'post',
        'publish',
        'claim',
        'blindbox',
        'refresh',
        'write',
        'command',
        'ota',
        'wallpaper',
      };
      for (final match in methodPattern.allMatches(classBody)) {
        final name = match.group(1)!;
        final words = name
            .replaceAllMapped(
              RegExp(r'([a-z0-9])([A-Z])'),
              (m) => '${m.group(1)} ${m.group(2)}',
            )
            .toLowerCase()
            .split(' ');
        for (final word in words) {
          expect(
            forbiddenWords.contains(word),
            isFalse,
            reason: '$name contains forbidden word "$word"',
          );
        }
      }
    });

    test('no public method accepts a path, URL, endpoint or host', () {
      final sendStart = apiSource.indexOf('Future<_Envelope> _send(');
      expect(sendStart, greaterThan(0));
      final publicSection = apiSource.substring(0, sendStart);
      // The constructor takes an injected client, not a URL.
      final match = RegExp(
        r'(?:required\s+)?(?:String|Uri)\s+(?:path|url|uri|endpoint|host)\b',
      ).firstMatch(publicSection);
      expect(
        match,
        isNull,
        reason:
            'public section must not expose raw request targets: ${match?.group(0)}',
      );
    });

    test(
      'transport uses only GET and POST (no PUT / PATCH / DELETE / HEAD)',
      () {
        for (final call in <String>[
          'put(',
          'patch(',
          'delete(',
          'head(',
          'read(',
        ]) {
          expect(
            apiSource.contains('_client.$call'),
            isFalse,
            reason: '_client.$call must not exist',
          );
        }
        // A single transport call site; the method of each endpoint is fixed.
        expect(apiSource.contains('_client.send('), isTrue);
        expect(apiSource.contains('_client.get('), isFalse);
        expect(apiSource.contains('_client.post('), isFalse);
      },
    );
  });

  group('forbidden endpoints', () {
    const forbiddenSubstrings = <String>[
      'unlock',
      'commonarticle',
      'likefavoriteinfo',
      'deletearticle',
      'adjustbyshare',
      'message/read',
      'message/delete',
      'dbpoint',
      'vehicleinfo/control',
      'vehicleset/',
      'supplementprize',
      'blindbox',
      'wallpaper',
      'ota/mmi',
      'ridetrack',
      'socialcommu',
      'commercial',
    ];

    test('no forbidden endpoint or capability appears in lib/cloud', () {
      for (final file in cloudFiles) {
        final lower = file.readAsStringSync().toLowerCase();
        for (final needle in forbiddenSubstrings) {
          expect(
            lower.contains(needle),
            isFalse,
            reason: '${file.path} contains "$needle"',
          );
        }
        expect(
          RegExp(r'\bcontrol\b').hasMatch(lower),
          isFalse,
          reason: '${file.path} contains the word "control"',
        );
        expect(
          RegExp(r'\bdelete\w*').hasMatch(lower),
          isFalse,
          reason: '${file.path} contains a delete* word',
        );
      }
    });

    test('only the two read-only Message endpoints are referenced', () {
      // Collect the endpoint name after "Message/" wherever it appears (code
      // and doc comments alike). A new message endpoint would show up here.
      final fragments = RegExp(r'Message/([A-Za-z0-9_]+)')
          .allMatches(apiSource)
          .map((match) => match.group(1)!)
          .toSet();
      expect(fragments, <String>{'allUnRead', 'list_v2'});
      expect(apiSource.contains('app/Message/allUnRead'), isTrue);
      expect(apiSource.contains('app/Message/list_v2'), isTrue);
    });

    test('every allowed endpoint path is present', () {
      for (final snippet in <String>[
        'authCode/',
        'user/loginByPhone',
        'vehicle/list',
        'vehicleHomePageV2/',
        'vehicle/widgets/',
        'batteryInfo/',
        'app/vehicle/tire/monitoring',
        'signin/count',
        '/cfmotoservermine/signin/info',
        'app/Message/allUnRead',
        'app/Message/list_v2',
        'integral/totalIntegral',
        'integral/getByUserId',
        'homeRideInfo',
        'myRideInfo',
        'setting/other/',
        'H5/signin/info',
        'H5/signin',
        "'signin'",
      ]) {
        expect(
          apiSource.contains(snippet),
          isTrue,
          reason: 'missing endpoint fragment: $snippet',
        );
      }
    });

    test('hosts are fixed to the protocol origins', () {
      expect(apiSource.contains("'https://tapi.zeehoev.com'"), isTrue);
      expect(apiSource.contains("'https://h5.zeehoev.com'"), isTrue);
      // Only those two http(s) origins appear in the library.
      final origins = RegExp(r"https?://[A-Za-z0-9._-]+")
          .allMatches(apiSource)
          .map((match) => match.group(0))
          .toSet();
      expect(origins, <String>{
        'https://tapi.zeehoev.com',
        'https://h5.zeehoev.com',
      });
    });
  });

  group('secrets and logging', () {
    test('no logging calls in lib/cloud', () {
      for (final file in cloudFiles) {
        final source = file.readAsStringSync();
        for (final needle in <String>[
          'print(',
          'debugPrint(',
          'developer.log',
          'stdout.',
          'stderr.',
        ]) {
          expect(
            source.contains(needle),
            isFalse,
            reason: '${file.path} contains "$needle"',
          );
        }
        // `log` as a bare function call, not as part of an identifier.
        expect(
          RegExp(r'(?<![A-Za-z0-9_.])log\(').hasMatch(source),
          isFalse,
          reason: '${file.path} calls log()',
        );
      }
    });

    test('no credential literals in lib/cloud', () {
      for (final file in cloudFiles) {
        final source = file.readAsStringSync();
        // KAT sample values and synthetic test fixtures live only in tests.
        for (final sample in <String>[
          'test-app-id',
          'test-secret',
          'TESTVIN0000000001',
          '10000000000',
          'h5testap',
        ]) {
          expect(
            source.contains(sample),
            isFalse,
            reason: '${file.path} embeds sample value "$sample"',
          );
        }
        // Basic <base64-ish> literals and long bare hex constants (secrets).
        expect(
          RegExp(r'Basic\s+[A-Za-z0-9+/=]{16,}').hasMatch(source),
          isFalse,
          reason: '${file.path} embeds a Basic credential literal',
        );
        expect(
          RegExp(r'(?<![A-Za-z0-9])[0-9a-fA-F]{32,}(?![A-Za-z0-9])')
              .hasMatch(source),
          isFalse,
          reason: '${file.path} embeds a long hex literal',
        );
      }
    });

    test('the base URI constants are the only literal hosts', () {
      final signer = File('lib/cloud/zeeho_signature.dart').readAsStringSync();
      final extractor = File('lib/cloud/h5_credentials_extractor.dart')
          .readAsStringSync();
      final models = File('lib/cloud/zeeho_models.dart').readAsStringSync();
      // `https://` followed by a quote is only a scheme check; a literal host
      // has a host name right after the slashes.
      for (final source in <String>[signer, extractor, models]) {
        expect(RegExp(r'https?://[A-Za-z0-9]').hasMatch(source), isFalse);
      }
    });
  });
}
