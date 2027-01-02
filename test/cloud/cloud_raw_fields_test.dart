import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/background/background_tasks.dart';
import 'package:evreadonly/cloud/cloud_raw_fields.dart';

void main() {
  group('cloud raw field visibility', () {
    test('ordinary telemetry keys stay visible', () {
      for (final key in const <String>[
        'bmssoc',
        'hmiRidableMile',
        'onlineStatus',
        'totalRideMile',
        'location',
        'charging',
        'province',
        'drivingMode',
        'remainingRange',
        'lastRefreshTime',
      ]) {
        expect(isVisibleCloudField(key), isTrue, reason: key);
      }
    });

    test('VIN, credentials and encryption/Wi-Fi material are hidden', () {
      for (final key in const <String>[
        'vin',
        'vinNo',
        'vinCode',
        'vehicleVin',
        'frameNo',
        'sn',
        'encryptInfo',
        'wifiAddress',
        'access_token',
        'refreshToken',
        'Authorization',
        'cookie',
        'password',
        'appSecret',
        'signature',
      ]) {
        expect(isVisibleCloudField(key), isFalse, reason: key);
      }
    });

    test('blank keys are hidden', () {
      expect(isVisibleCloudField(''), isFalse);
      expect(isVisibleCloudField('   '), isFalse);
    });
  });

  group('merged cloud raw payload', () {
    test('keeps home keys plain and prefixes widget/battery keys', () {
      final merged = mergedVisibleCloudRaw(
        home: <String, dynamic>{'bmssoc': '69', 'onlineStatus': 'ONLINE'},
        widgets: <String, dynamic>{'address': '测试地址', 'voltage': 79.1},
        batteryInfo: <String, dynamic>{'current': 5.5, 'batteryTemp': 28},
        tirePressure: <String, dynamic>{'realTimeData': <Object?>[]},
      );
      expect(merged['bmssoc'], '69');
      expect(merged['onlineStatus'], 'ONLINE');
      expect(merged['widgets.address'], '测试地址');
      expect(merged['widgets.voltage'], 79.1);
      expect(merged['batteryInfo.current'], 5.5);
      expect(merged['batteryInfo.batteryTemp'], 28);
      expect(merged['tirePressure.realTimeData'], <Object?>[]);
    });

    test('filters sensitive keys per source before prefixing', () {
      final merged = mergedVisibleCloudRaw(
        home: <String, dynamic>{
          'vinNo': 'X',
          'encryptInfo': <String, Object?>{},
        },
        widgets: <String, dynamic>{'vinNo': 'X', 'token': 't', 'address': 'A'},
        batteryInfo: <String, dynamic>{
          'secretKey': 's',
          'chargeStateStr': '未充电',
        },
      );
      expect(merged, <String, dynamic>{
        'widgets.address': 'A',
        'batteryInfo.chargeStateStr': '未充电',
      });
    });

    test('tolerates missing sources', () {
      expect(mergedVisibleCloudRaw(), isEmpty);
      expect(
        mergedVisibleCloudRaw(widgets: <String, dynamic>{'vin': 'X'}),
        isEmpty,
      );
    });
  });

  group('iOS background sign-in wiring', () {
    test('task id is derived from the installed bundle identifier', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(zeehoSigninTaskId, 'io.github.mswudy.evreadonly.zeeho-signin');
      expect(
        zeehoSigninTaskIdFor('io.github.mswudy.evreadonly'),
        'io.github.mswudy.evreadonly.zeeho-signin',
      );
      // iloader/SideStore add a team suffix to the bundle id and rewrite the
      // BGTask identifier in Info.plist the same way.
      expect(
        zeehoSigninTaskIdFor('io.github.mswudy.evreadonly.SB5J36WU6B'),
        'io.github.mswudy.evreadonly.SB5J36WU6B.zeeho-signin',
      );
      expect(zeehoSigninTaskIdFor(''), zeehoSigninTaskId);
      expect(plist, contains('<key>BGTaskSchedulerPermittedIdentifiers</key>'));
      expect(plist, contains('<string>$zeehoSigninTaskId</string>'));
      expect(plist, contains('<key>UIBackgroundModes</key>'));
      expect(plist, contains('<string>fetch</string>'));
    });

    test(
      'AppDelegate wires background plugin registrant for headless engine',
      () {
        final delegate = File('ios/Runner/AppDelegate.swift')
            .readAsStringSync();
        expect(delegate, contains('import workmanager_apple'));
        expect(delegate, contains('WorkmanagerPlugin.registerPeriodicTask('));
        expect(delegate, contains('Bundle.main.bundleIdentifier'));
        expect(delegate, contains('.zeeho-signin'));
        expect(
          delegate,
          contains('WorkmanagerPlugin.setPluginRegistrantCallback'),
        );
        expect(
          delegate,
          contains('GeneratedPluginRegistrant.register(with: registry)'),
        );
      },
    );

    test('background dispatcher is a top-level vm entry point', () {
      final source = File('lib/background/background_tasks.dart')
          .readAsStringSync();
      expect(source, contains("@pragma('vm:entry-point')"));
      expect(source, contains('void zeehoBackgroundCallbackDispatcher()'));
      expect(source, contains('runBackgroundCheckin()'));
      expect(source, contains('zeehoSigninTaskIdFor(bundleId)'));
      // Neither platform starts the ZEEHO cloud app or its background
      // sign-in task any more; the dispatcher is retained only for history.
      final mainSource = File('lib/main.dart').readAsStringSync();
      expect(mainSource, isNot(contains('initBackgroundTasks')));
      expect(mainSource, isNot(contains('_setupBackgroundTasks')));
    });
  });
}
