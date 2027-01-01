import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../diagnostics/test_log.dart';
import 'ble_widgets.dart';
import 'test_log_page.dart';

/// Device selection, scanning, controller password and connect/disconnect live
/// here so the home tab stays a pure data dashboard.
class DeviceSettingsPage extends StatefulWidget {
  const DeviceSettingsPage({super.key, required this.ble});

  final EvBleController ble;

  @override
  State<DeviceSettingsPage> createState() => _DeviceSettingsPageState();
}

class _DeviceSettingsPageState extends State<DeviceSettingsPage> {
  final TextEditingController _passwordController = TextEditingController();

  EvBleController get ble => widget.ble;

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final input = _passwordController.text.trim();
    if (input.isNotEmpty) {
      final accepted = await ble.setControllerPassword(input);
      if (!accepted) return;
      _passwordController.clear();
    }
    await ble.connectSelected();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设备与设置')),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[ble, TestLog.instance]),
          builder: (context, _) {
            final theme = Theme.of(context);
            final colors = theme.colorScheme;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _buildDevicesCard(context),
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: Icon(
                      Icons.fact_check_outlined,
                      color: colors.primary,
                    ),
                    title: const Text('测试记录（诊断）'),
                    subtitle: Text(
                      '扫描/选设备/连接错误/读数采样 · 共 ${TestLog.instance.count} 行',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TestLogPage(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.verified_user_outlined,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '只读与采集说明',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '• 只发送白名单读查询帧：彦阳 FC03 读块；凌博 0x20/0x22 只读查询。\n'
                          '• 凌博加密连接只写 FFC1 的 AT+BOND=<6 位数字> 认证，不写参数、不控制。\n'
                          '• 仅前台采集：骑行时保持 App 在前台；锁屏即停止，回前台自动重连已选设备。\n'
                          '• 密码只保存在本机 Keychain，不写入日志、不上传；断开连接会清空当前读数。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildDevicesCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final linked = ble.bmsWanted || ble.controllerWanted;
    final results = ble.scanResults;
    final canConnect =
        !linked && (ble.bmsId != null || ble.controllerId != null);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('连接设备', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              '选择要读取的设备后再连接；连接期间首页会实时显示读数。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            _DeviceSelectionRow(
              label: '彦阳 BMS',
              detail: 'YY-AE4S-DFE4 候选 · FFE0/FFE1/FFE2',
              name: ble.bmsName,
              phase: ble.bmsPhase,
            ),
            const SizedBox(height: 10),
            _DeviceSelectionRow(
              label: '凌博控制器',
              detail: 'LBMC-87078F 候选 · FFF0/FFC0',
              name: ble.controllerName,
              phase: ble.controllerPhase,
            ),
            if (ble.bmsError != null) ...[
              const SizedBox(height: 8),
              Text(
                '彦阳 BMS：${ble.bmsError}',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (ble.controllerError != null) ...[
              const SizedBox(height: 8),
              Text(
                '凌博控制器：${ble.controllerError}',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: 14),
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
                  child: FilledButton.icon(
                    onPressed: canConnect ? _connect : null,
                    icon: const Icon(Icons.link),
                    label: const Text('连接已选设备'),
                  ),
                ),
              ],
            ),
            if (linked) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: ble.isScanning ? null : ble.disconnect,
                icon: const Icon(Icons.link_off),
                label: const Text('断开连接并清空读数'),
              ),
              const SizedBox(height: 6),
              Text(
                '连接中/已连接。要重新扫描或改选设备，请先断开连接。',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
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
              const SizedBox(height: 12),
              Divider(height: 1),
              for (final device in results)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(device.name),
                  subtitle: Text(
                    'RSSI ${device.rssi} dBm'
                    '${device.services.isEmpty ? '' : ' · 服务 ${device.services.take(3).join('/')}'}'
                    ' · ${shortDeviceId(device.id)}',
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
            const SizedBox(height: 16),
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
              Text(
                name ?? '未选择',
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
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
        LinkPhaseBadge(phase: phase),
      ],
    );
  }
}
