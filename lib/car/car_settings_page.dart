import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ble/ev_ble_controller.dart';
import '../diagnostics/test_log.dart';
import '../ui/app_theme.dart';
import '../ui/bluetooth_settings_page.dart';
import '../ui/settings_widgets.dart';
import '../ui/test_log_page.dart';
import 'app_updater.dart';
import 'car_metrics.dart';
import 'car_telemetry.dart';
import 'diagnostic_uploader.dart';
import 'gps_service.dart';
import 'ios_update_checker.dart';

/// Settings hub for the local-first car edition. Local Bluetooth, wheel
/// calibration, diagnostics and the optional diagnostic-log upload live here.
/// Updates differ by platform: Android downloads and installs an APK in-app;
/// iOS only checks the N1 for a newer build and opens a browser download link.
class CarSettingsPage extends StatelessWidget {
  const CarSettingsPage({
    super.key,
    required this.ble,
    required this.wheelCircumferenceMm,
    required this.diagnosticUploader,
    required this.appUpdater,
    required this.gps,
    this.isIOS = false,
    this.iosUpdateChecker,
  });

  final EvBleController ble;
  final ValueNotifier<int> wheelCircumferenceMm;
  final DiagnosticUploader diagnosticUploader;
  final AppUpdater appUpdater;
  final GpsService gps;
  final bool isIOS;
  final IosUpdateChecker? iosUpdateChecker;

  static const String _wheelPresetKey = 'ev_ride_wheel_preset';
  static const String _wheelCircumferenceKey = 'ev_ride_wheel_circumference_mm';

