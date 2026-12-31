import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/main.dart';
import 'package:evreadonly/ui/home_page.dart';

const MethodChannel _diagnostics = MethodChannel('evreadonly/diagnostics');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('initial home tab from launch arguments', () {
    test('defaults to the BLE ride tab', () {
      expect(initialHomeTabFromArguments(const <String>[]), 0);
      expect(initialHomeTabFromArguments(const <String>['Runner']), 0);
      expect(
        initialHomeTabFromArguments(const <String>['Runner', '-evStartTab']),
        0,
      );
      expect(
        initialHomeTabFromArguments(const <String>[
          'Runner',
          '-evStartTab',
          'ride',
        ]),
        0,
      );
    });

    test('opens the cloud tab when explicitly requested for QA', () {
      expect(
        initialHomeTabFromArguments(const <String>[
          'Runner',
          '-evStartTab',
          'cloud',
        ]),
        1,
      );
      expect(
        initialHomeTabFromArguments(const <String>[
          'Runner',
          '-evStartTab=CLOUD',
        ]),
        1,
      );
      expect(
        initialHomeTabFromArguments(const <String>[
          'Runner',
          '--ev-start-tab=1',
        ]),
        1,
      );
      // A missing value after the flag must not crash or switch tabs.
      expect(
        initialHomeTabFromArguments(const <String>['Runner', '-evStartTab']),
        0,
      );
    });
  });

  group('home page diagnostic start tab', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(_diagnostics, null);
    });

    testWidgets('launch argument opens the cloud tab on iOS', (tester) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      messenger.setMockMethodCallHandler(_diagnostics, (call) async {
        expect(call.method, 'launchArguments');
        return <String>['Runner', '-evStartTab', 'cloud'];
      });

      await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('连接极核账号'), findsOneWidget);
    });

    testWidgets('stays on the ride tab without the launch argument', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      messenger.setMockMethodCallHandler(
        _diagnostics,
        (call) async => <String>['Runner'],
      );

      await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('连接极核账号'), findsNothing);
      expect(find.text('扫描附近蓝牙'), findsOneWidget);
    });
  });

  test('iOS AppDelegate exposes process launch arguments to Dart', () {
    final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final source = File('lib/ui/home_page.dart').readAsStringSync();
    expect(delegate, contains('"evreadonly/diagnostics"'));
    expect(delegate, contains('"launchArguments"'));
    expect(delegate, contains('ProcessInfo.processInfo.arguments'));
    expect(delegate, contains('engineBridge.applicationRegistrar.messenger()'));
    expect(source, contains("MethodChannel(\n  'evreadonly/diagnostics',\n)"));
    expect(source, contains('invokeListMethod<String>'));
  });
}
