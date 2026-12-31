import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/main.dart';

void main() {
  testWidgets('shows initial EV Readonly BLE setup screen', (tester) async {
    final ble = EvBleController();
    await tester.pumpWidget(EvReadonlyApp(ble: ble));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('EV Readonly'), findsOneWidget);
    expect(find.text('扫描附近蓝牙'), findsOneWidget);
    expect(find.text('连接已选设备'), findsOneWidget);
    expect(find.text('尚未选择保护板'), findsOneWidget);
    expect(find.text('尚未选择控制器'), findsOneWidget);
  });
}
