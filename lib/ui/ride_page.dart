import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble/ev_ble_controller.dart';
import '../cloud/consumption_learner.dart';
import '../cloud/range_estimator.dart';
import '../cloud/zeeho_cloud_controller.dart';
import '../cloud/zeeho_models.dart';
import '../protocol/lingbo_protocol.dart';
import '../protocol/yanyang_protocol.dart';
import 'app_theme.dart';
import 'ble_widgets.dart';

/// Single-screen dashboard.
///
/// Information hierarchy (top to bottom):
/// 1. a compact round-screen hero: SOC ring, status, power and *estimated*
///    remaining range (derived from real riding consumption, never from the
///    cloud's remaining-range figure);
/// 2. one fused live card: Yanyang BMS on the left, Lingbo controller on the
///    right — key readings only (voltage / delta / temperature; bus voltage /
///    bus current / phase current / temperature);
/// 3. one slim cloud strip: odometer and location.
///
/// All controls live in the separate Settings tab.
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

/// Design capacity of this vehicle's Yanyang YY-BCU14 24S150A pack (Ah),
/// observed in live readings. Only used as a fallback until a live design
/// capacity is read (which is then remembered in preferences).
const double kFallbackPackCapacityAh = 78.0;

class _RidePageState extends State<RidePage> {
  static const String _kLearnTotalWh = 'range_learn_total_wh';
  static const String _kLearnTotalKm = 'range_learn_total_km';
  static const String _kLearnDay = 'range_learn_day';
  static const String _kLearnDayCloudKm = 'range_learn_day_cloud_km';
  static const String _kLearnDayMeasuredWh = 'range_learn_day_measured_wh';

  ConsumptionLearning _learning = const ConsumptionLearning();
  bool _learningLoaded = false;

  EvBleController get ble => widget.ble;
  ZeehoCloudController get cloud => widget.cloud;

  @override
  void initState() {
    super.initState();
    ble.start();
    ble.addListener(_onInputsChanged);
    cloud.addListener(_onInputsChanged);
    _loadLearning();
  }

  @override
  void dispose() {
    ble.removeListener(_onInputsChanged);
    cloud.removeListener(_onInputsChanged);
    super.dispose();
  }

  void _onInputsChanged() {
    if (!mounted) return;
    _observeLearning();
  }

