import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import 'app_theme.dart';
import 'ble_widgets.dart';
import 'settings_widgets.dart';

/// Bluetooth setup lives here so the Settings tab can stay a one-screen hub.
/// It keeps the same read-only connection management as before: auto-connect,
/// device selection, the 6-digit Bond password, scan results and actions.
class BluetoothSettingsPage extends StatefulWidget {
  const BluetoothSettingsPage({
    super.key,
    required this.ble,
    this.storageLabel = '钥匙串',
  });

  final EvBleController ble;
  final String storageLabel;

  @override
  State<BluetoothSettingsPage> createState() => _BluetoothSettingsPageState();
}

class _BluetoothSettingsPageState extends State<BluetoothSettingsPage> {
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
      appBar: AppBar(title: const Text('蓝牙设备')),
      body: SafeArea(
        child: AnimatedBuilder(
          animation: ble,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.lg,
              AppSpace.md,
              AppSpace.lg,
              AppSpace.xxl,
            ),
            children: [_buildDevicesCard(context)],
          ),
        ),
      ),
    );
  }

  Widget _buildDevicesCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final linked = ble.bmsWanted || ble.controllerWanted;
    final results = ble.scanResults;
    final canConnect =
        !linked && (ble.bmsId != null || ble.controllerId != null);
    final errorStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.error,
      fontSize: 12.5,
    );
    final hintStyle = theme.textTheme.bodySmall?.copyWith(fontSize: 12.5);
    // Two-up icon buttons are tight at 16 pt on a 390 pt screen. When the
    // user's text size makes them too wide, stack them instead of clipping.
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 18.5;
    final scanButton = OutlinedButton.icon(
      onPressed: ble.isScanning ? ble.stopScan : ble.startScan,
      icon: ble.isScanning
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.bluetooth_searching_rounded, size: 20),
      label: Text(ble.isScanning ? '停止扫描' : '扫描附近蓝牙'),
    );
    final connectButton = FilledButton.icon(
      onPressed: canConnect ? _connect : null,
      icon: const Icon(Icons.link_rounded, size: 20),
      label: const Text('连接已选设备'),
    );
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSwitchRow(
            icon: Icons.bluetooth_connected_rounded,
            title: '自动连接已选设备',
            subtitle: '打开 App 或回到前台时，自动连接上次选择的设备',
            value: ble.autoConnect,
            onChanged: (value) => ble.setAutoConnect(value),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: AppSpace.md),
          SettingsDeviceRow(
            icon: Icons.battery_charging_full_rounded,
            role: '彦阳 BMS',
            name: ble.bmsName,
            detail: 'FFE0/FFE1/FFE2',
            phase: ble.bmsPhase,
          ),
          const SizedBox(height: AppSpace.md),
          SettingsDeviceRow(
            icon: Icons.speed_rounded,
            role: '凌博控制器',
            name: ble.controllerName,
            detail: 'FFF0/FFC0',
            phase: ble.controllerPhase,
          ),
          if (ble.bmsError != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text('彦阳 BMS：${ble.bmsError}', style: errorStyle),
          ],
          if (ble.controllerError != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text('凌博控制器：${ble.controllerError}', style: errorStyle),
          ],
          const SizedBox(height: AppSpace.lg),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: AppSpace.md),
          TextField(
            controller: _passwordController,
            obscureText: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: '凌博连接密码（6 位数字）',
              hintText: ble.hasControllerPassword
                  ? '已保存，留空沿用；输入则替换'
                  : '输入后仅保存在本机${widget.storageLabel}',
              helperText: ble.hasControllerPassword
                  ? '已保存 6 位密码，仅用于本机 AT+BOND 认证。'
                  : '密码不会写入日志或上传。',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              counterText: '',
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Text('连接失败时请确认凌博 App 的“加密连接”已开启、密码为 6 位数字。', style: hintStyle),
          const SizedBox(height: AppSpace.lg),
          if (linked) ...[
            OutlinedButton.icon(
              onPressed: ble.isScanning ? null : ble.disconnect,
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error.withValues(alpha: 0.35)),
              ),
              icon: const Icon(Icons.link_off_rounded, size: 20),
              label: const Text('断开连接并清空读数'),
            ),
            const SizedBox(height: AppSpace.sm),
            Text('已连接或正在连接。要扫描或改选设备，请先断开。', style: hintStyle),
          ] else if (largeText)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                scanButton,
                const SizedBox(height: AppSpace.sm),
                connectButton,
              ],
            )
          else
            Row(
              children: [
                Expanded(child: scanButton),
                const SizedBox(width: 10),
                Expanded(child: connectButton),
              ],
            ),
          if (ble.setupError != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text(ble.setupError!, style: errorStyle),
          ],
          if (ble.scanError != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text(ble.scanError!, style: errorStyle),
          ],
          if (ble.isScanning && results.isEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Text('正在扫描…请确认手机蓝牙已打开，并让车辆/保护板处于唤醒状态。', style: hintStyle),
          ],
          if (results.isNotEmpty) ...[
            const SizedBox(height: AppSpace.md),
            Divider(height: 1, color: scheme.outlineVariant),
            for (final device in results)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpace.xxs),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            device.name,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: AppSpace.xxs),
                          Text(
                            'RSSI ${device.rssi} dBm'
                            '${device.services.isEmpty ? '' : ' · 服务 ${device.services.take(3).join('/')}'}'
                            ' · ${shortDeviceId(device.id)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: '选择角色',
                      icon: Icon(
                        Icons.more_horiz_rounded,
                        color: scheme.onSurfaceVariant,
                      ),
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
                  ],
                ),
              ),
          ],
          if (ble.isScanning || results.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs + AppSpace.xxs),
            Text(
              '找不到凌博？请先退出官方凌博 App（避免占用连接），点亮车辆仪表后再扫描；'
              '控制器也可能显示为“未命名设备”，可按 FFF0 服务线索在右侧菜单手动设角色。',
              style: hintStyle,
            ),
          ],
        ],
      ),
    );
  }
}
