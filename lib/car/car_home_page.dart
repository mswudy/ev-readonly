import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble/ev_ble_controller.dart';
import '../diagnostics/test_log.dart';
import '../ride/ride_keepalive_android.dart';
import 'app_updater.dart';
import 'car_dashboard_page.dart';
import 'car_metrics.dart';
import 'car_platform.dart';
import 'car_settings_page.dart';
import 'diagnostic_uploader.dart';
import 'gps_service.dart';
import 'ios_update_checker.dart';
import 'trip_computer.dart';

/// Root of the offline car edition (Android and iOS).
///
/// Two local destinations only: the live dashboard and local settings. The
/// layout switches between a bottom tab bar (portrait) and a compact left rail
/// (landscape); the same state/controllers are kept in an [IndexedStack], so
/// rotating the device never reconnects BLE.
class CarHomePage extends StatefulWidget {
  const CarHomePage({
    super.key,
    required this.ble,
    this.isIOS,
    this.appUpdater,
    this.iosUpdateChecker,
  });

  final EvBleController ble;

  /// Platform override for tests; null derives from the running platform.
  final bool? isIOS;

  /// Optional updater override for tests; production builds create their own.
  final AppUpdater? appUpdater;

  /// Optional iOS update-check override for tests.
  final IosUpdateChecker? iosUpdateChecker;

  @override
  State<CarHomePage> createState() => _CarHomePageState();
}

class _CarHomePageState extends State<CarHomePage> with WidgetsBindingObserver {
  static const String _wheelCircumferenceKey = 'ev_ride_wheel_circumference_mm';

  int _index = 0;
  late final ValueNotifier<int> _wheelCircumferenceMm;
  late final DiagnosticUploader _diagnosticUploader;
  late final AppUpdater _appUpdater;
  late final bool _ownsAppUpdater;
  late final IosUpdateChecker _iosUpdateChecker;
  late final bool _ownsIosUpdateChecker;
  late final TripComputer _trip;
  late final GpsService _gps;
  int? _promptedUpdateVersion;
  bool _wasBackgrounded = false;
  bool? _lastLoggedLandscape;
  bool _keepAliveWanted = false;
  bool _keepAliveActive = false;
  bool _keepAliveSyncing = false;
  bool _keepAliveFailureLogged = false;

  EvBleController get ble => widget.ble;
  bool get _isIOS => carIsIOS(widget.isIOS);

  @override
  void initState() {
    super.initState();
    _wheelCircumferenceMm = ValueNotifier<int>(kCarDefaultWheelCircumferenceMm);
    _trip = TripComputer(ble: ble, wheelCircumferenceMm: _wheelCircumferenceMm);
    _gps = GpsService(isIOS: _isIOS);
    _diagnosticUploader = DiagnosticUploader(isIOS: _isIOS);
    _appUpdater = widget.appUpdater ?? AppUpdater();
    _ownsAppUpdater = widget.appUpdater == null;
    _iosUpdateChecker = widget.iosUpdateChecker ?? IosUpdateChecker();
    _ownsIosUpdateChecker = widget.iosUpdateChecker == null;
    WidgetsBinding.instance.addObserver(this);
    ble.start();
    unawaited(_loadWheelCalibration());
    unawaited(_startTestLog());
    unawaited(_trip.start());
    unawaited(_gps.start());
    unawaited(_diagnosticUploader.start());
    // The updater downloads Android APKs and the keep-alive bridge drives the
    // Android foreground service. Neither exists on iOS, so iOS never starts
    // them and never touches their platform channels.
    if (!_isIOS) {
      _appUpdater.addListener(_onUpdaterChanged);
      ble.addListener(_syncKeepAliveFromBle);
      unawaited(_appUpdater.start());
    } else {
      // iOS only reads the release metadata on demand; resolving the running
      // build here makes no network request.
      unawaited(_iosUpdateChecker.start());
    }
  }

