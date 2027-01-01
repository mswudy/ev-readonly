import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../cloud/zeeho_cloud_controller.dart';
import '../diagnostics/test_log.dart';
import 'about_page.dart';
import 'app_theme.dart';
import 'bluetooth_settings_page.dart';
import 'cloud_page.dart';
import 'settings_widgets.dart';
import 'test_log_page.dart';

/// Settings tab = a one-screen hub. Bluetooth setup lives on
/// [BluetoothSettingsPage], cloud details on [CloudPage], diagnostics on
/// [TestLogPage] and the read-only statement on [AboutPage]. The cloud
/// preferences stay here so they remain quick to change.
class AppSettingsPage extends StatefulWidget {
  const AppSettingsPage({super.key, required this.ble, required this.cloud});

  final EvBleController ble;
  final ZeehoCloudController cloud;

  @override
  State<AppSettingsPage> createState() => _AppSettingsPageState();
}

class _AppSettingsPageState extends State<AppSettingsPage> {
  EvBleController get ble => widget.ble;
  ZeehoCloudController get cloud => widget.cloud;

  Future<void> _openCloud() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => CloudPage(cloud: cloud)));
  }

  Future<void> _openTestLog() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const TestLogPage()));
  }

  Future<void> _openBluetooth() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => BluetoothSettingsPage(ble: ble)),
    );
  }

  Future<void> _openAbout() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const AboutPage()));
  }

  String _deviceSummary() {
    final names = <String?>[ble.bmsName, ble.controllerName]
        .whereType<String>()
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    return names.isEmpty ? '未选择设备' : names.join(' · ');
  }

  String _cloudSummary() {
    if (cloud.isLoggedIn) {
      final nickname = cloud.profile?.nickname?.trim();
      return (nickname != null && nickname.isNotEmpty)
          ? '已登录 · $nickname'
          : '已登录';
    }
    return cloud.isConfigured ? '未登录 · 点击登录' : '未配置 · 点击登录';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                AppSpace.xs,
                AppSpace.lg,
                AppSpace.xxl,
              ),
              children: [
                const AppScreenTitle(title: '设置', subtitle: '设备、云端与诊断'),
                const SectionHeader(title: '连接'),
                AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.lg,
                    vertical: AppSpace.xxs,
                  ),
                  child: Column(
                    children: [
                      SettingsNavRow(
                        icon: Icons.bluetooth_rounded,
                        title: '蓝牙设备',
                        subtitle: _deviceSummary(),
                        onTap: _openBluetooth,
                      ),
                      Divider(height: 1, color: scheme.outlineVariant),
                      SettingsNavRow(
                        icon: Icons.cloud_outlined,
                        title: '极核云端账号',
                        subtitle: _cloudSummary(),
                        onTap: _openCloud,
                      ),
                    ],
                  ),
                ),
                const SectionHeader(title: '极核云端偏好'),
                AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.lg,
                    vertical: AppSpace.xxs,
                  ),
                  child: Column(
                    children: [
                      SettingsSwitchRow(
                        icon: Icons.event_available_outlined,
                        title: '自动签到',
                        subtitle:
                            '打开或回到 App 时自动尝试，每天最多自动一次；后台签到由系统 best effort',
                        value: cloud.autoSignin,
                        onChanged: (value) => cloud.setAutoSignin(value),
                      ),
                      Divider(height: 1, color: scheme.outlineVariant),
                      _AutoRefreshRow(cloud: cloud),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.xs,
                    AppSpace.sm + 2,
                    AppSpace.xs,
                    0,
                  ),
                  child: Text(
                    'iOS 不允许 App 自行后台定时；自动刷新只在 App 前台运行。签到是唯一的账号写入动作，其余只读。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      height: 1.45,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SectionHeader(title: '诊断与关于'),
                AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.lg,
                    vertical: AppSpace.xxs,
                  ),
                  child: Column(
                    children: [
                      SettingsNavRow(
                        icon: Icons.fact_check_outlined,
                        title: '测试记录',
                        subtitle:
                            '扫描、连接、GATT 与读数采样 · 共 ${TestLog.instance.count} 行',
                        onTap: _openTestLog,
                      ),
                      Divider(height: 1, color: scheme.outlineVariant),
                      SettingsNavRow(
                        icon: Icons.verified_user_outlined,
                        title: '关于与只读声明',
                        subtitle: '只读范围、隐私与本机存储',
                        onTap: _openAbout,
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The whole row is the refresh-interval menu trigger (not just the small
/// trailing label), with the same options and current label as before.
class _AutoRefreshRow extends StatelessWidget {
  const _AutoRefreshRow({required this.cloud});

  final ZeehoCloudController cloud;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return PopupMenuButton<int>(
      tooltip: '自动刷新间隔',
      initialValue: cloud.autoRefreshMinutes,
      position: PopupMenuPosition.under,
      onSelected: (value) => cloud.setAutoRefreshMinutes(value),
      itemBuilder: (context) => [
        for (final minutes in ZeehoCloudController.autoRefreshOptions)
          PopupMenuItem<int>(
            value: minutes,
            child: Text(minutes == 0 ? '关闭' : '每 $minutes 分钟'),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
        child: Row(
          children: [
            const SettingsRoundIcon(icon: Icons.schedule_outlined),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '自动刷新云端数据',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '仅 App 在前台时按间隔刷新；打开或回到前台也会刷新一次',
                    style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Text(
              cloud.autoRefreshLabel,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            ),
            Icon(Icons.expand_more_rounded, size: 20, color: scheme.primary),
          ],
        ),
      ),
    );
  }
}
