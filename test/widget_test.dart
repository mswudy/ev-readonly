import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/main.dart';

const List<String> _hubEntries = <String>[
  '蓝牙设备',
  '极核云端账号',
  '自动签到',
  '自动刷新云端数据',
  '测试记录',
  '关于与只读声明',
];

void main() {
  testWidgets(
    'settings is a one-screen hub; bluetooth and cloud open from it',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
      await tester.pump(const Duration(milliseconds: 100));

      // Home: round-gauge hero + onboarding when nothing is connected yet.
      expect(find.text('车况'), findsOneWidget);
      expect(find.text('我的车辆'), findsOneWidget);
      expect(find.text('开始使用'), findsOneWidget);
      expect(find.text('前往设置'), findsOneWidget);
      // First-run onboarding is a compact two-row card, not a three-step
      // essay. Both rows name the settings entry they lead to and share the
      // same "go to settings" action.
      expect(find.text('两步完成设置；之后打开 App 会自动连接设备并刷新云端数据。'), findsOneWidget);
      expect(find.byIcon(Icons.bluetooth), findsOneWidget);
      expect(find.byIcon(Icons.cloud_outlined), findsOneWidget);
      expect(find.text('蓝牙设备'), findsOneWidget);
      expect(find.text('极核云端账号'), findsOneWidget);
      expect(find.text('选择彦阳保护板与凌博控制器，保存 6 位密码'), findsOneWidget);
      expect(find.text('手机号登录，自动签到并查看云端数据'), findsOneWidget);
      for (final old in <String>['连接并自动重连蓝牙', '登录极核云端', '一屏看全']) {
        expect(find.text(old), findsNothing, reason: old);
      }
      expect(find.text('骑行'), findsOneWidget);
      expect(find.text('设置'), findsOneWidget);
      // Connection controls are not on the home tab.
      expect(find.text('扫描附近蓝牙'), findsNothing);
      expect(find.text('连接已选设备'), findsNothing);
      expect(find.text('凌博连接密码（6 位数字）'), findsNothing);

      // Settings tab: a one-screen hub (default text size) with live summaries.
      await tester.tap(find.text('设置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      for (final entry in _hubEntries) {
        expect(find.text(entry).hitTestable(), findsOneWidget, reason: entry);
      }
      expect(find.text('每 5 分钟'), findsOneWidget);
      expect(find.text('未选择设备'), findsOneWidget);
      expect(find.textContaining('点击登录'), findsOneWidget);
      // The long forms are no longer on the settings root.
      expect(find.text('扫描附近蓝牙'), findsNothing);
      expect(find.text('连接已选设备'), findsNothing);
      expect(find.text('自动连接已选设备'), findsNothing);
      // The limits copy is kept verbatim under the cloud preferences.
      expect(
        find.text('iOS 不允许 App 自行后台定时；自动刷新只在 App 前台运行。签到是唯一的账号写入动作，其余只读。'),
        findsOneWidget,
      );

      // Bluetooth setup is one focused page with the previous controls.
      await tester.tap(find.text('蓝牙设备'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('扫描附近蓝牙'), findsOneWidget);
      expect(find.text('连接已选设备'), findsOneWidget);
      expect(find.text('自动连接已选设备'), findsOneWidget);
      expect(find.text('未选择'), findsNWidgets(2));
      expect(find.text('凌博连接密码（6 位数字）'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('极核云端账号').hitTestable(), findsOneWidget);
      expect(find.text('关于与只读声明').hitTestable(), findsOneWidget);

      // Cloud account entry still opens the credential/login page.
      await tester.tap(find.text('极核云端账号'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('连接极核账号'), findsOneWidget);
      expect(find.text('极核云端'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.text('骑行'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('车况'), findsOneWidget);
    },
  );

  testWidgets('the first-run card sends the user to the settings hub', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('前往设置').hitTestable(), findsOneWidget);
    await tester.tap(find.text('前往设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The Settings hub, not the old long form and not a BLE / cloud subpage.
    expect(find.text('蓝牙设备').hitTestable(), findsOneWidget);
    expect(find.text('极核云端账号').hitTestable(), findsOneWidget);
    expect(find.text('自动签到').hitTestable(), findsOneWidget);
    expect(find.text('扫描附近蓝牙'), findsNothing);
    expect(find.text('连接极核账号'), findsNothing);
    // The onboarding card belongs to the (now hidden) home tab.
    expect(find.text('开始使用'), findsNothing);
  });

  testWidgets(
    'settings hub fits all six entries on a 390x844 phone with safe areas',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      // A real 390x844 iPhone: status bar / notch above, home indicator
      // below. Without these paddings the viewport is bigger than the phone.
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);

      await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('设置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      // The whole hub fits: zero scroll extent, so the sixth entry (title,
      // subtitle and card edge) is on screen without dragging.
      final list = find.byType(ListView);
      expect(list, findsOneWidget);
      final position = tester
          .state<ScrollableState>(
            find.descendant(of: list, matching: find.byType(Scrollable)).first,
          )
          .position;
      expect(position.maxScrollExtent, 0);
      expect(position.pixels, 0);
      final listBottom = tester.getBottomLeft(list).dy;
      expect(
        tester.getBottomLeft(find.text('关于与只读声明')).dy,
        lessThanOrEqualTo(listBottom),
      );
      for (final entry in _hubEntries) {
        expect(find.text(entry).hitTestable(), findsOneWidget, reason: entry);
      }
      expect(find.text('只读范围、隐私与本机存储').hitTestable(), findsOneWidget);
    },
  );
}
