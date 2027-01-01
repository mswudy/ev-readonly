import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auto-connect defaults on and persists its switch', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final ble = EvBleController();
    addTearDown(ble.dispose);
    expect(ble.autoConnect, isTrue);

    await ble.setAutoConnect(false);
    expect(ble.autoConnect, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('ble_auto_connect'), isFalse);

    await ble.setAutoConnect(true);
    expect(ble.autoConnect, isTrue);
    expect(prefs.getBool('ble_auto_connect'), isTrue);
  });

  test('persisted off switch is loaded on start', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ble_auto_connect': false,
    });
    final ble = EvBleController();
    addTearDown(ble.dispose);
    await ble.start();
    expect(ble.autoConnect, isFalse);
    // No saved device ids were provided, so nothing tried to connect.
    expect(ble.bmsWanted, isFalse);
    expect(ble.controllerWanted, isFalse);
  });

  test('BLE controller has a launch auto-connect path', () {
    final source = File('lib/ble/ev_ble_controller.dart').readAsStringSync();
    expect(source, contains('自动连接已选设备（App 启动）'));
    expect(source, contains('_autoConnectOnStart'));
    expect(source, contains('prefs.getBool(_prefsAutoConnect) ?? true'));
  });

  test('loads the remembered Yanyang design capacity on start', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'bms_design_capacity_ah': 78.0,
    });
    final ble = EvBleController();
    addTearDown(ble.dispose);
    expect(ble.lastKnownDesignCapacityAh, isNull);
    await ble.start();
    expect(ble.lastKnownDesignCapacityAh, 78.0);
  });

  test('today measured energy loads only for the current day', () async {
    final now = DateTime.now();
    final today = '${now.year}-${now.month}-${now.day}';
    SharedPreferences.setMockInitialValues(<String, Object>{
      'range_energy_day': today,
      'range_energy_wh': 12.5,
    });
    final todayBle = EvBleController();
    addTearDown(todayBle.dispose);
    await todayBle.start();
    expect(todayBle.todayMeasuredEnergyWh, closeTo(12.5, 1e-9));

    SharedPreferences.setMockInitialValues(<String, Object>{
      'range_energy_day': '2020-1-1',
      'range_energy_wh': 12.5,
    });
    final staleBle = EvBleController();
    addTearDown(staleBle.dispose);
    await staleBle.start();
    expect(staleBle.todayMeasuredEnergyWh, 0);
  });
}