  /// Loads the running, self-correction consumption average and its day
  /// snapshot (persisted by [_persistLearning]).
  Future<void> _loadLearning() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _learning = ConsumptionLearning(
        totalWh: prefs.getDouble(_kLearnTotalWh) ?? 0,
        totalKm: prefs.getDouble(_kLearnTotalKm) ?? 0,
        dayKey: prefs.getString(_kLearnDay),
        dayCloudKm: prefs.getDouble(_kLearnDayCloudKm),
        dayMeasuredWh: prefs.getDouble(_kLearnDayMeasuredWh) ?? 0,
      );
    } catch (_) {
      // Keep the in-memory default when storage is unavailable.
    }
    _learningLoaded = true;
    if (mounted) setState(() {});
    _observeLearning();
  }

  /// Pairs the app-measured BMS energy with cloud distance increments.
  void _observeLearning() {
    if (!_learningLoaded) return;
    final now = DateTime.now();
    final dayKey = '${now.year}-${now.month}-${now.day}';
    final next = observeConsumption(
      _learning,
      dayKey: dayKey,
      measuredWhToday: ble.todayMeasuredEnergyWh,
      cloudKmToday: cloud.rideSummary?.todayMileageKm,
    );
    if (identical(next, _learning)) return;
    if (mounted) setState(() => _learning = next);
    _persistLearning(next);
  }

  Future<void> _persistLearning(ConsumptionLearning state) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_kLearnTotalWh, state.totalWh);
      await prefs.setDouble(_kLearnTotalKm, state.totalKm);
      final dayKey = state.dayKey;
      if (dayKey != null) await prefs.setString(_kLearnDay, dayKey);
      final dayKm = state.dayCloudKm;
      if (dayKm != null) await prefs.setDouble(_kLearnDayCloudKm, dayKm);
      await prefs.setDouble(_kLearnDayMeasuredWh, state.dayMeasuredWh);
    } catch (_) {
      // Learning persistence is best effort.
    }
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

            final soc =
                bms?.socPercent?.toDouble() ??
                battery?.socPercent ??
                widgets?.socPercent ??
                snap?.soc;
            final powerW = powerWatts(
              bms: bms,
              controller: controller,
              battery: battery,
            );
            // The vehicle itself has no power readout; with live BLE data the
            // hero shows power computed as voltage × current.
            final powerLabel = (bms != null || controller != null)
                ? '实时功率'
                : '功率';

            // Estimated remaining range from real riding consumption. The
            // cloud's "remaining range" figure is deliberately not used.
            final rangeCapacityAh =
                bms?.designCapacityAh ??
                ble.lastKnownDesignCapacityAh ??
                kFallbackPackCapacityAh;
            final rangeVoltage =
                bms?.packVoltageVolts ??
                battery?.voltageVolts ??
                widgets?.voltageVolts ??
                controller?.busVoltageVolts;
            final cloudRange = estimateRange(
              socPercent: soc,
              packVoltageVolts: rangeVoltage,
              designCapacityAh: rangeCapacityAh,
              batteryInfo: battery,
              rideSummary: cloud.rideSummary,
              monthRide: cloud.monthRide,
            );
            final remainingKwh = remainingEnergyKwh(
              socPercent: soc,
              packVoltageVolts: rangeVoltage,
              designCapacityAh: rangeCapacityAh,
            );
            double? rangeValue;
            String rangeHint;
            if (cloudRange != null) {
              rangeValue = cloudRange.remainingKm;
              rangeHint = '按${cloudRange.basis}电耗';
            } else if (remainingKwh != null) {
              // This vehicle's cloud reports 0 kWh for its energy fields, so
              // fall back to consumption measured by the phone itself (BMS
              // voltage × current over cloud distance). Until enough riding
              // has been measured, use the conservative prior.
              final learned = _learning.learnedWhPerKm;
              final whPerKm = learned ?? kDefaultWhPerKm;
              rangeValue = remainingKwh / (whPerKm / 1000.0);
              rangeHint = learned != null ? '按实测电耗' : '按默认电耗';
            } else {
              rangeHint = (soc == null && cloud.isLoggedIn && cloud.isBusy)
                  ? '加载中'
                  : '数据不足';
            }
            final rangeKm = rangeKmFromEstimate(rangeValue);

            final hasCloud =
                cloud.isLoggedIn &&
                (snap != null || widgets != null || battery != null);
            final hasAnyData =
                bms != null || controller != null || hasCloud || soc != null;
            // Once the account is connected or a device has been selected,
            // show the dashboard frame (with placeholders) instead of the
            // onboarding card while data is still arriving. The onboarding
            // card is only for a genuinely empty, logged-out first launch.
            final showDashboard =
                hasAnyData ||
                cloud.isLoggedIn ||
                ble.bmsWanted ||
                ble.controllerWanted;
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
              cloudLoggedIn: cloud.isLoggedIn,
              cloudBusy: cloud.isBusy,
            );
            final bmsStatus = _liveStatus(
              live: bms != null,
              wanted: ble.bmsWanted,
              error: ble.bmsError,
            );
            final controllerStatus = _liveStatus(
              live: controller != null,
              wanted: ble.controllerWanted,
              error: ble.controllerError,
            );

            // One screen on a 6.1" iPhone: the data groups keep their
            // natural height and the footnote is anchored to the bottom of
            // the viewport, so extra room reads as a deliberate footer gap
            // instead of unused space below a floating block. On shorter
            // screens the same column scrolls (Spacer collapses to zero).
            return LayoutBuilder(
              builder: (context, viewport) {
                const verticalPadding = AppSpace.xs + AppSpace.sm;
                final minHeight = math.max(
                  0.0,
                  viewport.maxHeight - verticalPadding,
                );
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.xs,
                    AppSpace.lg,
                    AppSpace.sm,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minHeight),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildHeader(context, subtitle),
                          const SizedBox(height: AppSpace.md),
                          _HeroGaugeCard(
                            soc: soc,
                            powerW: powerW,
                            powerLabel: powerLabel,
                            rangeText: rangeKm == null ? '--' : '$rangeKm km',
                            rangeHint: rangeHint,
                            vehicleName: vehicleName,
                            source: source,
                            online: snap?.online,
                            statusLine: statusParts.isEmpty
                                ? null
                                : statusParts.join('  ·  '),
                          ),
                          const SizedBox(height: AppSpace.lg),
                          if (!showDashboard)
                            _buildGetStartedCard(context)
                          else ...[
                            const Spacer(),
                            LiveReadingsCard(
                              bms: bms,
                              controller: controller,
                              bmsName: ble.bmsName,
                              controllerName: ble.controllerName,
                              bmsStatus: bmsStatus,
                              controllerStatus: controllerStatus,
                            ),
                            const SizedBox(height: AppSpace.lg),
                            const Spacer(),
                            CloudSummaryCard(
                              loggedIn: cloud.isLoggedIn,
                              snap: snap,
                              widgets: widgets,
                              errors: <String>[
                                if (cloud.sectionErrors['home'] != null) '车辆快照',
                                if (cloud.sectionErrors['widgets'] != null)
                                  '组件数据',
                                if (cloud.sectionErrors['battery'] != null)
                                  '电池数据',
                              ],
                            ),
                            const Spacer(),
                          ],
                          if (!showDashboard) const Spacer(),
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpace.xl),
                            child: Text(
                              '只读数据 · 预计续航按骑行电耗估算，仅供参考',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, String subtitle) {
    final theme = Theme.of(context);
    return AppScreenTitle(
      title: '车况',
      subtitle: subtitle,
      trailing: cloud.isLoggedIn
          ? IconButton(
              tooltip: '刷新极核云端',
              onPressed: cloud.isBusy ? null : _refreshCloud,
              style: IconButton.styleFrom(
                backgroundColor: theme.colorScheme.surface,
                fixedSize: const Size(44, 44),
                minimumSize: const Size(44, 44),
              ),
              icon: cloud.isBusy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 21),
            )
          : null,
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
            '两步完成设置；之后打开 App 会自动连接设备并刷新云端数据。',
            style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
          ),
          const SizedBox(height: AppSpace.sm),
          _SetupHintRow(
            icon: Icons.bluetooth,
            title: '蓝牙设备',
            subtitle: '选择彦阳保护板与凌博控制器，保存 6 位密码',
            onTap: widget.onOpenSettings,
          ),
          const SizedBox(height: AppSpace.xs),
          _SetupHintRow(
            icon: Icons.cloud_outlined,
            title: '极核云端账号',
            subtitle: '手机号登录，自动签到并查看云端数据',
            onTap: widget.onOpenSettings,
          ),
          const SizedBox(height: AppSpace.md),
          if (widget.onOpenSettings != null)
            FilledButton(
              onPressed: widget.onOpenSettings,
              child: const Text('前往设置'),
            ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Compact round-screen hero
// -----------------------------------------------------------------------------

class _HeroGaugeCard extends StatelessWidget {
  const _HeroGaugeCard({
    required this.soc,
    required this.powerW,
    required this.powerLabel,
    required this.rangeText,
    required this.rangeHint,
    required this.vehicleName,
    required this.source,
    required this.online,
    required this.statusLine,
  });

  final double? soc;
  final double? powerW;
  final String powerLabel;
  final String rangeText;
  final String rangeHint;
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
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          colors: <Color>[kHeroStart, kHeroEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: light
            ? <BoxShadow>[
                BoxShadow(
                  color: kHeroStart.withValues(alpha: 0.18),
                  blurRadius: 22,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        children: [
          Row(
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
              Expanded(
                child: Text(
                  vehicleName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kHeroText,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.1,
                  ),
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
                        size: 13,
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
          const SizedBox(height: 12),
          Row(
            children: [
              _RoundGauge(soc: soc, color: ringColor, size: 144),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (statusLine != null) ...[
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          statusLine!,
                          maxLines: 1,
                          style: const TextStyle(
                            color: kHeroMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _HeroMetric(
                            label: powerLabel,
                            value: _powerText(powerW),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _HeroMetric(
                            label: '预计续航',
                            value: rangeText,
                            hint: rangeHint,
                          ),
                        ),
                      ],
                    ),
                  ],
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
          maxLines: 1,
          style: const TextStyle(
            color: kHeroMuted,
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              color: kHeroText,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
        if (hint != null) ...[
          const SizedBox(height: 2),
          Text(
            hint!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: kHeroMuted,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }
}

class _RoundGauge extends StatelessWidget {
  const _RoundGauge({required this.soc, required this.color, this.size = 144});

  final double? soc;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final progress = soc == null ? 0.0 : soc!.clamp(0, 100) / 100.0;
    final valueText = soc == null ? '--' : '${soc!.round()}';
    return SizedBox(
      width: size,
      height: size,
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
                        fontSize: 36,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1.0,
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
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 1),
              const Text(
                'SOC',
                style: TextStyle(
                  color: kHeroMuted,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                ),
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

    // Subtle inner disc + fine outer ticks, like a small round instrument.
    canvas.drawCircle(
      center,
      radius - 12,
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
        3.0,
        Paint()..color = Colors.white.withValues(alpha: 0.95),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

// -----------------------------------------------------------------------------
// Fused live card: Yanyang BMS + Lingbo controller side by side
// -----------------------------------------------------------------------------

/// One compact card holding the key live readings of both Bluetooth devices.
///
/// Left column (Yanyang BMS): pack voltage, cell delta, MOS temperature.
/// Right column (Lingbo controller): bus voltage, bus current, phase current
/// (inferred), controller temperature. The remaining details (cell chart, SOH,
/// cycles, capacities, RPM, motor temperature, gear, fault bits) stay in the
/// protocol/diagnostics layer and are not repeated on the dashboard.
class LiveReadingsCard extends StatelessWidget {
  const LiveReadingsCard({
    super.key,
    required this.bms,
    required this.controller,
    this.bmsName,
    this.controllerName,
    this.bmsStatus,
    this.controllerStatus,
  });

  final YanyangBReading? bms;
  final LingboRealtimeReading? controller;
  final String? bmsName;
  final String? controllerName;

  /// `连接中` when a connection is being attempted but no reading exists yet.
  /// Ignored (overridden by `实时`) when the corresponding reading is present.
  final String? bmsStatus;
  final String? controllerStatus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final b = bms;
    final cells = b == null
        ? const <double>[]
        : b.cellVoltages.whereType<double>().toList(growable: false);
    final deltaMv = cells.length >= 2
        ? ((cells.reduce(math.max) - cells.reduce(math.min)) * 1000).round()
        : null;
    final bmsRows = <({String label, String value})>[
      (
        label: '总电压',
        value: b == null ? '--' : '${b.packVoltageVolts.toStringAsFixed(2)} V',
      ),
      (label: '压差', value: deltaMv == null ? '--' : '$deltaMv mV'),
      (label: 'MOS 温度', value: b == null ? '--' : _tempText(b.mosTemperatureC)),
    ];

    final c = controller;
    final controllerRows = <({String label, String value})>[
      (
        label: '母线电压',
        value: c?.busVoltageVolts == null
            ? '--'
            : '${c!.busVoltageVolts!.toStringAsFixed(2)} V',
      ),
      (
        label: '母线电流',
        value: c?.busCurrentAmps == null
            ? '--'
            : '${c!.busCurrentAmps!.toStringAsFixed(2)} A',
      ),
      (
        label: '相电流',
        value: c?.phaseCurrentAmps == null
            ? '--'
            : '${c!.phaseCurrentAmps!.toStringAsFixed(1)} A',
      ),
      (
        label: '温度',
        value: c == null ? '--' : _tempText(c.controllerTemperatureC),
      ),
    ];

    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _LiveColumn(
                title: '电池保护板',
                status: bms != null ? '实时' : (bmsStatus ?? '未连接'),
                deviceName: bmsName,
                rows: bmsRows,
              ),
            ),
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(horizontal: 14),
              color: scheme.outlineVariant.withValues(alpha: 0.7),
            ),
            Expanded(
              child: _LiveColumn(
                title: '控制器',
                status: controller != null ? '实时' : (controllerStatus ?? '未连接'),
                deviceName: controllerName,
                rows: controllerRows,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveColumn extends StatelessWidget {
  const _LiveColumn({
    required this.title,
    required this.status,
    required this.deviceName,
    required this.rows,
  });

  final String title;
  final String status;
  final String? deviceName;
  final List<({String label, String value})> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final live = status == '实时';
    final statusColor = live
        ? scheme.primary
        : status == '连接中'
        ? scheme.tertiary
        : scheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: live ? scheme.primary : scheme.outline,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              status,
              style: theme.textTheme.labelSmall?.copyWith(
                color: statusColor,
                fontWeight: FontWeight.w700,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
        const SizedBox(height: 1),
        Text(
          deviceName ?? '未选择设备',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
        ),
        const SizedBox(height: 10),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Text(
                  row.label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      row.value,
                      maxLines: 1,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 18.5,
                        height: 1.1,
                        color: live
                            ? scheme.onSurface
                            : scheme.onSurfaceVariant,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Slim cloud strip: odometer + location (everything else cloud is either in
// the hero status line or intentionally dropped from the dashboard)
// -----------------------------------------------------------------------------

class CloudSummaryCard extends StatelessWidget {
  const CloudSummaryCard({
    super.key,
    required this.loggedIn,
    required this.snap,
    required this.widgets,
    required this.errors,
  });

  final bool loggedIn;
  final ZeehoVehicleSnapshot? snap;
  final ZeehoVehicleWidgets? widgets;
  final List<String> errors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!loggedIn) {
      return AppCard(
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        child: Row(
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 17,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '极核云端未登录 · 可在「设置」登录后查看总里程与位置',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
              ),
            ),
          ],
        ),
      );
    }
    final address = widgets?.address?.trim();
    final hasAddress = address != null && address.isNotEmpty;
    final lat = widgets?.latitude ?? snap?.latitude;
    final lng = widgets?.longitude ?? snap?.longitude;
    final coords = (lat == null || lng == null)
        ? null
        : '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
    final location = hasAddress ? address : (coords ?? '--');
    final mileage = snap?.mileageKm == null
        ? '--'
        : '${_fmt(snap!.mileageKm!, 1)} km';
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.route_rounded,
                size: 17,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                '总里程',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                mileage,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              const SizedBox(width: 12),
              Container(width: 1, height: 14, color: scheme.outlineVariant),
              const SizedBox(width: 12),
              Icon(
                Icons.location_on_outlined,
                size: 17,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                '位置',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  location,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
          if (errors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '部分云端数据读取失败：${errors.join('、')}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  color: scheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One of the two first-run setup shortcuts on the empty dashboard: a round
/// icon, a bold title and a short supporting line. Both rows call the same
/// `onOpenSettings` as the button below (the settings hub, no deep link), so
/// the home page stays decoupled from the settings pages. The whole row is a
/// single button for semantics and is at least 44 pt tall.
class _SetupHintRow extends StatelessWidget {
  const _SetupHintRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 19, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    height: 1.35,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppSpace.xs),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      label: '$title，$subtitle',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: row,
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Helpers
// -----------------------------------------------------------------------------

/// Real-time power in watts as voltage × current from a single source.
///
/// Priority: live Yanyang BMS (pack voltage × pack current) → live Lingbo
/// controller (bus voltage × bus current) → ZEEHO cloud battery telemetry.
/// Never mixes values from two different sources. Public for unit tests.
double? powerWatts({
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
  bool cloudLoggedIn = false,
  bool cloudBusy = false,
}) {
  if (hasCloud) {
    final at = snap?.updatedAt ?? widgets?.locationTime;
    if (at != null) return '极核云端 · 数据时间 ${_fmtCloudTime(at)}';
    return '极核云端 · 已连接';
  }
  if (bms != null || controller != null) {
    final at = bms?.updatedAt ?? controller!.updatedAt;
    return '实时数据 · 更新 ${formatClock(at)}';
  }
  if (cloudBusy) return '正在刷新极核云端…';
  if (cloudLoggedIn) return '极核云端 · 正在等待数据';
  return '连接设备或登录极核云端后显示数据';
}

String _liveStatus({
  required bool live,
  required bool wanted,
  required String? error,
}) {
  if (live) return '实时';
  if (wanted && error == null) return '连接中';
  return '未连接';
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

String _fmtCloudTime(DateTime time) {
  final local = time.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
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
