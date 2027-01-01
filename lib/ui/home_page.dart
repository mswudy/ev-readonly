import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../cloud/zeeho_cloud_controller.dart';
import '../diagnostics/test_log.dart';
import 'cloud_fallback.dart';
import 'cloud_page.dart';
import 'launch_diagnostics.dart';
import 'ride_page.dart';

export 'launch_diagnostics.dart' show initialHomeTabFromArguments;

/// Root shell with two destinations: foreground BLE riding data and the ZEEHO
/// cloud snapshot/account area. BLE and cloud controllers have independent
/// lifecycles; losing BLE never stops cloud refresh and vice versa.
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
  final CloudFallbackGate _fallback = CloudFallbackGate();

  EvBleController get ble => widget.ble;

  @override
  void initState() {
    super.initState();
    _index = 0;
    _ownsCloud = widget.cloud == null;
    _cloud = widget.cloud ?? ZeehoCloudController();
    _cloud.start();
    ble.addListener(_onBleChanged);
    _applyDiagnosticStartTab();
    unawaited(_startTestLog());
  }

  Future<void> _startTestLog() async {
    final log = TestLog.instance;
    await log.ensureLoaded();
    log.add('session', 'App 启动（前台）');
  }

  /// QA aid: lets a launch argument open the cloud tab first so automated
  /// on-device checks can inspect it without touch input. Missing channel or
  /// arguments simply leave the default ride tab in place.
  Future<void> _applyDiagnosticStartTab() async {
    try {
      final arguments = await diagnosticsChannel.invokeListMethod<String>(
        'launchArguments',
      );
      if (!mounted || _userPickedTab || arguments == null) return;
      final tab = initialHomeTabFromArguments(arguments);
      if (tab != _index) setState(() => _index = tab);
    } catch (_) {
      // No native diagnostics channel (widget tests, non-iOS hosts): keep the
      // default ride tab.
    }
  }

  bool get _anyLinkActive =>
      ble.bmsPhase == LinkPhase.active ||
      ble.controllerPhase == LinkPhase.active;

  void _onBleChanged() {
    // Edge-triggered, one-shot decision (see CloudFallbackGate): retry churn
    // and drops observed while already on the cloud tab never re-trigger it.
    final shouldSwitch = _fallback.onBleState(
      anyActive: _anyLinkActive,
      onRideTab: _index == 0,
    );
    if (!shouldSwitch || !mounted) return;
    // A deliberate "断开" must not yank the page; only a loss of a link the
    // app is still trying to keep counts as an automatic fallback.
    if (!ble.bmsWanted && !ble.controllerWanted) return;
    if (!_cloud.hasSnapshot) return;
    setState(() => _index = 1);
  }

  void _selectTab(int value) {
    setState(() {
      _userPickedTab = true;
      _index = value;
      // Leaving for the cloud tab disarms; coming back while data is live
      // re-arms a future drop (see CloudFallbackGate).
      _fallback.onTabSelected(onRideTab: value == 0, anyActive: _anyLinkActive);
    });
  }

  @override
  void dispose() {
    ble.removeListener(_onBleChanged);
    if (_ownsCloud) _cloud.dispose();
    widget.ble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          RidePage(ble: ble),
          CloudPage(cloud: _cloud),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _selectTab,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.two_wheeler_outlined),
            selectedIcon: Icon(Icons.two_wheeler),
            label: '骑行',
          ),
          NavigationDestination(
            icon: Icon(Icons.cloud_outlined),
            selectedIcon: Icon(Icons.cloud),
            label: '极核云端',
          ),
        ],
      ),
    );
  }
}
