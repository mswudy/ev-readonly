import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/car/car_app.dart';
import 'package:evreadonly/car/car_platform.dart';
import 'package:evreadonly/car/car_settings_page.dart';
import 'package:evreadonly/car/diagnostic_uploader.dart';
import 'package:evreadonly/car/gps_service.dart';
import 'package:evreadonly/car/app_updater.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

const MethodChannel _keepAlive = MethodChannel('evreadonly/ride_keepalive');
const MethodChannel _updater = MethodChannel('evreadonly/updater');

/// Minimal BLE stand-in whose "wants a link" state can be toggled by the test.
class _ToggleBle extends EvBleController {
  bool wanted = false;
  bool recording = true;

  @override
  bool get bmsWanted => wanted;

  @override
  bool get controllerWanted => false;

  @override
  bool get backgroundRecording => recording;

  @override
  Future<void> start() async {}

  void setWanted(bool value) {
    wanted = value;
    notifyListeners();
  }
}

Future<void> _phone(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_keepAlive, null);
    messenger.setMockMethodCallHandler(_updater, null);
  });

  group('carIsIOS', () {
    test('honours the explicit override used by tests and widget plumbing', () {
      expect(carIsIOS(true), isTrue);
      expect(carIsIOS(false), isFalse);
    });
  });

  group('gpsLocationSettings', () {
    test('iOS uses AppleSettings and does not silently request background', () {
      final settings = gpsLocationSettings(isIOS: true);
      expect(settings, isA<AppleSettings>());
      final apple = settings as AppleSettings;
      expect(apple.accuracy, LocationAccuracy.high);
      expect(apple.distanceFilter, 0);
      expect(apple.allowBackgroundLocationUpdates, isFalse);
      expect(apple.pauseLocationUpdatesAutomatically, isFalse);
    });

    test('Android keeps the existing foreground-only settings', () {
      final settings = gpsLocationSettings(isIOS: false);
      expect(settings, isA<AndroidSettings>());
      final android = settings as AndroidSettings;
      expect(android.accuracy, LocationAccuracy.high);
      expect(android.distanceFilter, 0);
      expect(android.intervalDuration, const Duration(seconds: 1));
      expect(android.forceLocationManager, isTrue);
    });
  });

  group('DiagnosticUploader device label', () {
    test('iOS uploads are tagged with the per-phone device code', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'ev_diag_device_code': '1a2b3c4d',
      });
      TestLog.instance.add('ble', 'ios line');
      final captured = <http.Request>[];
      final client = MockClient((request) async {
        captured.add(request);
        return http.Response(
          jsonEncode(<String, Object>{'ok': true}),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      });
      final uploader = DiagnosticUploader(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'test-secret-token',
        client: client,
        isIOS: true,
      );
      addTearDown(uploader.dispose);

      await uploader.start();
      expect(uploader.device, 'ios-car-1a2b3c4d');
      expect(await uploader.uploadNow(force: true), isTrue);
      final body = jsonDecode(captured.single.body) as Map<String, dynamic>;
      expect(body['device'], 'ios-car-1a2b3c4d');
    });

    test('Android and host builds keep the android-car tag', () async {
      final uploader = DiagnosticUploader(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'test-secret-token',
        isIOS: false,
      );
      addTearDown(uploader.dispose);
      await uploader.start();
      expect(uploader.device, 'android-car');
      expect(DiagnosticUploader().device, 'android-car');
      expect(DiagnosticUploader(isIOS: false).device, 'android-car');
      final ios = DiagnosticUploader(isIOS: true);
      addTearDown(ios.dispose);
      // Before start (widget tests / no storage) the shared fallback is used.
      expect(ios.device, 'ios-car');
    });
  });

  group('iOS car UI', () {
    testWidgets('iOS never starts Android-only channels or the APK updater', (
      tester,
    ) async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(_keepAlive, (call) async {
        calls.add('keepalive:${call.method}');
        return true;
      });
      messenger.setMockMethodCallHandler(_updater, (call) async {
        calls.add('updater:${call.method}');
        return null;
      });
      await _phone(tester, const Size(393, 851));

      final ble = _ToggleBle();
      var updateRequests = 0;
      final updater = AppUpdater(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'test-secret-token',
        versionCodeOverride: 36,
        versionLabelOverride: '0.9.1+36',
        initialDelay: const Duration(seconds: 1),
        client: MockClient((request) async {
          updateRequests++;
          return http.Response('{"ok":true}', 404);
        }),
      );
      addTearDown(updater.dispose);
      await tester.pumpWidget(
        CarApp(ble: ble, isIOS: true, appUpdater: updater),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final label in <String>['总览', '电池', '电机', '行程']) {
        expect(find.text(label), findsOneWidget);
      }
      // Neither the updater nor the Android foreground-service bridge may be
      // touched on iOS, even when a link is wanted and recording is on.
      expect(calls, isEmpty);
      ble.setWanted(true);
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      // The updater was injected with a token and a mock client, so a started
      // updater would have checked after its 1 s delay; iOS must never start it.
      await tester.pump(const Duration(seconds: 2));
      expect(updateRequests, 0);
      expect(TestLog.instance.allText, isNot(contains('更新器就绪')));

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(find.text('蓝牙设备'), findsOneWidget);
      expect(calls, isEmpty);

      await tester.scrollUntilVisible(
        find.text('自动上传测试记录'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(calls, isEmpty);
      // iOS has its own update row, but it only reads N1 metadata: this test
      // build has no token, so it must stay "未配置" and offer no download.
      await tester.scrollUntilVisible(
        find.text('检查更新'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('应用更新'), findsOneWidget);
      expect(find.textContaining('未配置更新地址或令牌'), findsOneWidget);
      expect(find.text('下载并安装'), findsNothing);
      expect(find.text('打开下载链接'), findsNothing);
      expect(calls, isEmpty);
      expect(updateRequests, 0);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 600));
      await tester.pumpAndSettle();

      await tester.tap(find.text('蓝牙设备'));
      await tester.pumpAndSettle();
      expect(find.textContaining('钥匙串'), findsWidgets);
      expect(find.textContaining('安全存储'), findsNothing);
      expect(calls, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('iOS settings footnote drops the update sentence', (
      tester,
    ) async {
      await _phone(tester, const Size(393, 851));
      await tester.pumpWidget(
        MaterialApp(
          home: CarSettingsPage(
            ble: _ToggleBle(),
            wheelCircumferenceMm: ValueNotifier<int>(1402),
            diagnosticUploader: DiagnosticUploader(),
            appUpdater: AppUpdater(),
            gps: GpsService(),
            isIOS: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('应用更新'), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('纯本地车机版'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('纯本地车机版'), findsOneWidget);
      expect(find.textContaining('更新只从你的 N1'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('iOS about page names the Keychain', (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'EV Readonly',
        packageName: 'io.github.mswudy.evreadonly',
        version: '0.9.1',
        buildNumber: '36',
        buildSignature: '',
      );
      await _phone(tester, const Size(393, 851));
      await tester.pumpWidget(
        const MaterialApp(home: CarAboutPage(isIOS: true)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('本机钥匙串'), findsOneWidget);
      expect(find.textContaining('本机安全存储'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('版本'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('EV Readonly 0.9.1+36'), findsOneWidget);
    });

    testWidgets('Android default still drives the platform bridges', (
      tester,
    ) async {
      final calls = <String>[];
      var updateRequests = 0;
      messenger.setMockMethodCallHandler(_keepAlive, (call) async {
        calls.add('keepalive:${call.method}');
        if (call.method == 'start') return true;
        if (call.method == 'isRunning') return true;
        return null;
      });
      messenger.setMockMethodCallHandler(_updater, (call) async {
        calls.add('updater:${call.method}');
        return null;
      });
      await _phone(tester, const Size(393, 851));

      final ble = _ToggleBle();
      final updater = AppUpdater(
        endpoint: 'https://pc.tajiaozaizai.top/evlogs',
        token: 'test-secret-token',
        versionCodeOverride: 36,
        versionLabelOverride: '0.9.1+36',
        initialDelay: const Duration(seconds: 1),
        client: MockClient((request) async {
          updateRequests++;
          return http.Response('{"ok":true}', 404);
        }),
      );
      addTearDown(updater.dispose);
      await tester.pumpWidget(CarApp(ble: ble, appUpdater: updater));
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('keepalive:start')));

      ble.setWanted(true);
      await tester.pumpAndSettle();
      expect(calls, contains('keepalive:start'));
      // On Android the same injected updater does start and checks for a new
      // APK after its initial delay.
      await tester.pump(const Duration(seconds: 2));
      expect(updateRequests, 1);
      expect(TestLog.instance.allText, contains('更新器就绪'));

      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(find.text('蓝牙设备'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('应用更新'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('应用更新'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
