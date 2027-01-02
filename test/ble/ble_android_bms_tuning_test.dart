import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 2027-01-02: the Android BMS link switches to iOS-parity parameters after
/// the iOS foreground log showed a 20+ minute BMS session while the Android
/// phone dropped every few seconds. Android no longer requests a high-priority
/// connection interval and writes with response; it keeps only the one-time
/// best-effort MTU 247 negotiation (iOS negotiates a large ATT MTU itself).
/// These checks keep that experiment wired; real-link behaviour is verified
/// from the N1 test log.
void main() {
  final source = File('lib/ble/ev_ble_controller.dart').readAsStringSync();

  test('BMS connect negotiates MTU after connecting, without priority', () {
    expect(source, contains('mtu: android ? null : 247'));
    expect(
      source,
      contains('await _negotiateAndroidBmsMtu(device);'),
      reason: 'the BMS connect flow must call the Android MTU helper',
    );
    expect(
      source,
      isNot(contains('requestConnectionPriority')),
      reason: 'the iOS-like experiment removes high-priority requests',
    );
  });

  test('Android BMS tuning requests only the best-effort MTU', () {
    final helper = RegExp(
      r'Future<void> _negotiateAndroidBmsMtu\(BluetoothDevice device\) async \{([\s\S]*?)\n  \}',
    ).firstMatch(source);
    expect(helper, isNotNull, reason: '_negotiateAndroidBmsMtu missing');
    final body = helper!.group(1)!;
    expect(body, contains('requestMtu(247'));
    expect(body, isNot(contains('ConnectionPriority')));
    expect(
      body,
      contains('MTU 请求失败（继续使用当前 MTU='),
      reason: 'a failed MTU request must not abort the BMS connection',
    );
  });

  test('Android BMS queries use write-with-response like iOS', () {
    final query = RegExp(r'Future<List<int>> _bmsQuery\(([\s\S]*?)\n  \}')
        .firstMatch(source);
    expect(query, isNotNull);
    final queryBody = query!.group(0)!;
    expect(
      queryBody,
      contains('withoutResponse: false,'),
      reason: 'BMS reads use write-with-response like iOS',
    );
    expect(queryBody, isNot(contains('_useBmsWriteWithoutResponse')));
    expect(
      queryBody,
      contains('completer.future.timeout(const Duration(seconds: 3))'),
    );
    expect(
      source,
      isNot(contains('_useBmsWriteWithoutResponse')),
      reason: 'the old Android-only write-without-response helper is removed',
    );
  });
}
