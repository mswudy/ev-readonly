import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';
import 'package:evreadonly/car/car_metrics.dart';
import 'package:evreadonly/car/fullscreen_dashboard.dart';
import 'package:evreadonly/car/gps_service.dart';
import 'package:evreadonly/car/high_contrast.dart';
import 'package:evreadonly/car/trip_computer.dart';
import 'package:evreadonly/protocol/lingbo_protocol.dart';
import 'package:evreadonly/protocol/yanyang_protocol.dart';

import 'fake_car_ble.dart';

/// Fake BLE with a way to push a new reading and notify listeners, so the
/// test can prove the page rebuilds from `AnimatedBuilder`.
class _TestBle extends FakeCarBle {
  _TestBle({
    super.bms,
    super.controller,
    super.bmsPhase = LinkPhase.active,
    super.controllerPhase = LinkPhase.active,
  });

  void push({YanyangBReading? bms, LingboRealtimeReading? controller}) {
    bmsValue = bms ?? bmsValue;
    controllerValue = controller ?? controllerValue;
    notifyListeners();
  }
}

class _Harness {
  _Harness({
    YanyangBReading? bms,
    LingboRealtimeReading? controller,
    LinkPhase bmsPhase = LinkPhase.active,
    LinkPhase controllerPhase = LinkPhase.active,
  }) : ble = _TestBle(
         bms: bms,
         controller: controller,
         bmsPhase: bmsPhase,
         controllerPhase: controllerPhase,
       ),
       wheel = ValueNotifier<int>(kCarDefaultWheelCircumferenceMm),
       now = ValueNotifier<DateTime>(DateTime.now()),
       gps = GpsService(initiallyEnabled: false) {
    // No periodic timer: tests drive `tick()` with a controlled clock so no
    // pending timers are left behind.
    trip = TripComputer(
      ble: ble,
      wheelCircumferenceMm: wheel,
      autoTick: false,
      clock: () => now.value,
    );
  }

  final _TestBle ble;
  final ValueNotifier<int> wheel;
  final ValueNotifier<DateTime> now;
  final GpsService gps;
  late final TripComputer trip;

  FullscreenDashboardPage page({
    VoidCallback? onClose,
    bool lockSystemUi = false,
    bool lockOrientation = true,
    bool autoExitOnPortrait = false,
  }) {
    return FullscreenDashboardPage(
      ble: ble,
      gps: gps,
      trip: trip,
      wheelCircumferenceMm: wheel,
      onClose: onClose,
      lockSystemUi: lockSystemUi,
      lockOrientation: lockOrientation,
      autoExitOnPortrait: autoExitOnPortrait,
    );
  }

  void dispose() {
    trip.dispose();
    gps.dispose();
    ble.dispose();
    now.dispose();
    wheel.dispose();
  }
}

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpPage(
  WidgetTester tester,
  _Harness harness, {
  Size size = const Size(851, 393),
  VoidCallback? onClose,
  bool lockSystemUi = false,
  bool lockOrientation = true,
  bool autoExitOnPortrait = false,
}) async {
  _setSize(tester, size);
  await tester.pumpWidget(
    MaterialApp(
      home: harness.page(
        onClose: onClose,
        lockSystemUi: lockSystemUi,
        lockOrientation: lockOrientation,
        autoExitOnPortrait: autoExitOnPortrait,
      ),
    ),
  );
  await tester.pump();
}

/// Unmounts the page (cancelling its listeners) and disposes the fakes so no
/// timer or notifier outlives the test.
Future<void> _teardown(WidgetTester tester, _Harness harness) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  harness.dispose();
  await tester.pump();
}

