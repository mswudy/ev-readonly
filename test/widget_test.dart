import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/main.dart';

void main() {
  testWidgets('shows initial EV Readonly scaffold', (tester) async {
    await tester.pumpWidget(const EvReadonlyApp());
    expect(find.text('EV Readonly'), findsOneWidget);
    expect(find.text('项目骨架已就绪'), findsOneWidget);
    expect(find.text('彦阳 BMS + 凌博控制器 · 前台只读蓝牙遥测'), findsOneWidget);
  });
}
