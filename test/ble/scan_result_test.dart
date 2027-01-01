import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';

ScanResult _result({
  String advName = '',
  int rssi = -50,
  String id = 'test-peripheral-id',
  List<String> services = const <String>[],
}) {
  return ScanResult(
    device: BluetoothDevice(remoteId: DeviceIdentifier(id)),
    advertisementData: AdvertisementData(
      advName: advName,
      txPowerLevel: null,
      appearance: null,
      connectable: true,
      manufacturerData: const <int, List<int>>{},
      serviceData: const <Guid, List<int>>{},
      serviceUuids: services.map(Guid.new).toList(),
    ),
    rssi: rssi,
    timeStamp: DateTime(2027, 1, 1),
  );
}

void main() {
  group('scan result to list entry', () {
    test('keeps the advertised name, rssi and advertised services', () {
      final device = scannedDeviceFromResult(
        _result(
          advName: ' LBMC-87078F ',
          rssi: -47,
          id: 'peripheral-1',
          services: <String>['fff0', '180a', 'FFF0'],
        ),
      );
      expect(device.id, 'peripheral-1');
      expect(device.name, 'LBMC-87078F');
      expect(device.rssi, -47);
      expect(device.services, <String>['180A', 'FFF0']);
    });

    test('an unnamed result uses the placeholder', () {
      final device = scannedDeviceFromResult(
        _result(services: <String>['fff0']),
      );
      expect(device.name, unnamedDeviceName);
      expect(device.services, <String>['FFF0']);
    });

    test('a nameless advertisement never overwrites a name already seen in this scan', () {
      final named = scannedDeviceFromResult(_result(advName: 'LBMC-87078F'));
      final next = scannedDeviceFromResult(_result(rssi: -60), previous: named);
      expect(next.name, 'LBMC-87078F');
      expect(next.rssi, -60);
      expect(next.services, isEmpty);
    });

    test('a previous placeholder may still be replaced by a real name', () {
      final unnamed = scannedDeviceFromResult(_result(rssi: -45));
      expect(unnamed.name, unnamedDeviceName);
      final named = scannedDeviceFromResult(
        _result(advName: 'YY-AE4S-DFE4', rssi: -46),
        previous: unnamed,
      );
      expect(named.name, 'YY-AE4S-DFE4');
    });
  });
}
