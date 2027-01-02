import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/car/car_app.dart';
import 'package:evreadonly/diagnostics/test_log.dart';
import 'package:evreadonly/protocol/lingbo_protocol.dart';

import 'fake_car_ble.dart';

/// BLE stand-in with controllable recording demand, controller readings and
/// disconnect/connect calls, so the idle-stop wiring can be driven from a test.
class _IdleBle extends EvBleController {
  bool wanted = true;
  bool recording = true;
  LingboRealtimeReading? reading;
  int disconnectCalls = 0;
  int connectCalls = 0;

  @override
  bool get bmsWanted => wanted;

  @override
  bool get controllerWanted => false;

  @override
  bool get backgroundRecording => recording;

  @override
  LingboRealtimeReading? get controllerReading => reading;

  @override
  Future<void> start() async {}

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    wanted = false;
    reading = null;
    notifyListeners();
  }

  @override
  Future<void> connectSelected() async {
    connectCalls++;
    wanted = true;
    notifyListeners();
  }

  void pushReading(LingboRealtimeReading value) {
    reading = value;
    notifyListeners();
  }

  /// A BLE notification that does not carry a new controller frame.
  void ping() => notifyListeners();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await TestLog.instance.clear();
  });

  testWidgets('iOS stops background capture after five idle minutes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ble = _IdleBle()
      ..reading = sampleController(updatedAt: DateTime.now(), rpm: 0);
    await tester.pumpWidget(CarApp(ble: ble, isIOS: true));
    await tester.pumpAndSettle();
    expect(ble.disconnectCalls, 0);

    // Lock the screen / switch away. Recording is parked (RPM 0 throughout).
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.pump(const Duration(minutes: 4, seconds: 50));
    expect(ble.disconnectCalls, 0, reason: 'still inside the 5-minute window');

    // Regular BLE notifications carrying the same parked frame must not keep
    // pushing the idle window out.
    ble.ping();
    await tester.pump(const Duration(seconds: 9));
    expect(ble.disconnectCalls, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(ble.disconnectCalls, 1);
    expect(TestLog.instance.allText, contains('停车 5 分钟无运动，已自动停止'));
    expect(ble.wanted, isFalse);

    // Staying in the background after the stop: nothing restarts on its own.
    await tester.pump(const Duration(minutes: 15));
    expect(ble.connectCalls, 0);
    expect(ble.disconnectCalls, 1);

    // Back to the foreground: recording starts again (as decided: no IMU wake).
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(ble.connectCalls, 1);
    expect(TestLog.instance.allText, contains('App 回到前台，重新开始后台记录'));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets(
    'a moving controller frame restarts the idle window in the background',
    (tester) async {
      tester.view.physicalSize = const Size(393, 851);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final base = DateTime.now();
      final ble = _IdleBle()
        ..reading = sampleController(updatedAt: base, rpm: 0);
      await tester.pumpWidget(CarApp(ble: ble, isIOS: true));
      await tester.pumpAndSettle();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await tester.pump(const Duration(minutes: 4));
      expect(ble.disconnectCalls, 0);

      // The vehicle starts moving while the screen is locked: 354 RPM on a
      // 1402 mm wheel is ~30 km/h, well above the motion threshold.
      ble.pushReading(
        sampleController(
          updatedAt: base.add(const Duration(seconds: 1)),
          rpm: 354,
        ),
      );
      await tester.pump(const Duration(minutes: 4));
      expect(ble.disconnectCalls, 0, reason: 'motion restarted the 5 minutes');
      await tester.pump(const Duration(minutes: 1, seconds: 5));
      expect(ble.disconnectCalls, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(ble.connectCalls, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('iOS settings states idle stop and the Always requirement', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 851);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ble = _IdleBle();
    await tester.pumpWidget(CarApp(ble: ble, isIOS: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('后台记录（锁屏/切后台继续）'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('5 分钟无运动自动停'), findsOneWidget);
    expect(find.textContaining('系统蓝牙后台'), findsOneWidget);
    expect(find.textContaining('通知栏'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('GPS 辅助'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('始终允许'), findsOneWidget);
    expect(find.textContaining('不上传'), findsWidgets);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
