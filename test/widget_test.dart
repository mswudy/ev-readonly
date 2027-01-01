import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/main.dart';

void main() {
  testWidgets('unified dashboard home and a separate settings tab', (
    tester,
  ) async {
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
    expect(find.text('骑行'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    // Connection controls are not on the home tab.
    expect(find.text('扫描附近蓝牙'), findsNothing);
    expect(find.text('连接已选设备'), findsNothing);
    expect(find.text('凌博连接密码（6 位数字）'), findsNothing);

    // Settings tab: BLE devices, auto-connect, password.
    await tester.tap(find.text('设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('扫描附近蓝牙'), findsOneWidget);
    expect(find.text('连接已选设备'), findsOneWidget);
    expect(find.text('自动连接已选设备'), findsOneWidget);
    expect(find.text('未选择'), findsNWidgets(2));

    // Scroll to the cloud preferences: auto sign-in and refresh interval.
    await tester.dragUntilVisible(
      find.text('极核云端账号'),
      find.byType(Scrollable).first,
      const Offset(0, -240),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('极核云端账号'), findsOneWidget);
    expect(find.text('自动签到'), findsOneWidget);
    expect(find.text('自动刷新云端数据'), findsOneWidget);
    expect(find.text('每 5 分钟'), findsOneWidget);

    await tester.tap(find.text('骑行'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('车况'), findsOneWidget);
  });

  testWidgets('cloud account page opens from settings and asks for login', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('连接极核账号'), findsNothing);

    await tester.tap(find.text('设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.dragUntilVisible(
      find.text('极核云端账号'),
      find.byType(Scrollable).first,
      const Offset(0, -240),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('连接极核账号'), findsNothing);

    await tester.tap(find.text('极核云端账号'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('连接极核账号'), findsOneWidget);
    expect(find.text('极核云端'), findsOneWidget);
  });
}
