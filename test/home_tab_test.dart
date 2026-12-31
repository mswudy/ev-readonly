import 'package:flutter_test/flutter_test.dart';

import 'package:evreadonly/ui/home_page.dart';

void main() {
  group('initial home tab', () {
    test('defaults to the BLE ride tab', () {
      expect(initialHomeTab(const <String, String>{}), 0);
      expect(
        initialHomeTab(const <String, String>{'EV_READONLY_START_TAB': ''}),
        0,
      );
      expect(
        initialHomeTab(const <String, String>{'EV_READONLY_START_TAB': 'ride'}),
        0,
      );
    });

    test('opens the cloud tab when explicitly requested for QA', () {
      expect(
        initialHomeTab(const <String, String>{
          'EV_READONLY_START_TAB': 'cloud',
        }),
        1,
      );
      expect(
        initialHomeTab(const <String, String>{
          'EV_READONLY_START_TAB': '  CLOUD ',
        }),
        1,
      );
      expect(
        initialHomeTab(const <String, String>{'EV_READONLY_START_TAB': '1'}),
        1,
      );
    });
  });
}
