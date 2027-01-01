import 'dart:ui' show SemanticsAction;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/cloud/zeeho_cloud_controller.dart';
import 'package:evreadonly/diagnostics/test_log.dart';
import 'package:evreadonly/ui/about_page.dart';
import 'package:evreadonly/ui/app_settings_page.dart';
import 'package:evreadonly/ui/app_theme.dart';
import 'package:evreadonly/ui/bluetooth_settings_page.dart';

import '../cloud/cloud_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'hub summarises saved devices, cloud state, refresh interval and log count',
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
      final log = TestLog.instance;
      log.add('test', 'hub summary');
      final logCount = log.count;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: AppSettingsPage(ble: ble, cloud: cloud),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      expect(find.text('MY-BMS-X · MY-CTRL-Y'), findsOneWidget);
      expect(find.text('未配置 · 点击登录'), findsOneWidget);
      expect(find.text('每 5 分钟'), findsOneWidget);
      expect(find.textContaining('共 $logCount 行'), findsOneWidget);

      await cloud.setAutoRefreshMinutes(15);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('每 15 分钟'), findsOneWidget);
    },
  );

  testWidgets('about page keeps the read-only statement', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ble_auto_connect': false,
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
    await tester.tap(find.text('关于与只读声明'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(find.widgetWithText(AppBar, '关于与只读声明'), findsOneWidget);
    expect(find.textContaining('只读采集：仅发送白名单读查询'), findsOneWidget);
    expect(find.textContaining('登录凭据与密码只保存在本机钥匙串'), findsOneWidget);
  });

  testWidgets('hub shows the logged-in cloud account nickname', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues(<String, String>{
      'zeeho_app_id': testAppId,
      'zeeho_app_secret': testAppSecret,
      'zeeho_basic': testBasic,
      'zeeho_token': accessToken,
      'zeeho_user_id': 'U42',
    });
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ble_auto_connect': false,
      'zeeho_auto_refresh_minutes': 0,
    });
    final ble = EvBleController();
    addTearDown(ble.dispose);
    await ble.start();
    final cloud = ZeehoCloudController(
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/vehicle/list')) {
          return okResponse(<Object?>[]);
        }
        if (path.endsWith('/signin/count')) {
          return okResponse(<String, Object?>{'count': 5, 'signStatus': 1});
        }
        if (path.endsWith('/setting/other/U42')) {
          return okResponse(<String, Object?>{
            'uid': 'U42',
            'nickname': 'Tester',
          });
        }
        return http.Response(
          '{"code":"500","message":"x"}',
          500,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
    addTearDown(cloud.dispose);

    await cloud.start();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (cloud.profile?.nickname != null) break;
    }
    expect(cloud.isLoggedIn, isTrue);
    expect(cloud.profile?.nickname, 'Tester');

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: AppSettingsPage(ble: ble, cloud: cloud),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('已登录 · Tester'), findsOneWidget);
  });

  testWidgets('hub navigation rows expose a tap action to screen readers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ble_auto_connect': false,
    });
    final ble = EvBleController();
    addTearDown(ble.dispose);
    await ble.start();
    final cloud = ZeehoCloudController(
      httpClient: MockClient((_) async => http.Response('{}', 500)),
    );
    addTearDown(cloud.dispose);
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: AppSettingsPage(ble: ble, cloud: cloud),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Activation goes through the semantics action only (what VoiceOver's
    // double-tap does): a physical tap would not prove the node is usable.
    Future<void> activateBySemantics(String label, Type pageType) async {
      final node = tester.getSemantics(find.bySemanticsLabel(label));
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
        reason: '$label must expose a tap action',
      );
      // The test harness exposes the semantics tree through this owner;
      // Flutter's own semantics tests perform actions the same way.
      // ignore: deprecated_member_use
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      expect(find.byType(pageType), findsOneWidget, reason: label);
    }

    await activateBySemantics('蓝牙设备，未选择设备', BluetoothSettingsPage);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await activateBySemantics('关于与只读声明，只读范围、隐私与本机存储', AboutPage);
    // SemanticsHandles must be disposed before the test body ends.
    semantics.dispose();
  });
}
