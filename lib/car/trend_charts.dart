import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import 'telemetry_history.dart';

/// Keeps the samples of [samples] inside [timeRange] (inclusive on both ends),
/// sorted oldest-first, then evenly downsamples to at most [maxPoints] rows.
///
/// The first and the newest sample are always kept. `maxPoints <= 0` means no
/// limit; `maxPoints == 1` keeps only the newest sample. This is the same
/// preparation [RideTrendCharts] applies before plotting.
List<TelemetrySample> prepareTrendSamples(
  List<TelemetrySample> samples, {
  DateTimeRange<DateTime>? timeRange,
  int maxPoints = 60,
}) => _downsample(_filteredSorted(samples, timeRange), maxPoints);

List<TelemetrySample> _filteredSorted(
  List<TelemetrySample> samples,
  DateTimeRange<DateTime>? timeRange,
) {
  final filtered = <TelemetrySample>[
    for (final sample in samples)
      if (timeRange == null ||
          (!sample.time.isBefore(timeRange.start) &&
              !sample.time.isAfter(timeRange.end)))
        sample,
  ];
  filtered.sort((a, b) => a.time.compareTo(b.time));
  return filtered;
}

List<TelemetrySample> _downsample(List<TelemetrySample> sorted, int maxPoints) {
  final count = sorted.length;
  if (maxPoints <= 0 || count <= maxPoints) return sorted;
  if (maxPoints == 1) return <TelemetrySample>[sorted.last];
  final result = <TelemetrySample>[];
  var lastIndex = -1;
  for (var i = 0; i < maxPoints; i++) {
    final index = (i * (count - 1) / (maxPoints - 1)).round();
    if (index == lastIndex) continue;
    lastIndex = index;
    result.add(sorted[index]);
  }
  return result;
}

String _two(int value) => value.toString().padLeft(2, '0');

String _clockText(DateTime time) {
  final local = time.toLocal();
  return '${_two(local.hour)}:${_two(local.minute)}:${_two(local.second)}';
}

String _monthDayText(DateTime time) {
  final local = time.toLocal();
  return '${_two(local.month)}-${_two(local.day)}';
}

