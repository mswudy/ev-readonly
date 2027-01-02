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

  /// Requests a foreground service. `withLocation` adds Android's `location`
  /// service type while the optional GPS feature is enabled and permitted, so
  /// fixes keep arriving with the screen locked. On Android 13+ this also asks
  /// for POST_NOTIFICATIONS first; if the user declines, the service still
  /// starts and the ongoing notification is simply hidden. Returns false when
  /// Android refuses to start the service (for example from the background) or
  /// when the platform has no handler.
  static Future<bool> start({bool withLocation = false}) async {
    try {
      return await _channel.invokeMethod<bool>('start', <String, Object>{
            'withLocation': withLocation,
          }) ??
          false;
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
