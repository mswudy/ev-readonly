import 'dart:io';

import 'package:evreadonly/ride/ride_keepalive_android.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

String _read(String path) => File(path).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Android platform shell', () {
    test('manifest declares BLE, diagnostic upload and service permissions', () {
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
          '<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"',
        ),
      );
      expect(
        manifest,
        contains(
          '<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"',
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
      expect(
        manifest,
        contains('android.permission.FOREGROUND_SERVICE_LOCATION'),
      );
      expect(
        manifest,
        contains('android.permission.ACCESS_BACKGROUND_LOCATION'),
      );
      expect(manifest, contains('android.permission.WAKE_LOCK'));
      expect(manifest, contains('android.hardware.bluetooth_le'));
      // In-app update packages downloaded from the user's N1.
      expect(manifest, contains('android.permission.REQUEST_INSTALL_PACKAGES'));
      expect(
        manifest,
        contains(r'android:authorities="${applicationId}.fileprovider"'),
      );
    });

    test('MainActivity exposes Android diagnostics and QA launch extras', () {
      final activity = _read(
        'android/app/src/main/kotlin/io/github/mswudy/evreadonly/MainActivity.kt',
      );

      expect(activity, contains('"evreadonly/diagnostics"'));
      expect(activity, contains('"documentsPath"'));
      expect(activity, contains('"launchArguments"'));
      expect(activity, contains('"deviceIdentity"'));
      expect(activity, contains('Settings.Secure.ANDROID_ID'));
      expect(activity, contains('"model" to Build.MODEL'));
      expect(activity, contains('getExternalFilesDir'));
      expect(activity, contains('"evStartTab"'));
      expect(activity, contains('"evSettingsPage"'));
      expect(activity, contains('"evCloudTab"'));
      expect(activity, contains('"evCloudScroll"'));
      expect(activity, isNot(contains('evRideCaptureSpike')));
      // In-app N1 updater: validated APK hand-off to the system installer.
      expect(activity, contains('"evreadonly/updater"'));
      expect(activity, contains('"updatesDir"'));
      expect(activity, contains('"installApk"'));
      expect(activity, contains('ACTION_MANAGE_UNKNOWN_APP_SOURCES'));
      expect(activity, contains('FileProvider.getUriForFile'));
      expect(activity, contains('"signature_mismatch"'));
      // Android 9/10 only parse archive certificates with GET_SIGNATURES;
      // requesting both flags and falling back avoids a false mismatch.
      expect(
        activity,
        contains(
          'PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES',
        ),
      );
      expect(activity, contains('info.signatures ?: return emptySet()'));
    });

    test('background sign-in stays iOS-only; Android is offline', () {
      final source = _read('lib/background/background_tasks.dart');

      expect(source, contains('if (kIsWeb || !Platform.isIOS) return;'));
      expect(source, isNot(contains('Platform.isAndroid')));
    });

    test('Android disables the unused WorkManager auto-initializer', () {
      final manifest = _read('android/app/src/main/AndroidManifest.xml');
      final compact = manifest.replaceAll(RegExp(r'\s+'), ' ');

      expect(
        manifest,
        contains('xmlns:tools="http://schemas.android.com/tools"'),
      );
      expect(
        compact,
        contains('android:name="androidx.work.WorkManagerInitializer"'),
      );
      expect(compact, contains('tools:node="remove"'));
      expect(compact, contains('androidx.startup.InitializationProvider'));
    });

    test('manifest declares the connected-device keepalive service', () {
      final manifest = _read('android/app/src/main/AndroidManifest.xml');

      expect(manifest, contains('android:name=".RideKeepAliveService"'));
      expect(
        manifest,
        contains('android:foregroundServiceType="connectedDevice|location"'),
      );
      expect(manifest, contains('android:exported="false"'));
      expect(manifest, contains('android:stopWithTask="true"'));
    });

    test('native keepalive service has notification and stop semantics', () {
      final service = _read(
        'android/app/src/main/kotlin/io/github/mswudy/evreadonly/RideKeepAliveService.kt',
      );
      final activity = _read(
        'android/app/src/main/kotlin/io/github/mswudy/evreadonly/MainActivity.kt',
      );

      expect(service, contains('startForeground'));
      expect(service, contains('骑行记录中'));
      expect(service, contains('正在本机记录里程、时速与电耗'));
      expect(service, contains('正在本机记录里程、时速、电耗与位置（不上传）'));
      expect(service, contains('EXTRA_WITH_LOCATION'));
      expect(service, contains('FOREGROUND_SERVICE_TYPE_LOCATION'));
      expect(service, contains('START_NOT_STICKY'));
      expect(service, contains('onTaskRemoved'));
      expect(service, contains('stopSelf'));
      expect(service, contains('PARTIAL_WAKE_LOCK'));
      expect(service, contains('acquireWakeLock()'));
      expect(service, contains('releaseWakeLock()'));
      expect(activity, contains('evreadonly/ride_keepalive'));
      expect(activity, contains('call.argument<Boolean>("withLocation")'));
      expect(activity, contains('RideKeepAliveService.EXTRA_WITH_LOCATION'));
      expect(activity, contains('POST_NOTIFICATIONS'));
      expect(activity, contains('requestPermissions'));
      expect(activity, contains('startForegroundService'));
      expect(activity, contains('FLAG_KEEP_SCREEN_ON'));
      // Back/finish destroys the Flutter engine, so the service must stop too.
      expect(activity, contains('override fun onDestroy()'));
      expect(
        activity,
        contains('stopService(Intent(this, RideKeepAliveService::class.java))'),
      );
      // A denied notification permission still starts the service; Android
      // only hides the ongoing notification.
      expect(
        activity,
        contains(
          'pending.success(startKeepAliveService(pendingKeepAliveWithLocation))',
        ),
      );
      expect(
        activity,
        isNot(contains('if (granted) startKeepAliveService() else false')),
      );
    });
  });

  group('RideKeepAlive Android bridge', () {
    const channel = MethodChannel('evreadonly/ride_keepalive');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('forwards start, isRunning and stop to the Android handler', () async {
      final calls = <String>[];
      final startArguments = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'start') {
          startArguments.add(call.arguments);
          return true;
        }
        if (call.method == 'isRunning') return true;
        return null;
      });

      expect(await RideKeepAlive.start(withLocation: true), isTrue);
      expect(await RideKeepAlive.isRunning(), isTrue);
      await RideKeepAlive.stop();
      expect(calls, ['start', 'isRunning', 'stop']);
      expect(startArguments.single, <String, Object>{'withLocation': true});
    });

    test('returns false when native keepalive is unavailable', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'unavailable');
      });
      expect(await RideKeepAlive.start(), isFalse);
      expect(await RideKeepAlive.isRunning(), isFalse);
      await RideKeepAlive.stop();

      messenger.setMockMethodCallHandler(channel, null);
      expect(await RideKeepAlive.start(), isFalse);
      expect(await RideKeepAlive.isRunning(), isFalse);
      await RideKeepAlive.stop();
    });
  });
}
