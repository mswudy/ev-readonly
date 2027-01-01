import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ble/ev_ble_controller.dart';

void main() {
  group('canRunLink', () {
    test('runs only for the current session while foreground and wanted', () {
      expect(
        EvBleController.canRunLink(
          disposed: false,
          foreground: true,
          wanted: true,
          session: 3,
          currentSession: 3,
        ),
        isTrue,
      );
    });

    test('rejects every stale or inactive state', () {
      bool run({
        bool disposed = false,
        bool foreground = true,
        bool wanted = true,
        int session = 3,
        int currentSession = 3,
      }) => EvBleController.canRunLink(
        disposed: disposed,
        foreground: foreground,
        wanted: wanted,
        session: session,
        currentSession: currentSession,
      );

      expect(run(disposed: true), isFalse);
      expect(run(foreground: false), isFalse);
      expect(run(wanted: false), isFalse);
      expect(run(session: 2, currentSession: 3), isFalse);
    });

    test('a BMS reconnect must not invalidate the controller session', () {
      // Sessions advance independently: the controller was restarted once
      // (session 1) while the BMS was later restarted twice (session 2).
      const bmsSession = 2;
      const controllerSession = 1;

      final bmsRuns = EvBleController.canRunLink(
        disposed: false,
        foreground: true,
        wanted: true,
        session: bmsSession,
        currentSession: bmsSession,
      );
      final controllerRuns = EvBleController.canRunLink(
        disposed: false,
        foreground: true,
        wanted: true,
        session: controllerSession,
        currentSession: controllerSession,
      );

      expect(bmsRuns, isTrue);
      expect(controllerRuns, isTrue);
    });
  });

  test('each link guard checks its own session counter', () {
    final source = File('lib/ble/ev_ble_controller.dart').readAsStringSync();

    final bmsGuard = RegExp(
      r'bool _canRunBms\(int session\) => canRunLink\(([\s\S]*?)\);',
    ).firstMatch(source);
    final controllerGuard = RegExp(
      r'bool _canRunController\(int session\) => canRunLink\(([\s\S]*?)\);',
    ).firstMatch(source);

    expect(bmsGuard, isNotNull, reason: '_canRunBms definition missing');
    expect(
      controllerGuard,
      isNotNull,
      reason: '_canRunController definition missing',
    );
    expect(bmsGuard!.group(1), contains('currentSession: _bmsSession'));
    expect(bmsGuard.group(1), isNot(contains('_controllerSession')));
    expect(
      controllerGuard!.group(1),
      contains('currentSession: _controllerSession'),
    );
    expect(
      controllerGuard.group(1),
      isNot(contains('_bmsSession')),
      reason:
          'controller must not be gated by the BMS session counter; doing so '
          'silently skips every controller connection once sessions diverge',
    );

    // No call site should still use a shared guard with a hardcoded session.
    expect(source, isNot(contains('_canRun(')));
    expect(source, contains('while (_canRunController(session))'));
    expect(source, contains('while (_canRunBms(session)'));
  });
}
