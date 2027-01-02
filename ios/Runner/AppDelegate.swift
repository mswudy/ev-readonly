import CoreBluetooth
import CoreLocation
import Flutter
import Foundation
import UIKit
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var alwaysLocationManager: CLLocationManager?

  /// geolocator only requests When In Use (it prefers the WhenInUse usage
  /// description); the car edition needs the Always upgrade when background
  /// recording and GPS are both on. iOS shows the prompt; Dart re-reads the
  /// real authorization status afterwards, so this only triggers the request.
  private func requestAlwaysLocationAuthorization() {
    if alwaysLocationManager == nil {
      alwaysLocationManager = CLLocationManager()
    }
    alwaysLocationManager?.requestAlwaysAuthorization()
  }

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
    // QA-only, throwaway (0.9.1): native background capture spike.
    let rideCapture = FlutterMethodChannel(
      name: "evreadonly/ride_capture",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    rideCapture.setMethodCallHandler { call, result in
      RideCaptureSpike.shared.handle(call, result: result)
    }
    // Always-authorization upgrade for background GPS (see above).
    let locationPermission = FlutterMethodChannel(
      name: "evreadonly/location_permission",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    locationPermission.setMethodCallHandler { [weak self] call, result in
      if call.method == "requestAlways" {
        self?.requestAlwaysLocationAuthorization()
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

/// QA-only, throwaway native background capture probe (0.9.1).
///
/// The Dart spike coordinator hands over the two known devices, the exact
/// read frames and the AT+BOND payload once both FlutterBluePlus links are
/// live; this engine then owns both CoreBluetooth connections and writes a
/// JSON-lines raw log to `Documents/ride-spike-<mode>.jsonl`:
///
///  - `timer`: controller 0x22 every 250 ms, BMS basic/status from a 700 ms
///    timer. The old (timer-paced) design; expected to stall once iOS
///    suspends the app.
///  - `chain`: every next request is sent from the previous CoreBluetooth
///    callback (controller: 0xFFF1 notification -> next 0x22; BMS: complete
///    response -> next basic/status). No timer keeps the chain alive.
///
/// It never drives the UI or the ride records. The final background engine
/// replaces this class.
final class RideCaptureSpike: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
  static let shared = RideCaptureSpike()

  private var central: CBCentralManager?
  private var bmsUUID: UUID?
  private var ctrlUUID: UUID?
  private var bmsPeripheral: CBPeripheral?
  private var ctrlPeripheral: CBPeripheral?
  private var bmsNotify: CBCharacteristic?
  private var bmsWrite: CBCharacteristic?
  private var ctrlNotify: CBCharacteristic?
  private var ctrlWrite: CBCharacteristic?
  private var ctrlAuth: CBCharacteristic?

  private var bmsCharsReady = false
  private var ctrlCharsReady = false
  private var bmsReady = false
  private var ctrlReady = false
  private var bmsConnectAttempts = 0
  private var ctrlConnectAttempts = 0

  private var running = false
  private var mode = "timer"
  private var bondData: Data?
  private var bmsFrames: [String: Data] = [:]
  private var ctrlFrames: [String: Data] = [:]

  private var controllerTimer: DispatchSourceTimer?
  private var bmsTimer: DispatchSourceTimer?
  private var bmsNext = "basic"
  private var bmsWaiting = false
  private var bmsExpected = 0
  private var bmsReceived = 0
  private var lastBmsSend = Date()
  private var pendingCtrlFrame: (frame: Data, key: String)?
  private var foregroundObserver: NSObjectProtocol?

  // FC03 response: address(1) + function(1) + byteCount(1) + payload + CRC(2).
  private let bmsBasicResponseBytes = 3 + 79 * 2 + 2
  private let bmsStatusResponseBytes = 3 + 80 * 2 + 2

  private var logHandle: FileHandle?
  private var logURL: URL?
  private var logBytes: UInt64 = 0
  private let logLimitBytes: UInt64 = 64 * 1024 * 1024
  private var capSignaled = false
  private let logQueue = DispatchQueue(label: "io.github.mswudy.evreadonly.ride-spike.log")

  private override init() {
    super.init()
  }

  // MARK: Flutter channel

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "spikeStart":
      guard let args = call.arguments as? [String: Any],
            let mode = args["mode"] as? String, (mode == "timer" || mode == "chain"),
            let bmsIdString = args["bmsId"] as? String,
            let bmsId = UUID(uuidString: bmsIdString),
            let ctrlIdString = args["controllerId"] as? String,
            let ctrlId = UUID(uuidString: ctrlIdString),
            let bondB64 = args["bondB64"] as? String,
            let bond = Data(base64Encoded: bondB64),
            let bmsFrameStrings = args["bmsFrames"] as? [String: String],
            let ctrlFrameStrings = args["controllerFrames"] as? [String: String] else {
        result(FlutterError(code: "spike-args", message: "bad spike configuration", details: nil))
        return
      }
      var bf: [String: Data] = [:]
      for (key, value) in bmsFrameStrings {
        guard let data = Data(base64Encoded: value) else {
          result(FlutterError(code: "spike-args", message: "bad bms frame", details: key))
          return
        }
        bf[key] = data
      }
      var cf: [String: Data] = [:]
      for (key, value) in ctrlFrameStrings {
        guard let data = Data(base64Encoded: value) else {
          result(FlutterError(code: "spike-args", message: "bad controller frame", details: key))
          return
        }
        cf[key] = data
      }
      // Whitelist: only the two FC03 reads (address 1, function 3, register
      // 0x0001 x 79 / 0x0050 x 80) and the Lingbo 0x22 read request. The bond
      // payload must be exactly one AT+BOND write for a six-digit password.
      guard let basic = bf["basic"], let status = bf["status"],
            basic.count == 8, status.count == 8,
            Array(basic.prefix(6)) == [0x01, 0x03, 0x00, 0x01, 0x00, 0x4F],
            Array(status.prefix(6)) == [0x01, 0x03, 0x00, 0x50, 0x00, 0x50],
            let realtime = cf["realtime"],
            realtime == Data([0xAA, 0x55, 0x02, 0x22, 0x23]),
            let bondText = String(data: bond, encoding: .ascii),
            let bondRegex = try? NSRegularExpression(pattern: "^AT\\+BOND=[0-9]{6}\\r\\n$"),
            bondRegex.firstMatch(in: bondText, range: NSRange(bondText.startIndex..., in: bondText)) != nil else {
        result(FlutterError(code: "spike-args", message: "frame not in the spike whitelist", details: nil))
        return
      }
      do {
        try startSpike(mode: mode, bms: bmsId, ctrl: ctrlId, bond: bond, bmsFrames: bf, ctrlFrames: cf)
        result(["ok": true, "log": logURL?.path ?? ""])
      } catch {
        result(FlutterError(code: "spike-start", message: "\(error)", details: nil))
      }
    case "spikeStop":
      stopSpike("dart-stop")
      result(["ok": true, "log": logURL?.path ?? ""])
    case "spikeStatus":
      result(["active": running, "mode": mode, "log": logURL?.path ?? "", "bytes": logBytes])
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Start / stop

  private func startSpike(mode: String, bms: UUID, ctrl: UUID, bond: Data,
                          bmsFrames: [String: Data], ctrlFrames: [String: Data]) throws {
    if running {
      throw NSError(domain: "ride-spike", code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "spike already running"])
    }
    let fm = FileManager.default
    guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
      throw NSError(domain: "ride-spike", code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "no documents directory"])
    }
    let url = docs.appendingPathComponent("ride-spike-\(mode).jsonl")
    try? fm.removeItem(at: url)
    guard fm.createFile(atPath: url.path, contents: nil),
          let handle = FileHandle(forWritingAtPath: url.path) else {
      throw NSError(domain: "ride-spike", code: 3,
                    userInfo: [NSLocalizedDescriptionKey: "cannot open spike log"])
    }

    self.mode = mode
    self.bmsUUID = bms
    self.ctrlUUID = ctrl
    self.bondData = bond
    self.bmsFrames = bmsFrames
    self.ctrlFrames = ctrlFrames
    self.bmsPeripheral = nil
    self.ctrlPeripheral = nil
    self.bmsNotify = nil
    self.bmsWrite = nil
    self.ctrlNotify = nil
    self.ctrlWrite = nil
    self.ctrlAuth = nil
    self.bmsCharsReady = false
    self.ctrlCharsReady = false
    self.bmsReady = false
    self.ctrlReady = false
    self.bmsConnectAttempts = 0
    self.ctrlConnectAttempts = 0
    self.bmsNext = "basic"
    self.bmsWaiting = false
    self.bmsExpected = 0
    self.bmsReceived = 0
    self.pendingCtrlFrame = nil
    self.logURL = url
    self.logHandle = handle
    self.logBytes = 0
    self.capSignaled = false
    self.running = true

    log("eng", "evt", evt: "start mode=\(mode) bms=\(bms.uuidString) ctrl=\(ctrl.uuidString)")

    if foregroundObserver == nil {
      // The spike is launched in the foreground. Coming back to the
      // foreground after the lock window stops it (the log keeps the stop
      // event). Locking itself does not stop it.
      foregroundObserver = NotificationCenter.default.addObserver(
        forName: UIApplication.willEnterForegroundNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.stopSpike("foreground")
      }
    }

    if let central {
      if central.state == .poweredOn { maybeConnect() }
    } else {
      central = CBCentralManager(
        delegate: self,
        queue: .main,
        options: [CBCentralManagerOptionShowPowerAlertKey: false]
      )
    }
  }

  private func stopSpike(_ reason: String) {
    guard running else { return }
    log("eng", "evt", evt: "stop reason=\(reason)")
    running = false
    controllerTimer?.cancel()
    controllerTimer = nil
    bmsTimer?.cancel()
    bmsTimer = nil
    pendingCtrlFrame = nil
    if let bms = bmsPeripheral { central?.cancelPeripheralConnection(bms) }
    if let ctrl = ctrlPeripheral { central?.cancelPeripheralConnection(ctrl) }
    bmsPeripheral = nil
    ctrlPeripheral = nil
    bmsReady = false
    ctrlReady = false
    bmsWaiting = false
    bmsNotify = nil
    bmsWrite = nil
    ctrlNotify = nil
    ctrlWrite = nil
    ctrlAuth = nil
    bondData = nil
    // Wait for the queued log writes, then close the file.
    logQueue.sync {
      if let handle = self.logHandle {
        try? handle.synchronize()
        try? handle.close()
      }
      self.logHandle = nil
    }
  }

  // MARK: Logging

  private func log(_ ch: String, _ dir: String, data: Data? = nil, evt: String? = nil) {
    guard running else { return }
    let ms = Int64(Date().timeIntervalSince1970 * 1000.0)
    var obj: [String: Any] = ["t": ms, "ch": ch, "dir": dir]
    if let data {
      obj["hex"] = data.map { String(format: "%02X", $0) }.joined()
    }
    if let evt { obj["evt"] = evt }
    guard JSONSerialization.isValidJSONObject(obj),
          let json = try? JSONSerialization.data(withJSONObject: obj),
          let line = String(data: json, encoding: .utf8) else { return }
    logQueue.async { [weak self] in
      guard let self, let handle = self.logHandle, !self.capSignaled else { return }
      let lineData = Data((line + "\n").utf8)
      if self.logBytes + UInt64(lineData.count) > self.logLimitBytes {
        self.capSignaled = true
        DispatchQueue.main.async { [weak self] in self?.stopSpike("log-cap") }
        return
      }
      do {
        try handle.write(contentsOf: lineData)
        self.logBytes += UInt64(lineData.count)
      } catch {
        // Best effort: the probe result is read from whatever was written.
      }
    }
  }

  // MARK: Helpers

  private func isBmsPeripheral(_ peripheral: CBPeripheral) -> Bool {
    guard let bmsUUID else { return false }
    return peripheral.identifier == bmsUUID
  }

  private func isCtrlPeripheral(_ peripheral: CBPeripheral) -> Bool {
    guard let ctrlUUID else { return false }
    return peripheral.identifier == ctrlUUID
  }

  private func maybeConnect() {
    guard running, let central, central.state == .poweredOn,
          let bmsUUID, let ctrlUUID,
          bmsPeripheral == nil, ctrlPeripheral == nil else { return }
    let found = central.retrievePeripherals(withIdentifiers: [bmsUUID, ctrlUUID])
    guard let bms = found.first(where: { $0.identifier == bmsUUID }),
          let ctrl = found.first(where: { $0.identifier == ctrlUUID }) else {
      log("eng", "evt", evt: "peripheral-not-found")
      stopSpike("peripheral-not-found")
      return
    }
    bmsPeripheral = bms
    ctrlPeripheral = ctrl
    bms.delegate = self
    ctrl.delegate = self
    log("eng", "evt", evt: "connecting")
    central.connect(bms, options: nil)
    central.connect(ctrl, options: nil)
  }

  // MARK: CBCentralManagerDelegate

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard running else { return }
    switch central.state {
    case .poweredOn:
      maybeConnect()
    case .poweredOff, .unauthorized, .unsupported:
      log("eng", "evt", evt: "central-state=\(central.state.rawValue)")
      stopSpike("central-state")
    case .unknown, .resetting:
      log("eng", "evt", evt: "central-state=\(central.state.rawValue)")
    @unknown default:
      break
    }
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    guard running else { return }
    let isBms = isBmsPeripheral(peripheral)
    log(isBms ? "bms" : "ctrl", "evt", evt: "connected")
    peripheral.delegate = self
    if isBms {
      peripheral.discoverServices([CBUUID(string: "FFE0")])
    } else {
      peripheral.discoverServices([CBUUID(string: "FFF0"), CBUUID(string: "FFC0")])
    }
  }

  func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                      error: Error?) {
    guard running else { return }
    let isBms = isBmsPeripheral(peripheral)
    log(isBms ? "bms" : "ctrl", "evt", evt: "connect-failed \(error?.localizedDescription ?? "")")
    if isBms { bmsConnectAttempts += 1 } else { ctrlConnectAttempts += 1 }
    let attempts = isBms ? bmsConnectAttempts : ctrlConnectAttempts
    if attempts <= 3 {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
        guard let self, self.running else { return }
        self.central?.connect(peripheral, options: nil)
      }
    } else {
      stopSpike("connect-failed")
    }
  }

  func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                      error: Error?) {
    let isBms = isBmsPeripheral(peripheral)
    log(isBms ? "bms" : "ctrl", "evt", evt: "disconnected \(error?.localizedDescription ?? "")")
    guard running else { return }
    stopSpike("disconnected")
  }

  // MARK: CBPeripheralDelegate

  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard running else { return }
    if let error {
      log("eng", "evt", evt: "discover-services \(error.localizedDescription)")
      return
    }
    for service in peripheral.services ?? [] {
      peripheral.discoverCharacteristics(nil, for: service)
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                  error: Error?) {
    guard running else { return }
    if let error {
      log("eng", "evt", evt: "discover-chars \(error.localizedDescription)")
      return
    }
    let isBms = isBmsPeripheral(peripheral)
    for ch in service.characteristics ?? [] {
      let id = ch.uuid.uuidString.uppercased()
      if isBms {
        switch id {
        case "FFE1": bmsNotify = ch
        case "FFE2": bmsWrite = ch
        default: break
        }
      } else {
        switch id {
        case "FFF1": ctrlNotify = ch
        case "FFF2": ctrlWrite = ch
        case "FFC1": ctrlAuth = ch
        default: break
        }
      }
    }
    if isBms {
      if !bmsCharsReady, let notify = bmsNotify, let write = bmsWrite {
        bmsCharsReady = true
        bmsWrite = write
        log("bms", "evt", evt: "chars-ready; subscribe")
        peripheral.setNotifyValue(true, for: notify)
      }
    } else {
      if !ctrlCharsReady, let notify = ctrlNotify, let write = ctrlWrite, let auth = ctrlAuth {
        ctrlCharsReady = true
        guard let bond = bondData else {
          stopSpike("missing-bond")
          return
        }
        log("ctrl", "evt", evt: "auth-tx") // never log the bond payload
        peripheral.writeValue(bond, for: auth, type: .withResponse)
      }
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                  error: Error?) {
    guard running else { return }
    let id = characteristic.uuid.uuidString.uppercased()
    if let error {
      log("eng", "evt", evt: "notify-state \(id) \(error.localizedDescription)")
      stopSpike("notify-state")
      return
    }
    guard characteristic.isNotifying else { return }
    if id == "FFE1", isBmsPeripheral(peripheral) {
      guard !bmsReady else { return }
      bmsReady = true
      log("bms", "evt", evt: "notify-on")
      if mode == "timer" {
        startBmsTimer()
      } else {
        sendBmsRequest("basic")
      }
    } else if id == "FFF1", isCtrlPeripheral(peripheral) {
      guard !ctrlReady else { return }
      ctrlReady = true
      log("ctrl", "evt", evt: "notify-on")
      if mode == "timer" {
        startControllerTimer()
      }
      writeCtrlRealtime()
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic,
                  error: Error?) {
    guard running else { return }
    let id = characteristic.uuid.uuidString.uppercased()
    if let error {
      log("eng", "evt", evt: "write-failed \(id) \(error.localizedDescription)")
      if id == "FFC1" { stopSpike("auth-failed") }
      return
    }
    if id == "FFC1", isCtrlPeripheral(peripheral) {
      log("ctrl", "evt", evt: "auth-ok")
      if let notify = ctrlNotify {
        peripheral.setNotifyValue(true, for: notify)
      } else {
        stopSpike("no-notify-char")
      }
    }
  }

  func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                  error: Error?) {
    guard running else { return }
    if let error {
      log("eng", "evt", evt: "update-value \(error.localizedDescription)")
      return
    }
    guard let value = characteristic.value else { return }
    let isBms = isBmsPeripheral(peripheral)
    let id = characteristic.uuid.uuidString.uppercased()
    log(isBms ? "bms" : "ctrl", "rx", data: value)
    if isBms, id == "FFE1", bmsWaiting {
      bmsReceived += value.count
      if bmsReceived >= bmsExpected {
        bmsWaiting = false
        if mode == "chain" {
          let next = bmsNext
          sendBmsRequest(next)
        }
      }
    } else if !isBms, id == "FFF1", ctrlReady {
      if mode == "chain" {
        writeCtrlRealtime()
      }
    }
  }

  func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
    guard running, isCtrlPeripheral(peripheral), let pending = pendingCtrlFrame else { return }
    pendingCtrlFrame = nil
    writeCtrlFrame(pending.frame, key: pending.key)
  }

  // MARK: Polling (timer mode) and event chain (chain mode)

  private func sendBmsRequest(_ key: String) {
    guard running, bmsReady, let peripheral = bmsPeripheral,
          peripheral.state == .connected, let ch = bmsWrite,
          let frame = bmsFrames[key] else { return }
    bmsNext = key == "basic" ? "status" : "basic"
    bmsExpected = key == "basic" ? bmsBasicResponseBytes : bmsStatusResponseBytes
    bmsReceived = 0
    bmsWaiting = true
    lastBmsSend = Date()
    log("bms", "tx", data: frame)
    peripheral.writeValue(frame, for: ch, type: .withResponse)
  }

  private func startBmsTimer() {
    bmsTimer?.cancel()
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + .milliseconds(600),
                   repeating: .milliseconds(700),
                   leeway: .milliseconds(60))
    timer.setEventHandler { [weak self] in
      guard let self, self.running, self.bmsReady else { return }
      if self.bmsWaiting {
        // The timer is also the only timeout source in timer mode.
        if Date().timeIntervalSince(self.lastBmsSend) < 3.0 { return }
        self.log("bms", "evt", evt: "response-timeout")
        self.bmsWaiting = false
      }
      self.sendBmsRequest(self.bmsNext)
    }
    timer.resume()
    bmsTimer = timer
  }

  private func startControllerTimer() {
    controllerTimer?.cancel()
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + .milliseconds(250),
                   repeating: .milliseconds(250),
                   leeway: .milliseconds(30))
    timer.setEventHandler { [weak self] in
      guard let self, self.running, self.ctrlReady else { return }
      self.writeCtrlRealtime()
    }
    timer.resume()
    controllerTimer = timer
  }

  private func writeCtrlRealtime() {
    guard running, ctrlReady, let frame = ctrlFrames["realtime"] else { return }
    writeCtrlFrame(frame, key: "realtime")
  }

  private func writeCtrlFrame(_ frame: Data, key: String) {
    guard running, let peripheral = ctrlPeripheral,
          peripheral.state == .connected, let ch = ctrlWrite else { return }
    if !peripheral.canSendWriteWithoutResponse {
      // In timer mode the pending frame is flushed by the next ready or
      // notification; in chain mode the notification callback is the clock.
      pendingCtrlFrame = (frame, key)
      return
    }
    pendingCtrlFrame = nil
    log("ctrl", "tx", data: frame)
    peripheral.writeValue(frame, for: ch, type: .withoutResponse)
  }
}
