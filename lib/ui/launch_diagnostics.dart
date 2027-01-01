import 'package:flutter/services.dart';

/// Native diagnostics channel (iOS AppDelegate) exposing read-only process
/// launch arguments. Used only for QA launches on a real device.
const MethodChannel diagnosticsChannel = MethodChannel(
  'evreadonly/diagnostics',
);

/// Resolves the initial bottom-navigation tab from process launch arguments.
/// Defaults to the BLE ride tab; a QA/diagnostic launch can open the cloud tab
/// directly with `-evStartTab cloud` (or `-evStartTab=cloud` /
/// `--ev-start-tab=1`), e.g.
/// `pymobiledevice3 developer dvt launch "<bundle id> -evStartTab cloud"`.
/// This only chooses which tab is shown first; it grants no extra capability.
///
/// Note: iOS ignores host environment variables (Dart's `Platform.environment`
/// is empty there), so iOS passes the read-only process arguments through
/// [diagnosticsChannel] instead.
int initialHomeTabFromArguments(List<String> arguments) {
  for (var i = 0; i < arguments.length; i++) {
    final arg = arguments[i].trim();
    String? value;
    if (arg == '-evStartTab' || arg == '--ev-start-tab') {
      if (i + 1 < arguments.length) value = arguments[i + 1];
    } else if (arg.startsWith('-evStartTab=')) {
      value = arg.substring('-evStartTab='.length);
    } else if (arg.startsWith('--ev-start-tab=')) {
      value = arg.substring('--ev-start-tab='.length);
    }
    final normalized = value?.trim().toLowerCase();
    if (normalized == 'cloud' || normalized == '1') return 1;
    if (normalized == 'ride' || normalized == '0') return 0;
  }
  return 0;
}

/// QA-only initial scroll offset (logical pixels) for the cloud page, e.g.
/// `-evCloudScroll 700`. Lets on-device checks reach cards below the fold
/// without touch input; absent/invalid values leave the page at the top.
int cloudScrollOffsetFromArguments(List<String> arguments) {
  for (var i = 0; i < arguments.length; i++) {
    final arg = arguments[i].trim();
    String? value;
    if (arg == '-evCloudScroll' || arg == '--ev-cloud-scroll') {
      if (i + 1 < arguments.length) value = arguments[i + 1];
    } else if (arg.startsWith('-evCloudScroll=')) {
      value = arg.substring('-evCloudScroll='.length);
    } else if (arg.startsWith('--ev-cloud-scroll=')) {
      value = arg.substring('--ev-cloud-scroll='.length);
    }
    if (value == null) continue;
    final offset = double.tryParse(value.trim());
    if (offset == null || !offset.isFinite || offset <= 0) return 0;
    return offset.clamp(0, 4000).round();
  }
  return 0;
}
