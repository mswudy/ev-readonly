import 'package:material_ui/material_ui.dart';

import '../ui/app_theme.dart';
import 'car_telemetry.dart';
import 'gps_service.dart';

/// Opens the read-only metric drill-down for the dashboard.
///
/// [telemetry] is the fresh snapshot captured when the metric tile is tapped.
/// [CarTelemetry.from] already turns offline/stale readings into `null`, so a
/// stale value can never be presented as live here: missing fields render as
/// `--` with a "数据不足" note instead.
///
/// [gps] is optional. When it is supplied the GPS section listens to the
/// service, so status/altitude/heading/speed/accuracy refresh while the sheet
/// stays open. No credentials and no raw coordinates are ever read or shown.
Future<void> showMetricDetailSheet(
  BuildContext context, {
  required CarTelemetry telemetry,
  GpsService? gps,
}) {
  final theme = Theme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    clipBehavior: Clip.antiAlias,
    backgroundColor: theme.colorScheme.surface,
    barrierLabel: '关闭指标详情',
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => MetricDetailSheet(telemetry: telemetry, gps: gps),
  );
}

/// Scrollable content of the metric drill-down.
///
/// Public so tests and previews can mount it directly; production callers use
/// [showMetricDetailSheet] so the drag handle and rounded modal are included.
class MetricDetailSheet extends StatelessWidget {
  const MetricDetailSheet({super.key, required this.telemetry, this.gps});