/// Records and swallows every call on the system platform channel, including
/// the title updates MaterialApp itself sends.
List<MethodCall> _recordSystemCalls() {
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (
    MethodCall call,
  ) async {
    calls.add(call);
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return calls;
}

List<Object?> _argumentsOf(List<MethodCall> calls, String method) {
  return calls
      .where((call) => call.method == method)
      .map((call) => call.arguments)
      .toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('landscape cockpit', () {
    testWidgets(
      'shows big speed, gear, SOC, power, range, altitude/GPS and BMS/controller state',
      (tester) async {
        final harness = _Harness(
          bms: sampleBms(
            updatedAt: DateTime.now(),
            soc: 63,
            voltage: 78.5,
            current: 10,
          ),
          controller: sampleController(
            updatedAt: DateTime.now(),
            rpm: 1000,
            gear: 2,
          ),
        );
        await _pumpPage(tester, harness, size: const Size(851, 393));

        expect(tester.takeException(), isNull);
        expect(find.text('全屏仪表'), findsOneWidget);
        expect(find.text('车速'), findsOneWidget);
        expect(find.text('84'), findsOneWidget);
        expect(find.text('km/h'), findsOneWidget);
        expect(find.text('挡位 2 挡'), findsOneWidget);
        expect(find.text('保护板 实时'), findsOneWidget);
        expect(find.text('控制器 实时'), findsOneWidget);

        expect(find.text('电量'), findsOneWidget);
        expect(find.text('63%'), findsOneWidget);
        expect(find.text('预计续航'), findsOneWidget);
        expect(find.text('77 km'), findsOneWidget);
        expect(find.text('实时功率'), findsOneWidget);
        expect(find.text('785 W'), findsOneWidget);
        expect(find.text('今日里程'), findsOneWidget);
        expect(find.text('0.00 km'), findsOneWidget);
        expect(find.text('0 分'), findsOneWidget);

        expect(find.text('海拔'), findsOneWidget);
        expect(find.text('GPS 方向'), findsOneWidget);
        expect(
          find.text('--'),
          findsNWidgets(2),
        ); // GPS off: altitude + heading
        expect(find.text('保护板'), findsOneWidget);
        expect(find.text('控制器'), findsOneWidget);
        expect(find.text('放电'), findsOneWidget);
        expect(find.text('无故障'), findsOneWidget);

        // The big speed readout is truly the hero, not a small caption.
        final speed = tester.widget<Text>(find.text('84'));
        expect(speed.style?.fontSize, greaterThanOrEqualTo(120));
        expect(speed.style?.fontWeight, FontWeight.w900);
        expect(speed.style?.color, const Color(0xFFFFFFFF));

        // The page force-applies the dark high-contrast theme regardless of
        // the host theme.
        final context = tester.element(find.text('全屏仪表'));
        final theme = Theme.of(context);
        expect(theme.brightness, Brightness.dark);
        expect(theme.colorScheme.primary, kHighContrastDarkPrimary);
        expect(theme.scaffoldBackgroundColor, kHighContrastDarkBackground);
        expect(
          Theme.of(tester.element(find.byType(Scaffold))).brightness,
          Brightness.dark,
        );

        await _teardown(tester, harness);
      },
    );

    testWidgets('stale readings are shown as stale, never as live values', (
      tester,
    ) async {
      final harness = _Harness(
        bms: sampleBms(
          updatedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
        controller: sampleController(
          updatedAt: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
      );
      await _pumpPage(tester, harness, size: const Size(851, 393));

      expect(tester.takeException(), isNull);
      expect(find.text('保护板 陈旧'), findsOneWidget);
      expect(find.text('控制器 陈旧'), findsOneWidget);
      expect(find.text('63%'), findsNothing);
      expect(find.text('84'), findsNothing);
      expect(find.text('785 W'), findsNothing);
      expect(find.text('77 km'), findsNothing);
      expect(find.text('挡位 --'), findsOneWidget);
      expect(find.text('--'), findsWidgets);

      await _teardown(tester, harness);
    });

    testWidgets('offline links render placeholders instead of stale values', (
      tester,
    ) async {
      final harness = _Harness(
        bmsPhase: LinkPhase.idle,
        controllerPhase: LinkPhase.idle,
      );
      await _pumpPage(tester, harness, size: const Size(851, 393));

      expect(tester.takeException(), isNull);
      expect(find.text('保护板 离线'), findsOneWidget);
      expect(find.text('控制器 离线'), findsOneWidget);
      expect(find.text('挡位 --'), findsOneWidget);
      expect(find.text('63%'), findsNothing);
      expect(find.text('785 W'), findsNothing);
      expect(find.text('77 km'), findsNothing);
      expect(find.text('0.00 km'), findsOneWidget);
      expect(find.text('--'), findsWidgets);

      await _teardown(tester, harness);
    });
  });

  group('live updates', () {
    testWidgets('rebuilds from BLE notifications and wheel changes', (
      tester,
    ) async {
      final harness = _Harness(
        bms: sampleBms(
          updatedAt: DateTime.now(),
          soc: 63,
          voltage: 78.5,
          current: 10,
        ),
        controller: sampleController(
          updatedAt: DateTime.now(),
          rpm: 1000,
          gear: 2,
        ),
      );
      await _pumpPage(tester, harness, size: const Size(851, 393));
      expect(find.text('84'), findsOneWidget);
      expect(find.text('63%'), findsOneWidget);

      // 500 rpm → 42.06 km/h; 78.5 V × 20 A = 1570 W.
      harness.ble.push(
        bms: sampleBms(
          updatedAt: DateTime.now(),
          soc: 15,
          voltage: 78.5,
          current: 20,
        ),
        controller: sampleController(
          updatedAt: DateTime.now(),
          rpm: 500,
          gear: 1,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('挡位 1 挡'), findsOneWidget);
      expect(find.text('15%'), findsOneWidget);
      expect(find.text('1.57 kW'), findsOneWidget);
      expect(find.text('84'), findsNothing);

      // The wheel notifier is part of the same AnimatedBuilder: 500 rpm with
      // a 1426 mm circumference → 42.78 km/h → '43'.
      harness.wheel.value = 1426;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('43'), findsOneWidget);
      expect(find.text('42'), findsNothing);

      await _teardown(tester, harness);
    });

    testWidgets('trip computer updates flow into 今日里程 and 今日 duration', (
      tester,
    ) async {
      final harness = _Harness(
        bms: sampleBms(
          updatedAt: DateTime.now(),
          soc: 63,
          voltage: 78.5,
          current: 10,
        ),
        controller: sampleController(
          updatedAt: DateTime.now(),
          rpm: 1000,
          gear: 2,
        ),
      );
      harness.now.value = DateTime.now();
      await harness.trip.start();

      await _pumpPage(tester, harness, size: const Size(851, 393));
      expect(find.text('0.00 km'), findsOneWidget);
      expect(find.text('0 分'), findsOneWidget);

      // 60 one-second ticks at 84.12 km/h → ~1.40 km and 1 minute of moving
      // time. Refresh the readings' timestamps so both links stay fresh.
      for (var i = 0; i < 60; i++) {
        harness.ble.bmsValue = sampleBms(
          updatedAt: harness.now.value,
          soc: 63,
          voltage: 78.5,
          current: 10,
        );
        harness.ble.controllerValue = sampleController(
          updatedAt: harness.now.value,
          rpm: 1000,
          gear: 2,
        );
        harness.now.value = harness.now.value.add(const Duration(seconds: 1));
        harness.trip.tick();
      }
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('1.40 km'), findsOneWidget);
      expect(find.text('1 分'), findsOneWidget);
      expect(find.text('0.00 km'), findsNothing);

      await _teardown(tester, harness);
    });
  });

  group('responsive layout', () {
    testWidgets(
      'portrait and every tested screen size render without overflow',
      (tester) async {
        final harness = _Harness(
          bms: sampleBms(
            updatedAt: DateTime.now(),
            soc: 63,
            voltage: 78.5,
            current: 10,
          ),
          controller: sampleController(
            updatedAt: DateTime.now(),
            rpm: 1000,
            gear: 2,
          ),
        );
        _setSize(tester, const Size(851, 393));

        const sizes = <Size>[
          Size(393, 851), // phone portrait
          Size(320, 568), // narrow phone portrait
          Size(851, 393), // car landscape
          Size(640, 360), // small car landscape
          Size(800, 600), // default test surface
          Size(1024, 600), // wide landscape
          Size(2360, 1080), // large head-unit landscape
          Size(480, 320), // short landscape
          Size(320, 240), // tiny window: stacked fallback
        ];
        for (final size in sizes) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          await tester.pumpWidget(
            MaterialApp(home: harness.page(lockSystemUi: false)),
          );
          await tester.pump();
          final reason = 'size=$size';
          expect(tester.takeException(), isNull, reason: reason);
          expect(find.text('全屏仪表'), findsOneWidget, reason: reason);
          expect(find.text('84'), findsOneWidget, reason: reason);
          expect(find.text('63%'), findsOneWidget, reason: reason);
          expect(find.text('77 km'), findsOneWidget, reason: reason);
          expect(find.text('785 W'), findsOneWidget, reason: reason);
          expect(find.text('挡位 2 挡'), findsOneWidget, reason: reason);
          expect(find.text('海拔'), findsOneWidget, reason: reason);
          expect(find.text('GPS 方向'), findsOneWidget, reason: reason);
          expect(find.text('无故障'), findsOneWidget, reason: reason);
          expect(
            find.byKey(const ValueKey<String>('fullscreen-close')),
            findsOneWidget,
            reason: reason,
          );
        }

        await _teardown(tester, harness);
      },
    );

    testWidgets(
      'portrait keeps the full dashboard reachable in a scroll view',
      (tester) async {
        final harness = _Harness(
          bms: sampleBms(
            updatedAt: DateTime.now(),
            soc: 63,
            voltage: 78.5,
            current: 10,
          ),
          controller: sampleController(
            updatedAt: DateTime.now(),
            rpm: 1000,
            gear: 2,
          ),
        );
        await _pumpPage(tester, harness, size: const Size(393, 851));
        expect(tester.takeException(), isNull);
        expect(find.byType(SingleChildScrollView), findsOneWidget);

        // The status card sits below the fold on a phone portrait; scrolling
        // must reveal it without overflow.
        await tester.scrollUntilVisible(
          find.text('无故障'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('无故障'), findsOneWidget);
        expect(find.text('放电'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _teardown(tester, harness);
      },
    );
  });

  group('exit', () {
    testWidgets('close button calls onClose and exposes a tooltip', (
      tester,
    ) async {
      final harness = _Harness(
        bms: sampleBms(updatedAt: DateTime.now()),
        controller: sampleController(updatedAt: DateTime.now()),
      );
      var closed = 0;
      await _pumpPage(
        tester,
        harness,
        size: const Size(851, 393),
        onClose: () => closed++,
      );

      expect(find.byTooltip('退出全屏'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('fullscreen-close')));
      await tester.pump();
      expect(closed, 1);
      expect(tester.takeException(), isNull);

      await _teardown(tester, harness);
    });

    testWidgets('without onClose the close button pops the route', (
      tester,
    ) async {
      final harness = _Harness(
        bms: sampleBms(updatedAt: DateTime.now()),
        controller: sampleController(updatedAt: DateTime.now()),
      );
      _setSize(tester, const Size(851, 393));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => harness.page(lockSystemUi: false),
                      ),
                    );
                  },
                  child: const Text('打开全屏'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开全屏'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('全屏仪表'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('fullscreen-close')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('全屏仪表'), findsNothing);
      expect(find.text('打开全屏'), findsOneWidget);

      await _teardown(tester, harness);
    });
  });

  group('SystemChrome integration', () {
    testWidgets(
      'locks landscape + immersiveSticky on enter and restores all orientations + edgeToEdge on dispose',
      (tester) async {
        final calls = _recordSystemCalls();
        final harness = _Harness(
          bms: sampleBms(updatedAt: DateTime.now(), soc: 63),
          controller: sampleController(updatedAt: DateTime.now()),
        );
        _setSize(tester, const Size(393, 851));
        await tester.pumpWidget(
          MaterialApp(home: harness.page(lockSystemUi: true)),
        );
        await tester.pump();
        await tester.pump();

        // Platform calls flow through the mocked channel without throwing,
        // even in the default `lockSystemUi: true` mode.
        expect(tester.takeException(), isNull);

        final enterOrientations = _argumentsOf(
          calls,
          'SystemChrome.setPreferredOrientations',
        );
        expect(enterOrientations, isNotEmpty);
        expect(enterOrientations.first, <String>[
          'DeviceOrientation.landscapeLeft',
          'DeviceOrientation.landscapeRight',
        ]);
        final enterModes = _argumentsOf(
          calls,
          'SystemChrome.setEnabledSystemUIMode',
        );
        expect(enterModes, contains('SystemUiMode.immersiveSticky'));
        // Enter attempts orientation first, then immersive mode.
        final immutable = List<MethodCall>.of(calls)
            .map((call) => call.method)
            .where(
              (method) =>
                  method == 'SystemChrome.setPreferredOrientations' ||
                  method == 'SystemChrome.setEnabledSystemUIMode',
            )
            .toList();
        expect(immutable.take(2).toList(), <String>[
          'SystemChrome.setPreferredOrientations',
          'SystemChrome.setEnabledSystemUIMode',
        ]);

        // Dispose restores every orientation and edge-to-edge.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pump();
        final restoredOrientations = _argumentsOf(
          calls,
          'SystemChrome.setPreferredOrientations',
        );
        expect(restoredOrientations.length, greaterThanOrEqualTo(2));
        expect(
          restoredOrientations.last,
          unorderedEquals(<String>[
            'DeviceOrientation.portraitUp',
            'DeviceOrientation.portraitDown',
            'DeviceOrientation.landscapeLeft',
            'DeviceOrientation.landscapeRight',
          ]),
        );
        final restoredModes = _argumentsOf(
          calls,
          'SystemChrome.setEnabledSystemUIMode',
        );
        expect(restoredModes.last, 'SystemUiMode.edgeToEdge');
        expect(tester.takeException(), isNull);

        harness.dispose();
        await tester.pump();
      },
    );

    testWidgets('lockSystemUi: false skips SystemChrome calls entirely', (
      tester,
    ) async {
      final calls = _recordSystemCalls();
      final harness = _Harness(
        bms: sampleBms(updatedAt: DateTime.now()),
        controller: sampleController(updatedAt: DateTime.now()),
      );
      await _pumpPage(
        tester,
        harness,
        size: const Size(851, 393),
        lockSystemUi: false,
      );
      expect(tester.takeException(), isNull);
      expect(
        _argumentsOf(calls, 'SystemChrome.setPreferredOrientations'),
        isEmpty,
      );
      expect(
        _argumentsOf(calls, 'SystemChrome.setEnabledSystemUIMode'),
        isEmpty,
      );

      await _teardown(tester, harness);
      expect(
        _argumentsOf(calls, 'SystemChrome.setPreferredOrientations'),
        isEmpty,
      );
      expect(
        _argumentsOf(calls, 'SystemChrome.setEnabledSystemUIMode'),
        isEmpty,
      );
    });

    testWidgets(
      'auto mode skips the orientation lock but still goes immersive and '
      'restores on dispose',
      (tester) async {
        final calls = _recordSystemCalls();
        final harness = _Harness(
          bms: sampleBms(updatedAt: DateTime.now()),
          controller: sampleController(updatedAt: DateTime.now()),
        );
        await _pumpPage(
          tester,
          harness,
          size: const Size(851, 393),
          lockSystemUi: true,
          lockOrientation: false,
          autoExitOnPortrait: true,
        );
        await tester.pump();
        await tester.pump();

        expect(tester.takeException(), isNull);
        // The device keeps its own orientation so it can rotate back.
        expect(
          _argumentsOf(calls, 'SystemChrome.setPreferredOrientations'),
          isEmpty,
        );
        expect(
          _argumentsOf(calls, 'SystemChrome.setEnabledSystemUIMode'),
          contains('SystemUiMode.immersiveSticky'),
        );

        await _teardown(tester, harness);
        final restoredModes = _argumentsOf(
          calls,
          'SystemChrome.setEnabledSystemUIMode',
        );
        expect(restoredModes.last, 'SystemUiMode.edgeToEdge');
      },
    );

    testWidgets(
      'autoExitOnPortrait pops itself when the device rotates to portrait',
      (tester) async {
        _setSize(tester, const Size(851, 393));
        final harness = _Harness(
          bms: sampleBms(updatedAt: DateTime.now()),
          controller: sampleController(updatedAt: DateTime.now()),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => harness.page(
                          lockSystemUi: false,
                          lockOrientation: false,
                          autoExitOnPortrait: true,
                        ),
                      ),
                    ),
                    child: const Text('打开全屏'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开全屏'));
        await tester.pumpAndSettle();
        expect(find.text('全屏仪表'), findsOneWidget);

        // Rotate back to portrait: the page pops itself.
        tester.view.physicalSize = const Size(393, 851);
        await tester.pumpAndSettle();
        expect(find.text('全屏仪表'), findsNothing);
        expect(find.text('打开全屏'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _teardown(tester, harness);
      },
    );
  });
}
