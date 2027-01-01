import Flutter
import UIKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Register the BGAppRefreshTask launch handler before launch finishes.
    // workmanager 0.9.x requires this from the AppDelegate; the Dart side
    // schedules the task with the same identifier inside initBackgroundTasks.
    // Sideloading tools suffix the bundle id and rewrite the permitted BGTask
    // identifiers accordingly, so derive the task id at runtime.
    let bundleId = Bundle.main.bundleIdentifier ?? "io.github.mswudy.evreadonly"
    let signinTaskId = bundleId + ".zeeho-signin"
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: signinTaskId,
      frequency: NSNumber(value: 6 * 60 * 60)
    )
    // The background sign-in task runs in a separate headless engine; make
    // plugins such as flutter_secure_storage available in that engine.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Diagnostics channel: read-only process launch arguments (QA launches,
    // e.g. `-evStartTab cloud`) plus this app's private Documents directory,
    // where the local BLE test diary ("测试记录") is stored. It never exposes
    // credentials or other apps' data.
    let diagnostics = FlutterMethodChannel(
      name: "evreadonly/diagnostics",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    diagnostics.setMethodCallHandler { call, result in
      if call.method == "launchArguments" {
        result(ProcessInfo.processInfo.arguments)
      } else if call.method == "documentsPath" {
        result(NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first ?? "")
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
