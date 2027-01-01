import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../protocol/lingbo_protocol.dart';
import '../protocol/yanyang_protocol.dart';
import '../ui/app_theme.dart';
import '../ui/ride_page.dart' show LiveReadingsCard;
import 'car_metrics.dart';

/// Offline Android car dashboard.
///
/// This page intentionally knows nothing about the cloud: its only inputs are
/// the two BLE controllers and the local wheel-calibration preference. It
/// renders a portrait one-screen instrument or a horizontal car layout, both
/// from the same live readings.
class CarDashboardPage extends StatelessWidget {
  const CarDashboardPage({
    super.key,
    required this.ble,
    required this.wheelCircumferenceMm,
    this.onOpenSettings,
  });

  final EvBleController ble;
  final ValueListenable<int> wheelCircumferenceMm;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([ble, wheelCircumferenceMm]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          final landscape = constraints.maxWidth > constraints.maxHeight;
          return landscape
              ? _buildLandscape(context, constraints)
              : _buildPortrait(context, constraints);
        },
      ),
    );
  }

  Widget _buildPortrait(BuildContext context, BoxConstraints constraints) {
    final v = _ViewData.from(ble, wheelCircumferenceMm.value);
    final minHeight = math.max(0.0, constraints.maxHeight - 12);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppScreenTitle(title: '车况', subtitle: v.subtitle),
            const SizedBox(height: AppSpace.sm),
            _CarHeroCard(data: v, landscape: false),
            const SizedBox(height: AppSpace.md),
            if (v.hasVehicle)
              v.liveCard()
            else
              _CarEmptyCard(onOpenSettings: onOpenSettings),
            const SizedBox(height: AppSpace.md),
            const _CarFooter(),
          ],
        ),
      ),
    );
  }

  Widget _buildLandscape(BuildContext context, BoxConstraints constraints) {
    final v = _ViewData.from(ble, wheelCircumferenceMm.value);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.md,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '车况',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  v.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontSize: 12.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: 11,
                  child: _CarHeroCard(data: v, landscape: true),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  flex: 12,
                  child: v.hasVehicle
                      ? Align(
                          alignment: Alignment.center,
                          child: SingleChildScrollView(child: v.liveCard()),
                        )
                      : _CarEmptyCard(onOpenSettings: onOpenSettings),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          const _CarFooter(),
        ],
      ),
    );
  }
}

class _ViewData {
  const _ViewData({
    required this.bms,
    required this.controller,
    required this.bmsPhase,
    required this.controllerPhase,
    required this.bmsName,
    required this.controllerName,
    required this.speedKmh,
    required this.powerWatts,
    required this.socPercent,
    required this.rangeKm,
    required this.hasSavedOrLive,
  });

  factory _ViewData.from(EvBleController ble, int wheelCircumferenceMm) {
    final bmsOnline =
        ble.bmsPhase == LinkPhase.active || ble.bmsPhase == LinkPhase.connected;
    final controllerOnline =
        ble.controllerPhase == LinkPhase.active ||
        ble.controllerPhase == LinkPhase.connected;
    final bms = bmsOnline ? ble.bmsReading : null;
    final controller = controllerOnline ? ble.controllerReading : null;
    final hasSavedOrLive =
        bms != null ||
        controller != null ||
        ble.bmsWanted ||
        ble.controllerWanted ||
        ble.bmsId != null ||
        ble.controllerId != null;
    return _ViewData(
      bms: bms,
      controller: controller,
      bmsPhase: ble.bmsPhase,
      controllerPhase: ble.controllerPhase,
      bmsName: ble.bmsName,
      controllerName: ble.controllerName,
      speedKmh: carSpeedKmh(
        rpm: controller?.rpm,
        wheelCircumferenceMm: wheelCircumferenceMm,
      ),
      powerWatts: carPowerWatts(bms: bms, controller: controller),
      socPercent: bms?.socPercent,
      rangeKm: carEstimatedRangeKm(
        socPercent: bms?.socPercent,
        packVoltageVolts: bms?.packVoltageVolts,
        designCapacityAh: bms?.designCapacityAh,
      ),
      hasSavedOrLive: hasSavedOrLive,
    );
  }

  final YanyangBReading? bms;
  final LingboRealtimeReading? controller;
  final LinkPhase bmsPhase;
  final LinkPhase controllerPhase;
  final String? bmsName;
  final String? controllerName;
  final double? speedKmh;
  final double? powerWatts;
  final int? socPercent;
  final double? rangeKm;
  final bool hasSavedOrLive;

  bool get hasVehicle => hasSavedOrLive;

  String get bmsStatus =>
      bms != null ? '实时' : (bmsPhase == LinkPhase.connecting ? '连接中' : '未连接');

  String get controllerStatus => controller != null
      ? '实时'
      : (controllerPhase == LinkPhase.connecting ? '连接中' : '未连接');

  String get _linkStatus {
    if (bms != null && controller != null) return '双链路实时';
    if (bms != null) return '保护板实时';
    if (controller != null) return '控制器实时';
    if (bmsPhase == LinkPhase.connecting ||
        controllerPhase == LinkPhase.connecting) {
      return '正在连接';
    }
    if (hasSavedOrLive) return '等待连接';
    return '离线车机';
  }

