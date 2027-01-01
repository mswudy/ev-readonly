import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/diagnostics/test_log.dart';
import 'package:evreadonly/ui/test_log_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await TestLog.instance.clear();
  });

  tearDown(() async {
    await TestLog.instance.clear();
  });

  test('records timestamped category lines and clears them', () async {
    final log = TestLog.instance;
    log.add('scan', '开始扫描附近蓝牙');
    log.add('controller', 'RPM=2500');
    expect(log.count, 2);
    expect(log.allText, contains('[scan] 开始扫描附近蓝牙'));
    expect(log.allText, contains('[controller] RPM=2500'));
    expect(
      RegExp(r'^\[\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3}\] \[scan\] ')
          .hasMatch(log.lines.first),
      isTrue,
    );
    await log.clear();
    expect(log.count, 0);
    expect(log.allText, isEmpty);
  });

  test('keeps only the most recent maxLines entries', () {
    final log = TestLog.instance;
    for (var i = 0; i < TestLog.maxLines + 25; i++) {
      log.add('bms', 'line $i');
    }
    expect(log.count, TestLog.maxLines);
    expect(log.lines.first, endsWith('[bms] line 25'));
    expect(log.lines.last, endsWith('[bms] line ${TestLog.maxLines + 24}'));
  });

  test(
    'without the native channel the diary stays in-memory and usable',
    () async {
      await TestLog.instance.ensureLoaded();
      expect(TestLog.instance.hasFile, isFalse);
      TestLog.instance.add('session', 'widget-test');
      expect(TestLog.instance.allText, contains('[session] widget-test'));
      await TestLog.instance.flushNow();
    },
  );

  testWidgets('test log page lists recorded lines at phone width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    TestLog.instance.add(
      'scan',
      '发现 未命名设备 | RSSI -47 dBm | 服务 FFF0 | ID尾 12345678',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        ),
        home: const TestLogPage(),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('测试记录'), findsOneWidget);
    expect(find.text('BLE 测试日记'), findsOneWidget);
    expect(find.textContaining('发现 未命名设备'), findsOneWidget);
    expect(find.textContaining('共 1 行'), findsOneWidget);
  });

  test('native app + Dart wiring for the diary and file sharing', () {
    final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(delegate, contains('"documentsPath"'));
    expect(delegate, contains('NSSearchPathForDirectoriesInDomains'));
    expect(delegate, contains('evreadonly/diagnostics'));
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<key>UIFileSharingEnabled</key>'));
    expect(plist, contains('<key>LSSupportsOpeningDocumentsInPlace</key>'));

    final controller = File('lib/ble/ev_ble_controller.dart')
        .readAsStringSync();
    expect(controller, contains('TestLog.instance.add'));
    for (final needle in <String>[
      '开始扫描附近蓝牙（15 秒',
      '扫描结束：共发现',
      '扫描结论：未发现名称含 LBMC',
      '蓝牙尚未就绪',
      '选择为彦阳 BMS',
      '选择为凌博控制器',
      '点击连接已选设备',
      '手动断开并清空读数',
      'App 进入后台/锁屏',
      'App 回到前台',
      '保留连接并重试一次',
      '已找到 FFF0(FFF1 通知/FFF2 写)',
      'AT+BOND 认证写入完成',
      '首帧原始字节',
      '首帧实时数据解析成功',
      'SOC=',
      '总压=',
      'RPM=',
      '母线=',
    ]) {
      expect(controller, contains(needle), reason: needle);
    }
    final settings = File('lib/ui/device_settings_page.dart')
        .readAsStringSync();
    expect(settings, contains('测试记录（诊断）'));
    expect(settings, contains('TestLogPage'));
    final home = File('lib/ui/home_page.dart').readAsStringSync();
    expect(home, contains('TestLog.instance'));
    expect(home, contains('log.ensureLoaded()'));
  });
}
