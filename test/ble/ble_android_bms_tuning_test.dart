import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The Yanyang BMS link is tuned on Android after connecting (high-priority
/// connection, then best-effort MTU) because the default connection interval
/// made the weak BMS path drop with GATT 133. These checks keep the wiring in
/// place; the real-link behaviour is verified from the N1 test log.
void main() {
  final source = File('lib/ble/ev_ble_controller.dart').readAsStringSync();

  test('BMS connect tunes the Android link after connecting', () {
    expect(source, contains('mtu: android ? null : 247'));
    expect(
      source,
      contains('await _tuneAndroidBmsLink(device);'),
      reason: 'the BMS connect flow must call the Android tuning helper',
    );
  });

  test('Android tuning requests a high-priority connection then MTU', () {
    final helper = RegExp(
      r'Future<void> _tuneAndroidBmsLink\(BluetoothDevice device\) async \{([\s\S]*?)\n  \}',
    ).firstMatch(source);
    expect(helper, isNotNull, reason: '_tuneAndroidBmsLink missing');
    final body = helper!.group(1)!;
    final priority = body.indexOf('ConnectionPriority.high');
    final mtu = body.indexOf('requestMtu(247');
    expect(priority, greaterThanOrEqualTo(0));
    expect(mtu, greaterThan(priority));
    expect(
      body,
      contains('MTU 请求失败（继续使用当前 MTU='),
      reason: 'a failed MTU request must not abort the BMS connection',
    );
  });

  test('Android BMS queries use write-without-response when supported', () {
    final helper = RegExp(
      r'bool _useBmsWriteWithoutResponse\(BluetoothCharacteristic characteristic\) \{([\s\S]*?)\n  \}',
    ).firstMatch(source);
    expect(helper, isNotNull, reason: '_useBmsWriteWithoutResponse missing');
    final body = helper!.group(1)!;
    expect(body, contains('Platform.isAndroid'));
    expect(body, contains('characteristic.properties.writeWithoutResponse'));

    final query = RegExp(r'Future<List<int>> _bmsQuery\(([\s\S]*?)\n  \}')
        .firstMatch(source);
    expect(query, isNotNull);
    final queryBody = query!.group(0)!;
    expect(
      queryBody,
      contains('withoutResponse: _useBmsWriteWithoutResponse(writeChar)'),
    );
    expect(
      queryBody,
      contains('completer.future.timeout(const Duration(seconds: 3))'),
    );
  });
}
