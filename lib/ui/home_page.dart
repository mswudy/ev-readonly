import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../cloud/zeeho_cloud_controller.dart';
import 'cloud_page.dart';
import 'ride_page.dart';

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
  int _index = 0;
  bool _wasAnyActive = false;
  bool _fallbackArmed = false;

  EvBleController get ble => widget.ble;

  @override
  void initState() {
    super.initState();
    _ownsCloud = widget.cloud == null;
    _cloud = widget.cloud ?? ZeehoCloudController();
    _cloud.start();
    ble.addListener(_onBleChanged);
  }

  bool get _anyLinkActive =>
      ble.bmsPhase == LinkPhase.active ||
      ble.controllerPhase == LinkPhase.active;

  void _onBleChanged() {
    final active = _anyLinkActive;
    if (active) {
      if (!_wasAnyActive) {
        _wasAnyActive = true;
        // Arm only when the user is looking at the ride page at the moment
        // live data appears. Returning to the ride page while a link is still
        // active re-arms via _selectTab.
        _fallbackArmed = _index == 0;
      }
      return;
    }
    if (!_wasAnyActive) return;
    // Edge-triggered, one-shot: the last live link just went down. Clearing
    // the flags here (whatever tab is visible) prevents every reconnect retry
    // from yanking the user back to the cloud tab.
    _wasAnyActive = false;
    final armed = _fallbackArmed;
    _fallbackArmed = false;
    if (!armed || _index != 0 || !mounted) return;
    // A deliberate "断开" must not yank the page; only a loss of a link the
    // app is still trying to keep counts as an automatic fallback.
    if (!ble.bmsWanted && !ble.controllerWanted) return;
    if (!_cloud.hasSnapshot) return;
    setState(() => _index = 1);
  }

  void _selectTab(int value) {
    setState(() {
      _index = value;
      if (value == 1) {
        _fallbackArmed = false;
      } else if (_anyLinkActive) {
        // The user came back to the ride page while data is live: a later drop
        // should fall back to the cloud snapshot again.
        _fallbackArmed = true;
      }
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
