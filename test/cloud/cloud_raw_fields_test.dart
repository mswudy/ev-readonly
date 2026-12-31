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

  group('iOS background sign-in wiring', () {
    test('task id matches Info.plist permitted identifiers', () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(zeehoSigninTaskId, 'io.github.mswudy.evreadonly.zeeho-signin');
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
        expect(
          delegate,
          contains('WorkmanagerPlugin.registerPeriodicTask('),
        );
        expect(delegate, contains(zeehoSigninTaskId));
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
    });
  });
}