  final CarTelemetry telemetry;
  final GpsService? gps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.86;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.xl,
              0,
              AppSpace.lg,
              AppSpace.sm,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '指标详情',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xxs),
                      Text(
                        '只读快照 · 下滑或点击外部关闭',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                const SourceBadge(
                  label: '只读',
                  icon: Icons.lock_outline_rounded,
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                AppSpace.xl,
                0,
                AppSpace.xl,
                AppSpace.lg + bottomInset,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SectionHeader(title: '连接与协议'),
                  _buildConnection(),
                  const SectionHeader(title: '电池'),
                  _buildBattery(),
                  const SectionHeader(title: '控制器 / 电机'),
                  _buildController(),
                  const SectionHeader(title: 'GPS'),
                  _buildGps(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ connection

  Widget _buildConnection() {
    final bms = telemetry.bms;
    final controller = telemetry.controller;
    final bmsName = _trimmedOrNull(telemetry.bmsName);
    final controllerName = _trimmedOrNull(telemetry.controllerName);
    final rows = <_MetricData>[
      _MetricData('BMS 链路', telemetry.bmsLink.label),
      _MetricData('控制器链路', telemetry.controllerLink.label),
      _MetricData('BMS 设备', bmsName ?? '--'),
      _MetricData('控制器设备', controllerName ?? '--'),
      _MetricData('BMS 最后更新', _clockText(bms?.updatedAt)),
      _MetricData('控制器最后更新', _clockText(controller?.updatedAt)),
    ];
    final missingLinks = <String>[
      if (bms == null) 'BMS',
      if (controller == null) '控制器',
    ];
    final String? note;
    if (missingLinks.isNotEmpty) {
      note =
          '数据不足：${missingLinks.join('、')} 当前未实时（离线、连接中或读数已过期），'
          '对应设备与更新时间以 -- 显示，不使用旧值顶替。';
    } else if (bmsName == null || controllerName == null) {
      note = '数据不足：未读取到设备名，以 -- 显示。';
    } else {
      note = null;
    }
    return _MetricSection(
      rows: rows,
      note: note,
      extra: const _ProtocolFactsCard(),
    );
  }

  // --------------------------------------------------------------- battery

  Widget _buildBattery() {
    final bms = telemetry.bms;
    final soc = telemetry.socPercent;
    final rows = <_MetricData>[
      _MetricData('SOC', soc == null ? '--' : '$soc%'),
      _MetricData('总压', telemetry.packVoltageText),
      _MetricData('电流', telemetry.packCurrentText),
      _MetricData('MOS 温度', telemetry.mosTemperatureText),
      _MetricData('SOH', telemetry.bmsSohText),
      _MetricData('循环次数', telemetry.bmsCyclesText),
      _MetricData('剩余 / 设计容量', telemetry.bmsCapacityText),
      _MetricData('单体最低', telemetry.cellMinText),
      _MetricData('单体最高', telemetry.cellMaxText),
      _MetricData('单体压差', telemetry.cellDeltaText),
      _MetricData('告警', telemetry.alarmBitsText),
      _MetricData('运行状态', telemetry.bmsStateText),
    ];
    final String? note;
    if (bms == null) {
      note = '数据不足：电池保护板离线、连接中或读数已过期，以下 -- 不使用旧值顶替。';
    } else if (rows.any((row) => row.isMissing)) {
      note = '数据不足：部分电池字段当前无读数，缺失项统一以 -- 显示。';
    } else {
      note = null;
    }
    return _MetricSection(rows: rows, note: note);
  }

  // ------------------------------------------------------------ controller

  Widget _buildController() {
    final controller = telemetry.controller;
    final rows = <_MetricData>[
      _MetricData(
        '车速',
        telemetry.speedKmh == null ? '--' : '${telemetry.speedText} km/h',
      ),
      _MetricData('挡位', telemetry.gearText),
      _MetricData('RPM', controller == null ? '--' : telemetry.rpmText),
      _MetricData('母线电压', telemetry.busVoltageText),
      _MetricData('母线电流', telemetry.busCurrentText),
      _MetricData('控制器功率', telemetry.controllerOnlyPowerText),
      _MetricData('相电流', telemetry.phaseCurrentText),
      _MetricData('控制器温度', telemetry.controllerTemperatureText),
      _MetricData('电机温度', telemetry.motorTemperatureText),
      _MetricData('故障', telemetry.faultText),
      _MetricData(
        '帧长度',
        controller == null ? '--' : '${controller.payloadLength} 字节',
      ),
    ];
    final String? note;
    if (controller == null) {
      note = '数据不足：控制器离线、连接中或读数已过期，以下 -- 不使用旧值顶替。';
    } else if (rows.any((row) => row.isMissing)) {
      note = '数据不足：部分控制器字段当前无读数，缺失项统一以 -- 显示。';
    } else {
      note = null;
    }
    return _MetricSection(rows: rows, note: note);
  }

  // ------------------------------------------------------------------- GPS

  Widget _buildGps() {
    final service = gps;
    if (service == null) {
      return const _MetricSection(
        rows: <_MetricData>[
          _MetricData('GPS 状态', '未开启 / 无数据'),
          _MetricData('海拔', '--'),
          _MetricData('方向', '--'),
          _MetricData('GPS 速度', '--'),
          _MetricData('定位精度', '--'),
        ],
        note: '数据不足：GPS 未开启或没有可用数据，以下 -- 表示无定位读数。',
        extra: _GpsPrivacyNote(),
      );
    }
    return AnimatedBuilder(
      animation: service,
      builder: (context, _) {
        final rows = <_MetricData>[
          _MetricData('GPS 状态', service.enabled ? service.status : 'GPS 未开启'),
          _MetricData('海拔', service.altitudeText),
          _MetricData(
            '海拔来源',
            service.barometerActive ? '气压计（GPS 校准）' : 'GPS 滤波',
          ),
          _MetricData('方向', service.headingText),
          _MetricData('GPS 速度', service.speedText),
          _MetricData('定位精度', service.accuracyText),
        ];
        final String? note;
        if (!service.enabled) {
          note = '数据不足：GPS 辅助未开启，无海拔、方向、速度与精度。';
        } else if (!service.active) {
          note = '数据不足：尚未获得有效定位（或信号已丢失），具体原因见 GPS 状态。';
        } else if (rows.skip(1).any((row) => row.isMissing)) {
          note = '数据不足：部分定位字段缺失，缺失项统一以 -- 显示。';
        } else {
          note = null;
        }
        return _MetricSection(
          rows: rows,
          note: note,
          extra: const _GpsPrivacyNote(),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- helpers

String? _trimmedOrNull(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

String _clockText(DateTime? at) {
  if (at == null) return '--';
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
}

/// One label/value pair in a section. A value containing `--` marks a missing
/// reading (including combined values such as `-- / 78.0 Ah`).
class _MetricData {
  const _MetricData(this.label, this.value);

  final String label;
  final String value;

  bool get isMissing => value == '--' || value.contains('--');
}

class _MetricSection extends StatelessWidget {
  const _MetricSection({required this.rows, this.note, this.extra});

  final List<_MetricData> rows;
  final String? note;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _MetricGrid(rows: rows),
        if (extra != null) ...[const SizedBox(height: AppSpace.sm), extra!],
        if (note != null) ...[
          const SizedBox(height: AppSpace.sm),
          _SectionNote(message: note!),
        ],
      ],
    );
  }
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.rows});

  final List<_MetricData> rows;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Two columns only when a tile still has room for a long value, so
        // narrow portrait screens keep one readable column.
        final columns = constraints.maxWidth >= 560 ? 2 : 1;
        final children = <Widget>[];
        for (var i = 0; i < rows.length; i += columns) {
          final cells = <Widget>[];
          for (var j = 0; j < columns; j++) {
            if (j > 0) cells.add(const SizedBox(width: AppSpace.sm));
            cells.add(
              Expanded(
                child: i + j < rows.length
                    ? _MetricRow(data: rows[i + j])
                    : const SizedBox.shrink(),
              ),
            );
          }
          if (children.isNotEmpty) {
            children.add(const SizedBox(height: AppSpace.sm));
          }
          children.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: cells,
              ),
            ),
          );
        }
        return Column(mainAxisSize: MainAxisSize.min, children: children);
      },
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.data});

  final _MetricData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final missing = data.isMissing;
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              data.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Flexible(
            child: Text(
              data.value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: missing ? scheme.onSurfaceVariant : scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionNote extends StatelessWidget {
  const _SectionNote({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(
            Icons.info_outline_rounded,
            size: 15,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: AppSpace.xs + 2),
        Expanded(
          child: Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              height: 1.35,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _ProtocolFactsCard extends StatelessWidget {
  const _ProtocolFactsCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: dark ? 0.4 : 0.6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const _ProtocolFact(
            icon: Icons.battery_charging_full_rounded,
            title: '彦阳 BMS',
            detail: '只读：仅用 FC03 读取寄存器，不发送写参数指令。',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
            child: Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          const _ProtocolFact(
            icon: Icons.memory_rounded,
            title: '凌博控制器 · AA55',
            detail: '只读：0x22 实时帧 + 0x20 标定帧。',
          ),
        ],
      ),
    );
  }
}

class _ProtocolFact extends StatelessWidget {
  const _ProtocolFact({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = theme.colorScheme.onPrimaryContainer;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 17, color: fg),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
              const SizedBox(height: AppSpace.xxs),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12.5,
                  height: 1.35,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Reassures the reader that only derived GPS values are shown. The service's
/// latitude/longitude are never touched by this sheet.
class _GpsPrivacyNote extends StatelessWidget {
  const _GpsPrivacyNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      '仅展示方向、海拔、速度与精度，不展示任何位置点。',
      style: theme.textTheme.bodySmall?.copyWith(
        fontSize: 12,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
