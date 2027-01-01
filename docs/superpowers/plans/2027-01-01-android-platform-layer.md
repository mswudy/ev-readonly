# Android Platform Layer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers-executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Superseded (2027-01-01 21:19):** The user changed Android to an offline, pure car-dashboard edition. See `2027-01-01-android-car-mode.md` for the active plan. The Android cloud sign-in/INTERNET parts below are no longer in scope; generic platform work (permissions, diagnostics, foreground service, signing, CI) remains reusable.

**Goal:** Make the existing Flutter app installable and runnable on the connected Android 13 phone, and provide the Android platform shell the shared ride-recorder will use.

**Architecture:** Keep the existing Flutter/Dart business code and UI. Add Android-only platform capabilities: manifest permissions, a `MethodChannel` for diagnostics/log export and QA launch extras, a foreground-service bridge that keeps the Dart ride recorder alive while backgrounded, Android CI with a stable release signing key, and platform-aware user-facing copy. Shared ride math/UI remain owned by the parallel iOS work and are integrated later.

**Tech Stack:** Flutter 3.50.4 / Dart 3.14.4; Android Gradle Plugin 9.3.1, Gradle 9.5.0, Kotlin 2.4.20, Java 17; GitHub Actions `ubuntu-latest`; existing `flutter_blue_plus 2.3.17`, `flutter_secure_storage 11.2.0`, `workmanager 0.9.0+3`.

**Spec:** `docs/android-parallel-development-handoff.md` (latest handoff, 2027-01-01 20:52) and `docs/superpowers/specs/2027-01-01-local-ride-speed-records-native-background-design.md` (product rules). Do not edit those files in this branch.

## Global Constraints

- Baseline: main `5bd9c2e` (version `0.9.1+25` iOS QA probe); do not bump `pubspec.yaml` version in this branch — iOS side owns the next formal version.
- Do not modify `lib/protocol/**`, `lib/cloud/**`, shared ride math/UI (`lib/ride/**` except a new Android-only bridge), `ios/**`, or `lib/ride/ride_capture_spike.dart`.
- Existing iOS copy and behavior must remain unchanged; Android copy must not say “iOS 不允许” or “钥匙串”.
- Read-only boundary unchanged; no new network upload/telemetry; credentials never written to logs/repo.
- Android package id `io.github.mswudy.evreadonly`, label `EV Readonly`; minSdk/compileSdk from Flutter template unless a plugin requires otherwise.
- Release APK must be signed by a stable, private keystore stored outside the repo and injected into CI via GitHub Secrets; never commit `*.jks`, `key.properties`, or passwords.
- Use LF line endings for source edits in this worktree; `.worktrees/` is ignored.
- Run `flutter analyze` and full `flutter test` at each task boundary; Flutter requires unrestricted execution in this environment (no `sandbox_permissions` parameter now; policy is danger-full-access).

## Review Focus

- Android 13 first-run Bluetooth permission prompt and denial/retry path: scanning/connecting must prompt for `BLUETOOTH_SCAN`/`BLUETOOTH_CONNECT` and fail clearly if denied; no crash.
- Android 14+ foreground-service type/prerequisite and Android 13 `POST_NOTIFICATIONS` denial: starting the ride keepalive must return a clear false/no-notification state instead of crashing or silently running without a visible notification.
- App process/task removal while recording: no zombie “recording” notification after Dart stops; v1 records a gap/ends rather than faking continuity.
- Release build on a clean runner: key.properties is present only from Secrets, Gradle falls back to debug only when absent, and APK installs/upgrades with the same signature on later builds.
- Test log export on Android: `documentsPath` returns a writable app-specific external directory and `adb pull` can read the log; no native channel absence silently loses logs.

---

### Task 1: Android permissions, diagnostics channel and background sign-in

**Files:**
- Modify: `android/app/src/main/AndroidManifest.xml`
- Modify: `android/app/src/main/kotlin/io/github/mswudy/evreadonly/MainActivity.kt`
- Modify: `lib/background/background_tasks.dart` (Android registration only)
- Create: `test/android_platform_test.dart`
- Create: `docs/android-usage.md` (initial Android install/permissions/log guide; finish in Task 4)

**Interfaces:**
- Produces `MethodChannel('evreadonly/diagnostics')` methods `documentsPath` → `String`, `launchArguments` → `List<String>` from Intent extras `evStartTab`, `evSettingsPage`, `evCloudTab`, `evCloudScroll`.
- Produces WorkManager periodic task for Android when `initBackgroundTasks()` is called; same unique name/task name as iOS.
- Consumes existing Dart `launch_diagnostics.dart` and `test_log.dart`; no Dart edits required.

- [ ] **Step 1: Write failing source-contract tests** in `test/android_platform_test.dart`: manifest contains INTERNET, BLUETOOTH_SCAN (neverForLocation), BLUETOOTH_CONNECT, ACCESS_FINE_LOCATION maxSdkVersion 30, POST_NOTIFICATIONS, FOREGROUND_SERVICE, FOREGROUND_SERVICE_CONNECTED_DEVICE, `uses-feature` BLE, and the `RideKeepAliveService` declaration with `foregroundServiceType="connectedDevice"`. Assert `MainActivity.kt` registers `evreadonly/diagnostics` with `documentsPath` and `launchArguments`, maps the four extras, and `background_tasks.dart` has `Platform.isAndroid`.
- [ ] **Step 2: Run `flutter test test/android_platform_test.dart`; expect failure (missing permissions/channel/Android branch).**
- [ ] **Step 3: Add manifest permissions and `MainActivity` diagnostics handler**; add `Platform.isAndroid` to `initBackgroundTasks` and update comments.
- [ ] **Step 4: Run the new test and full suite; analyze clean.**
- [ ] **Step 5: Commit** `feat(android): add permissions, diagnostics channel and Android background sign-in`.

