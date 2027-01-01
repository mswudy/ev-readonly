import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSwitch;
import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../cloud/zeeho_cloud_controller.dart';
import '../diagnostics/test_log.dart';
import 'app_theme.dart';
import 'ble_widgets.dart';
import 'cloud_page.dart';
import 'test_log_page.dart';

/// Settings tab: Bluetooth devices & connection controls, ZEEHO cloud account
/// and auto-refresh preferences, local diagnostics and privacy notes. The full
/// cloud account / sign-in / messages / riding details page opens from here.
class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({super.key, required this.ble, required this.cloud});

  final EvBleController ble;
  final ZeehoCloudController cloud;

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  final TextEditingController _passwordController = TextEditingController();

  EvBleController get ble => widget.ble;
  ZeehoCloudController get cloud => widget.cloud;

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

  Future<void> _openCloud() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => CloudPage(cloud: cloud)));
  }

  Future<void> _openTestLog() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const TestLogPage()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[
            ble,
            cloud,
            TestLog.instance,
          ]),
          builder: (context, _) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '设置',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontSize: 34,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.7,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text('蓝牙设备、极核云端与诊断', style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                const SectionHeader(title: '蓝牙设备'),
                _buildDevicesCard(context),
                const SectionHeader(title: '极核云端'),
                _buildCloudCard(context),
                const SectionHeader(title: '诊断与记录'),
                _buildDiagnosticsCard(context),
                const SectionHeader(title: '关于'),
                _buildAboutCard(context),
                const SizedBox(height: 24),
              ],
            );
          },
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
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SwitchRow(
            icon: Icons.bluetooth_connected_rounded,
            title: '自动连接已选设备',
            subtitle: '打开 App 时自动连接上次选择的设备；回到前台时恢复正在进行的连接',
            value: ble.autoConnect,
            onChanged: (value) => ble.setAutoConnect(value),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: 14),
          _DeviceRow(
            icon: Icons.battery_charging_full_rounded,
            role: '彦阳 BMS',
            name: ble.bmsName,
            detail: 'YY-AE4S-DFE4 候选 · FFE0/FFE1/FFE2',
            phase: ble.bmsPhase,
          ),
          const SizedBox(height: 12),
          _DeviceRow(
            icon: Icons.speed_rounded,
            role: '凌博控制器',
            name: ble.controllerName,
            detail: 'LBMC-87078F 候选 · FFF0/FFC0',
            phase: ble.controllerPhase,
          ),
          if (ble.bmsError != null) ...[
            const SizedBox(height: 8),
            Text('彦阳 BMS：${ble.bmsError}', style: errorStyle),
          ],
          if (ble.controllerError != null) ...[
            const SizedBox(height: 6),
            Text('凌博控制器：${ble.controllerError}', style: errorStyle),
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
                      : const Icon(Icons.bluetooth_searching_rounded, size: 20),
                  label: Text(ble.isScanning ? '停止扫描' : '扫描附近蓝牙'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: canConnect ? _connect : null,
                  icon: const Icon(Icons.link_rounded, size: 20),
                  label: const Text('连接已选设备'),
                ),
              ),
            ],
          ),
          if (linked) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: ble.isScanning ? null : ble.disconnect,
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.error,
                side: BorderSide(color: scheme.error.withValues(alpha: 0.35)),
              ),
              icon: const Icon(Icons.link_off_rounded, size: 20),
              label: const Text('断开连接并清空读数'),
            ),
            const SizedBox(height: 6),
            Text(
              '连接中/已连接。要重新扫描或改选设备，请先断开连接。',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
            ),
          ],
          if (ble.setupError != null) ...[
            const SizedBox(height: 8),
            Text(ble.setupError!, style: errorStyle),
          ],
          if (ble.scanError != null) ...[
            const SizedBox(height: 8),
            Text(ble.scanError!, style: errorStyle),
          ],
          if (ble.isScanning && results.isEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '正在扫描…请确认手机蓝牙已打开，并让车辆/保护板处于唤醒状态。',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
            ),
          ],
          if (results.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: scheme.outlineVariant),
            for (final device in results)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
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
                          const SizedBox(height: 2),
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
            const SizedBox(height: 6),
            Text(
              '找不到凌博？请先彻底退出官方凌博 App（避免它占用连接），点亮车辆仪表后再扫描；'
              '控制器也可能显示为“未命名设备”，可按 FFF0 服务线索在右侧菜单手动设角色。',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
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
              labelText: '凌博连接密码（6 位数字）',
              hintText: ble.hasControllerPassword
                  ? '已安全保存，可留空；输入则替换'
                  : '输入后仅保存在本机钥匙串',
              helperText: ble.hasControllerPassword
                  ? '已保存 6 位密码，连接时会用于 AT+BOND 认证。'
                  : '密码不会写入日志或上传。',
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              counterText: '',
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '首次连接若提示密码或数据超时：请确认凌博 App 的“加密连接”已开启，且密码恰好为 6 位数字。',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
          ),
        ],
      ),
    );
  }

  Widget _buildCloudCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final nickname = cloud.profile?.nickname;
    final accountSubtitle = cloud.isLoggedIn
        ? '已登录${nickname == null ? '' : ' · $nickname'}'
        : (cloud.isConfigured ? '未登录 · 点击用手机号与验证码登录' : '未配置 · 点击查看并登录');
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: _openCloud,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  _RoundIcon(icon: Icons.cloud_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '极核云端账号',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(accountSubtitle, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          _SwitchRow(
            icon: Icons.event_available_outlined,
            title: '自动签到',
            subtitle: '打开或回到 App 时自动尝试，每天最多自动一次；后台签到由系统 best effort',
            value: cloud.autoSignin,
            onChanged: (value) => cloud.setAutoSignin(value),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                const _RoundIcon(icon: Icons.schedule_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '自动刷新云端数据',
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '仅 App 在前台时按间隔刷新；打开或回到前台也会刷新一次',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<int>(
                  tooltip: '刷新间隔',
                  initialValue: cloud.autoRefreshMinutes,
                  onSelected: (value) => cloud.setAutoRefreshMinutes(value),
                  itemBuilder: (context) => [
                    for (final minutes
                        in ZeehoCloudController.autoRefreshOptions)
                      PopupMenuItem<int>(
                        value: minutes,
                        child: Text(minutes == 0 ? '关闭' : '每 $minutes 分钟'),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          cloud.autoRefreshLabel,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: scheme.primary,
                          ),
                        ),
                        Icon(
                          Icons.expand_more_rounded,
                          size: 20,
                          color: scheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'iOS 不允许 App 自行后台定时；自动刷新只在 App 前台运行。签到是唯一的账号写入动作，其余只读。',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiagnosticsCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      onTap: _openTestLog,
      child: Row(
        children: [
          const _RoundIcon(icon: Icons.fact_check_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '测试记录',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '扫描、连接、GATT 与读数采样 · 共 ${TestLog.instance.count} 行',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }

  Widget _buildAboutCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 20,
                color: scheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                '只读与隐私',
                style: theme.textTheme.titleSmall?.copyWith(fontSize: 16),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '只读采集：仅发送白名单读查询；凌博加密连接只写 FFC1 的 AT+BOND=<6 位数字> 认证。不控车、不改参数、不升级。\n'
            '登录凭据与密码只保存在本机钥匙串；测试记录仅保存在本机，不记录密码、验证码或账号 token。',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 13,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 20, color: scheme.onPrimaryContainer),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 22, color: scheme.primary),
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
                Text(subtitle, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          CupertinoSwitch(
            value: value,
            activeTrackColor: scheme.primary,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    required this.icon,
    required this.role,
    required this.name,
    required this.detail,
    required this.phase,
  });

  final IconData icon;
  final String role;
  final String? name;
  final String detail;
  final LinkPhase phase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _RoundIcon(icon: icon),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                role,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                name ?? '未选择',
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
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
