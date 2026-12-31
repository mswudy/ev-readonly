import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/main.dart';

void main() {
  testWidgets('shows initial EV Readonly BLE setup screen and cloud tab', (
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
    expect(find.text('扫描附近蓝牙'), findsOneWidget);
    expect(find.text('连接已选设备'), findsOneWidget);
    expect(find.text('尚未选择保护板'), findsOneWidget);
    expect(find.text('尚未选择控制器'), findsOneWidget);
    // The bottom navigation exposes the cloud area next to the BLE ride page.
    expect(find.text('骑行'), findsOneWidget);
    expect(find.text('极核云端'), findsOneWidget);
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
