import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/main.dart';
import 'package:evreadonly/ui/about_page.dart';
import 'package:evreadonly/ui/bluetooth_settings_page.dart';
import 'package:evreadonly/ui/cloud_page.dart';
import 'package:evreadonly/ui/launch_diagnostics.dart';
import 'package:evreadonly/ui/test_log_page.dart';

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

    testWidgets(
      'an unknown settings subpage falls back to the normal start tab',
      (tester) async {
        tester.view.physicalSize = const Size(1200, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        messenger.setMockMethodCallHandler(_diagnostics, (call) async {
          if (call.method == 'documentsPath') return null;
          return <String>[
            'Runner',
            '-evStartTab',
            'cloud',
            '-evSettingsPage',
            'bogus',
          ];
        });

        await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        // Still the settings tab (from -evStartTab), but no page was pushed.
        expect(find.text('自动签到').hitTestable(), findsOneWidget);
        expect(find.byType(BluetoothSettingsPage), findsNothing);
        expect(find.byType(CloudPage), findsNothing);
        expect(find.byType(AboutPage), findsNothing);
        expect(find.byType(TestLogPage), findsNothing);
      },
    );

    final subpages = <({String flag, Type type, String anchor})>[
      (flag: 'bluetooth', type: BluetoothSettingsPage, anchor: '扫描附近蓝牙'),
      (flag: 'cloud', type: CloudPage, anchor: '连接极核账号'),
      (flag: 'testlog', type: TestLogPage, anchor: '测试记录'),
      (flag: 'about', type: AboutPage, anchor: '只读与隐私'),
    ];
    for (final page in subpages) {
      testWidgets('launch argument opens the ${page.flag} settings subpage', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(1200, 2600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        messenger.setMockMethodCallHandler(_diagnostics, (call) async {
          if (call.method == 'documentsPath') return null;
          return <String>[
            'Runner',
            // The subpage deep link wins over the start tab, and going back
            // must land on the Settings hub (not the ride dashboard).
            '-evStartTab',
            'ride',
            '-evSettingsPage',
            page.flag,
          ];
        });

        await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pumpAndSettle();

        expect(find.byType(page.type), findsOneWidget);
        expect(find.text(page.anchor), findsWidgets);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(page.type), findsNothing);
        expect(find.text('自动签到').hitTestable(), findsOneWidget);
        expect(find.text('车况'), findsNothing);
      });
    }
  });

  group('QA settings subpage from launch arguments', () {
    test('reads the documented values in either flag spelling', () {
      expect(
        settingsSubpageFromArguments(const <String>[
          'Runner',
          '-evSettingsPage',
          'bluetooth',
        ]),
        'bluetooth',
      );
      expect(
        settingsSubpageFromArguments(const <String>[
          'Runner',
          '--ev-settings-page=about',
        ]),
        'about',
      );
      expect(
        settingsSubpageFromArguments(const <String>[
          'Runner',
          '-evSettingsPage=CLOUD',
        ]),
        'cloud',
      );
      expect(
        settingsSubpageFromArguments(const <String>[
          'Runner',
          '-evSettingsPage',
          'testLog',
        ]),
        'testlog',
      );
    });

    test('missing, unknown or unrelated values fall back to null', () {
      expect(settingsSubpageFromArguments(const <String>[]), isNull);
      expect(settingsSubpageFromArguments(const <String>['Runner']), isNull);
      expect(
        settingsSubpageFromArguments(const <String>[
          'Runner',
          '-evSettingsPage',
        ]),
        isNull,
      );
      expect(
        settingsSubpageFromArguments(const <String>[
          'Runner',
          '-evSettingsPage',
          'bogus',
        ]),
        isNull,
      );
      expect(
        settingsSubpageFromArguments(const <String>[
          'Runner',
          '-evStartTab',
          'cloud',
        ]),
        isNull,
      );
      expect(
        settingsSubpageFromArguments(const <String>[
          'Runner',
          '--ev-settings-page=',
        ]),
        isNull,
      );
    });
  });

  group('QA cloud tab from launch arguments', () {
    test('reads the documented values in either flag spelling', () {
      for (final tab in <String>[
        'overview',
        'battery',
        'rides',
        'messages',
        'more',
      ]) {
        expect(
          cloudTabFromArguments(<String>['Runner', '-evCloudTab', tab]),
          tab,
        );
      }
      expect(
        cloudTabFromArguments(const <String>['Runner', '-evCloudTab=messages']),
        'messages',
      );
      expect(
        cloudTabFromArguments(const <String>[
          'Runner',
          '--ev-cloud-tab',
          'More',
        ]),
        'more',
      );
    });

    test('missing or unknown values fall back to null', () {
      expect(cloudTabFromArguments(const <String>[]), isNull);
      expect(
        cloudTabFromArguments(const <String>['Runner', '-evCloudTab']),
        isNull,
      );
      expect(
        cloudTabFromArguments(const <String>[
          'Runner',
          '-evCloudTab',
          'settings',
        ]),
        isNull,
      );
      // Short aliases of -evStartTab are not cloud tab names.
      expect(
        cloudTabFromArguments(const <String>['Runner', '-evCloudTab', '1']),
        isNull,
      );
      expect(
        cloudTabFromArguments(const <String>['Runner', '--ev-cloud-tab=']),
        isNull,
      );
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
    expect(source, contains('settingsSubpageFromArguments'));
    expect(source, contains('cloudTabFromArguments'));
    expect(home, contains('diagnosticsChannel.invokeListMethod<String>'));
    expect(home, contains('settingsSubpageFromArguments'));
    expect(cloud, contains('cloudScrollOffsetFromArguments'));
    expect(cloud, contains('cloudTabFromArguments'));
  });
}
