import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/main.dart';

void main() {
  testWidgets('home is a data dashboard; device setup lives in settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ble = EvBleController();
    await tester.pumpWidget(EvReadonlyApp(ble: ble));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('EV Readonly'), findsOneWidget);
    expect(find.text('开始骑行采集'), findsOneWidget);
    expect(find.text('打开设备设置'), findsOneWidget);
    // Connection controls are no longer on the home tab.
    expect(find.text('扫描附近蓝牙'), findsNothing);
    expect(find.text('连接已选设备'), findsNothing);
    expect(find.text('凌博连接密码（6 位数字）'), findsNothing);
    // The bottom navigation exposes the cloud area next to the BLE ride page.
    expect(find.text('骑行'), findsOneWidget);
    expect(find.text('极核云端'), findsOneWidget);

    await tester.tap(find.text('打开设备设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('设备与设置'), findsOneWidget);
    expect(find.text('扫描附近蓝牙'), findsOneWidget);
    expect(find.text('连接已选设备'), findsOneWidget);
    expect(find.text('凌博连接密码（6 位数字）'), findsOneWidget);
    expect(find.textContaining('彦阳 BMS'), findsOneWidget);
    expect(find.textContaining('凌博控制器'), findsOneWidget);
    expect(find.text('未选择'), findsNWidgets(2));

    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('开始骑行采集'), findsOneWidget);
  });

  testWidgets('bottom navigation switches to the cloud credential setup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(EvReadonlyApp(ble: EvBleController()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('连接极核账号'), findsNothing);

    await tester.tap(find.text('极核云端'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('连接极核账号'), findsOneWidget);
    expect(find.text('保存到本机钥匙串'), findsOneWidget);
  });
}