  Future<void> _openWheelCalibration(BuildContext context) async {
    final choice = await showModalBottomSheet<({String preset, int mm})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _WheelCalibrationSheet(
        initialMm: wheelCircumferenceMm.value,
        gps: gps,
        ble: ble,
      ),
    );
    if (choice == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_wheelPresetKey, choice.preset);
      await prefs.setInt(_wheelCircumferenceKey, choice.mm);
    } catch (_) {
      // Keep the in-memory choice usable even when storage is unavailable.
    }
    wheelCircumferenceMm.value = choice.mm;
  }

  Future<void> _downloadAndInstallUpdate(BuildContext context) async {
    await appUpdater.downloadAndInstall();
    if (!context.mounted) return;
    if (!appUpdater.needsInstallPermission) return;
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('允许安装更新'),
        content: const Text(
          '安卓需要你允许本应用安装未知来源应用。点“打开设置”，打开“允许来自此来源的应用”，返回后再点“安装更新”。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('打开设置'),
          ),
        ],
      ),
    );
    if (openSettings == true) {
      await appUpdater.openInstallPermissionSettings();
    }
  }

  /// iOS never installs anything itself: open the public HTTPS link in the
  /// system browser; when that fails, copy the link so it can be pasted into
  /// Safari. The IPA is never fetched or installed by the app.
  Future<void> _openIosDownload(
    BuildContext context,
    IosUpdateInfo info,
  ) async {
    final uri = Uri.tryParse(info.downloadUrl);
    if (uri == null || uri.scheme != 'https') return;
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (opened || !context.mounted) return;
    await Clipboard.setData(ClipboardData(text: info.downloadUrl));
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('无法打开浏览器，已复制下载链接')));
  }

  Future<void> _copyIosDownloadLink(
    BuildContext context,
    IosUpdateInfo info,
  ) async {
    await Clipboard.setData(ClipboardData(text: info.downloadUrl));
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('下载链接已复制')));
  }

  Future<void> _copyDeviceCode(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: diagnosticUploader.device));
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('设备码已复制')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge([
        ble,
        wheelCircumferenceMm,
        TestLog.instance,
        diagnosticUploader,
        appUpdater,
        gps,
        ?iosUpdateChecker,
      ]),
      builder: (context, _) {
        final bms = ble.bmsName?.trim();
        final controller = ble.controllerName?.trim();
        final deviceSummary =
            (bms == null || bms.isEmpty) &&
                (controller == null || controller.isEmpty)
            ? '尚未选择设备'
            : '保护板 ${bms?.isNotEmpty == true ? bms : '未选'} · 控制器 ${controller?.isNotEmpty == true ? controller : '未选'}';
        return ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.xs,
            AppSpace.lg,
            AppSpace.xxl,
          ),
          children: [
            const AppScreenTitle(title: '设置', subtitle: '离线车机 · 只读数据'),
            const SectionHeader(title: '车辆连接'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
              child: Column(
                children: [
                  SettingsNavRow(
                    icon: Icons.bluetooth_rounded,
                    title: '蓝牙设备',
                    subtitle: deviceSummary,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => BluetoothSettingsPage(
                          ble: ble,
                          storageLabel: isIOS ? '钥匙串' : '安全存储',
                        ),
                      ),
                    ),
                  ),
                  Divider(height: 1, color: theme.colorScheme.outlineVariant),
                  SettingsNavRow(
                    icon: Icons.speed_rounded,
                    title: '车速校准',
                    subtitle: '后轮滚动周长 ${wheelCircumferenceMm.value} mm',
                    onTap: () => _openWheelCalibration(context),
                  ),
                ],
              ),
            ),
            const SectionHeader(title: '诊断与关于'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
              child: Column(
                children: [
                  SettingsNavRow(
                    icon: Icons.receipt_long_rounded,
                    title: '测试记录',
                    subtitle: '${TestLog.instance.count} 行 · 仅保存在本机',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TestLogPage(),
                      ),
                    ),
                  ),
                  Divider(height: 1, color: theme.colorScheme.outlineVariant),
                  SettingsNavRow(
                    icon: Icons.info_outline_rounded,
                    title: '关于与只读声明',
                    subtitle: '纯本地、只读、隐私边界',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CarAboutPage(isIOS: isIOS),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SectionHeader(title: '辅助与后台'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
              child: Column(
                children: [
                  SettingsSwitchRow(
                    icon: Icons.nights_stay_rounded,
                    title: '后台记录（锁屏/切后台继续）',
                    subtitle: ble.backgroundRecording
                        ? (isIOS
                              ? '锁屏/切后台继续记录（系统蓝牙后台；停车 5 分钟无运动自动停，回前台再开始）；耗电会增加'
                              : '锁屏/切后台继续 BLE 与行程统计；通知栏显示“骑行记录中”，耗电会增加')
                        : '仅在前台记录；锁屏/切后台会暂停 BLE 与行程统计',
                    value: ble.backgroundRecording,
                    onChanged: (value) => ble.setBackgroundRecording(value),
                  ),
                  Divider(height: 1, color: theme.colorScheme.outlineVariant),
                  SettingsSwitchRow(
                    icon: Icons.my_location_rounded,
                    title: 'GPS 辅助',
                    subtitle: isIOS
                        ? (gps.enabled
                              ? '${gps.status} · 方向/海拔/速度对照 · 仅本机使用${gps.backgroundRestricted ? ' · 后台 GPS 受限：需在系统设置把定位权限改为“始终允许”' : (gps.backgroundGpsEnabled ? ' · 后台记录期间锁屏也记录 GPS（仅本机、不上传）' : '')}'
                              : '方向/海拔/速度对照/轮周校准参考 · 仅本机使用，不上传；后台记录开启时锁屏也记录 GPS（需“始终允许”定位权限）')
                        : (gps.enabled
                              ? '${gps.status} · 方向/海拔/速度对照/轮周校准参考 · 仅本机使用'
                              : '方向/海拔/速度对照/轮周校准参考 · 仅本机使用，不上传'),
                    value: gps.enabled,
                    onChanged: (value) => gps.setEnabled(value),
                  ),
                ],
              ),
            ),
            const SectionHeader(title: '诊断日志上传'),
            AppCard(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
              child: Column(
                children: [
                  SettingsSwitchRow(
                    icon: Icons.cloud_upload_outlined,
                    title: '自动上传测试记录',
                    subtitle: diagnosticUploader.configured
                        ? '有新日志时自动发送到你的 N1（约每 60 秒检查一次）'
                        : '未配置上传地址或令牌',
                    value: diagnosticUploader.enabled,
                    onChanged: diagnosticUploader.configured
                        ? (value) => diagnosticUploader.setEnabled(value)
                        : (_) {},
                  ),
                  Divider(height: 1, color: theme.colorScheme.outlineVariant),
                  SettingsNavRow(
                    icon: Icons.cloud_upload_rounded,
                    title: '立即上传测试记录',
                    subtitle: diagnosticUploader.status,
                    onTap: () => diagnosticUploader.uploadNow(force: true),
                  ),
                  if (isIOS) ...[
                    Divider(height: 1, color: theme.colorScheme.outlineVariant),
                    SettingsNavRow(
                      icon: Icons.qr_code_2_rounded,
                      title: '本机设备码',
                      subtitle: diagnosticUploader.device,
                      onTap: () => _copyDeviceCode(context),
                    ),
                  ],
                ],
              ),
            ),
            if (isIOS)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, AppSpace.xs, 4, 0),
                child: Text(
                  '设备码由本机随机生成（不是硬件序列号），用于在 N1 上区分每台手机；清除 App 数据或重装后会生成新的设备码。',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
                ),
              ),
            if (!isIOS) ...[
              const SectionHeader(title: '应用更新'),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
                child: Column(
                  children: [
                    SettingsNavRow(
                      icon: Icons.system_update_rounded,
                      title: '检查更新',
                      subtitle: appUpdater.configured
                          ? '${appUpdater.status} · 当前 ${appUpdater.currentVersionLabel}'
                          : '未配置更新地址或令牌',
                      onTap: () => appUpdater.checkForUpdate(force: true),
                    ),
                    if (appUpdater.hasUpdate && appUpdater.info != null) ...[
                      Divider(
                        height: 1,
                        color: theme.colorScheme.outlineVariant,
                      ),
                      _UpdateCard(
                        updater: appUpdater,
                        onInstall: () => _downloadAndInstallUpdate(context),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (isIOS && iosUpdateChecker != null) ...[
              const SectionHeader(title: '应用更新'),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
                child: Column(
                  children: [
                    SettingsNavRow(
                      icon: Icons.system_update_rounded,
                      title: '检查更新',
                      subtitle: iosUpdateChecker!.configured
                          ? '${iosUpdateChecker!.status} · 当前 ${iosUpdateChecker!.currentVersionLabel}'
                          : '未配置更新地址或令牌',
                      onTap: () => iosUpdateChecker!.checkForUpdate(),
                    ),
                    if (iosUpdateChecker!.hasUpdate &&
                        iosUpdateChecker!.info != null) ...[
                      Divider(
                        height: 1,
                        color: theme.colorScheme.outlineVariant,
                      ),
                      _IosUpdateCard(
                        info: iosUpdateChecker!.info!,
                        onOpenDownload: () =>
                            _openIosDownload(context, iosUpdateChecker!.info!),
                        onCopyLink: () => _copyIosDownloadLink(
                          context,
                          iosUpdateChecker!.info!,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, AppSpace.xs, 4, 0),
                child: Text(
                  'iOS 不能在应用内自动安装更新：检查到新版后，在浏览器下载 IPA，再用 iloader / SideStore 导入安装。',
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
                ),
              ),
            ],
            const SizedBox(height: AppSpace.lg),
            Text(
              isIOS ? '纯本地车机版不登录极核账号，仪表数据只来自车辆蓝牙；测试记录只在本机，开启上传后才会发送到你的 N1。' : '车机模式不登录极核账号，仪表数据只来自车辆蓝牙；测试记录只在本机，开启上传后才会发送到你的 N1；更新只从你的 N1 下载并校验签名。',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
            ),
          ],
        );
      },
    );
  }
}

class _WheelCalibrationSheet extends StatefulWidget {
  const _WheelCalibrationSheet({
    required this.initialMm,
    required this.gps,
    required this.ble,
  });

  final int initialMm;
  final GpsService gps;
  final EvBleController ble;

  @override
  State<_WheelCalibrationSheet> createState() => _WheelCalibrationSheetState();
}

class _WheelCalibrationSheetState extends State<_WheelCalibrationSheet> {
  late String _preset;
  late final TextEditingController _customController;
  String? _error;

  @override
  void initState() {
    super.initState();
    final match = kCarWheelPresets
        .where((p) => p.mm == widget.initialMm)
        .toList();
    if (match.isNotEmpty) {
      _preset = match.first.label;
      _customController = TextEditingController(text: '${widget.initialMm}');
    } else {
      _preset = 'custom';
      _customController = TextEditingController(text: '${widget.initialMm}');
    }
  }

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  void _save() {
    if (_preset == 'custom') {
      final mm = int.tryParse(_customController.text.trim());
      if (mm == null || mm < kCarWheelMinMm || mm > kCarWheelMaxMm) {
        setState(() {
          _error = '请输入 $kCarWheelMinMm–$kCarWheelMaxMm 之间的整数（mm）';
        });
        return;
      }
      Navigator.of(context).pop((preset: 'custom', mm: mm));
      return;
    }
    final preset = kCarWheelPresets.firstWhere((p) => p.label == _preset);
    Navigator.of(context).pop((preset: preset.label, mm: preset.mm));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.xs,
          AppSpace.lg,
          AppSpace.xl,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '车速校准',
              style: theme.textTheme.titleLarge?.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              '时速由控制器转速 × 后轮滚动周长换算，是估算值，不是原车表显。载重、胎压和磨损会带来约 ±2–3% 误差。',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
            ),
            const SizedBox(height: AppSpace.sm),
            AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[widget.gps, widget.ble]),
              builder: (context, _) {
                final telemetry = CarTelemetry.from(
                  ble: widget.ble,
                  wheelCircumferenceMm: widget.initialMm,
                );
                final controllerSpeed =
                    telemetry.controllerLink == CarLinkState.live
                    ? telemetry.speedKmh
                    : null;
                final suggestion = widget.gps.suggestedWheelCircumference(
                  currentWheelMm: widget.initialMm,
                  controllerSpeedKmh: controllerSpeed,
                );
                return Container(
                  margin: const EdgeInsets.only(bottom: AppSpace.xs),
                  padding: const EdgeInsets.all(AppSpace.md),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: scheme.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'GPS 辅助参考',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (!widget.gps.enabled)
                        Text(
                          '在设置里开启「GPS 辅助」后，可用 GPS 速度与控制器速度的比值得到轮周建议（仅本机使用）。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        )
                      else if (suggestion != null) ...[
                        Text(
                          'GPS ${widget.gps.speedText} · 控制器 ${telemetry.speedText} km/h'
                          '（定位精度 ${widget.gps.accuracyText}）',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '建议轮周 $suggestion mm（当前 ${widget.initialMm} mm）',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          onPressed: () => setState(() {
                            _preset = 'custom';
                            _customController.text = '$suggestion';
                            _error = null;
                          }),
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: const Text('采用建议（可再修改）'),
                        ),
                      ] else
                        Text(
                          '暂时没有可用样本：需要 GPS 与控制器速度都 ≥ 15 km/h、GPS 精度 ≤ 25 m。'
                          '当前 GPS ${widget.gps.speedText} · 控制器 ${telemetry.speedText} km/h。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: AppSpace.md),
            for (final p in kCarWheelPresets)
              _WheelOptionTile(
                label: '${p.label} 后胎',
                detail: '${p.mm} mm',
                selected: _preset == p.label,
                onTap: () => setState(() {
                  _preset = p.label;
                  _customController.text = '${p.mm}';
                  _error = null;
                }),
              ),
            _WheelOptionTile(
              label: '自定义…',
              detail: '$kCarWheelMinMm–$kCarWheelMaxMm mm',
              selected: _preset == 'custom',
              onTap: () => setState(() {
                _preset = 'custom';
                _error = null;
              }),
            ),
            if (_preset == 'custom') ...[
              const SizedBox(height: AppSpace.sm),
              TextField(
                controller: _customController,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: const InputDecoration(
                  labelText: '后轮滚动周长（mm）',
                  helperText: '默认 1402（110/70-12）；范围 800–2200',
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpace.sm),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            const SizedBox(height: AppSpace.lg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: FilledButton(
                    onPressed: _save,
                    child: const Text('保存'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WheelOptionTile extends StatelessWidget {
  const _WheelOptionTile({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label，$detail',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyLarge?.copyWith(fontSize: 16),
                  ),
                ),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CarAboutPage extends StatelessWidget {
  const CarAboutPage({super.key, this.isIOS = false});

  final bool isIOS;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('关于与只读声明')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.md,
            AppSpace.lg,
            AppSpace.xxl,
          ),
          children: [
            const SectionHeader(title: '只读与隐私'),
            AppCard(
              child: Text(
                '只通过蓝牙只读获取彦阳保护板与凌博控制器的数据；不控制车辆、不写入参数。仪表数据不联网、不上传；只有在设置里开启诊断日志上传后，测试记录才会发送到你的 N1。',
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
              ),
            ),
            const SectionHeader(title: '本地存储'),
            AppCard(
              child: Text(
                isIOS
                    ? '凌博连接密码只保存在本机钥匙串，不写入日志。测试记录仅保存在本机，不记录密码、验证码或账号 token。'
                    : '凌博连接密码只保存在本机安全存储，不写入日志。测试记录仅保存在本机，不记录密码、验证码或账号 token。',
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
              ),
            ),
            const SectionHeader(title: '纯车机模式'),
            AppCard(
              child: Text(
                '打开即进入本地仪表。数据只来自车辆蓝牙；设备未连接时显示 --，不会用云端数据回退。',
                style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
              ),
            ),
            // iOS has no in-app APK updater, so the build version shown in the
            // Android update row is kept here instead.
            if (isIOS) ...[
              const SectionHeader(title: '版本'),
              AppCard(
                child: FutureBuilder<PackageInfo>(
                  future: PackageInfo.fromPlatform(),
                  builder: (context, snapshot) {
                    final info = snapshot.data;
                    final label = info != null
                        ? 'EV Readonly ${info.version}+${info.buildNumber}'
                        : (snapshot.hasError ? '版本信息不可用' : '正在读取版本…');
                    return Text(
                      label,
                      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _UpdateCard extends StatelessWidget {
  const _UpdateCard({required this.updater, required this.onInstall});

  final AppUpdater updater;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final info = updater.info;
    if (info == null) return const SizedBox.shrink();
    final downloading = updater.phase == UpdatePhase.downloading;
    final percent = (updater.progress * 100).round();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '发现新版本 ${info.label}',
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (info.notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              info.notes,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          Text(
            '${(info.size / 1048576).toStringAsFixed(1)} MB · 从你的 N1 下载，校验 SHA-256 与签名后由系统安装',
            style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
          ),
          if (downloading) ...[
            const SizedBox(height: AppSpace.sm),
            LinearProgressIndicator(
              value: updater.progress > 0 ? updater.progress : null,
            ),
            const SizedBox(height: 6),
            Text(
              '已下载 $percent%',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: updater.busy ? null : onInstall,
              icon: Icon(
                downloading
                    ? Icons.downloading_rounded
                    : Icons.download_rounded,
              ),
              label: Text(
                updater.downloaded || updater.needsInstallPermission
                    ? '安装更新'
                    : '下载并安装',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// iOS update notice: metadata plus a browser download link. There is no
/// download/install button here on purpose — iOS does not allow the app to
/// install an IPA; iloader / SideStore does that after the browser download.
class _IosUpdateCard extends StatelessWidget {
  const _IosUpdateCard({
    required this.info,
    required this.onOpenDownload,
    required this.onCopyLink,
  });

  final IosUpdateInfo info;
  final VoidCallback onOpenDownload;
  final VoidCallback onCopyLink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '发现新版本 ${info.label}',
            style: theme.textTheme.titleMedium?.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (info.notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              info.notes,
              style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14),
            ),
          ],
          if (info.size > 0) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              '${(info.size / 1048576).toStringAsFixed(1)} MB · 下载链接来自你的 N1',
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onOpenDownload,
              icon: const Icon(Icons.open_in_browser_rounded),
              label: const Text('打开下载链接'),
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onCopyLink,
              icon: const Icon(Icons.link_rounded),
              label: const Text('复制下载链接'),
            ),
          ),
        ],
      ),
    );
  }
}
