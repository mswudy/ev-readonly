import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/car/car_app.dart';
import 'package:evreadonly/car/ios_update_checker.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

import 'fake_car_ble.dart';

const MethodChannel _urlLauncher = MethodChannel(
  'plugins.flutter.io/url_launcher',
);
const String _downloadUrl =
    'https://pc.tajiaozaizai.top/evlogs/app/ios/b/ios-test-key';

Map<String, Object> _metadata({int versionCode = 37}) => <String, Object>{
  'ok': true,
  'versionCode': versionCode,
  'versionName': '0.9.2',
  'notes': '新增 iOS 应用内检查更新与下载链接',
  'fileName': 'ev-readonly-ios-$versionCode.ipa',
  'sha256': 'b' * 64,
  'size': 7340032,
  'publishedAt': '2027-01-02T16:00:00+08:00',
  'downloadUrl': _downloadUrl,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_urlLauncher, null);
  });

  testWidgets('iOS settings checks the N1 and offers a download link', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final launched = <Map<String, Object?>>[];
    messenger.setMockMethodCallHandler(_urlLauncher, (call) async {
      if (call.method == 'launch') {
        launched.add(Map<String, Object?>.from(call.arguments as Map));
        return true;
      }
      if (call.method == 'canLaunch') return true;
      return null;
    });
    final copied = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final captured = <http.Request>[];
    final checker = IosUpdateChecker(
      endpoint: 'https://pc.tajiaozaizai.top/evlogs',
      token: 'test-secret-token',
      versionCodeOverride: 36,
      versionLabelOverride: '0.9.1+36',
      client: MockClient((request) async {
        captured.add(request);
        return http.Response(
          jsonEncode(_metadata()),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(checker.dispose);

    await tester.pumpWidget(
      CarApp(ble: FakeCarBle(), isIOS: true, iosUpdateChecker: checker),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    // The update section is visible again on iOS (no longer hidden like M0).
    await tester.scrollUntilVisible(
      find.text('检查更新'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('应用更新'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.textContaining('当前 0.9.1+36'), findsOneWidget);
    expect(find.textContaining('发现新版本'), findsNothing);
    expect(captured, isEmpty, reason: 'no network before the user checks');

    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(captured, hasLength(1));
    expect(find.text('发现新版本 0.9.2+37'), findsOneWidget);
    expect(find.text('新增 iOS 应用内检查更新与下载链接'), findsOneWidget);
    expect(TestLog.instance.allText, contains('检查更新：发现新版本 0.9.2+37'));

    await tester.scrollUntilVisible(
      find.text('打开下载链接'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('打开下载链接'));
    await tester.pumpAndSettle();
    expect(launched, hasLength(1));
    expect(launched.single['url'], _downloadUrl);
    expect(launched.single['useSafariVC'], isFalse);
    expect(captured, hasLength(1), reason: 'the app only opens the link');

    await tester.scrollUntilVisible(
      find.text('复制下载链接'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('复制下载链接'));
    await tester.pumpAndSettle();
    expect(copied, <String>[_downloadUrl]);
    expect(find.text('下载链接已复制'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('an up-to-date iOS build shows no download buttons', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final checker = IosUpdateChecker(
      endpoint: 'https://pc.tajiaozaizai.top/evlogs',
      token: 'test-secret-token',
      versionCodeOverride: 36,
      versionLabelOverride: '0.9.1+36',
      client: MockClient(
        (request) async => http.Response(
          jsonEncode(_metadata(versionCode: 36)),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        ),
      ),
    );
    addTearDown(checker.dispose);

    await tester.pumpWidget(
      CarApp(ble: FakeCarBle(), isIOS: true, iosUpdateChecker: checker),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('检查更新'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();

    expect(find.textContaining('已是最新版本（0.9.1+36）'), findsOneWidget);
    expect(find.text('打开下载链接'), findsNothing);
    expect(find.text('复制下载链接'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