bool _sameLocalDay(DateTime a, DateTime b) {
  final x = a.toLocal();
  final y = b.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

String _rangeLabel(DateTime start, DateTime end, int points) {
  final sameDay = _sameLocalDay(start, end);
  final from =
      '${sameDay ? '' : '${_monthDayText(start)} '}${_clockText(start)}';
  final to = '${sameDay ? '' : '${_monthDayText(end)} '}${_clockText(end)}';
  return '$from – $to · $points 点';
}

class _TrendSeries {
  const _TrendSeries({
    required this.label,
    required this.unit,
    required this.decimals,
    required this.lightColor,
    required this.darkColor,
    required this.extract,
  });

  final String label;
  final String unit;
  final int decimals;
  final Color lightColor;
  final Color darkColor;
  final double? Function(TelemetrySample sample) extract;
}

class _SeriesData {
  const _SeriesData({
    required this.label,
    required this.unit,
    required this.decimals,
    required this.color,
    required this.values,
    required this.minValue,
    required this.maxValue,
    required this.hasData,
  });

  final String label;
  final String unit;
  final int decimals;
  final Color color;

  /// Values aligned with the plotted rows; null where the row has no reading.
  final List<double?> values;
  final double? minValue;
  final double? maxValue;
  final bool hasData;

  String get minText =>
      minValue == null ? '--' : minValue!.toStringAsFixed(decimals);
  String get maxText =>
      maxValue == null ? '--' : maxValue!.toStringAsFixed(decimals);
}

double? _finiteOrNull(double? value) =>
    value != null && value.isFinite ? value : null;

/// Three companion mini line charts for ride telemetry: power (W), controller
/// bus current (A) and GPS altitude (m).
///
/// Pass any list of [TelemetrySample] (for example
/// `TelemetryHistoryStore.loadDay()` / `loadRange()` results, or
/// `TelemetryRecorder.todaySamples`): that is the whole API a history-detail
/// page needs. The widget draws with a [CustomPainter] and adds no chart
/// dependency, uses the ambient [Theme] so light and dark surfaces both get
/// readable series colours, and never invents data: missing readings are gaps
/// in the line and an entirely empty selection shows [emptyText].
///
/// [timeRange] limits the selection (inclusive bounds) and is shown as the
/// displayed window; [maxPoints] bounds how many rows are plotted (the first
/// and newest are kept). Min/max labels always describe every sample in the
/// selected time range, not just the downsampled rows.
class RideTrendCharts extends StatelessWidget {
  const RideTrendCharts({
    super.key,
    required this.samples,
    this.title = '骑行趋势',
    this.timeRange,
    this.maxPoints = 60,
    this.chartHeight = 56,
    this.emptyText = '暂无趋势数据',
    this.showHeader = true,
  }) : assert(chartHeight > 0, 'chartHeight must be positive');

  final List<TelemetrySample> samples;
  final String title;
  final DateTimeRange<DateTime>? timeRange;
  final int maxPoints;
  final double chartHeight;
  final String emptyText;
  final bool showHeader;

  static const List<_TrendSeries> _series = <_TrendSeries>[
    _TrendSeries(
      label: '功率',
      unit: 'W',
      decimals: 0,
      lightColor: Color(0xFFE65100),
      darkColor: Color(0xFFFFB74D),
      extract: _power,
    ),
    _TrendSeries(
      label: '母线电流',
      unit: 'A',
      decimals: 1,
      lightColor: Color(0xFF1565C0),
      darkColor: Color(0xFF64B5F6),
      extract: _busCurrent,
    ),
    _TrendSeries(
      label: '海拔',
      unit: 'm',
      decimals: 1,
      lightColor: Color(0xFF2E7D32),
      darkColor: Color(0xFF81C784),
      extract: _altitude,
    ),
  ];

  static double? _power(TelemetrySample sample) => _finiteOrNull(sample.powerW);
  static double? _busCurrent(TelemetrySample sample) =>
      _finiteOrNull(sample.busCurrentA);
  static double? _altitude(TelemetrySample sample) =>
      _finiteOrNull(sample.altitudeM);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    final filtered = _filteredSorted(samples, timeRange);
    final plotted = _downsample(filtered, maxPoints);

    final data = <_SeriesData>[];
    for (final series in _series) {
      final values = <double?>[
        for (final sample in plotted) series.extract(sample),
      ];
      double? minValue;
      double? maxValue;
      for (final sample in filtered) {
        final value = series.extract(sample);
        if (value == null) continue;
        if (minValue == null || value < minValue) minValue = value;
        if (maxValue == null || value > maxValue) maxValue = value;
      }
      data.add(
        _SeriesData(
          label: series.label,
          unit: series.unit,
          decimals: series.decimals,
          color: dark ? series.darkColor : series.lightColor,
          values: values,
          minValue: minValue,
          maxValue: maxValue,
          hasData: minValue != null && maxValue != null,
        ),
      );
    }

    final hasAnyData = data.any((series) => series.hasData);
    final titleStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: scheme.onSurface,
    );
    final hintStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final labelStyle = theme.textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
    );
    final valueStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final gridColor = scheme.outlineVariant.withValues(alpha: 0.55);

    final children = <Widget>[];
    if (showHeader && title.isNotEmpty) {
      children.add(
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: titleStyle,
        ),
      );
    }

    if (!hasAnyData) {
      children.add(
        SizedBox(
          height: chartHeight * 2,
          child: Center(
            child: Text(
              emptyText,
              textAlign: TextAlign.center,
              style: hintStyle,
            ),
          ),
        ),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }

    if (showHeader) {
      final windowStart =
          timeRange?.start ?? (filtered.isEmpty ? null : filtered.first.time);
      final windowEnd =
          timeRange?.end ?? (filtered.isEmpty ? null : filtered.last.time);
      if (windowStart != null && windowEnd != null) {
        children.add(const SizedBox(height: 2));
        children.add(
          Text(
            _rangeLabel(windowStart, windowEnd, plotted.length),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: valueStyle,
          ),
        );
      }
    }
    children.add(const SizedBox(height: 6));

    for (var i = 0; i < data.length; i++) {
      if (i > 0) children.add(const SizedBox(height: 10));
      final series = data[i];
      children.add(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: series.color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(series.label, style: labelStyle),
                const SizedBox(width: 4),
                Text(series.unit, style: valueStyle),
              ],
            ),
            const SizedBox(height: 2),
            if (!series.hasData)
              SizedBox(
                height: chartHeight,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text('暂无数据', style: valueStyle),
                ),
              )
            else ...<Widget>[
              Text(
                '最小 ${series.minText} ${series.unit} · '
                '最大 ${series.maxText} ${series.unit}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: valueStyle,
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: chartHeight,
                child: CustomPaint(
                  painter: TrendLinePainter(
                    values: series.values,
                    lineColor: series.color,
                    fillColor: series.color.withValues(alpha: 0.14),
                    gridColor: gridColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

/// Paints one mini trend line. [values] are aligned with the plotted rows;
/// `null` (or non-finite) entries are gaps and are not connected or filled.
/// The vertical scale comes only from the supplied values.
class TrendLinePainter extends CustomPainter {
  TrendLinePainter({
    required this.values,
    required this.lineColor,
    required this.fillColor,
    required this.gridColor,
    this.strokeWidth = 2.0,
  });

  final List<double?> values;
  final Color lineColor;
  final Color fillColor;
  final Color gridColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (final y in <double>[0.5, size.height / 2, size.height - 0.5]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    double? minValue;
    double? maxValue;
    for (final value in values) {
      if (value == null || !value.isFinite) continue;
      if (minValue == null || value < minValue) minValue = value;
      if (maxValue == null || value > maxValue) maxValue = value;
    }
    if (minValue == null || maxValue == null) return;

    // Pad the drawing range so a flat line sits mid-chart and the stroke is
    // not clipped by the top/bottom edge. Labels still show the true min/max.
    var low = minValue;
    var high = maxValue;
    if (high - low < 1e-9) {
      final pad = math.max(high.abs() * 0.1, 1.0);
      low -= pad;
      high += pad;
    } else {
      final pad = (high - low) * 0.08;
      low -= pad;
      high += pad;
    }

    final count = values.length;
    double xFor(int index) =>
        count == 1 ? size.width / 2 : size.width * index / (count - 1);
    double yFor(double value) =>
        size.height - ((value - low) / (high - low)) * size.height;

    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final dotPaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    var index = 0;
    while (index < count) {
      final value = values[index];
      if (value == null || !value.isFinite) {
        index++;
        continue;
      }
      final start = index;
      while (index < count) {
        final next = values[index];
        if (next == null || !next.isFinite) break;
        index++;
      }
      final end = index; // exclusive
      if (end - start == 1) {
        // A single isolated reading has no line to draw; show a dot instead.
        final only = values[start]!;
        canvas.drawCircle(
          Offset(xFor(start), yFor(only)),
          strokeWidth * 1.2,
          dotPaint,
        );
        continue;
      }
      final linePath = Path();
      final fillPath = Path();
      final first = Offset(xFor(start), yFor(values[start]!));
      linePath.moveTo(first.dx, first.dy);
      fillPath.moveTo(first.dx, size.height);
      fillPath.lineTo(first.dx, first.dy);
      for (var i = start + 1; i < end; i++) {
        final point = Offset(xFor(i), yFor(values[i]!));
        linePath.lineTo(point.dx, point.dy);
        fillPath.lineTo(point.dx, point.dy);
      }
      final last = Offset(xFor(end - 1), yFor(values[end - 1]!));
      fillPath.lineTo(last.dx, size.height);
      fillPath.close();
      canvas.drawPath(fillPath, fillPaint);
      canvas.drawPath(linePath, linePaint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(TrendLinePainter oldDelegate) =>
      !listEquals(oldDelegate.values, values) ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.fillColor != fillColor ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.strokeWidth != strokeWidth;
}
