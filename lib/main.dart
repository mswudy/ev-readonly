import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:material_ui/material_ui.dart';

import 'ble/ev_ble_controller.dart';
import 'car/car_app.dart';
import 'ui/app_theme.dart';
import 'ui/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterBluePlus.setOperationQueueMode(OperationQueueMode.perDevice);
  // The offline car edition is the only entry on both platforms. iOS no longer
  // ships the ZEEHO cloud app, so neither platform starts the cloud sign-in
  // BGTask or creates a cloud controller.
  runApp(CarApp(ble: EvBleController()));
}

/// Legacy ZEEHO cloud shell, kept for the retained cloud tests and history.
/// No entry point launches it any more; iOS ships [CarApp].
class EvReadonlyApp extends StatelessWidget {
  const EvReadonlyApp({super.key, required this.ble});

  final EvBleController ble;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EV Readonly',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: HomePage(ble: ble),
    );
  }
}
