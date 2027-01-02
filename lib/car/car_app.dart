import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../ble/ev_ble_controller.dart';
import '../ui/app_theme.dart';
import 'car_theme_controller.dart';
import 'car_home_page.dart';
import 'high_contrast.dart';

/// MaterialApp for the offline Android car edition. Kept separate from
/// `EvReadonlyApp` so the iOS/cloud app and its tests are left untouched.
class CarApp extends StatefulWidget {
  const CarApp({super.key, required this.ble, this.clock});

  final EvBleController ble;
  final DateTime Function()? clock;

  @override
  State<CarApp> createState() => _CarAppState();
}

class _CarAppState extends State<CarApp> {
  late final CarThemeController _themeController;

  @override
  void initState() {
    super.initState();
    _themeController = CarThemeController();
    unawaited(_themeController.load());
  }

  @override
  void dispose() {
    _themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _themeController,
      builder: (context, _) => MaterialApp(
        title: 'EV Readonly',
        debugShowCheckedModeBanner: false,
        theme: _themeController.highContrast
            ? buildHighContrastTheme()
            : buildAppTheme(Brightness.light),
        darkTheme: buildAppTheme(Brightness.dark),
        themeMode: _themeController.highContrast
            ? ThemeMode.light
            : ThemeMode.system,
        home: CarHomePage(
          ble: widget.ble,
          clock: widget.clock,
          themeController: _themeController,
        ),
      ),
    );
  }
}
