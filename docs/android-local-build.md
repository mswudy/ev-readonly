# Android 本地构建环境（Windows）

这台电脑已经装好可用的 Android 构建链，并已实际成功跑通一次本地 release 构建。**新开一个终端**后即可使用，不再依赖 GitHub Actions。

> 重要：Android 的 release 构建必须从**纯 ASCII 路径**的 Git 工作树进行。原仓库路径里的中文用户名会让 AGP 拒绝构建，也会让 Dart AOT snapshotter 读到乱码路径而失败（`Unable to read file: ...app.dill`）。因此 Android 工作树放在 `C:\dev\ev-readonly-android`，不要直接在中文路径的原工作区里跑 `flutter build apk --release`（`flutter test`/`flutter analyze` 在中文路径仍可运行）。

## 已安装的工具链

| 组件 | 位置 / 版本 |
|---|---|
| Android 工作树（`feat/android-port`） | `C:\dev\ev-readonly-android` |
| 原主工作区（`main`，iOS 侧在用） | `C:\Users\上汤芥菜\Documents\deepseek-harness\default-workspace\ev-readonly` |
| Flutter / Dart | `C:\dev\flutter`（Flutter 3.50.4 / Dart 3.14.4） |
| JDK | `C:\dev\jdk-17`（Temurin 17.0.21.1） |
| Android SDK | `C:\dev\android-sdk`（已用 `flutter config --android-sdk` 指向） |
| Pub 缓存 | `C:\dev\pub-cache`（`PUB_CACHE` 已指向这里，避开中文用户名路径） |
| Platform | `platforms;android-36`（Flutter 3.50.4 compileSdk/targetSdk 36）；插件另自动装了 `android-35` |
| Build-Tools | `36.0.0`、`36.1.0`（Flutter 默认选 36.1.0） |
| NDK | `28.2.13676358`（Flutter 3.50.4 默认） |
| Platform-Tools | `37.0.3`（adb） |
| CMake | `3.22.1`（插件构建自动安装） |
| minSdk | 24（Flutter 默认） |
| SDK 许可 | 已全部接受 |

用户环境变量已设置（**重开终端生效**）：

- `JAVA_HOME=C:\dev\jdk-17`
- `ANDROID_HOME=C:\dev\android-sdk`
- `ANDROID_SDK_ROOT=C:\dev\android-sdk`
- `PUB_CACHE=C:\dev\pub-cache`
- `PATH` 前置了 `C:\dev\jdk-17\bin`、`C:\dev\android-sdk\platform-tools`、`C:\dev\android-sdk\cmdline-tools\latest\bin`（Flutter/Git/gh 路径原本已有）

验证：

```powershell
flutter doctor -v
java -version
adb version
```

应看到 `Android toolchain` 为 `[√]`、SDK 36.1.0、JDK 17、All Android licenses accepted，且不再报 “Unable to locate Android SDK”。

## 本地签名（与 GitHub Actions 同一发布密钥）

- 主密钥库：`C:\dev\android-keys\ev-readonly-release.jks`（alias `ev-readonly`，仓库外，**不要提交/外传**）
- 私密配置：`C:\dev\android-keys\ev-readonly-keystore.properties`
- 备份也保留在 `C:\Users\上汤芥菜\.android\ev-readonly-release.jks` 与 `ev-readonly-keystore.properties`（旧路径，未删除）。
- `android/key.properties` 已复制到 `C:\dev\ev-readonly-android\android\` 和原主工作区 `...\ev-readonly\android\`，指向 `C:/dev/android-keys/ev-readonly-release.jks`；该文件被 `.gitignore` 忽略。
- 对应 GitHub Secrets：`ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`。
- 证书 SHA-256（公开指纹，可用于核对签名一致性）：`d3036f79705b3d50a0299c5e3c173014325009099fab34434e88bbd3addd78c5`。本地 APK 与 CI APK 已核对为同一证书，并且本地包能直接覆盖安装 CI 包（`adb install -r` 成功）。
- 备份 `ev-readonly-release.jks` + 私密 properties；丢失后新包无法覆盖安装旧包。换新工作树时把两个文件（或 `android/key.properties`）带过去。
- 若 `android/key.properties` 不存在，Gradle 会退回 debug 签名以便编译；debug 签名包不能与正式包互相覆盖升级，不适合长期使用。

## 本地构建

在一个新的 PowerShell 中：

```powershell
cd C:\dev\ev-readonly-android
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

