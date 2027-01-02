import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'china_coords.dart';
import 'gps_track.dart';

/// Amap (高德) raster tile template used by [RideTrackMap].
///
/// The public OpenStreetMap tile server was unreachable on a real phone in
/// mainland China (even though the same device could reach domestic sites),
/// so the shipped basemap is the Amap road tile style. These tiles are drawn
/// in GCJ-02; [wgs84ToGcj02] converts the local WGS-84 samples for display.
const String rideTrackMapTileUrl =
    'https://wprd01.is.autonavi.com/appmaptile'
    '?lang=zh_cn&size=1&scale=1&style=7&x={x}&y={y}&z={z}';

/// Package id used as part of the tile request User-Agent.
const String rideTrackMapUserAgent = 'io.github.mswudy.evreadonly';

/// Attribution shown in the corner of the map.
const String rideTrackMapAttribution = '© 高德地图';

/// A rounded map card that draws a day's local GPS [GpsSample]s on an
/// Amap base layer.
///
/// The camera fits all samples (and [currentPosition], when provided); the
/// track is a [PolylineLayer] with start/end [Marker]s and an optional live
/// position dot. Coordinates are only drawn here — nothing is uploaded.
///
/// Set [showTiles] to false to render the track without any tile requests
/// (used by widget tests and offline previews). When [showTiles] is true and no
/// [tileProvider] is injected, flutter_map's network provider fetches Amap
/// tiles (needs a network connection). Samples stay WGS-84 on disk; only the
/// drawn points are converted to GCJ-02 so they line up with the basemap.
class RideTrackMap extends StatelessWidget {
  const RideTrackMap({
    super.key,
    required this.samples,
    this.height = 220,
    this.borderRadius = 16,
    this.showTiles = true,
    this.interactive = true,
    this.currentPosition,
    this.onTap,
    this.tileProvider,
    this.polylineColor,
    this.fitPadding = const EdgeInsets.all(32),
    this.fitMaxZoom = 17,
  });

  /// Local GPS samples to draw. They are sorted by recorded time before
  /// drawing; an empty list shows a friendly empty state.
  final List<GpsSample> samples;

  /// Height of the rounded card.
  final double height;

  /// Corner radius of the card.
  final double borderRadius;

  /// Whether the OSM tile layer is requested. False keeps the widget fully
  /// offline: no [TileLayer] is created.
  final bool showTiles;

  /// Whether drag/pinch/zoom gestures are enabled. False locks the camera.
  final bool interactive;

  /// Optional live position drawn on top of the track and included in the
  /// camera fit.
  final GpsSample? currentPosition;

  /// Optional tap callback receiving the tapped map coordinate.
  final void Function(LatLng point)? onTap;

  /// Optional tile provider (for tests or a custom cache). Only used when
  /// [showTiles] is true.
  final TileProvider? tileProvider;

  /// Optional track colour; defaults to the theme's primary colour.
  final Color? polylineColor;

  /// Padding between the fitted track and the card edges.
  final EdgeInsets fitPadding;

  /// Upper zoom bound for the automatic camera fit. Also keeps a single point
  /// (or several identical points) from requesting an infinite zoom.
  final double fitMaxZoom;

  @override
  Widget build(BuildContext context) {
    final ordered = List<GpsSample>.of(samples)
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

    return SizedBox(
      width: double.infinity,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: ordered.isEmpty
            ? const _EmptyTrack()
            : _buildMap(context, ordered),
      ),
    );
  }

  Widget _buildMap(BuildContext context, List<GpsSample> ordered) {
    final points = <LatLng>[
      for (final sample in ordered)
        _mapPoint(sample.latitude, sample.longitude),
    ];
    final current = currentPosition;
    final currentPoint = current == null
        ? null
        : _mapPoint(current.latitude, current.longitude);
    final fitPoints = <LatLng>[...points, ?currentPoint];
    final trackColor = polylineColor ?? Theme.of(context).colorScheme.primary;

    final markers = <Marker>[
      Marker(
        key: const ValueKey('ride-track-start'),
        point: points.first,
        width: 28,
        height: 28,
        child: const _MarkerBadge(label: '起', color: Color(0xFF2E7D32)),
      ),
      if (points.length > 1)
        Marker(
          key: const ValueKey('ride-track-end'),
          point: points.last,
          width: 28,
          height: 28,
          child: const _MarkerBadge(label: '终', color: Color(0xFFC62828)),
        ),
      if (currentPoint != null)
        Marker(
          key: const ValueKey('ride-track-current'),
          point: currentPoint,
          width: 24,
          height: 24,
          child: const _CurrentDot(),
        ),
    ];

    return FlutterMap(
      options: MapOptions(
        initialCenter: points.first,
        initialZoom: 15,
        initialCameraFit: CameraFit.coordinates(
          coordinates: fitPoints,
          padding: fitPadding,
          maxZoom: fitMaxZoom,
        ),
        minZoom: 2,
        maxZoom: 19,
        backgroundColor: const Color(0xFFE9EDF0),
        interactionOptions: InteractionOptions(
          flags: interactive ? InteractiveFlag.all : InteractiveFlag.none,
        ),
        onTap: onTap == null ? null : (tapPosition, point) => onTap!(point),
      ),
      children: <Widget>[
        if (showTiles)
          TileLayer(
            urlTemplate: rideTrackMapTileUrl,
            userAgentPackageName: rideTrackMapUserAgent,
            tileProvider: tileProvider,
            maxNativeZoom: 19,
          ),
        if (points.length > 1)
          PolylineLayer(
            polylines: <Polyline<Object>>[
              Polyline<Object>(
                points: points,
                strokeWidth: 4,
                color: trackColor,
                borderStrokeWidth: 1.5,
                borderColor: Colors.white,
              ),
            ],
          ),
        MarkerLayer(markers: markers),
        if (ordered.length == 1)
          const Align(
            alignment: Alignment.topLeft,
            child: _HintChip(text: '仅 1 个定位点，暂无轨迹线'),
          ),
        SimpleAttributionLayer(
          alignment: Alignment.bottomRight,
          backgroundColor: const Color(0xCCFFFFFF),
          foregroundColor: const Color(0xFF212121),
          builder: (context) => const Text(
            rideTrackMapAttribution,
            style: TextStyle(fontSize: 10, height: 1.2),
          ),
        ),
      ],
    );
  }

  static LatLng _mapPoint(double latitude, double longitude) {
    final gcj = wgs84ToGcj02(latitude, longitude);
    return LatLng(gcj.latitude, gcj.longitude);
  }
}

class _EmptyTrack extends StatelessWidget {
  const _EmptyTrack();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: const Color(0xFFF1F4F7),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.route_outlined,
              size: 32,
              color: Color(0xFF90A4AE),
            ),
            const SizedBox(height: 8),
            Text(
              '暂无 GPS 轨迹',
              style: theme.textTheme.titleSmall?.copyWith(
                color: const Color(0xFF455A64),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '开启 GPS 后会自动记录当天轨迹',
              style: theme.textTheme.bodySmall?.copyWith(
                color: const Color(0xFF607D8B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HintChip extends StatelessWidget {
  const _HintChip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xE6FFFFFF),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, color: Color(0xFF37474F)),
      ),
    );
  }
}

class _MarkerBadge extends StatelessWidget {
  const _MarkerBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Center(
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

class _CurrentDot extends StatelessWidget {
  const _CurrentDot();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(
          color: const Color(0xFF1E88E5),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x55000000), blurRadius: 4),
          ],
        ),
      ),
    );
  }
}
