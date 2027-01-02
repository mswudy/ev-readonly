import 'package:material_ui/material_ui.dart';

import 'car_metrics.dart';
import 'gps_track.dart';
import 'telemetry_history.dart';
import 'track_map.dart';
import 'trend_charts.dart';
import 'trip_computer.dart';

/// Detail view for one saved ride: summary, local GPS track with an
/// Amap basemap, and the local power/current/altitude trends for the
/// same time window.
class RideHistoryDetailPage extends StatefulWidget {
  const RideHistoryDetailPage({
    super.key,
    required this.record,
    this.telemetryStore,
    this.gpsStore,
    this.showTiles = true,
    this.gpsSamples,
    this.telemetrySamples,
  });

  final RideRecord record;
  final TelemetryHistoryStore? telemetryStore;
  final GpsTrackStore? gpsStore;
  final bool showTiles;

  /// Optional already-loaded samples (used by previews/tests to avoid doing
  /// file IO inside a widget build).
  final List<GpsSample>? gpsSamples;
  final List<TelemetrySample>? telemetrySamples;

  @override
  State<RideHistoryDetailPage> createState() => _RideHistoryDetailPageState();
}

class _RideHistoryDetailPageState extends State<RideHistoryDetailPage> {
  late final Future<_RideDetailData> _future = _load();

  Future<_RideDetailData> _load() async {
    if (widget.gpsSamples != null || widget.telemetrySamples != null) {
      return _RideDetailData(
        gps: widget.gpsSamples ?? const <GpsSample>[],
        telemetry: widget.telemetrySamples ?? const <TelemetrySample>[],
      );
    }
    final from = widget.record.startedAt.subtract(const Duration(seconds: 5));
    final to = widget.record.endedAt.add(const Duration(seconds: 5));
    List<GpsSample> gps = const <GpsSample>[];
    List<TelemetrySample> telemetry = const <TelemetrySample>[];
    try {
      gps = await (widget.gpsStore ?? GpsTrackStore()).loadRange(from, to);
    } catch (_) {
      gps = const <GpsSample>[];
    }
    try {
      telemetry = await (widget.telemetryStore ?? TelemetryHistoryStore())
          .loadRange(from, to);
    } catch (_) {
      telemetry = const <TelemetrySample>[];
    }
    return _RideDetailData(gps: gps, telemetry: telemetry);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('骑行详情')),
      body: SafeArea(
        child: FutureBuilder<_RideDetailData>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final data =
                snapshot.data ??
                const _RideDetailData(
                  gps: <GpsSample>[],
                  telemetry: <TelemetrySample>[],
                );
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                _RideSummaryCard(record: widget.record),
                const SizedBox(height: 12),
                if (data.gps.isEmpty)
                  _EmptyDetailCard(
                    icon: Icons.route_rounded,
                    title: '这次骑行没有本机轨迹',
                    message:
                        '轨迹只在 GPS 辅助开启并成功定位时保存。可以检查当天的 GPS 记录或下一次骑行时保持 GPS 开启。',
                  )
                else ...[
                  Text(
                    '骑行轨迹',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  RideTrackMap(
                    samples: data.gps,
                    height: 300,
                    showTiles: widget.showTiles,
                    interactive: true,
                    currentPosition: data.gps.last,
                    borderRadius: 20,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '底图 © 高德地图（需要联网）；轨迹仅保存在本机。',
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
                  ),
                ],
                const SizedBox(height: 12),
                if (data.telemetry.isEmpty)
                  const _EmptyDetailCard(
                    icon: Icons.show_chart_rounded,
                    title: '这次骑行没有趋势数据',
                    message: '应用每秒在本机记录功率、母线电流和海拔；从升级到支持趋势记录的版本后的骑行才会出现曲线。',
                  )
                else
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    child: RideTrendCharts(
                      samples: data.telemetry,
                      title: '这次骑行的趋势',
                      maxPoints: 240,
                      chartHeight: 64,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RideDetailData {
  const _RideDetailData({required this.gps, required this.telemetry});

  final List<GpsSample> gps;
  final List<TelemetrySample> telemetry;
}

class _RideSummaryCard extends StatelessWidget {
  const _RideSummaryCard({required this.record});

  final RideRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final avg = record.avgSpeedKmh;
    final whPerKm = record.whPerKm;
    final facts = <(String, String)>[
      ('平均速度', avg == null ? '--' : '${avg.round()} km/h'),
      ('最高速度', '${record.maxSpeedKmh.round()} km/h'),
      ('能耗', '${record.energyWh.round()} Wh'),
      ('电耗', whPerKm == null ? '--' : '${whPerKm.toStringAsFixed(1)} Wh/km'),
    ];
    final start = record.startedAt.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    final timeLabel =
        '${start.year}-${two(start.month)}-${two(start.day)} '
        '${two(start.hour)}:${two(start.minute)}';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            timeLabel,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  carTripDistanceText(record.distanceKm),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 34,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
              Text(
                carDurationText(Duration(milliseconds: record.movingMs)),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < facts.length; i += 2)
            Padding(
              padding: EdgeInsets.only(bottom: i + 2 < facts.length ? 8 : 0),
              child: Row(
                children: [
                  Expanded(
                    child: _SummaryFact(label: facts[i].$1, value: facts[i].$2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _SummaryFact(
                      label: facts[i + 1].$1,
                      value: facts[i + 1].$2,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryFact extends StatelessWidget {
  const _SummaryFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: TextStyle(
            color: scheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _EmptyDetailCard extends StatelessWidget {
  const _EmptyDetailCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
