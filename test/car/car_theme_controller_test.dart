import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:evreadonly/car/car_theme_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('defaults to normal theme and persists high contrast', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final controller = CarThemeController();
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.highContrast, isFalse);

    await controller.setHighContrast(true);
    expect(controller.highContrast, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('ev_high_contrast'), isTrue);
  });

  test('loads a persisted high-contrast preference', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'ev_high_contrast': true,
    });
    final controller = CarThemeController();
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.highContrast, isTrue);

    await controller.setHighContrast(false);
    expect(controller.highContrast, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('ev_high_contrast'), isFalse);
  });
}
