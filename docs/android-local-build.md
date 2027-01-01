# Android 本地构建环境（Windows）

这台电脑已经装好可用的 Android 构建链，**新开一个终端**后可以直接本地构建，不再依赖 GitHub Actions。

## 已安装的工具链

| 组件 | 位置 / 版本 |
|---|---|
| Flutter / Dart | `C:\dev\flutter`（Flutter 3.50.4 / Dart 3.14.4） |
| JDK | `C:\dev\jdk-17`（Temurin 17.0.21.1） |
| Android SDK | `C:\dev\android-sdk`（由 `flutter config --android-sdk` 指向） |
| Platform | `platforms;android-36`（Flutter 3.50.4 的 compileSdk/targetSdk 36） |
| Build-Tools | `36.0.0`、`36.1.0` |
| NDK | `28.2.13676358`（Flutter 3.50.4 默认值） |
| Platform-Tools | `37.0.3`（adb） |
| minSdk | 24（Flutter 默认） |
| SDK 许可 | 已全部接受 |

用户环境变量已设置（**重开终端生效**）：

- `JAVA_HOME=C:\dev\jdk-17`
- `ANDROID_HOME=C:\dev\android-sdk`
- `ANDROID_SDK_ROOT=C:\dev\android-sdk`
- `PATH` 前置了 `C:\dev\jdk-17\bin`、`C:\dev\android-sdk\platform-tools`、`C:\dev\android-sdk\cmdline-tools\latest\bin`

验证：

```powershell
flutter doctor -v
java -version
adb version
```

应看到 `Android toolchain` 为 `[√]`、SDK 36.1.0、JDK 17、All Android licenses accepted。Flutter 不会再报 “Unable to locate Android SDK”。

## 本地签名（与 GitHub Actions 同一个发布密钥）

- 密钥库：`C:\Users\上汤芥菜\.android\ev-readonly-release.jks`（alias `ev-readonly`，仓库外，**不要提交/外传**）
- 私密配置：`C:\Users\上汤芥菜\.android\ev-readonly-keystore.properties`
- 已把同一份配置复制到仓库的 `android/key.properties`（该文件被 `.gitignore` 忽略）。Gradle 在所有构建中使用这个固定密钥，因此本地和 CI 产出的 APK 可以互相覆盖升级。
- 对应 GitHub Secrets：`ANDROID_KEYSTORE_BASE64`、`ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD`。
- 备份密钥库与 `ev-readonly-keystore.properties`；丢了之后新包无法覆盖安装旧包。换新 worktree 时，把这两个文件（或 `android/key.properties`）带过去。
- 若 `android/key.properties` 不存在，Gradle 会退回 debug 签名以便编译；debug 签名包不能与正式包互相覆盖升级，也不适合长期使用。

## 本地构建

在仓库根目录（当前 Android 车机分支在 `.worktrees/android-port`；合并后主仓库同样适用）：

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

产物：

```
build\app\outputs\flutter-apk\app-release.apk
```

首次构建会下载 Gradle 9.5.0 和依赖，耗时较长；后续会走缓存。`android/local.properties` 已写入：

```
sdk.dir=C\:\\dev\\android-sdk
flutter.sdk=C\:\\dev\\flutter
```

## 安装到已连接的安卓手机

```powershell
adb devices -l
adb install -r build\app\outputs\flutter-apk\app-release.apk
```

本机设备：`be06028c0221`（Xiaomi M2010J19SG，Android 13 / API 33，1080×2340 / 440 dpi，arm64）。

## 构建调试小抄

- `flutter doctor -v`：先看 Android toolchain 是否 OK。
- `flutter clean` + `flutter pub get`：Gradle/Flutter 缓存异常时使用；之后重新 `flutter build apk --release`。
- Gradle 报缺 SDK/build-tools/NDK：用 `sdkmanager` 安装对应版本（当前已装齐 Flutter 3.50.4 默认需求）。
- `adb` 报 `cannot open ...\Temp\adb.log: Permission denied`：删掉旧的 `%TEMP%\adb.log` 后重试 `adb start-server`，或设置 `ADB_TRACE` / 更换临时目录；本机已验证删除该日志即可恢复 adb。
- 需要看构建日志：`flutter build apk --release -v > build.log 2>&1`。
- 仅打调试包：`flutter build apk --debug`（debug 签名，与正式包签名不同；用于临时调试即可）。

## 与 CI 的关系

- `.github/workflows/android-apk.yml` 在 `feat/android-port`/`main` 的相关文件推送时构建带签名的 release APK，并上传 `android-apk-v<version>` artifact；它也读取同一组 `ANDROID_*` Secrets，不注入极核云端凭据。
- 本地构建与 CI 使用同一份密钥与 SDK 大版本；如果 CI 成功而本地失败，优先对照本机 `flutter doctor -v` 与 Gradle 日志。
