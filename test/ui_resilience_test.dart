import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/cloud/zeeho_cloud_controller.dart';
import 'package:evreadonly/ui/app_settings_page.dart';
import 'package:evreadonly/ui/app_theme.dart';
import 'package:evreadonly/ui/home_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('home, settings hub and bluetooth page render at 1.3x text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ble = EvBleController();
    addTearDown(ble.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        // MaterialApp.builder puts the scaler above the Navigator, so pushed
        // routes (bluetooth page) inherit it exactly like the real app does.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.3)),
          child: child!,
        ),
        home: HomePage(ble: ble),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('车况'), findsOneWidget);

    await tester.tap(find.text('设置'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    // The hub may scroll at 1.3x; it must not overflow horizontally.
    expect(find.text('蓝牙设备'), findsOneWidget);
    expect(find.text('极核云端账号'), findsOneWidget);

    await tester.tap(find.text('蓝牙设备'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('扫描附近蓝牙'), findsOneWidget);
    // Stacked buttons are used when text is large enough to need the room.
    expect(find.text('连接已选设备'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('扫描附近蓝牙')).dy,
      lessThan(tester.getTopLeft(find.text('连接已选设备')).dy),
    );
  });

  testWidgets(
    'hub summarises saved devices and the bluetooth page shows them with protocol info',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      SharedPreferences.setMockInitialValues(<String, Object>{
        'ble_auto_connect': false,
        'bms_remote_id': 'bms-id',
        'bms_remote_name': 'MY-BMS-X',
        'controller_remote_id': 'ctrl-id',
        'controller_remote_name': 'MY-CTRL-Y',
      });
      final ble = EvBleController();
      addTearDown(ble.dispose);
      await ble.start();
      final cloud = ZeehoCloudController(
        httpClient: MockClient((_) async => http.Response('{}', 500)),
      );
      addTearDown(cloud.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: AppSettingsPage(ble: ble, cloud: cloud),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      expect(find.text('MY-BMS-X · MY-CTRL-Y'), findsOneWidget);
      // No hard-coded candidate names anywhere on the hub.
      expect(find.textContaining('候选'), findsNothing);
      expect(find.textContaining('YY-AE4S'), findsNothing);
      expect(find.textContaining('LBMC-87078F'), findsNothing);

      await tester.tap(find.text('蓝牙设备'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      expect(find.text('MY-BMS-X'), findsOneWidget);
      expect(find.text('MY-CTRL-Y'), findsOneWidget);
      expect(find.text('彦阳 BMS · FFE0/FFE1/FFE2'), findsOneWidget);
      expect(find.text('凌博控制器 · FFF0/FFC0'), findsOneWidget);
      // The old hard-coded candidate strings must never come back.
      expect(find.textContaining('候选'), findsNothing);
      expect(find.textContaining('YY-AE4S'), findsNothing);
      expect(find.textContaining('LBMC-87078F'), findsNothing);
    },
  );
}
