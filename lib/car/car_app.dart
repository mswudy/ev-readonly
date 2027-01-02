import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../ui/app_theme.dart';
import 'car_home_page.dart';

/// MaterialApp for the offline Android car edition. Kept separate from
/// `EvReadonlyApp` so the iOS/cloud app and its tests are left untouched.
class CarApp extends StatelessWidget {
  const CarApp({super.key, required this.ble, this.clock});

  final EvBleController ble;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EV Readonly',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: CarHomePage(ble: ble, clock: clock),
    );
  }
}
