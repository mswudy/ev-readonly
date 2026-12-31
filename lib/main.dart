import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:material_ui/material_ui.dart';

import 'background/background_tasks.dart';
import 'ble/ev_ble_controller.dart';
import 'ui/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterBluePlus.setOperationQueueMode(OperationQueueMode.perDevice);
  // Optional iOS best-effort daily sign-in (system decides if/when it runs).
  unawaited(initBackgroundTasks());
  runApp(EvReadonlyApp(ble: EvBleController()));
}

class EvReadonlyApp extends StatelessWidget {
  const EvReadonlyApp({super.key, required this.ble});

  final EvBleController ble;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EV Readonly',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      home: HomePage(ble: ble),
    );
  }
}
