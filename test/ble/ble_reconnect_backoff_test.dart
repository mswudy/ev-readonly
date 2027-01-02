import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';

/// 2027-01-02 21:38 log: the BMS link had been active for minutes, then a
/// GATT 133 write error dropped it. Because the consecutive-failure counter
/// was only reset when `_connectBmsOnce` returned normally (which never
/// happens on a drop), the reconnect waited the full 15 s used for the 26
/// earlier *connect* failures. The link was back ~25 s after the drop.
void main() {
  group('reconnectDelaySeconds', () {
    test('BMS uses 3/6/12/15 s for consecutive connect failures', () {
      final delays = <int>[
        for (var attempt = 1; attempt <= 6; attempt++)
          EvBleController.reconnectDelaySeconds(
            attempt,
            baseSeconds: 3,
            maxShift: 3,
          ),
      ];
      expect(delays, <int>[3, 6, 12, 15, 15, 15]);
    });

    test('controller uses 1/2/4/8/15 s for consecutive connect failures', () {
      final delays = <int>[
        for (var attempt = 1; attempt <= 6; attempt++)
          EvBleController.reconnectDelaySeconds(
            attempt,
            baseSeconds: 1,
            maxShift: 4,
          ),
      ];
      expect(delays, <int>[1, 2, 4, 8, 15, 15]);
    });

    test('a non-positive attempt is clamped to the first delay', () {
      expect(
        EvBleController.reconnectDelaySeconds(0, baseSeconds: 3, maxShift: 3),
        3,
      );
    });
  });

  group('drops of an active session restart the backoff', () {
    final source = File('lib/ble/ev_ble_controller.dart').readAsStringSync();

    test('BMS resets the attempt counter when an active link drops', () {
      final run = RegExp(r'Future<void> _runBms\([\s\S]*?\n  \}\n')
          .firstMatch(source);
      expect(run, isNotNull, reason: '_runBms not found');
      final body = run!.group(0)!;
      expect(
        body,
        contains('final wasActive = _bmsPhase == LinkPhase.active;'),
        reason: 'a drop must be classified before the phase is set to error',
      );
      expect(body, contains('if (wasActive) attempt = 0;'));
      expect(body, contains('reconnectDelaySeconds('));
      expect(body, contains('baseSeconds: 3,'));
      expect(body, contains('maxShift: 3,'));
    });

    test('controller resets the attempt counter when an active link drops', () {
      final run = RegExp(r'Future<void> _runController\([\s\S]*?\n  \}\n')
          .firstMatch(source);
      expect(run, isNotNull, reason: '_runController not found');
      final body = run!.group(0)!;
      expect(
        body,
        contains('final wasActive = _controllerPhase == LinkPhase.active;'),
      );
      expect(body, contains('if (wasActive) attempt = 0;'));
      expect(body, contains('reconnectDelaySeconds('));
      expect(body, contains('baseSeconds: 1,'));
      expect(body, contains('maxShift: 4,'));
    });
  });
}
