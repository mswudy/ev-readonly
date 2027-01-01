import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../protocol/lingbo_protocol.dart';
import '../protocol/yanyang_protocol.dart';
import 'ble_widgets.dart';
import 'device_settings_page.dart';

/// Home tab: a data-first dashboard. Device selection, scanning, password and
/// connect/disconnect actions live in [DeviceSettingsPage] (gear icon).
class RidePage extends StatefulWidget {
  const RidePage({super.key, required this.ble});

  final EvBleController ble;

  @override
  State<RidePage> createState() => _RidePageState();
}

class _RidePageState extends State<RidePage> {
  EvBleController get ble => widget.ble;

  @override
  void initState() {
    super.initState();
    ble.start();
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => DeviceSettingsPage(ble: ble)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('EV Readonly'),
        actions: [
          IconButton(
            tooltip: '设备与设置',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: ble,
          builder: (context, _) {
            final bmsOnline =
                ble.bmsPhase == LinkPhase.active ||
                ble.bmsPhase == LinkPhase.connected;
            final controllerOnline =
                ble.controllerPhase == LinkPhase.active ||
                ble.controllerPhase == LinkPhase.connected;
            final bmsReading = bmsOnline ? ble.bmsReading : null;
            final controllerReading = controllerOnline
                ? ble.controllerReading
                : null;
            final showBms = bmsReading != null;
            final showController = controllerReading != null;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (!showBms && !showController)
                  _buildWelcomeCard(context)
                else ...[
                  _buildLiveStrip(context),
                  const SizedBox(height: 12),
                  if (showBms)
                    BmsDashboardCard(
                      reading: bmsReading,
                      deviceName: ble.bmsName,
                    )
                  else
                    _buildOfflineRow(context, isBms: true),
                  const SizedBox(height: 12),
                  if (showController)
                    ControllerDashboardCard(
                      reading: controllerReading,
                      deviceName: ble.controllerName,
                    )
                  else
                    _buildOfflineRow(context, isBms: false),
                ],
                const SizedBox(height: 16),
                Text(
                  '只读采集 · 数据来自车旁蓝牙 · 极核云端数据在“极核云端”标签',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildWelcomeCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final linked = ble.bmsWanted || ble.controllerWanted;
    final hasSelection = ble.bmsName != null || ble.controllerName != null;
    final title = linked ? '正在连接设备…' : (hasSelection ? '设备未连接' : '开始骑行采集');
    final subtitle = linked
        ? '正在与已选设备建立蓝牙连接，读数到达后会自动显示在这里。'
        : '在设置里选择并连接彦阳 BMS 与凌博控制器，实时读数会显示在这里。';
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.two_wheeler,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (linked) ...[
              const SizedBox(height: 14),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 18),
            _BleStatusLine(
              label: '彦阳 BMS',
              name: ble.bmsName,
              phase: ble.bmsPhase,
              error: ble.bmsError,
            ),
            const SizedBox(height: 10),
            _BleStatusLine(
              label: '凌博控制器',
              name: ble.controllerName,
              phase: ble.controllerPhase,
              error: ble.controllerError,
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _openSettings,
                icon: const Icon(Icons.settings_outlined),
                label: Text(linked ? '查看连接状态' : '打开设备设置'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLiveStrip(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.sensors, size: 18, color: colors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '前台实时读取 · 锁屏即停止 · 回前台自动重连',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineRow(BuildContext context, {required bool isBms}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = isBms ? ble.bmsName : ble.controllerName;
    final phase = isBms ? ble.bmsPhase : ble.controllerPhase;
    final error = isBms ? ble.bmsError : ble.controllerError;
    final wanted = isBms ? ble.bmsWanted : ble.controllerWanted;
    final hint = error ?? (wanted ? '正在连接并等待数据…' : '未连接');
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
        child: Row(
          children: [
            Icon(
              isBms ? Icons.battery_charging_full : Icons.speed,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          isBms ? '彦阳 BMS' : '凌博控制器',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      LinkPhaseBadge(phase: phase),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    name == null ? '未选择设备 · $hint' : '$name · $hint',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: error != null
                          ? colors.error
                          : colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(onPressed: _openSettings, child: const Text('设置')),
          ],
        ),
      ),
    );
  }
}

class _BleStatusLine extends StatelessWidget {
  const _BleStatusLine({
    required this.label,
    required this.name,
    required this.phase,
    required this.error,
  });

  final String label;
  final String? name;
  final LinkPhase phase;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name == null ? '$label · 未选择' : '$label · $name',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 8),
            LinkPhaseBadge(phase: phase),
          ],
        ),
        if (error != null) ...[
          const SizedBox(height: 3),
          Text(
            error!,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
          ),
        ],
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Dashboard cards
// -----------------------------------------------------------------------------

class BmsDashboardCard extends StatelessWidget {
  const BmsDashboardCard({super.key, required this.reading, this.deviceName});

  final YanyangBReading reading;
  final String? deviceName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final cells = reading.cellVoltages.whereType<double>().toList(
      growable: false,
    );
    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: _cardShape(colors),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DashHeader(
              icon: Icons.battery_charging_full,
              title: '彦阳 BMS',
              subtitle: deviceName == null
                  ? 'B 代只读解析 · ${reading.cellCount} 串'
                  : '$deviceName · ${reading.cellCount} 串',
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                _SocRing(soc: reading.socPercent),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '总电压',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              reading.packVoltageVolts.toStringAsFixed(2),
                              style: theme.textTheme.displaySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                height: 1.0,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                'V',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '电流',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            '${reading.currentAmps.toStringAsFixed(2)} A',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          _MiniChip(label: reading.operatingStateLabel),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Divider(height: 1, color: colors.outlineVariant),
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
                      child: _DashTile(
                        label: '单体电压',
                        value: '${reading.cellCount} 串',
                        hint: _cellSummary(cells),
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: 'MOS 温度',
                        value: _tempText(reading.mosTemperatureC),
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: '循环次数',
                        value: reading.cycles == null
                            ? '--'
                            : '${reading.cycles} 次',
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: '健康度 SOH',
                        value: reading.sohPercent == null
                            ? '--'
                            : '${reading.sohPercent} %',
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: '设计 / 剩余容量',
                        value:
                            '${_ahText(reading.designCapacityAh)} / ${_ahText(reading.remainingCapacityAh)}',
                        hint: 'Ah',
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: '告警字',
                        value: reading.alarmBits == 0
                            ? '无'
                            : '0x${reading.alarmBits.toRadixString(16).toUpperCase()}',
                        valueColor: reading.alarmBits == 0
                            ? null
                            : colors.error,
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
            Text(
              '更新 ${formatClock(reading.updatedAt)} · B 代只读解析 · 未写入任何参数',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _cellSummary(List<double> cells) {
    if (cells.isEmpty) return '单体不可用';
    final sorted = [...cells]..sort();
    final minV = sorted.first;
    final maxV = sorted.last;
    return '${minV.toStringAsFixed(3)}–${maxV.toStringAsFixed(3)} V · 压差 ${((maxV - minV) * 1000).round()} mV';
  }

  static String _tempText(double? value) {
    if (value == null) return '--';
    return '${value.toStringAsFixed(0)} °C';
  }

  static String _ahText(double? value) {
    if (value == null) return '--';
    return value.toStringAsFixed(1);
  }
}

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
    final colors = theme.colorScheme;
    final fault = reading.faultBits;
    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      shape: _cardShape(colors),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DashHeader(
              icon: Icons.speed,
              title: '凌博控制器',
              subtitle: deviceName ?? '只读 AA55 查询 · 0x20 / 0x22',
            ),
            const SizedBox(height: 16),
            Text(
              '电机转速',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${reading.rpm}',
                    style: theme.textTheme.displayLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colors.primary,
                      height: 0.95,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      'RPM',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '仅显示转速（不做时速换算）',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            Divider(height: 1, color: colors.outlineVariant),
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
                      child: _DashTile(
                        label: '母线电压',
                        value: reading.busVoltageVolts == null
                            ? '--'
                            : '${reading.busVoltageVolts!.toStringAsFixed(2)} V',
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: '母线电流',
                        value: reading.busCurrentAmps == null
                            ? '--'
                            : '${reading.busCurrentAmps!.toStringAsFixed(2)} A',
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: '控制器温度',
                        value: _tempText(reading.controllerTemperatureC),
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: '电机温度',
                        value: _tempText(reading.motorTemperatureC),
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: '挡位',
                        value: reading.gear == null ? '--' : '${reading.gear}',
                      ),
                    ),
                    SizedBox(
                      width: tileWidth,
                      child: _DashTile(
                        label: '故障位',
                        value: fault == 0
                            ? '无'
                            : '0x${fault.toRadixString(16).toUpperCase()}',
                        valueColor: fault == 0 ? null : colors.error,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Text(
              '更新 ${formatClock(reading.updatedAt)} · 只读查询 0x20 / 0x22',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _tempText(double? value) {
    if (value == null) return '--';
    return '${value.toStringAsFixed(0)} °C';
  }
}

ShapeBorder _cardShape(ColorScheme colors) => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(24),
  side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
);

class _DashHeader extends StatelessWidget {
  const _DashHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 22, color: colors.onPrimaryContainer),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        const LinkPhaseBadge(phase: LinkPhase.active),
      ],
    );
  }
}

class _SocRing extends StatelessWidget {
  const _SocRing({required this.soc});

  final int? soc;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final value = soc == null ? 0.0 : soc!.clamp(0, 100) / 100.0;
    return SizedBox(
      width: 128,
      height: 128,
      child: Stack(
        fit: StackFit.expand,
        children: [
          CircularProgressIndicator(
            value: value,
            strokeWidth: 11,
            strokeCap: StrokeCap.round,
            backgroundColor: colors.surfaceContainerHighest,
            color: colors.primary,
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  soc == null ? '--' : '$soc',
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: colors.primary,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'SOC %',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    letterSpacing: 1.0,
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

class _DashTile extends StatelessWidget {
  const _DashTile({
    required this.label,
    required this.value,
    this.hint,
    this.valueColor,
  });

  final String label;
  final String value;
  final String? hint;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 78),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
          if (hint != null) ...[
            const SizedBox(height: 2),
            Text(
              hint!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  const _MiniChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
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
    final colors = theme.colorScheme;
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
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            Text(
              '${cells.length} 个采样',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 52,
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
                              ? colors.tertiary
                              : (v == maxV
                                    ? colors.primary
                                    : colors.primary.withValues(alpha: 0.55)),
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
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const Spacer(),
            Text(
              '最高 ${maxV.toStringAsFixed(3)} V',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
