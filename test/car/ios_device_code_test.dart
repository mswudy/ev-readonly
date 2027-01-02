import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/car/app_updater.dart';
import 'package:evreadonly/car/car_settings_page.dart';
import 'package:evreadonly/car/diagnostic_uploader.dart';
import 'package:evreadonly/car/gps_service.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

import 'fake_car_ble.dart';

const String _endpoint = 'https://pc.tajiaozaizai.top/evlogs';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
  });

  DiagnosticUploader newUploader({http.Client? client}) => DiagnosticUploader(
    endpoint: _endpoint,
    token: 'test-secret-token',
    isIOS: true,
    client: client,
  );

  group('per-phone device code', () {
    test(
      'one iOS install keeps one stable random code across launches',
      () async {
        final first = newUploader();
        addTearDown(first.dispose);
        await first.start();
        expect(
          first.device,
          matches(RegExp(r'^ios-car-[0-9a-f]{8}$')),
          reason: first.device,
        );
        final prefs = await SharedPreferences.getInstance();
        final code = prefs.getString('ev_diag_device_code');
        expect(code, matches(RegExp(r'^[0-9a-f]{8}$')));
        expect(first.device, 'ios-car-$code');

        // A second app launch reuses the stored code.
        final second = newUploader();
        addTearDown(second.dispose);
        await second.start();
        expect(second.device, first.device);

        // Another phone starts from empty preferences and gets its own code.
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final other = newUploader();
        addTearDown(other.dispose);
        await other.start();
        expect(other.device, isNot(first.device));
        expect(other.device, matches(RegExp(r'^ios-car-[0-9a-f]{8}$')));
      },
    );

    test(
      'a stored code is reused verbatim and sent as the upload tag',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'ev_diag_device_code': '1a2b3c4d',
        });
        TestLog.instance.add('ble', 'device code test line');
        final captured = <http.Request>[];
        final uploader = newUploader(
          client: MockClient((request) async {
            captured.add(request);
            return http.Response(jsonEncode(<String, Object>{'ok': true}), 200);
          }),
        );
        addTearDown(uploader.dispose);
        await uploader.start();
        expect(uploader.device, 'ios-car-1a2b3c4d');
        expect(await uploader.uploadNow(force: true), isTrue);
        final body = jsonDecode(captured.single.body) as Map<String, dynamic>;
        expect(body['device'], 'ios-car-1a2b3c4d');
        // The code is upload metadata only; it never leaks into the diary text.
        expect(TestLog.instance.allText, isNot(contains('1a2b3c4d')));
      },
    );

    test(
      'bad stored values are replaced; Android and explicit tags unchanged',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'ev_diag_device_code': 'not-a-code',
        });
        final ios = newUploader();
        addTearDown(ios.dispose);
        await ios.start();
        expect(ios.device, matches(RegExp(r'^ios-car-[0-9a-f]{8}$')));
        expect(ios.device, isNot('ios-car-not-a-code'));

        final android = DiagnosticUploader(isIOS: false);
        addTearDown(android.dispose);
        await android.start();
        expect(android.device, 'android-car');

        final explicit = DiagnosticUploader(device: 'lab-phone', isIOS: true);
        addTearDown(explicit.dispose);
        await explicit.start();
        expect(explicit.device, 'lab-phone');

        final host = DiagnosticUploader();
        addTearDown(host.dispose);
        await host.start();
        expect(host.device, 'android-car');
      },
    );

    testWidgets('iOS settings shows and copies the device code', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'ev_diag_device_code': '1a2b3c4d',
      });
      // Without the package-info mock, start() awaits a platform channel that
      // never answers inside the widget test's fake-async zone.
      PackageInfo.setMockInitialValues(
        appName: 'EV Readonly',
        packageName: 'io.github.mswudy.evreadonly',
        version: '0.9.2',
        buildNumber: '38',
        buildSignature: '',
      );
      final copied = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      tester.view.physicalSize = const Size(393, 851);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final uploader = DiagnosticUploader(
        endpoint: _endpoint,
        token: 'test-secret-token',
        isIOS: true,
        initialDelay: const Duration(hours: 1),
        interval: const Duration(hours: 1),
      );
      await uploader.start();
      final gps = GpsService();
      final updater = AppUpdater();
      addTearDown(gps.dispose);
      addTearDown(updater.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CarSettingsPage(
              ble: FakeCarBle(),
              wheelCircumferenceMm: ValueNotifier<int>(1402),
              diagnosticUploader: uploader,
              appUpdater: updater,
              gps: gps,
              isIOS: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('本机设备码'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('ios-car-1a2b3c4d'), findsOneWidget);
      await tester.tap(find.text('本机设备码'));
      await tester.pumpAndSettle();
      expect(copied, <String>['ios-car-1a2b3c4d']);
      expect(find.text('设备码已复制'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      uploader.dispose();
    });
  });
}
