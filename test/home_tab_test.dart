import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/main.dart';
import 'package:evreadonly/ui/launch_diagnostics.dart';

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

    testWidgets('launch argument opens the settings tab on iOS', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      messenger.setMockMethodCallHandler(_diagnostics, (call) async {
        if (call.method == 'documentsPath') return null;
        expect(call.method, 'launchArguments');
        return <String>['Runner', '-evStartTab', 'cloud'];
      });

      await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
      await tester.pump(const Duration(milliseconds: 100));
      // The launch argument lands on the settings hub, not the old long form.
      expect(find.text('蓝牙设备'), findsOneWidget);
      expect(find.text('极核云端账号'), findsOneWidget);
      expect(find.text('自动签到'), findsOneWidget);
      expect(find.text('扫描附近蓝牙'), findsNothing);
      expect(find.text('自动连接已选设备'), findsNothing);
      expect(find.text('车况'), findsNothing);
    });

    testWidgets('stays on the dashboard tab without the launch argument', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      messenger.setMockMethodCallHandler(
        _diagnostics,
        (call) async =>
            call.method == 'documentsPath' ? null : <String>['Runner'],
      );

      await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('连接极核账号'), findsNothing);
      expect(find.text('车况'), findsOneWidget);
      expect(find.text('开始使用'), findsOneWidget);
      expect(find.text('扫描附近蓝牙'), findsNothing);
    });
  });

  group('cloud QA scroll offset', () {
    test('absent or invalid offsets stay at the top', () {
      expect(cloudScrollOffsetFromArguments(const <String>[]), 0);
      expect(cloudScrollOffsetFromArguments(const <String>['Runner']), 0);
      expect(
        cloudScrollOffsetFromArguments(const <String>[
          'Runner',
          '-evCloudScroll',
          'abc',
        ]),
        0,
      );
      expect(
        cloudScrollOffsetFromArguments(const <String>[
          'Runner',
          '-evCloudScroll',
          '-5',
        ]),
        0,
      );
    });

    test('explicit positive offsets are parsed and clamped', () {
      expect(
        cloudScrollOffsetFromArguments(const <String>[
          'Runner',
          '-evCloudScroll',
          '700',
        ]),
        700,
      );
      expect(
        cloudScrollOffsetFromArguments(const <String>[
          'Runner',
          '-evCloudScroll=850',
        ]),
        850,
      );
      expect(
        cloudScrollOffsetFromArguments(const <String>[
          'Runner',
          '--ev-cloud-scroll',
          '99999',
        ]),
        4000,
      );
    });
  });

  test('iOS AppDelegate exposes process launch arguments to Dart', () {
    final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    final source = File('lib/ui/launch_diagnostics.dart').readAsStringSync();
    final home = File('lib/ui/home_page.dart').readAsStringSync();
    final cloud = File('lib/ui/cloud_page.dart').readAsStringSync();
    expect(delegate, contains('"evreadonly/diagnostics"'));
    expect(delegate, contains('"launchArguments"'));
    expect(delegate, contains('ProcessInfo.processInfo.arguments'));
    expect(delegate, contains('engineBridge.applicationRegistrar.messenger()'));
    expect(source, contains("MethodChannel(\n  'evreadonly/diagnostics',\n)"));
    expect(source, contains('initialHomeTabFromArguments'));
    expect(source, contains('cloudScrollOffsetFromArguments'));
    expect(home, contains('diagnosticsChannel.invokeListMethod<String>'));
    expect(cloud, contains('cloudScrollOffsetFromArguments'));
  });
}
