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
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "io.github.mswudy.evreadonly.zeeho-signin",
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
  }
}
