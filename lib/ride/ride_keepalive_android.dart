import 'package:flutter/services.dart';

/// Android foreground-service bridge for the local ride recorder.
///
/// The native handler lives in `MainActivity`/`RideKeepAliveService`. Other
/// platforms have no handler: every call degrades to a false/no-op result so
/// shared callers can guard with [isAvailable]-like behavior without importing
/// `dart:io` or platform-specific code.
class RideKeepAlive {
  RideKeepAlive._();

  static const MethodChannel _channel = MethodChannel(
    'evreadonly/ride_keepalive',
  );

  /// Requests a connected-device foreground service (and POST_NOTIFICATIONS on
  /// Android 13+). Returns false when permission is denied, the app is not
  /// allowed to start a foreground service, or the platform has no handler.
  static Future<bool> start() async {
    try {
      return await _channel.invokeMethod<bool>('start') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Whether the native keepalive service is currently running.
  static Future<bool> isRunning() async {
    try {
      return await _channel.invokeMethod<bool>('isRunning') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Stops the native keepalive service. Safe to call when it is not running
  /// or when the platform has no handler.
  static Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // No native service on this platform.
    } on PlatformException {
      // Best effort; the ride recorder stops regardless.
    }
  }
}
