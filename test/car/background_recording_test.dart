import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/car/car_app.dart';
import 'package:evreadonly/diagnostics/test_log.dart';

/// Minimal BLE stand-in whose "wants a link" state can be toggled by the test.
class _ToggleBle extends EvBleController {
  bool wanted = false;
  bool recording = true;
  bool suspendedForIdle = false;

  @override
  bool get bmsWanted => wanted;

  @override
  bool get controllerWanted => false;

  @override
  bool get backgroundRecording => recording;

  @override
  Future<void> start() async {}

  void setWanted(bool value) {
    wanted = value;
    notifyListeners();
  }

  void setRecording(bool value) {
    recording = value;
    notifyListeners();
  }

  @override
  void suspendBackgroundRecordingForIdle() {
    suspendedForIdle = true;
    wanted = false;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('evreadonly/ride_keepalive');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('foreground service follows the link and the recording switch', (
    tester,
  ) async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'start') return true;
      if (call.method == 'isRunning') return true;
      return null;
    });

    final ble = _ToggleBle();
    await tester.pumpWidget(CarApp(ble: ble, autoFullscreenOnLandscape: false));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('start')));
    expect(TestLog.instance.allText, isNot(contains('后台记录服务')));

    // Connecting the vehicle asks for the foreground service.
    ble.setWanted(true);
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'start'), hasLength(1));
    expect(TestLog.instance.allText, contains('后台记录服务：已启动'));

    // No repeated start calls while the demand stays the same.
    ble.setWanted(true);
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'start'), hasLength(1));

    // Turning background recording off stops the service (foreground only).
    ble.setRecording(false);
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'stop'), hasLength(1));
    expect(TestLog.instance.allText, contains('后台记录服务：已停止'));

    // Turning it back on while a link is wanted starts it again; disconnecting
    // afterwards stops it.
    ble.setRecording(true);
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'start'), hasLength(2));
    ble.setWanted(false);
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'stop'), hasLength(2));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('a failed service start is logged once and retried on resume', (
    tester,
  ) async {
    var startResult = false;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'start') return startResult;
      if (call.method == 'isRunning') return false;
      return null;
    });

    final ble = _ToggleBle();
    await tester.pumpWidget(CarApp(ble: ble, autoFullscreenOnLandscape: false));
    await tester.pumpAndSettle();

    ble.setWanted(true);
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'start'), hasLength(1));
    expect(TestLog.instance.allText, contains('后台记录服务：启动失败'));

    // Another BLE notification with the same demand must not spam start calls
    // or failure logs.
    ble.setWanted(true);
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'start'), hasLength(1));

    // Android allows starting a foreground service again once we're resumed.
    startResult = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'start'), hasLength(2));
    expect(TestLog.instance.allText, contains('后台记录服务：已启动'));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'background recording auto-stops after five idle minutes and resumes later',
    (tester) async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'start') return true;
        if (call.method == 'isRunning') return true;
        return null;
      });
      var now = DateTime(2027, 1, 2, 17, 30);
      final ble = _ToggleBle();
      await tester.pumpWidget(
        CarApp(ble: ble, clock: () => now, autoFullscreenOnLandscape: false),
      );
      await tester.pumpAndSettle();

      ble.setWanted(true);
      await tester.pumpAndSettle();
      expect(calls.where((m) => m == 'start'), hasLength(1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      now = now.add(const Duration(minutes: 4, seconds: 55));
      await tester.pump(const Duration(seconds: 5));
      expect(ble.suspendedForIdle, isFalse);

      now = now.add(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 5));
      expect(ble.suspendedForIdle, isTrue);
      expect(TestLog.instance.allText, contains('后台记录自动停止：5 分钟无运动（回前台后继续）'));
      expect(calls.where((m) => m == 'stop'), hasLength(1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(TestLog.instance.allText, contains('后台记录自动停已解除（回前台继续）'));

      ble.setWanted(true);
      await tester.pumpAndSettle();
      expect(calls.where((m) => m == 'start'), hasLength(2));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
