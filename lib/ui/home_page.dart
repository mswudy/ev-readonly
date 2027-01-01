import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../cloud/zeeho_cloud_controller.dart';
import '../diagnostics/test_log.dart';
import '../ride/ride_capture_spike.dart';
import 'about_page.dart';
import 'app_settings_page.dart';
import 'bluetooth_settings_page.dart';
import 'cloud_page.dart';
import 'launch_diagnostics.dart';
import 'ride_page.dart';
import 'test_log_page.dart';

export 'launch_diagnostics.dart' show initialHomeTabFromArguments;

/// Root shell with two destinations: the unified data dashboard ("骑行") and
/// "设置" (Bluetooth devices, cloud account/preferences, diagnostics). Cloud
/// data is fused into the dashboard; the full cloud account/details page is
/// opened from Settings.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.ble, this.cloud});

  final EvBleController ble;
  final ZeehoCloudController? cloud;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final ZeehoCloudController _cloud;
  late final bool _ownsCloud;
  late int _index;
  bool _userPickedTab = false;
  bool _diagnosticSubpageOpened = false;
  RideCaptureSpike? _rideCaptureSpike;

  EvBleController get ble => widget.ble;

  @override
  void initState() {
    super.initState();
    _index = 0;
    _ownsCloud = widget.cloud == null;
    _cloud = widget.cloud ?? ZeehoCloudController();
    _cloud.start();
    ble.start();
    _applyDiagnosticStartTab();
    unawaited(_startTestLog());
  }

  Future<void> _startTestLog() async {
    final log = TestLog.instance;
    await log.ensureLoaded();
    log.add('session', 'App 启动（前台）');
  }

  /// QA aid: `-evStartTab cloud|1` opens the second tab, `ride|0` the
  /// dashboard; `-evSettingsPage <name>` additionally opens that settings
  /// subpage after the first frame. Missing channel/arguments keep the
  /// default dashboard tab; an unknown subpage name falls back to the normal
  /// start-tab behaviour.
  Future<void> _applyDiagnosticStartTab() async {
    try {
      final arguments = await diagnosticsChannel.invokeListMethod<String>(
        'launchArguments',
      );
      if (!mounted || arguments == null) return;
      // QA-only, throwaway 0.9.1 spike: `-evRideCaptureSpike timer|chain`
      // starts the native background probe as soon as both BLE links are
      // live. Plain launches never enter this path.
      final spikeMode = rideCaptureSpikeModeFromArguments(arguments);
      if (spikeMode != null) {
        _rideCaptureSpike ??= RideCaptureSpike(ble: ble, mode: spikeMode)
          ..start();
      }
      final subpage = settingsSubpageFromArguments(arguments);
      if (subpage != null) {
        // The subpage lives on the settings tab: show that tab underneath so
        // going back lands on the Settings hub, not the ride dashboard.
        if (_index != 1) setState(() => _index = 1);
        _openDiagnosticSubpage(subpage);
        return;
      }
      if (_userPickedTab) return;
      final tab = initialHomeTabFromArguments(arguments);
      if (tab != _index) setState(() => _index = tab);
    } catch (_) {
      // No native diagnostics channel (tests / non-iOS): keep default tab.
    }
  }

  /// QA-only deep link: opens the requested settings page once, after the
  /// frame that shows the settings tab has been built. Any failure (no
  /// navigator, page disposed before the callback) is silent: it must never
  /// affect a normal launch.
  void _openDiagnosticSubpage(String subpage) {
    if (_diagnosticSubpageOpened) return;
    _diagnosticSubpageOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final Widget page;
      switch (subpage) {
        case 'bluetooth':
          page = BluetoothSettingsPage(ble: ble);
        case 'cloud':
          page = CloudPage(cloud: _cloud);
        case 'testlog':
          page = const TestLogPage();
        case 'about':
          page = const AboutPage();
        default:
          return;
      }
      try {
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => page));
      } catch (_) {
        // Keep normal use unaffected if no navigator is available.
      }
    });
  }

  void _selectTab(int value) {
    if (_index == value) return;
    setState(() {
      _userPickedTab = true;
      _index = value;
    });
  }

  @override
  void dispose() {
    if (_ownsCloud) _cloud.dispose();
    ble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          RidePage(
            ble: ble,
            cloud: _cloud,
            onOpenSettings: () => _selectTab(1),
          ),
          AppSettingsPage(ble: ble, cloud: _cloud),
        ],
      ),
      bottomNavigationBar: _AppTabBar(index: _index, onSelected: _selectTab),
    );
  }
}

class _AppTabBar extends StatelessWidget {
  const _AppTabBar({required this.index, required this.onSelected});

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
          height: 54,
          child: Row(
            children: [
              Expanded(
                child: _TabButton(
                  icon: Icons.two_wheeler_outlined,
                  selectedIcon: Icons.two_wheeler,
                  label: '骑行',
                  selected: index == 0,
                  onTap: () => onSelected(0),
                ),
              ),
              Expanded(
                child: _TabButton(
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

class _TabButton extends StatelessWidget {
  const _TabButton({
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
