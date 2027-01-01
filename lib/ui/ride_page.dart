import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';

class RidePage extends StatefulWidget {
  const RidePage({super.key, required this.ble});

  final EvBleController ble;

  @override
  State<RidePage> createState() => _RidePageState();
}

class _RidePageState extends State<RidePage> {
  final TextEditingController _passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.ble.start();
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final input = _passwordController.text.trim();
    if (input.isNotEmpty) {
      final accepted = await widget.ble.setControllerPassword(input);
      if (!accepted) return;
      _passwordController.clear();
    }
    await widget.ble.connectSelected();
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
            tooltip: '断开并清空读数',
            onPressed: widget.ble.isScanning ? null : widget.ble.disconnect,
            icon: const Icon(Icons.link_off),
          ),
        ],
      ),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: widget.ble,
          builder: (context, _) {
            final ble = widget.ble;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline, size: 20, color: colors.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '骑行时前台采集，锁屏即停止、回前台自动重连。车辆与控制器只读。',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _buildSetupCard(context, ble),
                const SizedBox(height: 12),
                _buildBmsCard(context, ble),
                const SizedBox(height: 12),
                _buildControllerCard(context, ble),
                const SizedBox(height: 16),
                Text(
                  '只读模式：只发送白名单查询帧；凌博加密连接仅发送 AT+BOND 认证。',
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

  Widget _buildSetupCard(BuildContext context, EvBleController ble) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final linked = ble.bmsWanted || ble.controllerWanted;
    final results = ble.scanResults;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('设备', style: theme.textTheme.titleMedium),
            const SizedBox(height: 10),
            _DeviceSelectionRow(
              label: '彦阳 BMS',
              detail: 'YY-AE4S-DFE4 候选 · FFE0/FFE1/FFE2',
              name: ble.bmsName,
              phase: ble.bmsPhase,
            ),
            const SizedBox(height: 6),
            _DeviceSelectionRow(
              label: '凌博控制器',
              detail: 'LBMC-87078F 候选 · FFF0/FFC0',
              name: ble.controllerName,
              phase: ble.controllerPhase,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: ble.isScanning
                        ? ble.stopScan
                        : linked
                        ? null
                        : ble.startScan,
                    icon: ble.isScanning
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.bluetooth_searching),
                    label: Text(ble.isScanning ? '停止扫描' : '扫描附近蓝牙'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: linked ? null : _connect,
                    icon: const Icon(Icons.link),
                    label: const Text('连接已选设备'),
                  ),
                ),
              ],
            ),
            if (linked) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '连接中/已连接；要重新扫描或改选设备，请先点右上角断开。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            if (ble.setupError != null) ...[
              const SizedBox(height: 8),
              Text(
                ble.setupError!,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (ble.scanError != null) ...[
              const SizedBox(height: 8),
              Text(
                ble.scanError!,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (ble.isScanning && results.isEmpty) ...[
              const SizedBox(height: 10),
              Text(
                '正在扫描…请确认手机蓝牙已打开，并让车/保护板处于唤醒状态。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            if (results.isNotEmpty) ...[
              const SizedBox(height: 10),
              Divider(height: 1),
              for (final device in results)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(device.name),
                  subtitle: Text(
                    'RSSI ${device.rssi} dBm'
                    '${device.services.isEmpty ? '' : ' · 服务 ${device.services.take(3).join('/')}'}'
                    ' · ${_shortId(device.id)}',
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: '选择角色',
                    onSelected: (role) async {
                      if (role == 'bms') {
                        await ble.selectBms(device);
                      } else if (role == 'controller') {
                        await ble.selectController(device);
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'bms', child: Text('设为彦阳 BMS')),
                      PopupMenuItem(
                        value: 'controller',
                        child: Text('设为凌博控制器'),
                      ),
                    ],
                  ),
                ),
            ],
            if (ble.isScanning || results.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '找不到凌博？先彻底退出官方凌博 App（避免它占用连接），点亮车辆仪表后再扫描；'
                '控制器可能排在下方或显示为“未命名设备”，可按 FFF0 服务线索点右侧 ⋯ 设为凌博控制器。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _passwordController,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: '凌博连接密码（6 位数字）',
                hintText: ble.hasControllerPassword
                    ? '已安全保存，可留空；输入则替换'
                    : '输入后仅保存在本机 Keychain',
                helperText: ble.hasControllerPassword
                    ? '已保存 6 位密码，连接时会用于 AT+BOND 认证。'
                    : '密码不会写入日志或上传。',
                prefixIcon: const Icon(Icons.lock_outline),
                counterText: '',
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '第一次连接若提示密码/数据超时：确认凌博 App 的“加密连接”已开启，且密码是 6 位数字。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBmsCard(BuildContext context, EvBleController ble) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reading = ble.bmsReading;
    final online =
        ble.bmsPhase == LinkPhase.active || ble.bmsPhase == LinkPhase.connected;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('彦阳 BMS', style: theme.textTheme.titleMedium),
                ),
                _PhaseBadge(phase: ble.bmsPhase),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              ble.bmsName ?? '尚未选择保护板',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (ble.bmsError != null) ...[
              const SizedBox(height: 8),
              Text(
                ble.bmsError!,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (reading != null && online) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  _ValueTile(
                    label: 'SOC',
                    value: reading.socPercent == null
                        ? '--'
                        : '${reading.socPercent} %',
                  ),
                  _ValueTile(
                    label: '总电压',
                    value: '${reading.packVoltageVolts.toStringAsFixed(2)} V',
                  ),
                  _ValueTile(
                    label: '电流',
                    value: '${reading.currentAmps.toStringAsFixed(2)} A',
                    hint: reading.operatingStateLabel,
                  ),
                  _ValueTile(
                    label: '单体',
                    value: '${reading.cellCount} 串',
                    hint: _cellSummary(reading),
                  ),
                  _ValueTile(
                    label: 'MOS 温度',
                    value: reading.mosTemperatureC == null
                        ? '--'
                        : '${reading.mosTemperatureC!.toStringAsFixed(0)} °C',
                  ),
                  _ValueTile(
                    label: '循环',
                    value: reading.cycles == null
                        ? '--'
                        : '${reading.cycles} 次',
                  ),
                  _ValueTile(
                    label: '设计/剩余容量',
                    value:
                        '${reading.designCapacityAh?.toStringAsFixed(1) ?? '--'} / ${reading.remainingCapacityAh?.toStringAsFixed(1) ?? '--'} Ah',
                  ),
                  _ValueTile(
                    label: '告警字',
                    value: reading.alarmBits == 0
                        ? '无'
                        : '0x${reading.alarmBits.toRadixString(16).toUpperCase()}',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '更新 ${_time(reading.updatedAt)} · B 代只读解析（首次真机字段待对照官方 App）',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ] else if (!online) ...[
              const SizedBox(height: 10),
              Text(
                ble.bmsWanted ? '正在连接并等待数据…' : '连接后显示电压、电流、SOC、单体与温度。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildControllerCard(BuildContext context, EvBleController ble) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reading = ble.controllerReading;
    final online =
        ble.controllerPhase == LinkPhase.active ||
        ble.controllerPhase == LinkPhase.connected;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('凌博控制器', style: theme.textTheme.titleMedium),
                ),
                _PhaseBadge(phase: ble.controllerPhase),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              ble.controllerName ?? '尚未选择控制器',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (ble.controllerError != null) ...[
              const SizedBox(height: 8),
              Text(
                ble.controllerError!,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (reading != null && online) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${reading.rpm}',
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('rpm', style: theme.textTheme.titleMedium),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  _ValueTile(
                    label: '母线电压',
                    value: reading.busVoltageVolts == null
                        ? '--'
                        : '${reading.busVoltageVolts!.toStringAsFixed(2)} V',
                  ),
                  _ValueTile(
                    label: '母线电流',
                    value: reading.busCurrentAmps == null
                        ? '--'
                        : '${reading.busCurrentAmps!.toStringAsFixed(2)} A',
                  ),
                  _ValueTile(
                    label: '控制器温度',
                    value: reading.controllerTemperatureC == null
                        ? '--'
                        : '${reading.controllerTemperatureC!.toStringAsFixed(0)} °C',
                  ),
                  _ValueTile(
                    label: '电机温度',
                    value: reading.motorTemperatureC == null
                        ? '--'
                        : '${reading.motorTemperatureC!.toStringAsFixed(0)} °C',
                  ),
                  _ValueTile(
                    label: '故障位',
                    value: reading.faultBits == 0
                        ? '无'
                        : '0x${reading.faultBits.toRadixString(16).toUpperCase()}',
                  ),
                  _ValueTile(
                    label: '挡位',
                    value: reading.gear == null ? '--' : '${reading.gear}',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '更新 ${_time(reading.updatedAt)} · 仅显示转速（不做时速换算）',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ] else if (!online) ...[
              const SizedBox(height: 10),
              Text(
                ble.controllerWanted ? '正在连接并等待数据…' : '连接后显示转速、母线电压/电流与温度。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _cellSummary(dynamic reading) {
    final cells = (reading.cellVoltages as List<double?>)
        .whereType<double>()
        .toList(growable: false);
    if (cells.isEmpty) return '单体不可用';
    cells.sort();
    final minV = cells.first;
    final maxV = cells.last;
    return '${minV.toStringAsFixed(3)}–${maxV.toStringAsFixed(3)} V · 压差 ${((maxV - minV) * 1000).round()} mV';
  }

  String _shortId(String id) {
    if (id.length <= 12) return id;
    return '…${id.substring(id.length - 8)}';
  }

  String _time(DateTime time) {
    final local = time.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }
}

class _DeviceSelectionRow extends StatelessWidget {
  const _DeviceSelectionRow({
    required this.label,
    required this.detail,
    required this.name,
    required this.phase,
  });

  final String label;
  final String detail;
  final String? name;
  final LinkPhase phase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name ?? '未选择', style: theme.textTheme.bodyLarge),
              Text(
                '$label · $detail',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _PhaseBadge(phase: phase),
      ],
    );
  }
}

class _PhaseBadge extends StatelessWidget {
  const _PhaseBadge({required this.phase});

  final LinkPhase phase;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    late final String text;
    late final Color background;
    late final Color foreground;
    switch (phase) {
      case LinkPhase.idle:
        text = '未连接';
        background = colors.surfaceContainerHighest;
        foreground = colors.onSurfaceVariant;
      case LinkPhase.connecting:
        text = '连接中';
        background = colors.secondaryContainer;
        foreground = colors.onSecondaryContainer;
      case LinkPhase.connected:
        text = '已连接';
        background = colors.tertiaryContainer;
        foreground = colors.onTertiaryContainer;
      case LinkPhase.active:
        text = '采集中';
        background = colors.primaryContainer;
        foreground = colors.onPrimaryContainer;
      case LinkPhase.error:
        text = '异常';
        background = colors.errorContainer;
        foreground = colors.onErrorContainer;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: foreground, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _ValueTile extends StatelessWidget {
  const _ValueTile({required this.label, required this.value, this.hint});

  final String label;
  final String value;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SizedBox(
      width: 150,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (hint != null)
            Text(
              hint!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}
