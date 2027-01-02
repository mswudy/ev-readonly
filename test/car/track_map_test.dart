import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'package:evreadonly/car/gps_track.dart';
import 'package:evreadonly/car/china_coords.dart';
import 'package:evreadonly/car/track_map.dart';

final Uint8List _transparentPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

/// Serves an in-memory pixel instead of touching the network.
class _FakeTileProvider extends TileProvider {
  int requests = 0;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    requests++;
    return MemoryImage(_transparentPng);
  }
}

GpsSample _sample(
  DateTime time, {
  required double latitude,
  required double longitude,
}) {
  return GpsSample(recordedAt: time, latitude: latitude, longitude: longitude);
}

LatLng _gcj(double latitude, double longitude) {
  final converted = wgs84ToGcj02(latitude, longitude);
  return LatLng(converted.latitude, converted.longitude);
}

final List<GpsSample> _threeSamples = <GpsSample>[
  _sample(DateTime(2027, 1, 2, 9), latitude: 30.0, longitude: 120.0),
  _sample(DateTime(2027, 1, 2, 9, 1), latitude: 30.01, longitude: 120.01),
  _sample(DateTime(2027, 1, 2, 9, 2), latitude: 30.02, longitude: 120.02),
];

Future<void> _pumpMap(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(child: SizedBox(width: 320, child: child)),
      ),
    ),
  );
  await tester.pump();
  // flutter_map's tap detector arms a 250 ms timeout timer on mount. Let it
  // expire inside the test so no fake-async timer is left pending.
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('empty samples show a friendly placeholder without a map', (
    tester,
  ) async {
    await _pumpMap(tester, const RideTrackMap(samples: [], showTiles: false));

    expect(find.text('暂无 GPS 轨迹'), findsOneWidget);
    expect(find.text('开启 GPS 后会自动记录当天轨迹'), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
    expect(find.byType(TileLayer), findsNothing);
    expect(find.byIcon(Icons.route_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(RideTrackMap)).height, 220);
  });

  testWidgets('a single sample shows a map, one marker and a friendly hint', (
    tester,
  ) async {
    await _pumpMap(
      tester,
      RideTrackMap(samples: [_threeSamples.first], showTiles: false),
    );

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(TileLayer), findsNothing);
    expect(find.text('仅 1 个定位点，暂无轨迹线'), findsOneWidget);
    expect(find.text('© 高德地图'), findsOneWidget);
    expect(find.byKey(const ValueKey('ride-track-start')), findsOneWidget);
    expect(find.byKey(const ValueKey('ride-track-end')), findsNothing);
    expect(find.byKey(const ValueKey('ride-track-current')), findsNothing);
    expect(find.byType(PolylineLayer), findsNothing);

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.initialCameraFit, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('several samples draw a polyline, start/end markers and fit', (
    tester,
  ) async {
    await _pumpMap(
      tester,
      RideTrackMap(samples: _threeSamples, showTiles: false),
    );

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(TileLayer), findsNothing);
    expect(find.text('仅 1 个定位点，暂无轨迹线'), findsNothing);
    expect(find.text('© 高德地图'), findsOneWidget);

    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final fit = map.options.initialCameraFit;
    expect(fit, isA<FitCoordinates>());
    final coordinates = (fit! as FitCoordinates).coordinates;
    expect(coordinates, <LatLng>[
      _gcj(30.0, 120.0),
      _gcj(30.01, 120.01),
      _gcj(30.02, 120.02),
    ]);
    // The drawn points are converted to GCJ-02 to match the Amap basemap,
    // while the raw WGS-84 samples stay unchanged.
    expect(coordinates.first, isNot(const LatLng(30.0, 120.0)));
    expect(_threeSamples.first.latitude, 30.0);

    final polylineLayer = tester.widget<PolylineLayer>(
      find.byType(PolylineLayer),
    );
    expect(polylineLayer.polylines, hasLength(1));
    expect(polylineLayer.polylines.single.points, <LatLng>[
      _gcj(30.0, 120.0),
      _gcj(30.01, 120.01),
      _gcj(30.02, 120.02),
    ]);

    final markerLayer = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    final keys = markerLayer.markers.map((m) => m.key).toList();
    expect(keys, contains(const ValueKey('ride-track-start')));
    expect(keys, contains(const ValueKey('ride-track-end')));
    expect(keys, isNot(contains(const ValueKey('ride-track-current'))));
    expect(find.byKey(const ValueKey('ride-track-start')), findsOneWidget);
    expect(find.byKey(const ValueKey('ride-track-end')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sorts samples by time and draws an optional current position', (
    tester,
  ) async {
    final current = _sample(
      DateTime(2027, 1, 2, 9, 3),
      latitude: 30.03,
      longitude: 120.03,
    );
    await _pumpMap(
      tester,
      RideTrackMap(
        samples: [_threeSamples[2], _threeSamples[0], _threeSamples[1]],
        currentPosition: current,
        showTiles: false,
      ),
    );

    final polylineLayer = tester.widget<PolylineLayer>(
      find.byType(PolylineLayer),
    );
    expect(polylineLayer.polylines.single.points, <LatLng>[
      _gcj(30.0, 120.0),
      _gcj(30.01, 120.01),
      _gcj(30.02, 120.02),
    ]);

    final markerLayer = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(markerLayer.markers, hasLength(3));
    final currentMarker = markerLayer.markers.firstWhere(
      (m) => m.key == const ValueKey('ride-track-current'),
    );
    expect(currentMarker.point, _gcj(30.03, 120.03));
    expect(find.byKey(const ValueKey('ride-track-current')), findsOneWidget);

    // The fit keeps the live position visible as well.
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    final coordinates =
        (map.options.initialCameraFit! as FitCoordinates).coordinates;
    expect(coordinates.last, _gcj(30.03, 120.03));
    expect(coordinates, hasLength(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('showTiles true adds the Amap tile layer with the user agent', (
    tester,
  ) async {
    final provider = _FakeTileProvider();
    await _pumpMap(
      tester,
      RideTrackMap(
        samples: _threeSamples,
        showTiles: true,
        tileProvider: provider,
      ),
    );

    final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer));
    expect(
      tileLayer.urlTemplate,
      'https://wprd01.is.autonavi.com/appmaptile'
      '?lang=zh_cn&size=1&scale=1&style=7&x={x}&y={y}&z={z}',
    );
    expect(identical(tileLayer.tileProvider, provider), isTrue);
    expect(
      tileLayer.tileProvider.headers['User-Agent'],
      'flutter_map (io.github.mswudy.evreadonly)',
    );
    expect(find.text('© 高德地图'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('interactive false disables all map gestures', (tester) async {
    await _pumpMap(
      tester,
      RideTrackMap(
        samples: _threeSamples,
        showTiles: false,
        interactive: false,
      ),
    );
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.interactionOptions.flags, InteractiveFlag.none);
    expect(tester.takeException(), isNull);
  });

  testWidgets('interactive defaults to all map gestures', (tester) async {
    await _pumpMap(
      tester,
      RideTrackMap(samples: _threeSamples, showTiles: false),
    );
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.interactionOptions.flags, InteractiveFlag.all);
    expect(tester.takeException(), isNull);
  });

  testWidgets('onTap reports the tapped coordinate', (tester) async {
    LatLng? tapped;
    await _pumpMap(
      tester,
      RideTrackMap(
        samples: _threeSamples,
        showTiles: false,
        onTap: (point) => tapped = point,
      ),
    );

    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    // A tap is confirmed after flutter_map's 250 ms double-tap delay.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(tapped, isNotNull);
    expect(tapped!.latitude, closeTo(30.01, 0.2));
    expect(tapped!.longitude, closeTo(120.01, 0.2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline map settles under pumpAndSettle', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: RideTrackMap(
                samples: _threeSamples,
                showTiles: false,
                interactive: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('height and corner radius are configurable', (tester) async {
    await _pumpMap(
      tester,
      RideTrackMap(
        samples: _threeSamples,
        height: 180,
        borderRadius: 24,
        showTiles: false,
      ),
    );

    expect(tester.getSize(find.byType(RideTrackMap)).height, 180);
    final clip = tester.widget<ClipRRect>(
      find
          .descendant(
            of: find.byType(RideTrackMap),
            matching: find.byType(ClipRRect),
          )
          .first,
    );
    expect(clip.borderRadius, BorderRadius.circular(24));
    expect(tester.takeException(), isNull);
  });
}