已实测通过，产物：

```
build\app\outputs\flutter-apk\app-release.apk
```

当前本地构建（2027-01-01，0.9.1+25，已含后胎 110/70-12 → 默认 1402 mm）：`√ Built build\app\outputs\flutter-apk\app-release.apk (50.0MB)`，52,437,222 字节，SHA-256 `99f732e4992d59dc943382e3cc7d57e6aadbad3133da23888f716466989c5f3a`。首次构建需要下载 Gradle 9.5.0/依赖，耗时约 2–5 分钟；后续会走缓存。

说明：

- `android/local.properties` 已写入 `sdk.dir=C:\dev\android-sdk` 与 `flutter.sdk=C:\dev\flutter`。
- `android/gradle.properties` 已设 `android.overridePathCheck=true`（对原中文路径的 AGP 检查；AOT 仍要求 ASCII 路径）。
- 旧版 `workmanager` 的 Android 自动初始化已在 `AndroidManifest.xml` 中禁用（纯车机版不用后台云端签到）；否则 release 混淆后启动会因 `WorkDatabase_Impl` 崩溃。
- 构建输出里 KGP 插件弃用提示与 `cmdline-tools;latest` 位置不一致警告目前不影响成功构建。

## 安装到已连接的安卓手机

```powershell
cd C:\dev\ev-readonly-android
adb devices -l
adb install -r build\app\outputs\flutter-apk\app-release.apk
adb shell am start -W -n io.github.mswudy.evreadonly/.MainActivity
```

本机设备：`be06028c0221`（Xiaomi M2010J19SG，Android 13 / API 33，1080×2340 / 440 dpi，arm64）。已实测：本地 APK 签名校验通过、覆盖安装成功、启动无崩溃。

蓝牙/通知权限需要真机首次点击允许；测试记录落在应用专属目录，可拉取：

```powershell
adb pull /sdcard/Android/data/io.github.mswudy.evreadonly/files/Documents/ev-readonly-test-log.txt .
```

## 构建调试小抄

- `flutter doctor -v`：先看 Android toolchain 是否 OK。
- `flutter clean` + `flutter pub get`：Gradle/Flutter 缓存异常时使用；之后重新 `flutter build apk --release`。
- 不要用中文路径做 Android release 构建；如需新工作树，请建在 `C:\dev\` 这类 ASCII 路径，并携带 `android/local.properties` 与 `android/key.properties`。
- Gradle 报缺 SDK/build-tools/NDK：用 `sdkmanager` 安装对应版本（当前 Flutter 3.50.4 默认需求均已安装）。`sdkmanager.bat` 位于 `C:\dev\android-sdk\cmdline-tools\latest\bin`。
- `adb` 报 `cannot open ...\Temp\adb.log: Permission denied`：删掉旧的 `%TEMP%\adb.log` 后重试 `adb start-server`（本机已验证此方法可恢复）。
- 查看完整构建日志：`flutter build apk --release -v > build.log 2>&1`。
- 仅打调试包：`flutter build apk --debug`（debug 签名，与正式包不同；仅用于临时调试）。

## 与 CI 的关系

- `.github/workflows/android-apk.yml` 在 `feat/android-port`/`main` 的相关文件推送时构建签名 release APK，并上传 `android-apk-v<version>` artifact；它读取同一组 `ANDROID_*` Secrets，**不注入极核云端凭据**。当前 Android 纯车机版不申请联网权限。
- 本地与 CI 使用同一份发布密钥，可直接互相覆盖安装。如果 CI 成功而本地失败，先确认是否在 ASCII 路径构建、`flutter doctor -v` 是否 OK，再看 Gradle 日志。