  String get subtitle {
    final updated = <DateTime>[
      if (bms != null) bms!.updatedAt,
      if (controller != null) controller!.updatedAt,
    ]..sort();
    if (updated.isNotEmpty) {
      final t = updated.last.toLocal();
      String two(int n) => n.toString().padLeft(2, '0');
      return '本地实时 · 更新 ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    }
    return hasSavedOrLive ? '本地车机 · 等待蓝牙数据' : '离线车机 · 只读本地数据';
  }

  String get rangeSource => rangeKm == null ? '数据不足' : '按默认电耗';

  LiveReadingsCard liveCard() => LiveReadingsCard(
    bms: bms,
    controller: controller,
    bmsName: bmsName,
    controllerName: controllerName,
    bmsStatus: bmsStatus,
    controllerStatus: controllerStatus,
  );

  String get statusLabel => _linkStatus;
}

class _CarHeroCard extends StatelessWidget {
  const _CarHeroCard({required this.data, required this.landscape});

  final _ViewData data;
  final bool landscape;

  @override
  Widget build(BuildContext context) {
    final soc = data.socPercent;
    final socFraction = soc == null ? null : (soc.clamp(0, 100) / 100.0);
    final socColor = (soc != null && soc <= 20) ? kHeroWarning : kHeroAccent;
    final speedText = carSpeedText(data.speedKmh);
    final speedLabel = speedText == '--' ? '时速未知' : '时速 $speedText 公里每小时';
    final speedBlock = Semantics(
      label: speedLabel,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '时速',
            style: const TextStyle(
              color: kHeroMuted,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    speedText,
                    style: TextStyle(
                      color: kHeroText,
                      fontSize: landscape ? 58 : 68,
                      height: 0.95,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -2,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'km/h',
                  style: TextStyle(
                    color: kHeroMuted,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
    final ring = _SocRing(
      fraction: socFraction,
      color: socColor,
      size: landscape ? 94 : 112,
      label: soc == null ? '--' : '${soc.clamp(0, 100)}%',
    );
    final speedRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(child: speedBlock),
        const SizedBox(width: 10),
        ring,
      ],
    );
    return Container(
      padding: EdgeInsets.fromLTRB(
        landscape ? 14 : 18,
        landscape ? 12 : 16,
        landscape ? 12 : 18,
        landscape ? 12 : 14,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[kHeroStart, kHeroEnd],
        ),
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: landscape ? MainAxisSize.max : MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: kHeroText.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: kHeroText.withValues(alpha: 0.16),
                    width: 0.7,
                  ),
                ),
                child: const Text(
                  '纯本地 · 无云端',
                  style: TextStyle(
                    color: kHeroText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                data.statusLabel,
                style: const TextStyle(
                  color: kHeroMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          SizedBox(height: landscape ? 4 : 8),
          if (landscape) Expanded(child: speedRow) else speedRow,
          SizedBox(height: landscape ? 2 : 6),
          Row(
            children: [
              Expanded(
                child: _HeroMetric(
                  label: '实时功率',
                  value: carPowerText(data.powerWatts),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: _HeroMetric(
                  label: '预计续航',
                  value: carRangeText(data.rangeKm),
                  hint: data.rangeSource,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({required this.label, required this.value, this.hint});

  final String label;
  final String value;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: kHeroMuted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: kHeroText,
            fontSize: 24,
            height: 1.1,
            fontWeight: FontWeight.w800,
            fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
        if (hint != null)
          Text(
            hint!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: kHeroMuted,
              fontSize: 10.5,
              fontWeight: FontWeight.w500,
            ),
          ),
      ],
    );
  }
}

class _SocRing extends StatelessWidget {
  const _SocRing({
    required this.fraction,
    required this.color,
    required this.size,
    required this.label,
  });

  final double? fraction;
  final Color color;
  final double size;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label == '--' ? '电量未知' : '电量 $label',
      excludeSemantics: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _SocRingPainter(fraction: fraction, color: color),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: kHeroText,
                    fontSize: size >= 100 ? 25 : 21,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'SOC',
                  style: TextStyle(
                    color: kHeroMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SocRingPainter extends CustomPainter {
  const _SocRingPainter({required this.fraction, required this.color});

  final double? fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 8.0;
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - stroke) / 2;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = kHeroText.withValues(alpha: 0.14);
    canvas.drawCircle(center, radius, track);
    final f = fraction;
    if (f == null) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * f.clamp(0.0, 1.0),
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(covariant _SocRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction || oldDelegate.color != color;
}

class _CarEmptyCard extends StatelessWidget {
  const _CarEmptyCard({this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.link_rounded, color: scheme.primary, size: 20),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  '连接车辆',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '在设置里选择彦阳保护板和凌博控制器。仪表数据只来自车辆蓝牙，不接极核云端。',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
              label: const Text('前往设置'),
            ),
          ),
        ],
      ),
    );
  }
}

class _CarFooter extends StatelessWidget {
  const _CarFooter();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.lock_outline_rounded,
          size: 13,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 5),
        Text(
          '纯本地 · 只读数据 · 无云端',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(fontSize: 11.5),
        ),
      ],
    );
  }
}
