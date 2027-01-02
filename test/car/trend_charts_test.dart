import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/car/telemetry_history.dart';
import 'package:evreadonly/car/trend_charts.dart';

TelemetrySample sample(
  int second, {
  double? power,
  double? current,
  double? altitude,
}) => TelemetrySample(
  time: DateTime(2027, 1, 2, 10, 0, second),
  powerW: power,
  busCurrentA: current,
  altitudeM: altitude,
);

Future<void> pumpCharts(
  WidgetTester tester,
  Widget child, {
  ThemeData? theme,
  Size size = const Size(360, 720),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? ThemeData.light(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  // MaterialApp animates theme changes; settle so the new brightness applies.
  await tester.pumpAndSettle();
}

Finder findTrendPaints() => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is TrendLinePainter,
);

List<TrendLinePainter> trendPainters(WidgetTester tester) => tester
    .widgetList<CustomPaint>(findTrendPaints())
    .map((paint) => paint.painter! as TrendLinePainter)
    .toList();

void main() {
  testWidgets('empty samples show the empty state and no chart', (tester) async {
    await pumpCharts(tester, const RideTrendCharts(samples: <TelemetrySample>[]));

    expect(find.text('暂无趋势数据'), findsOneWidget);
    expect(find.text('骑行趋势'), findsOneWidget);
    expect(findTrendPaints(), findsNothing);
    expect(find.text('功率'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('samples without any chartable value show the empty state', (
    tester,
  ) async {
    final samples = <TelemetrySample>[
      TelemetrySample(
        time: DateTime(2027, 1, 2, 10, 0, 0),
        speedKmh: 20,
        socPercent: 60,
      ),
      TelemetrySample(time: DateTime(2027, 1, 2, 10, 0, 1), speedKmh: 25),
    ];
    await pumpCharts(tester, RideTrendCharts(samples: samples));

    expect(find.text('暂无趋势数据'), findsOneWidget);
    expect(findTrendPaints(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom title, empty text and range label are honoured', (
    tester,
  ) async {
    await pumpCharts(
      tester,
      const RideTrendCharts(
        samples: <TelemetrySample>[],
        title: '今日骑行趋势',
        emptyText: '该时段暂无趋势数据',
      ),
    );
    expect(find.text('今日骑行趋势'), findsOneWidget);
    expect(find.text('该时段暂无趋势数据'), findsOneWidget);
    expect(find.text('暂无趋势数据'), findsNothing);
  });

  testWidgets('shows the three series with units and min/max labels', (
    tester,
  ) async {
    final samples = <TelemetrySample>[
      sample(0, power: 100, current: 2, altitude: 10),
      sample(1, power: 900, current: 8.5, altitude: 12.5),
      sample(2, power: 400, current: 5, altitude: 11),
    ];
    await pumpCharts(tester, RideTrendCharts(samples: samples));

    expect(find.text('功率'), findsOneWidget);
    expect(find.text('母线电流'), findsOneWidget);
    expect(find.text('海拔'), findsOneWidget);
    expect(find.text('W'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('m'), findsOneWidget);
    expect(find.text('最小 100 W · 最大 900 W'), findsOneWidget);
    expect(find.text('最小 2.0 A · 最大 8.5 A'), findsOneWidget);
    expect(find.text('最小 10.0 m · 最大 12.5 m'), findsOneWidget);
    expect(find.text('10:00:00 – 10:00:02 · 3 点'), findsOneWidget);
    expect(find.text('暂无趋势数据'), findsNothing);

    expect(trendPainters(tester), hasLength(3));
    final power = trendPainters(tester).first;
    expect(power.values, <double?>[100, 900, 400]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('draws from the supplied samples, not hard-coded data', (
    tester,
  ) async {
    final first = <TelemetrySample>[
      sample(0, power: 10, current: 1, altitude: 5),
    ];
    await pumpCharts(tester, RideTrendCharts(samples: first));
    expect(find.text('最小 10 W · 最大 10 W'), findsOneWidget);
    expect(find.text('最小 1.0 A · 最大 1.0 A'), findsOneWidget);
    expect(find.text('最小 5.0 m · 最大 5.0 m'), findsOneWidget);
    expect(trendPainters(tester).first.values, <double?>[10]);

    final second = <TelemetrySample>[
      sample(0, power: -250, current: -3, altitude: 100),
      sample(1, power: 750, current: 12.5, altitude: 200),
    ];
    await pumpCharts(tester, RideTrendCharts(samples: second));
    expect(find.text('最小 -250 W · 最大 750 W'), findsOneWidget);
    expect(find.text('最小 -3.0 A · 最大 12.5 A'), findsOneWidget);
    expect(find.text('最小 100.0 m · 最大 200.0 m'), findsOneWidget);
    expect(trendPainters(tester).first.values, <double?>[-250, 750]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('timeRange filters the samples and the displayed range', (
    tester,
  ) async {
    final samples = List<TelemetrySample>.generate(
      11,
      (i) => sample(
        i,
        power: 100.0 * i,
        current: i.toDouble(),
        altitude: 10.0 + i,
      ),
    );
    await pumpCharts(
      tester,
      RideTrendCharts(
        samples: samples,
        timeRange: DateTimeRange<DateTime>(
          start: DateTime(2027, 1, 2, 10, 0, 3),
          end: DateTime(2027, 1, 2, 10, 0, 7),
        ),
      ),
    );

    expect(find.text('10:00:03 – 10:00:07 · 5 点'), findsOneWidget);
    expect(find.text('最小 300 W · 最大 700 W'), findsOneWidget);
    expect(find.text('最小 3.0 A · 最大 7.0 A'), findsOneWidget);
    expect(find.text('最小 13.0 m · 最大 17.0 m'), findsOneWidget);
    final painters = trendPainters(tester);
    expect(painters, hasLength(3));
    expect(painters.first.values, hasLength(5));
    expect(painters.first.values.first, 300);
    expect(painters.first.values.last, 700);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a timeRange without samples falls back to the empty state', (
    tester,
  ) async {
    final samples = List<TelemetrySample>.generate(
      5,
      (i) => sample(i, power: 100.0 * i, current: 1, altitude: 10),
    );
    await pumpCharts(
      tester,
      RideTrendCharts(
        samples: samples,
        timeRange: DateTimeRange<DateTime>(
          start: DateTime(2027, 1, 2, 11, 0, 0),
          end: DateTime(2027, 1, 2, 11, 5, 0),
        ),
      ),
    );

    expect(find.text('暂无趋势数据'), findsOneWidget);
    expect(findTrendPaints(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('maxPoints bounds the plotted points but keeps true min/max', (
    tester,
  ) async {
    final samples = List<TelemetrySample>.generate(
      100,
      (i) => sample(i, power: 100.0 + i, current: 1, altitude: 10),
    );
    await pumpCharts(
      tester,
      RideTrendCharts(samples: samples, maxPoints: 10),
    );

    expect(find.text('10:00:00 – 10:01:39 · 10 点'), findsOneWidget);
    // Min/max describe the whole selected range, not just the 10 plotted rows.
    expect(find.text('最小 100 W · 最大 199 W'), findsOneWidget);
    final painters = trendPainters(tester);
    expect(painters, hasLength(3));
    for (final painter in painters) {
      expect(painter.values, hasLength(10));
    }
    expect(painters.first.values.first, 100);
    expect(painters.first.values.last, 199);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a series without values shows its own placeholder', (
    tester,
  ) async {
    final samples = <TelemetrySample>[
      sample(0, power: 100, altitude: 10),
      sample(1, power: 200),
      sample(2, power: 150, altitude: 12),
    ];
    await pumpCharts(tester, RideTrendCharts(samples: samples));

    expect(find.text('功率'), findsOneWidget);
    expect(find.text('母线电流'), findsOneWidget);
    expect(find.text('海拔'), findsOneWidget);
    expect(find.text('暂无数据'), findsOneWidget);
    expect(find.text('暂无趋势数据'), findsNothing);
    // Only power and altitude have a drawable series.
    final painters = trendPainters(tester);
    expect(painters, hasLength(2));
    expect(painters[0].values, <double?>[100, 200, 150]);
    expect(painters[1].values, <double?>[10, null, 12]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders without overflow at narrow width in light and dark', (
    tester,
  ) async {
    final samples = List<TelemetrySample>.generate(
      30,
      (i) => sample(
        i,
        power: 500 + 400 * (i.isEven ? 1 : -1),
        current: 5 + (i % 5),
        altitude: 15 + i * 0.5,
      ),
    );

    Color firstLineColor() => trendPainters(tester).first.lineColor;

    await pumpCharts(
      tester,
      RideTrendCharts(
        samples: samples,
        title: '一段很长很长的标题用来验证窄屏下不会溢出布局',
      ),
      theme: ThemeData.light(),
      size: const Size(240, 640),
    );
    expect(tester.takeException(), isNull);
    expect(trendPainters(tester), hasLength(3));
    final lightColor = firstLineColor();

    await pumpCharts(
      tester,
      RideTrendCharts(
        samples: samples,
        title: '一段很长很长的标题用来验证窄屏下不会溢出布局',
      ),
      theme: ThemeData.dark(),
      size: const Size(240, 640),
    );
    expect(tester.takeException(), isNull);
    expect(trendPainters(tester), hasLength(3));
    final darkColor = firstLineColor();

    // The series palette adapts to the brightness of the theme.
    expect(lightColor, isNot(equals(darkColor)));
  });

  test('prepareTrendSamples filters, sorts and downsamples', () {
    // Deliberately out of order.
    final samples = <TelemetrySample>[
      sample(4, power: 4),
      sample(0, power: 0),
      sample(2, power: 2),
      sample(1, power: 1),
      sample(3, power: 3),
    ];

    final all = prepareTrendSamples(samples, maxPoints: 0);
    expect(all.map((item) => item.powerW), <double?>[0, 1, 2, 3, 4]);

    final limited = prepareTrendSamples(samples, maxPoints: 3);
    expect(limited.map((item) => item.powerW), <double?>[0, 2, 4]);

    final ranged = prepareTrendSamples(
      samples,
      maxPoints: 10,
      timeRange: DateTimeRange<DateTime>(
        start: DateTime(2027, 1, 2, 10, 0, 1),
        end: DateTime(2027, 1, 2, 10, 0, 3),
      ),
    );
    expect(ranged.map((item) => item.powerW), <double?>[1, 2, 3]);

    expect(
      prepareTrendSamples(
        samples,
        timeRange: DateTimeRange<DateTime>(
          start: DateTime(2027, 1, 2, 11, 0),
          end: DateTime(2027, 1, 2, 12, 0),
        ),
      ),
      isEmpty,
    );

    final single = prepareTrendSamples(samples, maxPoints: 1);
    expect(single, hasLength(1));
    expect(single.single.powerW, 4);
  });
}
