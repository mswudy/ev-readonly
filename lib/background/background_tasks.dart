import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../cloud/zeeho_cloud_controller.dart';

/// BGTaskScheduler identifier. Must match Info.plist
/// `BGTaskSchedulerPermittedIdentifiers` exactly on iOS.
const String zeehoSigninTaskId = 'io.github.mswudy.evreadonly.zeeho-signin';

/// Suffix appended to the *installed* bundle identifier for the background
/// task. Sideloading tools (iloader, AltStore/SideStore) append a team suffix
/// to the bundle id and rewrite the permitted BGTask identifiers to match
/// (e.g. `io.github.mswudy.evreadonly.SB5J36WU6B.zeeho-signin`). Deriving the
/// task id from the runtime bundle identifier keeps the Dart registration and
/// the AppDelegate launch handler in sync with Info.plist on those builds.
const String zeehoSigninTaskSuffix = '.zeeho-signin';

String zeehoSigninTaskIdFor(String bundleId) {
  final id = bundleId.trim();
  if (id.isEmpty) return zeehoSigninTaskId;
  return '$id$zeehoSigninTaskSuffix';
}

/// Task name passed to Workmanager. On iOS the handler receives the uniqueName
/// (the BGTaskScheduler identifier) instead, so the dispatcher does not switch
/// on this value.
const String zeehoSigninTaskName = 'zeehoSignin';

/// Background check-in is a best-effort enhancement. iOS (BGTaskScheduler) and
/// Android (WorkManager) decide if and when this runs; neither guarantees a
/// particular time. Foreground refresh/sign-in remains the primary path.
///
/// The callback runs in a separate headless Flutter engine/isolate with its own
/// plugin registrant (wired in AppDelegate.swift on iOS and by the WorkManager
/// plugin on Android). It only touches the cloud module: BLE is never started
/// from the background.
@pragma('vm:entry-point')
void zeehoBackgroundCallbackDispatcher() {
  DartPluginRegistrant.ensureInitialized();
  Workmanager().executeTask((task, inputData) async {
    ZeehoCloudController? controller;
    try {
      controller = ZeehoCloudController();
      // Reads Keychain credentials/session and performs at most one sign-in
      // attempt with status check + verification. Never refresh messages or
      // poll the vehicle here.
      await controller.runBackgroundCheckin();
    } catch (_) {
      // Best effort: never log credential or server data from this isolate.
      // Returning true avoids the OS treating a handled attempt as a crash;
      // the next scheduled window tries again.
    } finally {
      controller?.dispose();
    }
    return true;
  });
}

/// Registers the periodic sign-in request once per app launch (idempotent at
/// the OS: duplicates are rejected by BGTaskScheduler and ignored by the
/// plugin). Network is required so a check-in does not fail on a plane.
///
/// On Android the WorkManager registration also survives reboot and is subject
/// to Doze/OEM battery policy; it remains best-effort.
///
/// Failures are swallowed: background check-in is optional and must never
/// block the UI or BLE features.
Future<void> initBackgroundTasks({required String bundleId}) async {
  if (kIsWeb || (!Platform.isIOS && !Platform.isAndroid)) return;
  try {
    final taskId = zeehoSigninTaskIdFor(bundleId);
    await Workmanager().initialize(zeehoBackgroundCallbackDispatcher);
    await Workmanager().registerPeriodicTask(
      taskId,
      zeehoSigninTaskName,
      frequency: const Duration(hours: 12),
      initialDelay: const Duration(hours: 6),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
    );
  } catch (_) {
    // Ignored: foreground check-in (app open) remains the primary path.
  }
}