  Future<void> _loadWheelCalibration() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _wheelCircumferenceMm.value = sanitizeWheelCircumferenceMm(
        prefs.getInt(_wheelCircumferenceKey),
      );
    } catch (_) {
      // Keep the built-in 1402 mm (110/70-12) default when storage is unavailable.
    }
  }

  Future<void> _startTestLog() async {
    final log = TestLog.instance;
    await log.ensureLoaded();
    log.add('session', 'App 启动（车机模式）');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (!_isIOS) {
      ble.removeListener(_syncKeepAliveFromBle);
      unawaited(RideKeepAlive.stop());
    }
    _keepAliveActive = false;
    _appUpdater.removeListener(_onUpdaterChanged);
    if (_ownsAppUpdater) _appUpdater.dispose();
    if (_isIOS && _ownsIosUpdateChecker) _iosUpdateChecker.dispose();
    _gps.dispose();
    _trip.dispose();
    _wheelCircumferenceMm.dispose();
    _diagnosticUploader.dispose();
    ble.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _wasBackgrounded = true;
    } else if (state == AppLifecycleState.resumed && _isIOS) {
      _wasBackgrounded = false;
      // iOS has no APK updater and no Android foreground service to verify.
    } else if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      // Only a real background→foreground transition checks for updates.
      // Transient focus/resume events (for example rotation or a system
      // dialog) must not start network work while BLE links are active.
      unawaited(_appUpdater.checkForUpdate());
      unawaited(_verifyKeepAliveOnResume());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_verifyKeepAliveOnResume());
    }
  }

  /// The foreground service is only wanted while a link is actually wanted
  /// (connected or reconnecting) and the user left background recording on.
  bool get _shouldKeepAlive =>
      !_isIOS &&
      ble.backgroundRecording &&
      (ble.bmsWanted || ble.controllerWanted);

  void _syncKeepAliveFromBle() {
    if (_isIOS) return;
    final wanted = _shouldKeepAlive;
    if (wanted == _keepAliveWanted) return;
    _keepAliveWanted = wanted;
    unawaited(_runKeepAliveSync());
  }

  /// Serialises start/stop calls so a quick connect→disconnect cannot leave a
  /// stale "骑行记录中" notification running or stop a service that was just
  /// requested.
  Future<void> _runKeepAliveSync() async {
    if (_isIOS) return;
    if (_keepAliveSyncing) return;
    _keepAliveSyncing = true;
    try {
      while (true) {
        final wanted = _keepAliveWanted;
        if (wanted && !_keepAliveActive) {
          final ok = await RideKeepAlive.start();
          if (wanted != _keepAliveWanted) continue;
          _keepAliveActive = ok;
          if (ok) {
            _keepAliveFailureLogged = false;
            TestLog.instance.add('lifecycle', '后台记录服务：已启动（锁屏/切后台保持连接与行程记录）');
          } else if (!_keepAliveFailureLogged) {
            _keepAliveFailureLogged = true;
            TestLog.instance.add('lifecycle', '后台记录服务：启动失败（目前仅前台记录；回到前台后会再试）');
          }
          if (ok) return;
        }
        if (!wanted && _keepAliveActive) {
          await RideKeepAlive.stop();
          _keepAliveActive = false;
          _keepAliveFailureLogged = false;
          TestLog.instance.add('lifecycle', '后台记录服务：已停止');
          if (_keepAliveWanted != wanted) continue;
        }
        return;
      }
    } finally {
      _keepAliveSyncing = false;
    }
  }

  /// On resume, check whether the service is still alive. A failed start (for
  /// example before the notification permission dialog was answered) is
  /// retried here, where Android always allows starting a foreground service.
  Future<void> _verifyKeepAliveOnResume() async {
    if (_isIOS) return;
    if (!_keepAliveWanted || _keepAliveSyncing) return;
    if (_keepAliveActive) {
      final running = await RideKeepAlive.isRunning();
      if (running || _keepAliveWanted == false) return;
      _keepAliveActive = false;
    }
    await _runKeepAliveSync();
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final size = MediaQuery.sizeOf(context);
      final landscape = size.width > size.height;
      if (_lastLoggedLandscape == landscape) return;
      _lastLoggedLandscape = landscape;
      TestLog.instance.add(
        'ui',
        '方向切换：${landscape ? '横屏' : '竖屏'}（${size.width.round()}×${size.height.round()}）',
      );
    });
  }

  void _onUpdaterChanged() {
    if (_isIOS) return;
    final info = _appUpdater.info;
    if (!_appUpdater.hasUpdate || info == null) return;
    if (_promptedUpdateVersion == info.versionCode) return;
    _promptedUpdateVersion = info.versionCode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_appUpdater.hasUpdate) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.showSnackBar(
        SnackBar(
          content: Text('发现新版本 ${info.label}，可在设置中更新'),
          duration: const Duration(seconds: 10),
          action: SnackBarAction(label: '去更新', onPressed: () => _selectTab(1)),
        ),
      );
    });
  }

  void _selectTab(int value) {
    if (_index == value) return;
    TestLog.instance.add('ui', '切换标签：${value == 0 ? '骑行' : '设置'}');
    setState(() => _index = value);
    if (value == 1 && !_isIOS) unawaited(_appUpdater.checkForUpdate());
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final landscape = constraints.maxWidth > constraints.maxHeight;
        final body = IndexedStack(
          index: _index,
          children: [
            CarDashboardPage(
              ble: ble,
              wheelCircumferenceMm: _wheelCircumferenceMm,
              trip: _trip,
              gps: _gps,
              isIOS: _isIOS,
              appUpdater: _isIOS ? null : _appUpdater,
              onOpenSettings: () => _selectTab(1),
            ),
            CarSettingsPage(
              ble: ble,
              wheelCircumferenceMm: _wheelCircumferenceMm,
              diagnosticUploader: _diagnosticUploader,
              appUpdater: _appUpdater,
              gps: _gps,
              isIOS: _isIOS,
              iosUpdateChecker: _isIOS ? _iosUpdateChecker : null,
            ),
          ],
        );
        if (landscape) {
          return Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  _CarRail(index: _index, onSelected: _selectTab),
                  VerticalDivider(
                    width: 1,
                    thickness: 0.5,
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                  Expanded(child: body),
                ],
              ),
            ),
          );
        }
        return Scaffold(
          body: SafeArea(bottom: false, child: body),
          bottomNavigationBar: _CarTabBar(
            index: _index,
            onSelected: _selectTab,
          ),
        );
      },
    );
  }
}

