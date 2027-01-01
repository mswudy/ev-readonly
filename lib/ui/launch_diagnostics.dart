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

/// Value of a QA launch flag in any accepted spelling: `-flag value`,
/// `--long-flag value`, `-flag=value` or `--long-flag=value`. Returns null
/// when the flag is absent and an empty string when it has no value, so the
/// callers below can reject both as "not set". QA-only, like the rest of this
/// file: these arguments choose what a diagnostic launch shows; they grant no
/// extra capability and never change normal launches.
String? _diagnosticArgumentValue(
  List<String> arguments, {
  required String shortFlag,
  required String longFlag,
}) {
  for (var i = 0; i < arguments.length; i++) {
    final arg = arguments[i].trim();
    if (arg == shortFlag || arg == longFlag) {
      return i + 1 < arguments.length ? arguments[i + 1].trim() : '';
    }
    if (arg.startsWith('$shortFlag=')) {
      return arg.substring(shortFlag.length + 1).trim();
    }
    if (arg.startsWith('$longFlag=')) {
      return arg.substring(longFlag.length + 1).trim();
    }
  }
  return null;
}

/// QA-only settings subpage to open after launch, e.g.
/// `-evSettingsPage bluetooth` (`cloud`, `testlog` or `about` also work).
/// Returns the lower-cased name, or null when the flag is absent, has no
/// value or names anything else. A valid value also puts the app on the
/// settings tab first, so going back lands on the Settings hub.
String? settingsSubpageFromArguments(List<String> arguments) {
  final value = _diagnosticArgumentValue(
    arguments,
    shortFlag: '-evSettingsPage',
    longFlag: '--ev-settings-page',
  )?.toLowerCase();
  return switch (value) {
    'bluetooth' || 'cloud' || 'testlog' || 'about' => value,
    _ => null,
  };
}

/// QA-only initial segment of the cloud page, e.g. `-evCloudTab battery`
/// (`overview`, `rides`, `messages`, `more` also work). Returns the
/// lower-cased name, or null when absent / invalid. The segment only has an
/// effect while the account is logged in; logged-out launches still show the
/// normal credential / login flow. `-evCloudScroll` then scrolls this
/// initially shown segment.
String? cloudTabFromArguments(List<String> arguments) {
  final value = _diagnosticArgumentValue(
    arguments,
    shortFlag: '-evCloudTab',
    longFlag: '--ev-cloud-tab',
  )?.toLowerCase();
  return switch (value) {
    'overview' || 'battery' || 'rides' || 'messages' || 'more' => value,
    _ => null,
  };
}

/// QA-only, throwaway (0.9.1 spike): selects the native iOS background
/// capture probe mode, `-evRideCaptureSpike timer` or `chain`. `timer` drives
/// the two polls from timers; `chain` sends the next request from the
/// previous CoreBluetooth callback. Anything else means "no spike".
String? rideCaptureSpikeModeFromArguments(List<String> arguments) {
  final value = _diagnosticArgumentValue(
    arguments,
    shortFlag: '-evRideCaptureSpike',
    longFlag: '--ev-ride-capture-spike',
  )?.toLowerCase();
  return switch (value) {
    'timer' || 'chain' => value,
    _ => null,
  };
}
