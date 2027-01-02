import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../ui/app_theme.dart';
import 'app_updater.dart';
import 'car_home_page.dart';
import 'ios_update_checker.dart';

/// MaterialApp for the offline car edition (Android and iOS). Kept separate
/// from the legacy `EvReadonlyApp` shell so the retained cloud tests still
/// compile; no entry point launches that shell any more.
class CarApp extends StatelessWidget {
  const CarApp({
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
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EV Readonly',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      home: CarHomePage(
        ble: ble,
        isIOS: isIOS,
        appUpdater: appUpdater,
        iosUpdateChecker: iosUpdateChecker,
      ),
    );
  }
}