class _CarTabBar extends StatelessWidget {
  const _CarTabBar({required this.index, required this.onSelected});

  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: (dark ? const Color(0xFF0A0A0A) : Colors.white).withValues(
          alpha: 0.97,
        ),
        border: Border(
          top: BorderSide(color: scheme.outlineVariant, width: 0.5),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              Expanded(
                child: _CarTabButton(
                  icon: Icons.two_wheeler_outlined,
                  selectedIcon: Icons.two_wheeler,
                  label: '骑行',
                  selected: index == 0,
                  onTap: () => onSelected(0),
                ),
              ),
              Expanded(
                child: _CarTabButton(
                  icon: Icons.settings_outlined,
                  selectedIcon: Icons.settings,
                  label: '设置',
                  selected: index == 1,
                  onTap: () => onSelected(1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CarTabButton extends StatelessWidget {
  const _CarTabButton({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? Theme.of(context).colorScheme.primary
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(selected ? selectedIcon : icon, size: 24, color: color),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CarRail extends StatelessWidget {
  const _CarRail({required this.index, required this.onSelected});

  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      width: 74,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Icon(Icons.two_wheeler_rounded, size: 22, color: scheme.primary),
          const SizedBox(height: 3),
          Text(
            'EV',
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          _CarRailButton(
            icon: Icons.two_wheeler_outlined,
            selectedIcon: Icons.two_wheeler,
            label: '骑行',
            selected: index == 0,
            onTap: () => onSelected(0),
          ),
          const SizedBox(height: 4),
          _CarRailButton(
            icon: Icons.settings_outlined,
            selectedIcon: Icons.settings,
            label: '设置',
            selected: index == 1,
            onTap: () => onSelected(1),
          ),
        ],
      ),
    );
  }
}

class _CarRailButton extends StatelessWidget {
  const _CarRailButton({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
          child: SizedBox(
            width: 58,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(selected ? selectedIcon : icon, size: 22, color: color),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: color,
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
