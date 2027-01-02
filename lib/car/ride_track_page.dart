import 'package:material_ui/material_ui.dart';

import 'car_metrics.dart';
import 'gps_track.dart';
import 'ride_track.dart';
import 'track_map.dart';

/// Full-width interactive view of one local ride segment. Opening this page
/// is the only place the map is pannable/zoomable; the trip-page preview stays
/// locked so vertical scrolling is not hijacked by the map.
class RideTrackPage extends StatelessWidget {
  const RideTrackPage({
    super.key,
    required this.samples,
    this.title = '骑行轨迹',
    this.showTiles = true,
  });

  final List<GpsSample> samples;
  final String title;
  final bool showTiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final segment = RideTrackSegment(samples: samples);
    final minAlt = segment.minAltitudeM;
    final maxAlt = segment.maxAltitudeM;
    final altitudeRange = minAlt == null || maxAlt == null
        ? '--'
        : '约 ${minAlt.round()}–${maxAlt.round()} m';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            RideTrackMap(
              samples: samples,
              height: 420,
              showTiles: showTiles,
              interactive: true,
              currentPosition: samples.isEmpty ? null : samples.last,
              borderRadius: 20,
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '轨迹概览',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 22,
                    runSpacing: 12,
                    children: [
                      _TrackFact(label: '轨迹点', value: '${segment.sampleCount}'),
                      _TrackFact(
                        label: '时长',
                        value: carDurationText(segment.duration),
                      ),
                      _TrackFact(label: '海拔范围', value: altitudeRange),
                      _TrackFact(
                        label: 'GPS 里程',
                        value: segment.sampleCount > 1
                            ? '${segment.distanceKm.toStringAsFixed(2)} km'
                            : '--',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '底图 © 高德地图（需要联网）；轨迹坐标只保存在本机。',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackFact extends StatelessWidget {
  const _TrackFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(fontSize: 12)),
        const SizedBox(height: 1),
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
