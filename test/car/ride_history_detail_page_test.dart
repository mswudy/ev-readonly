import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/car/gps_track.dart';
import 'package:evreadonly/car/ride_history_detail_page.dart';
import 'package:evreadonly/car/telemetry_history.dart';
import 'package:evreadonly/car/trip_computer.dart';
import 'package:evreadonly/ui/app_theme.dart';

void main() {
  testWidgets('shows ride summary, local track and trend charts', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final started = DateTime(2027, 1, 2, 18, 0, 0);
    final ended = DateTime(2027, 1, 2, 18, 3, 0);
    final gpsSamples = <GpsSample>[
      for (var i = 0; i < 4; i++)
        GpsSample(
          recordedAt: started.add(Duration(seconds: i * 15)),
          latitude: 22.847 + i * 0.0001,
          longitude: 113.241 + i * 0.0001,
          altitudeM: 20 + i.toDouble(),
          accuracyM: 5,
          speedKmh: 18,
        ),
    ];
    final telemetrySamples = <TelemetrySample>[
      for (var i = 0; i < 4; i++)
        TelemetrySample(
          time: started.add(Duration(seconds: i * 15)),
          powerW: 800 + i * 100,
          busCurrentA: 10 + i.toDouble(),
          altitudeM: 20 + i.toDouble(),
          speedKmh: 18,
          rpm: 1200 + i * 100,
        ),
    ];
    final record = RideRecord(
      startedAt: started,
      endedAt: ended,
      distanceKm: 1.2,
      movingMs: 180000,
      maxSpeedKmh: 35,
      energyWh: 60,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: RideHistoryDetailPage(
          record: record,
          gpsSamples: gpsSamples,
          telemetrySamples: telemetrySamples,
          showTiles: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('骑行详情'), findsOneWidget);
    expect(find.text('1.20 km'), findsOneWidget);
    expect(find.text('骑行轨迹'), findsOneWidget);
    expect(find.text('这次骑行的趋势'), findsOneWidget);
    expect(find.textContaining('底图 © 高德地图'), findsOneWidget);
  });

  testWidgets('shows empty states when no local samples exist', (tester) async {
    final started = DateTime(2027, 1, 2, 18);
    final record = RideRecord(
      startedAt: started,
      endedAt: started.add(const Duration(minutes: 1)),
      distanceKm: 1.2,
      movingMs: 60000,
      maxSpeedKmh: 20,
      energyWh: 20,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: RideHistoryDetailPage(
          record: record,
          gpsSamples: const <GpsSample>[],
          telemetrySamples: const <TelemetrySample>[],
          showTiles: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('这次骑行没有本机轨迹'), findsOneWidget);
    expect(find.text('这次骑行没有趋势数据'), findsOneWidget);
  });
}