### Task 2: Ride-recording foreground service and Dart bridge

**Files:**
- Create: `android/app/src/main/kotlin/io/github/mswudy/evreadonly/RideKeepAliveService.kt`
- Modify: `android/app/src/main/kotlin/io/github/mswudy/evreadonly/MainActivity.kt`
- Create: `lib/ride/ride_keepalive_android.dart`
- Create: `android/app/src/main/res/drawable/ic_stat_ride.xml`
- Test: `test/android_platform_test.dart` additions

**Interfaces:**
- MethodChannel `evreadonly/ride_keepalive`: `start` → `bool` (true only if notification permission is granted and `startForegroundService` accepted), `stop` → `void`, `isRunning` → `bool`.
- Dart API: `RideKeepAlive.start()`, `RideKeepAlive.stop()`, `RideKeepAlive.isRunning()`; all catch `MissingPluginException`/errors and return false/no-op on platforms without the Android handler.
- Native service: `RideKeepAliveService`, channel `ride_recording`, notification title `骑行记录中`, body `正在本机记录里程、时速与电耗`; `START_NOT_STICKY`, `stopWithTask=true`; notification tap opens `MainActivity`.

- [ ] **Step 1: Extend `test/android_platform_test.dart`** with a mocked `RideKeepAlive` channel test (start returns true/false from native, stop invokes channel, no-plugin returns false) and source checks for service/notification/startForeground and MainActivity's `POST_NOTIFICATIONS` request + `startForegroundService`.
- [ ] **Step 2: Run the test and watch it fail.**
- [ ] **Step 3: Implement the native service, notification channel/icon, MainActivity permission + method channel handling, and Dart bridge.**
- [ ] **Step 4: Run new test + full `flutter analyze` / `flutter test`.**
- [ ] **Step 5: Commit** `feat(android): add ride keepalive foreground service and Dart bridge`.

### Task 3: Stable Android signing and CI workflow

**Files:**
- Create: `.github/workflows/android-apk.yml`
- Modify: `android/app/build.gradle.kts`
- Local private files (not committed): `~/.android/ev-readonly-release.jks`, `~/.android/ev-readonly-keystore.properties`
- GitHub Secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`

**Interfaces:**
- Workflow triggers on pushes to `main`/`feat/android-port` (path-filtered) and tags `v*`, builds `app-release.apk` with `--dart-define=ZEEHO_*` from existing repo secrets, uploads artifact `android-apk-v<version>`.
- Gradle reads `android/key.properties` when present and signs release with it; otherwise falls back to debug signing so local/CI builds without secrets still compile.

- [ ] **Step 1: Generate dedicated keystore outside the repo**, store password/alias in a private properties file with restricted ACL, and set the four GitHub secrets without printing values.
- [ ] **Step 2: Add signing config and Android workflow; verify YAML references only existing secret names and never echoes secrets.**
- [ ] **Step 3: Commit** `ci(android): build signed release APK`.
- [ ] **Step 4: Push `feat/android-port`, run the workflow, wait for success; download the artifact and verify version/signature/credential presence (presence booleans only).**

### Task 4: Real-device installation and smoke verification

**Devices:** connected `be06028c0221` (Xiaomi M2010J19SG, Android 13/API 33, 1080×2340/440dpi, arm64), adb at `carplay-lime/tools/platform-tools/adb.exe`.

- [ ] **Step 1: Install the CI APK via `adb install -r`; launch and capture home + Settings screenshots (QA extras implemented in Task 1).**
- [ ] **Step 2: Verify `documentsPath` works**: first launch writes `ev-readonly-test-log.txt` under the app-specific external Documents dir; pull it with `adb pull`; inspect for startup/lifecycle lines.
- [ ] **Step 3: Verify Bluetooth permission flow** (open Settings → 扫描附近蓝牙; grant prompt; confirm scan does not crash; no live controller needed for baseline). Check logcat for unhandled exceptions.
- [ ] **Step 4: Verify foreground-service notification path** via a debug/QA trigger once shared ride code exists or a minimal test channel invocation; confirm notification appears and stops with `stop`. Record what could not be verified without the shared ride UI.
- [ ] **Step 5: Verify cloud UI at least in logged-out state and built-in credential presence in APK (booleans only). Do not enter SMS codes or credentials.**
- [ ] **Step 6: Update `docs/android-usage.md` with build/install/log pull/background/battery notes and current verification evidence; commit.**

### Task 5: Integrate shared ride work and platform copy

**Precondition:** iOS side has landed shared `lib/ride/**`, ride UI/records, and platform copy mechanism on `main` (or a commit we can rebase/cherry-pick).

- [ ] **Step 1: Fetch and rebase `feat/android-port` onto latest `origin/main`; resolve shared-file conflicts without reverting iOS work.**
- [ ] **Step 2: Add Android platform copy (no “iOS 不允许/钥匙串” on Android) via the shared copy mechanism; keep iOS strings/tests intact.**
- [ ] **Step 3: Wire the shared ride store to start/stop `RideKeepAlive` on Android only; verify FGS + recording on device with static or live samples; accept task-removal gap behavior.**
- [ ] **Step 4: Run full analyze/tests; CI both iOS and Android; install final APK; capture evidence (home with speed, records/calibration, FGS notification, log file, lock/background behavior where feasible).**
- [ ] **Step 5: Merge/rebase to `main` only when integration is clean; keep version/tag/Release decisions with iOS side; final status report.**
