import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted "daylight high contrast" preference. Kept separate from the
/// system dark/light mode: the user can force the high-contrast light palette
/// for bright outdoor riding without changing the rest of the phone.
class CarThemeController extends ChangeNotifier {
  static const String prefsKey = 'ev_high_contrast';

  bool _highContrast = false;
  bool _disposed = false;

  bool get highContrast => _highContrast;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getBool(prefsKey) ?? false;
      if (_disposed) return;
      _highContrast = value;
      notifyListeners();
    } catch (_) {
      // Keep the default normal theme when storage is unavailable.
    }
  }

  Future<void> setHighContrast(bool value) async {
    if (_disposed || _highContrast == value) return;
    _highContrast = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefsKey, value);
    } catch (_) {
      // The current session still respects the in-memory choice.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
