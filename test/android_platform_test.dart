import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  group('Android platform shell', () {
    test('manifest declares BLE, internet and background-service permissions', () {
      final manifest = _read('android/app/src/main/AndroidManifest.xml');

      expect(
        manifest,
        contains('<uses-permission android:name="android.permission.INTERNET"'),
      );
      expect(
        manifest,
        contains(
          'android:name="android.permission.BLUETOOTH_SCAN" '
          'android:usesPermissionFlags="neverForLocation"',
        ),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.BLUETOOTH_CONNECT"',
        ),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" '
          'android:maxSdkVersion="30"',
        ),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.BLUETOOTH" '
          'android:maxSdkVersion="30"',
        ),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" '
          'android:maxSdkVersion="30"',
        ),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.POST_NOTIFICATIONS"',
        ),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.FOREGROUND_SERVICE"',
        ),
      );
      expect(
        manifest,
        contains('android.permission.FOREGROUND_SERVICE_CONNECTED_DEVICE'),
      );
      expect(manifest, contains('android.permission.WAKE_LOCK'));
      expect(manifest, contains('android.hardware.bluetooth_le'));
    });

    test('MainActivity exposes Android diagnostics and QA launch extras', () {
      final activity = _read(
        'android/app/src/main/kotlin/io/github/mswudy/evreadonly/MainActivity.kt',
      );

      expect(activity, contains('"evreadonly/diagnostics"'));
      expect(activity, contains('"documentsPath"'));
      expect(activity, contains('"launchArguments"'));
      expect(activity, contains('getExternalFilesDir'));
      expect(activity, contains('"evStartTab"'));
      expect(activity, contains('"evSettingsPage"'));
      expect(activity, contains('"evCloudTab"'));
      expect(activity, contains('"evCloudScroll"'));
      expect(activity, isNot(contains('evRideCaptureSpike')));
    });

    test('background sign-in registers on Android as well as iOS', () {
      final source = _read('lib/background/background_tasks.dart');

      expect(source, contains('Platform.isAndroid'));
      expect(
        source,
        contains(
          'if (kIsWeb || (!Platform.isIOS && !Platform.isAndroid)) return;',
        ),
      );
    });
  });
}
