import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../cloud/zeeho_cloud_controller.dart';
import '../cloud/zeeho_models.dart';
import '../protocol/lingbo_protocol.dart';
import '../protocol/yanyang_protocol.dart';
import 'app_theme.dart';
import 'ble_widgets.dart';

/// Unified home dashboard: a round "instrument" hero gauge plus fused data from
/// the Yanyang BMS, the Lingbo controller and the ZEEHO cloud. All controls
/// live in the separate Settings tab.
class RidePage extends StatefulWidget {
  const RidePage({
    super.key,
    required this.ble,
    required this.cloud,
    this.onOpenSettings,
  });

  final EvBleController ble;
  final ZeehoCloudController cloud;
  final VoidCallback? onOpenSettings;

  @override
  State<RidePage> createState() => _RidePageState();
}

class _RidePageState extends State<RidePage> {
  EvBleController get ble => widget.ble;
  ZeehoCloudController get cloud => widget.cloud;

  @override
  void initState() {
    super.initState();
    ble.start();
  }

  Future<void> _refreshCloud() async {
    if (cloud.isBusy) return;
    await cloud.refreshAll();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[ble, cloud]),
          builder: (context, _) {
            final bmsOnline =
                ble.bmsPhase == LinkPhase.active ||
                ble.bmsPhase == LinkPhase.connected;
            final controllerOnline =
                ble.controllerPhase == LinkPhase.active ||
                ble.controllerPhase == LinkPhase.connected;
            final bms = bmsOnline ? ble.bmsReading : null;
            final controller = controllerOnline ? ble.controllerReading : null;
            final snap = cloud.home?.snapshot;
            final widgets = cloud.widgets;
            final battery = cloud.batteryInfo;

            // Fused hero values: live BMS/controller first, then cloud.
            final soc =
                bms?.socPercent?.toDouble() ??
                battery?.socPercent ??
                widgets?.socPercent ??
                snap?.soc;
            final rangeKm =
                battery?.rangeKm ?? widgets?.rangeKm ?? snap?.rangeKm;
            final voltage =
                bms?.packVoltageVolts ??
                controller?.busVoltageVolts ??
                battery?.voltageVolts ??
                widgets?.voltageVolts;
            final current =
                bms?.currentAmps ??
                controller?.busCurrentAmps ??
                battery?.currentAmps;
            final powerW = _powerWatts(
              bms: bms,
              controller: controller,
              battery: battery,
            );
            final hasCloud =
                cloud.isLoggedIn &&
                (snap != null || widgets != null || battery != null);
            final hasAnyData =
                bms != null || controller != null || hasCloud || soc != null;
            final vehicleName =
                snap?.vehicleName ??
                widgets?.vehicleName ??
                cloud.selectedVehicle?.vehicleName ??
                '我的车辆';
            final source = bms != null
                ? 'BMS 实时'
                : controller != null
                ? '控制器实时'
                : hasCloud
                ? '极核云端'
                : null;
            final chargeLabel = _chargeLabel(
              battery?.chargeStateText,
              battery?.charging ?? snap?.charging,
            );
            final lockLabel = _lockLabel(snap?.lockState);
            final statusParts = <String>[
              if (snap?.online != null) snap!.online! ? '在线' : '离线',
              ?lockLabel,
              ?chargeLabel,
            ];
            final subtitle = _dashboardSubtitle(
              bms: bms,
              controller: controller,
              hasCloud: hasCloud,
              snap: snap,
              widgets: widgets,
            );

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: [
                _buildHeader(context, subtitle),
                const SizedBox(height: 12),
                _HeroGaugeCard(
                  soc: soc,
                  rangeKm: rangeKm,
                  voltage: voltage,
                  current: current,
                  powerW: powerW,
                  vehicleName: vehicleName,
                  source: source,
                  online: snap?.online,
                  statusLine: statusParts.isEmpty
                      ? null
                      : statusParts.join('  ·  '),
                ),
                if (!hasAnyData) ...[
                  const SizedBox(height: 16),
                  _buildGetStartedCard(context),
                ] else ...[
                  SectionHeader(
                    title: '电池与保护板',
                    trailing: bms != null
                        ? const SourceBadge(
                            label: 'BMS 实时',
                            icon: Icons.bolt_rounded,
                          )
                        : (battery != null || widgets != null)
                        ? const SourceBadge(
                            label: '极核云端',
                            icon: Icons.cloud_outlined,
                            tone: SourceTone.neutral,
                          )
                        : null,
                  ),
                  if (bms != null)
                    BmsDashboardCard(reading: bms, deviceName: ble.bmsName)
                  else if (battery != null || widgets != null)
                    _CloudBatteryCard(
                      battery: battery,
                      widgets: widgets,
                      snap: snap,
                      updatedAt: snap?.updatedAt,
                    )
                  else
                    _buildMissingRow(
                      context,
                      icon: Icons.battery_alert_outlined,
                      title: '保护板未连接',
                      subtitle:
                          ble.bmsError ??
                          (ble.bmsWanted
                              ? '正在连接并等待数据…'
                              : '在「设置」中连接彦阳 BMS，或登录极核云端后显示云端电池数据。'),
                      isError: ble.bmsError != null,
                    ),
                  SectionHeader(
                    title: '驱动与控制器',
                    trailing: controller != null
                        ? const SourceBadge(
                            label: '凌博实时',
                            icon: Icons.bolt_rounded,
                          )
                        : null,
                  ),
                  if (controller != null)
                    ControllerDashboardCard(
                      reading: controller,
                      deviceName: ble.controllerName,
                    )
                  else
                    _buildMissingRow(
                      context,
                      icon: Icons.speed_rounded,
                      title: '控制器未连接',
                      subtitle:
                          ble.controllerError ??
                          (ble.controllerWanted
                              ? '正在连接并等待数据…'
                              : '在「设置」中选择凌博控制器并连接后，这里会显示 RPM、母线电压与温度。'),
                      isError: ble.controllerError != null,
                    ),
                  SectionHeader(
                    title: '车辆与极核云端',
                    trailing: cloud.isLoggedIn
                        ? const SourceBadge(
                            label: '极核云端',
                            icon: Icons.cloud_outlined,
                            tone: SourceTone.neutral,
                          )
                        : null,
                  ),
                  if (cloud.isLoggedIn)
                    _CloudVehicleCard(
                      snap: snap,
                      widgets: widgets,
                      lockLabel: lockLabel,
                      chargeLabel: chargeLabel,
                      errors: <String>[
                        if (cloud.sectionErrors['home'] != null) '车辆快照',
                        if (cloud.sectionErrors['widgets'] != null) '组件数据',
                        if (cloud.sectionErrors['battery'] != null) '电池数据',
                      ],
                    )
                  else
                    _buildMissingRow(
                      context,
                      icon: Icons.cloud_off_outlined,
                      title: '极核云端未登录',
                      subtitle: '在「设置」→「极核云端账号」用手机号登录后，这里会融合显示在线、锁、位置与总里程。',
                    ),
                ],
                const SizedBox(height: 18),
                Text(
                  '只读数据 · 蓝牙实时读数与极核云端数据在同一页融合显示',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, String subtitle) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 0, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '车况',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 13),
                ),
              ],
            ),
          ),
          if (cloud.isLoggedIn)
            IconButton(
              tooltip: '刷新极核云端',
              onPressed: cloud.isBusy ? null : _refreshCloud,
              style: IconButton.styleFrom(
                backgroundColor: theme.colorScheme.surface,
                fixedSize: const Size(42, 42),
              ),
              icon: cloud.isBusy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 21),
            ),
        ],
      ),
    );
  }

  Widget _buildGetStartedCard(BuildContext context) {
    final theme = Theme.of(context);
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('开始使用', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            '连接设备或登录极核云端后，这里会把保护板、控制器与云端数据融合在一起。',
            style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
          ),
          const SizedBox(height: 14),
          _OnboardingStep(
            number: '1',
            title: '连接并自动重连蓝牙',
            subtitle: '在「设置」中选择彦阳 BMS 与凌博控制器并输入一次 6 位密码；之后打开 App 会自动连接。',
          ),
          const SizedBox(height: 12),
          _OnboardingStep(
            number: '2',
            title: '登录极核云端',
            subtitle: '在「设置」→「极核云端账号」短信登录；可设置自动签到与云端数据刷新间隔。',
          ),
          const SizedBox(height: 12),
          _OnboardingStep(
            number: '3',
            title: '一页看全',
            subtitle: '圆环显示电量与续航；下方依次是保护板单体、控制器 RPM 与车辆的在线/锁/位置/总里程。',
          ),
          const SizedBox(height: 16),
          if (widget.onOpenSettings != null)
            FilledButton(
              onPressed: widget.onOpenSettings,
              child: const Text('前往设置'),
            ),
        ],
      ),
    );
  }

  Widget _buildMissingRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    bool isError = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 19, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    color: isError ? scheme.error : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (widget.onOpenSettings != null)
            TextButton(
              onPressed: widget.onOpenSettings,
              child: const Text('设置'),
            ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Hero round gauge
// -----------------------------------------------------------------------------

class _HeroGaugeCard extends StatelessWidget {
  const _HeroGaugeCard({
    required this.soc,
    required this.rangeKm,
    required this.voltage,
    required this.current,
    required this.powerW,
    required this.vehicleName,
    required this.source,
    required this.online,
    required this.statusLine,
  });

  final double? soc;
  final double? rangeKm;
  final double? voltage;
  final double? current;
  final double? powerW;
  final String vehicleName;
  final String? source;
  final bool? online;
  final String? statusLine;

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    final ringColor = (soc != null && soc! <= 15) ? kHeroWarning : kHeroAccent;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: const LinearGradient(
          colors: <Color>[kHeroStart, kHeroEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: light
            ? <BoxShadow>[
                BoxShadow(
                  color: kHeroStart.withValues(alpha: 0.22),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ]
            : null,
      ),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: online == false
                            ? Colors.white.withValues(alpha: 0.4)
                            : kHeroAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        vehicleName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: kHeroText,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (source != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        source!.contains('实时')
                            ? Icons.bolt_rounded
                            : Icons.cloud_outlined,
                        size: 12,
                        color: kHeroAccent,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        source!,
                        style: const TextStyle(
                          color: kHeroAccent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          _RoundGauge(soc: soc, rangeKm: rangeKm, color: ringColor),
          if (statusLine != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                statusLine!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: kHeroMuted,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          const SizedBox(height: 16),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _HeroMetric(
                  label: '电压',
                  value: voltage == null
                      ? '--'
                      : '${voltage!.toStringAsFixed(2)} V',
                ),
              ),
              _heroDivider(),
              Expanded(
                child: _HeroMetric(
                  label: '电流',
                  value: current == null
                      ? '--'
                      : '${current!.toStringAsFixed(2)} A',
                ),
              ),
              _heroDivider(),
              Expanded(
                child: _HeroMetric(label: '功率', value: _powerText(powerW)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroDivider() => Container(
    width: 1,
    height: 30,
    color: Colors.white.withValues(alpha: 0.10),
  );
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: kHeroMuted,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(
              color: kHeroText,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundGauge extends StatelessWidget {
  const _RoundGauge({
    required this.soc,
    required this.rangeKm,
    required this.color,
  });

  final double? soc;
  final double? rangeKm;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final progress = soc == null ? 0.0 : soc!.clamp(0, 100) / 100.0;
    final valueText = soc == null ? '--' : '${soc!.round()}';
    return SizedBox(
      width: 216,
      height: 216,
      child: CustomPaint(
        painter: _GaugePainter(progress: progress, color: color),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              RichText(
                text: TextSpan(
                  children: [
                    TextSpan(
                      text: valueText,
                      style: const TextStyle(
                        color: kHeroText,
                        fontSize: 60,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -2.0,
                        height: 1.0,
                        fontFeatures: <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    if (soc != null)
                      const TextSpan(
                        text: '%',
                        style: TextStyle(
                          color: kHeroMuted,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'SOC · 剩余电量',
                style: TextStyle(
                  color: kHeroMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                width: 42,
                height: 1,
                color: Colors.white.withValues(alpha: 0.14),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.route_rounded, size: 15, color: color),
                  const SizedBox(width: 5),
                  Text(
                    rangeKm == null ? '续航 --' : '续航 ${_fmt(rangeKm!, 0)} km',
                    style: const TextStyle(
                      color: kHeroText,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 14;

    // Subtle inner disc + fine outer ticks, like a round instrument cluster.
    canvas.drawCircle(
      center,
      radius - 14,
      Paint()..color = Colors.white.withValues(alpha: 0.035),
    );
    final tickPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.15)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 60; i++) {
      final angle = (i / 60) * 2 * math.pi - math.pi / 2;
      final major = i % 5 == 0;
      final outer = radius + 9;
      final inner = outer - (major ? 5.5 : 2.5);
      tickPaint.strokeWidth = major ? 1.5 : 1.0;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        center + direction * inner,
        center + direction * outer,
        tickPaint,
      );
    }

    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.10),
    );
    if (progress > 0.001) {
      final sweep = 2 * math.pi * progress.clamp(0.0, 1.0);
      canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 11
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
      final endAngle = -math.pi / 2 + sweep;
      final endpoint =
          center + Offset(math.cos(endAngle), math.sin(endAngle)) * radius;
      canvas.drawCircle(
        endpoint,
        3.2,
        Paint()..color = Colors.white.withValues(alpha: 0.95),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

// -----------------------------------------------------------------------------
// Battery / BMS
// -----------------------------------------------------------------------------

class BmsDashboardCard extends StatelessWidget {
  const BmsDashboardCard({super.key, required this.reading, this.deviceName});

  final YanyangBReading reading;
  final String? deviceName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cells = reading.cellVoltages.whereType<double>().toList(
      growable: false,
    );
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  deviceName ?? '彦阳 BMS',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                '更新 ${formatClock(reading.updatedAt)}',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '单体电压',
                      value: '${reading.cellCount} 串',
                      hint: _cellSummary(cells),
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: 'MOS 温度',
                      value: _tempText(reading.mosTemperatureC),
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '健康度 SOH',
                      value: reading.sohPercent == null
                          ? '--'
                          : '${reading.sohPercent} %',
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '循环次数',
                      value: reading.cycles == null
                          ? '--'
                          : '${reading.cycles} 次',
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '设计 / 剩余容量',
                      value:
                          '${_ahText(reading.designCapacityAh)} / ${_ahText(reading.remainingCapacityAh)} Ah',
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '告警字',
                      value: reading.alarmBits == 0
                          ? '无'
                          : '0x${reading.alarmBits.toRadixString(16).toUpperCase()}',
                      valueColor: reading.alarmBits == 0 ? null : scheme.error,
                    ),
                  ),
                ],
              );
            },
          ),
          if (cells.isNotEmpty) ...[
            const SizedBox(height: 16),
            _CellVoltageChart(cells: cells),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                '${reading.operatingStateLabel} · 电流 ${reading.currentAmps.toStringAsFixed(2)} A',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
              ),
              const Spacer(),
              Text(
                'B 代只读解析',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CloudBatteryCard extends StatelessWidget {
  const _CloudBatteryCard({
    required this.battery,
    required this.widgets,
    required this.snap,
    required this.updatedAt,
  });

  final ZeehoBatteryInfo? battery;
  final ZeehoVehicleWidgets? widgets;
  final ZeehoVehicleSnapshot? snap;
  final DateTime? updatedAt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final b = battery;
    final soc = b?.socPercent ?? widgets?.socPercent ?? snap?.soc;
    final voltage = b?.voltageVolts ?? widgets?.voltageVolts;
    final rangeKm = b?.rangeKm ?? widgets?.rangeKm ?? snap?.rangeKm;
    final chargeLabel = _chargeLabel(
      b?.chargeStateText,
      b?.charging ?? snap?.charging,
    );
    final tiles = <({String label, String value})>[
      (label: '电池电量', value: soc == null ? '--' : '${_fmt(soc, 0)} %'),
      (label: '充电状态', value: chargeLabel ?? '--'),
      (
        label: '电压',
        value: voltage == null ? '--' : '${voltage.toStringAsFixed(1)} V',
      ),
      (
        label: '电流',
        value: b?.currentAmps == null
            ? '--'
            : '${b!.currentAmps!.toStringAsFixed(2)} A',
      ),
      (label: '电池温度', value: _tempText(b?.batteryTempC)),
      (label: '续航', value: rangeKm == null ? '--' : '${_fmt(rangeKm, 0)} km'),
      (label: '今日用电', value: _kwhText(b?.powerUseToday)),
      (label: '本月用电', value: _kwhText(b?.powerUseMonth)),
      (label: '本月充电量', value: _kwhText(b?.powerChargeMonth)),
      (
        label: '充电次数',
        value: b?.chargeCount == null ? '--' : '${b!.chargeCount} 次',
      ),
    ];
    final updated = updatedAt;
    final timeText = updated == null ? '' : ' · ${_fmtCloudTime(updated)}';
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '云端电池与充电',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                '极核云端$timeText',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = (constraints.maxWidth - 16) / 3;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final tile in tiles)
                    SizedBox(
                      width: tileWidth,
                      child: MetricTile(label: tile.label, value: tile.value),
                    ),
                ],
              );
            },
          ),
          if (b == null) ...[
            const SizedBox(height: 10),
            Text(
              '极核云端暂未返回充电细项，仅显示电量、电压与续航。',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CellVoltageChart extends StatelessWidget {
  const _CellVoltageChart({required this.cells});

  final List<double> cells;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final minV = cells.reduce(math.min);
    final maxV = cells.reduce(math.max);
    final range = maxV - minV;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '单体电压分布',
              style: theme.textTheme.titleSmall?.copyWith(fontSize: 14),
            ),
            const Spacer(),
            Text(
              '${cells.length} 个采样',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 48,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final v in cells)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: FractionallySizedBox(
                      alignment: Alignment.bottomCenter,
                      heightFactor: range <= 0.000001
                          ? 1.0
                          : (0.25 + (v - minV) / range * 0.75).clamp(0.25, 1.0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: v == minV
                              ? scheme.tertiary
                              : (v == maxV
                                    ? scheme.primary
                                    : scheme.primary.withValues(alpha: 0.45)),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(
              '最低 ${minV.toStringAsFixed(3)} V',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
            const Spacer(),
            Text(
              '最高 ${maxV.toStringAsFixed(3)} V',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
            ),
          ],
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Controller
// -----------------------------------------------------------------------------

class ControllerDashboardCard extends StatelessWidget {
  const ControllerDashboardCard({
    super.key,
    required this.reading,
    this.deviceName,
  });

  final LingboRealtimeReading reading;
  final String? deviceName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fault = reading.faultBits;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  deviceName ?? '凌博控制器',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                '更新 ${formatClock(reading.updatedAt)}',
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${reading.rpm}',
                  style: TextStyle(
                    fontSize: 54,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1.5,
                    height: 1.0,
                    color: scheme.onSurface,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: Text(
                    'RPM',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '电机转速 · 仅显示转速，不做时速换算',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '母线电压',
                      value: reading.busVoltageVolts == null
                          ? '--'
                          : '${reading.busVoltageVolts!.toStringAsFixed(2)} V',
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '母线电流',
                      value: reading.busCurrentAmps == null
                          ? '--'
                          : '${reading.busCurrentAmps!.toStringAsFixed(2)} A',
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '控制器温度',
                      value: _tempText(reading.controllerTemperatureC),
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '电机温度',
                      value: _tempText(reading.motorTemperatureC),
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '挡位',
                      value: reading.gear == null ? '--' : '${reading.gear}',
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: MetricTile(
                      label: '故障位',
                      value: fault == 0
                          ? '无'
                          : '0x${fault.toRadixString(16).toUpperCase()}',
                      valueColor: fault == 0 ? null : scheme.error,
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Text(
            '只读查询 0x20 / 0x22 · 未写入任何参数',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Cloud vehicle section
// -----------------------------------------------------------------------------

class _CloudVehicleCard extends StatelessWidget {
  const _CloudVehicleCard({
    required this.snap,
    required this.widgets,
    required this.lockLabel,
    required this.chargeLabel,
    required this.errors,
  });

  final ZeehoVehicleSnapshot? snap;
  final ZeehoVehicleWidgets? widgets;
  final String? lockLabel;
  final String? chargeLabel;
  final List<String> errors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final address = widgets?.address?.trim();
    final hasAddress = address != null && address.isNotEmpty;
    final lat = widgets?.latitude ?? snap?.latitude;
    final lng = widgets?.longitude ?? snap?.longitude;
    final coords = (lat == null || lng == null)
        ? null
        : '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
    final location = hasAddress ? address : (coords ?? '--');
    final online = snap?.online;
    final onlineText = online == null ? '--' : (online ? '在线' : '离线');
    final mileage = snap?.mileageKm == null
        ? '--'
        : '${_fmt(snap!.mileageKm!, 1)} km';
    final updated = snap?.updatedAt == null
        ? '--'
        : _fmtCloudDateTime(snap!.updatedAt!);

    final rows = <({IconData icon, String label, String value, Color? color})>[
      (
        icon: Icons.wifi_rounded,
        label: '在线状态',
        value: onlineText,
        color: online == true ? scheme.primary : null,
      ),
      (
        icon: Icons.lock_outline_rounded,
        label: '锁状态',
        value: lockLabel ?? '--',
        color: null,
      ),
      (
        icon: Icons.battery_charging_full_rounded,
        label: '充电状态',
        value: chargeLabel ?? '--',
        color: (chargeLabel == '充电中') ? scheme.primary : null,
      ),
      (icon: Icons.route_rounded, label: '总里程', value: mileage, color: null),
      (
        icon: Icons.location_on_outlined,
        label: '位置',
        value: location,
        color: null,
      ),
      (icon: Icons.update_rounded, label: '数据时间', value: updated, color: null),
    ];
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 29,
                color: scheme.outlineVariant.withValues(alpha: 0.7),
              ),
            _CloudInfoRow(
              icon: rows[i].icon,
              label: rows[i].label,
              value: rows[i].value,
              valueColor: rows[i].color,
            ),
          ],
          if (errors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                '部分云端数据读取失败：${errors.join('、')}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  color: scheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CloudInfoRow extends StatelessWidget {
  const _CloudInfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 19, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(width: 10),
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: valueColor ?? scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OnboardingStep extends StatelessWidget {
  const _OnboardingStep({
    required this.number,
    required this.title,
    required this.subtitle,
  });

  final String number;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Text(
            number,
            style: TextStyle(
              color: scheme.onPrimaryContainer,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Helpers
// -----------------------------------------------------------------------------

double? _powerWatts({
  YanyangBReading? bms,
  LingboRealtimeReading? controller,
  ZeehoBatteryInfo? battery,
}) {
  if (bms != null) return bms.packVoltageVolts * bms.currentAmps;
  if (controller != null &&
      controller.busVoltageVolts != null &&
      controller.busCurrentAmps != null) {
    return controller.busVoltageVolts! * controller.busCurrentAmps!;
  }
  if (battery != null &&
      battery.voltageVolts != null &&
      battery.currentAmps != null) {
    return battery.voltageVolts! * battery.currentAmps!;
  }
  return null;
}

String _powerText(double? watts) {
  if (watts == null) return '--';
  if (watts.abs() >= 1000) {
    return '${(watts / 1000).toStringAsFixed(2)} kW';
  }
  return '${watts.round()} W';
}

String _dashboardSubtitle({
  YanyangBReading? bms,
  LingboRealtimeReading? controller,
  required bool hasCloud,
  ZeehoVehicleSnapshot? snap,
  ZeehoVehicleWidgets? widgets,
}) {
  if (bms != null || controller != null) {
    final at = bms?.updatedAt ?? controller!.updatedAt;
    return '实时数据 · 更新 ${formatClock(at)}';
  }
  if (hasCloud) {
    final at = snap?.updatedAt ?? widgets?.locationTime;
    if (at != null) return '极核云端 · 数据时间 ${_fmtCloudTime(at)}';
    return '极核云端 · 已连接';
  }
  return '连接设备或登录极核云端后显示数据';
}

String _fmt(double value, int digits) {
  final text = value.toStringAsFixed(digits);
  if (!text.contains('.')) return text;
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

String _tempText(double? value) {
  if (value == null) return '--';
  return '${value.toStringAsFixed(0)} °C';
}

String _ahText(double? value) {
  if (value == null) return '--';
  return value.toStringAsFixed(1);
}

String _kwhText(double? value) {
  if (value == null) return '--';
  return '${_fmt(value, 2)} kWh';
}

String _cellSummary(List<double> cells) {
  if (cells.isEmpty) return '单体不可用';
  final sorted = [...cells]..sort();
  final minV = sorted.first;
  final maxV = sorted.last;
  return '${minV.toStringAsFixed(3)}–${maxV.toStringAsFixed(3)} V · 压差 ${((maxV - minV) * 1000).round()} mV';
}

String _fmtCloudDateTime(DateTime time) {
  final local = time.toLocal();
  final now = DateTime.now();
  final sameDay =
      local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  String two(int n) => n.toString().padLeft(2, '0');
  if (sameDay) return '${two(local.hour)}:${two(local.minute)}';
  return '${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

String _fmtCloudTime(DateTime time) {
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final now = DateTime.now();
  final sameDay =
      local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  return sameDay
      ? '${two(local.hour)}:${two(local.minute)}'
      : '${two(local.month)}-${two(local.day)} ${two(local.hour)}:${two(local.minute)}';
}

String? _chargeLabel(String? stateText, bool? charging) {
  final text = stateText?.trim();
  if (text != null && text.isNotEmpty) return text;
  if (charging == null) return null;
  return charging ? '充电中' : '未充电';
}

String? _lockLabel(Object? lockState) {
  if (lockState == null) return null;
  final text = lockState.toString().trim();
  if (text == '1') return '已锁';
  if (text == '0') return '未锁';
  if (text.isEmpty || text == 'null') return null;
  return text;
}
