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
  bool _hadActiveLink = false;

  EvBleController get ble => widget.ble;

  @override
  void initState() {
    super.initState();
    _ownsCloud = widget.cloud == null;
    _cloud = widget.cloud ?? ZeehoCloudController();
    _cloud.start();
    ble.addListener(_onBleChanged);
  }

  void _onBleChanged() {
    final active =
        ble.bmsPhase == LinkPhase.active ||
        ble.controllerPhase == LinkPhase.active;
    if (active) {
      _hadActiveLink = true;
      return;
    }
    if (!_hadActiveLink || _index == 1) return;
    // Both links are no longer live after having been live. If we already hold
    // a cloud snapshot, fall back to it; BLE keeps retrying on its own (or the
    // user can press "连接已选设备" to reconnect manually).
    if (ble.bmsWanted || ble.controllerWanted) {
      final bothDown =
          ble.bmsPhase != LinkPhase.active &&
          ble.controllerPhase != LinkPhase.active &&
          (ble.bmsPhase == LinkPhase.error ||
              ble.controllerPhase == LinkPhase.error);
      if (!bothDown) return;
    }
    if (!_cloud.hasSnapshot) return;
    _hadActiveLink = false;
    if (!mounted) return;
    setState(() => _index = 1);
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
        onDestinationSelected: (value) => setState(() => _index = value),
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
