import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/car/car_app.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

import 'fake_car_ble.dart';

Future<void> _disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

/// iPhone screen sizes from the iOS handoff: 390x844 and 430x932, portrait and
/// landscape, plus 1.3x text on each orientation. The car shell must render
/// all four dashboard pages, the settings hub, its pushed pages and the trip
/// note without a layout overflow on any of them.
const List<(String, Size, double)> _cases = <(String, Size, double)>[
  ('390x844 portrait', Size(390, 844), 1.0),
  ('430x932 portrait', Size(430, 932), 1.0),
  ('844x390 landscape', Size(844, 390), 1.0),
  ('932x430 landscape', Size(932, 430), 1.0),
  ('390x844 portrait 1.3x', Size(390, 844), 1.3),
  ('430x932 portrait 1.3x', Size(430, 932), 1.3),
  ('844x390 landscape 1.3x', Size(844, 390), 1.3),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
  });

  for (final (name, size, scale) in _cases) {
    testWidgets('iOS car shell fits on $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final now = DateTime.now();
      final ble = FakeCarBle(
        bms: sampleBms(updatedAt: now),
        controller: sampleController(updatedAt: now),
      );
      await tester.pumpWidget(CarApp(ble: ble, isIOS: true));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'overview on $name');

      // Every dashboard page with live data.
      for (final label in <String>['电池', '电机', '行程']) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$label on $name');
        if (label == '行程') {
          expect(find.text('本次'), findsOneWidget, reason: 'trip on $name');
          expect(
            find.textContaining('系统蓝牙后台'),
            findsWidgets,
            reason: 'iOS trip note on $name',
          );
          expect(find.textContaining('通知栏'), findsNothing);
          expect(find.textContaining('前台服务'), findsNothing);
        }
      }

      // Settings hub, scrolled to its end so every row is built.
      await tester.tap(find.text('设置'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'settings on $name');
      expect(find.text('蓝牙设备'), findsOneWidget);
      expect(find.textContaining('通知栏'), findsNothing);
      expect(find.textContaining('安全存储'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('自动上传测试记录'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull, reason: 'settings end on $name');

      // Push the About page from the same scroll position.
      await tester.scrollUntilVisible(
        find.text('关于与只读声明'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('关于与只读声明'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'about on $name');
      expect(find.textContaining('本机钥匙串'), findsOneWidget);
      expect(find.textContaining('本机安全存储'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Push the Bluetooth page; at 1.3x it switches to stacked buttons, which
      // must still fit the screen.
      await tester.scrollUntilVisible(
        find.text('蓝牙设备'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('蓝牙设备'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('蓝牙设备'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'bluetooth on $name');
      // The password field sits below the fold at small heights / 1.3x text,
      // so scroll the page until its Keychain hint is built.
      await tester.scrollUntilVisible(
        find.textContaining('钥匙串'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('钥匙串'), findsWidgets);
      expect(find.textContaining('安全存储'), findsNothing);

      await _disposeApp(tester);
    });
  }
}
