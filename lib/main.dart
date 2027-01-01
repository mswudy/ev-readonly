import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'background/background_tasks.dart';
import 'ble/ev_ble_controller.dart';
import 'car/car_app.dart';
import 'ui/app_theme.dart';
import 'ui/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterBluePlus.setOperationQueueMode(OperationQueueMode.perDevice);
  // Optional iOS best-effort daily sign-in (Android is an offline car app).
  unawaited(_setupBackgroundTasks());
  final ble = EvBleController();
  runApp(Platform.isAndroid ? CarApp(ble: ble) : EvReadonlyApp(ble: ble));
}

Future<void> _setupBackgroundTasks() async {
  try {
    // The installed bundle id may carry a sideloading-team suffix; the signer
    // rewrites Info.plist's BGTask identifiers to match it.
    final info = await PackageInfo.fromPlatform();
    await initBackgroundTasks(bundleId: info.packageName);
  } catch (_) {
    // Background sign-in is optional; foreground check-in still works.
  }
}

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
