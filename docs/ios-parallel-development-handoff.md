# iOS 车机版并行开发交接（Handoff）

日期：2027-01-02 · 仓库：`ev-readonly`（Flutter 3.50.4 / Dart 3.14.4，iOS 部署目标 15.0）
读者：负责 iOS 车机版的开发者 / 代理
目标：**以 Android 车机版 0.9.1+36 为产品基线，并行交付 iOS 车机版（纯本地）**——前台功能与 Android 对齐，后台采集用 iOS 原生方案。

## 0. 先看这里（TL;DR）

1. **两条线的现状**
   - `main` `5bd9c2e`：**0.9.1+25**，极核云端只读版（`EvReadonlyApp`）+ iOS 原生后台采集 QA 探针（`RideCaptureSpike`）。
   - `origin/feat/android-port` `e993ce3`：**0.9.1+36**，Android 纯本地车机版（`CarApp`）；`flutter analyze` 干净、`flutter test` **414 项全过**；该分支已包含 `main` 的全部 iOS 云端代码与探针。
   - 当前 `lib/main.dart` 是 `Platform.isAndroid ? CarApp : EvReadonlyApp` —— **iOS 现在仍走云端版**，车机版还没在 iOS 上启用。
2. **车机版是纯本地**：不登录极核、不接云端；只有 BLE（彦阳 BMS + 凌博控制器）、本机 GPS 辅助（可选）、本机行程/骑行记录、本机日志（可选上传到自己的 N1）。现有 iOS 极核云端版**建议保留**，车机版先作为构建模式加入（见 §2.2）。
3. **不能照搬 Android 的后台方案**：Android 是 `RideKeepAliveService`（connectedDevice 前台服务 + `PARTIAL_WAKE_LOCK`）+ Dart 继续跑；iOS 没有前台服务，Dart 的 1 秒 Timer 在锁屏后会被挂起。iOS 必须走 `docs/superpowers/specs/2027-01-01-local-ride-speed-records-native-background-design.md` §5 的**原生 CoreBluetooth 事件链**方案（pre-arm + 原生接管 + 原始帧日志 + 回到前台回放）。仓库里已有 `ios/Runner/AppDelegate.swift` 的 `RideCaptureSpike` 和 `lib/ride/ride_capture_spike.dart`（**QA 探针，不是正式功能**）。
4. **开工前先确认探针状态**：`RideCaptureSpike` 是否在真机上跑过、结果如何（仓库/文档里没看到结果记录）；没跑就先按旧设计 §9.0 跑一次锁屏 10–15 分钟（`timer` vs `chain` 两模式），再决定正式实现或旧设计 §12 的兜底。**不要在没有验证后台可行性的情况下直接写正式引擎并声称“锁屏可记录”。**
5. **iOS 的真正工作量**：平台门控（Android-only 通道/文案/权限）、原生后台引擎 + Dart 回放、GPS 的 iOS 配置、诊断上传设备标签/CI、iOS 构建与真机验收。Dart 的仪表/遥测/行程/协议/日志代码大部分可以直接复用。
6. **推荐从 `origin/feat/android-port` 切分支**（例如 `feat/ios-car`）；不要从 `main` 开始（缺车机版代码）。Android 与 iOS 共享 Dart 文件，改动必须加平台门控并保持 Android 414 项测试全绿。

---

## 1. 当前状态与如何起步

### 1.1 基线事实（已核对）

| 项目 | 现状 |
|---|---|
| iOS 云端版 | `main` `5bd9c2e`，版本 `0.9.1+25`；`lib/main.dart` → `EvReadonlyApp`；`ios/Runner/AppDelegate.swift` 已有 `evreadonly/diagnostics`（`documentsPath`、`launchArguments`）、`evreadonly/ride_capture`（`spikeStart/spikeStop/spikeStatus`）、workmanager 后台签到。 |
| iOS 后台探针 | `RideCaptureSpike`（`AppDelegate.swift`）+ `lib/ride/ride_capture_spike.dart`；模式 `timer`（计时器节奏，预期会被挂起）与 `chain`（回调事件链）；原始日志写 `Documents/ride-spike-<mode>.jsonl`；仅由启动参数触发，不进 UI/记录。 |
| iOS 能力现状 | `Info.plist` 的 `UIBackgroundModes` = `fetch` + `bluetooth-central`；`BGTaskSchedulerPermittedIdentifiers` 有 `…zeeho-signin`；**没有** `NSLocationWhenInUseUsageDescription` / `NSLocationAlwaysAndWhenInUseUsageDescription`。`NSBluetoothAlwaysUsageDescription` 已有。 |
| iOS 工程 | Flutter 3.50.4；Xcode 工程 `ios/Runner.xcworkspace`；`IPHONEOS_DEPLOYMENT_TARGET = 15.0`；使用 **Swift Package Manager**（`ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage`，仓库里没有 Podfile）。 |
| iOS CI | `.github/workflows/ios-unsigned-ipa.yml`：`macos-15-intel`；push `main`/`v*` tag 或手动触发；`flutter analyze` + `flutter test`；`flutter build ios --release --no-codesign`（注入 ZEEHO 云端凭据）；ad-hoc 签名打包 unsigned IPA 并上传 artifact / 挂 Release。**当前没有注入 `EV_LOG_TOKEN`**。 |
| iOS 测试 | `test/` 下是云端版测试（`widget_test.dart`、`cloud/**`、`ride_dashboard_test.dart` 等）；车机版测试位于 `feat/android-port` 的 `test/car/**`、`test/ble/**`、`test/android_platform_test.dart` 等。 |
| Android 车机版 | `origin/feat/android-port` `e993ce3`（0.9.1+36）；`lib/main.dart` 在 Android 上运行 `CarApp`；`lib/car/**` + `lib/ble` + `lib/protocol` + `lib/ride/ride_keepalive_android.dart` + `lib/diagnostics`；Android 原生壳 `android/**`（见 §5）。 |
| Android 文档 | 车机版设计/取舍：`docs/superpowers/specs/2027-01-01-aio5-aio6-inspired-dashboard-optimization.md`（在 `feat/android-port`）；Android 构建/真机记录：`docs/android-local-build.md`（在 `feat/android-port`）。`README.md` / `DESIGN.md` 仍描述旧 iOS 云端版，**不要当作车机版规则来源**。 |

### 1.2 起步命令

```bash
git fetch origin
git switch -c feat/ios-car origin/feat/android-port
flutter pub get
flutter analyze
flutter test          # 基线：414 项全过
```

- 需要 macOS + Xcode；iOS 真机（模拟器没有 BLE）。
- `geolocator` 已在 `feat/android-port` 的 `pubspec.yaml` 里（`^14.2.0`）；`flutter pub get` 后会进入生成的 Swift package。`main` 没有这个依赖。
- 旧文档 `docs/android-parallel-development-handoff.md` 写于 Android 开工前（当时还没有车机版）；现在只有平台历史/Android 背景参考价值，**车机版规则以本文件 + 当前 Android 代码为准**。

### 1.3 建议的入口改造（iOS 车机模式）

`feat/android-port` 的 `lib/main.dart`：

```dart
runApp(Platform.isAndroid ? CarApp(ble: ble) : EvReadonlyApp(ble: ble));
```

建议改为显式构建开关（默认保持“iOS = 云端版”，不破坏现有云端用户/测试）：

```dart
const bool kCarEdition = bool.fromEnvironment('CAR_EDITION');
...
if (!kCarEdition) unawaited(_setupBackgroundTasks()); // 车机版纯本地，不需要云端签到 BGTask
runApp(kCarEdition || Platform.isAndroid ? CarApp(ble: ble) : EvReadonlyApp(ble: ble));
```

iOS 车机构建：`flutter build ios --release --no-codesign --dart-define=CAR_EDITION=true --dart-define=EV_LOG_TOKEN=...`（或 `--dart-define-from-file`）。若产品最终决定“iOS 也只发纯车机版”，把 iOS 默认入口改为 `CarApp`，并决定是否保留/隐藏云端代码；这是产品决策，见 §9。

---

## 2. 产品范围

### 2.1 iOS 车机版要做的（与 Android 0.9.1+36 对齐）

1. **四页仪表**：骑行 Tab 内二级分页「总览 / 电池 / 电机 / 行程」（顶部胶囊 + 左右滑，记住上次页）；横屏 45/55 分栏 + 左侧 rail；状态条只放两路连接状态与“有新版本”（iOS 无更新，见 §3.7）。
2. **纯本地 BLE**：彦阳 BMS + 凌博控制器只读；自动连接、扫描/选择、密码在本机 Keychain、断开、防重连会话保护；README/关于页的只读边界。
3. **统一遥测**：新鲜度、告警、功率不混源、续航修正、轮周/车速。
4. **行程**：本次/今日统计、重置本次/重置今日、预计续航来源、今日实测能耗、电耗学习（≥2 km 才采信）、骑行记录（自动保存、历史、清空、进行中快照恢复）。
5. **GPS 辅助（可选、默认关）**：方向/海拔/GPS 速度/精度、与控制器速度对照、轮周校准建议；仅本机、不记录坐标。
6. **后台记录**：设置开关默认开；锁屏/切后台保持链接与行程统计（iOS 用原生 CoreBluetooth 实现，见 §6.2）。
7. **设置/关于/测试记录**：设置分组（车辆连接 / 诊断与关于 / 辅助与后台 / 诊断日志上传 / 应用更新[仅 Android]）；关于页纯本地声明；`TestLog` 测试日记与导出/清空；可选 N1 上传。
8. **不做**：极核账号/云端、登录/签到、云控车；TPMS（传感器型号/协议未知，**不显示假数据**）；主题切换；后台 GPS；iOS 应用内自更新（见 §3.7）。

### 2.2 与现有 iOS 云端版的关系（建议）

- **保留现有云端版**：`EvReadonlyApp`、`lib/ui/**` 旧页面、`lib/cloud/**`、iOS 云端测试都不删；车机版通过 `CAR_EDITION` 构建模式加入，或以后单独做 target。
- **同一 bundle id 会互相覆盖**：如果想让同一台 iPhone 同时保留“云端版”和“车机版”，必须新增 Xcode target / Flutter flavor + 独立 bundle id（例如 `io.github.mswudy.evreadonly.car`）和显示名，并处理 SideStore 的重签名/BGTask 标识改写。若只装一个版本，继续用现有 bundle id、用构建开关切换即可。
- **纯车机版不初始化云端**：车机构建不要创建 `ZeehoCloudController`、不跑 `_setupBackgroundTasks()`（签到 BGTask）、不请求云端；`lib/car/**` 本身不 import `lib/cloud/**`。

### 2.3 旧 iOS 设计/README 与当前 Android 车机版的冲突（车机版以 Android 当前行为为准）

| 旧 iOS 文档（`main` 的 README / 2027-01-01 骑行设计） | 当前 Android 车机版（0.9.1+36） |
|---|---|
| 首页是圆屏主仪表 + 融合卡 + 云端摘要，两个底部标签 | 四页：总览/电池/电机/行程 + 设置；无云端；无时钟；速度只作次要小字 |
| 第三个标签「记录」+ 首页新增时速读数；轮周默认 `100/80-12` 1420 mm | 行程是第四页；总览底部小字车速；轮周默认 **110/70-12 → 1402 mm**（预设见 §3.1） |
| 一程 5 分钟无运动结束；1000 条记录；`ev_ride_records_v1` / `ev_ride_active_v1`；paired coverage/学习 | 3 分钟无运动保存；≥0.2 km 且 ≥30 s；最多 20 条；`ev_ride_records` / `ev_ride_in_progress`；今日/本次；来源与阈值见 §3.3 |
| 保留极核云端与首页云端回退 | 纯本地，无云端登录/页面 |
| 后台：原生引擎 10 分钟无运动/3 小时上限停止；后台靠原生引擎、回前台 Dart 回放 | Android 前台服务保持到手动断开/关闭开关；iOS 仍需原生引擎（见 §6.2 的差异处理） |
| 应用内更新（无，iOS） | Android 有 N1 自更新 APK；iOS **不做**，隐藏更新入口（见 §3.7） |

> 旧设计文档的**原生后台架构**（§5 pre-arm / 事件链 / 原始日志 / 回放 / FBP 门控 / Keychain / 状态恢复）仍然有效，是 iOS 后台的实现蓝本；**产品规则/UI/记录模型以本文件和当前 Android 代码为准**。

---

## 3. 功能对齐规则（Android 0.9.1+36 的事实）

### 3.1 BLE 与遥测

- **协议与只读白名单（两端共享，`lib/protocol/**` 不改）**
  - 彦阳 BMS：`FFE0` 服务；`FFE1` 通知；`FFE2` 写。FC03 读：`0x003F × 4`（B 代识别，连接时一次）、`0x0001 × 79`（basic）、`0x0050 × 80`（status）。带响应写（iOS）/无响应写（仅 Android 的 BMS 优化）。
  - 凌博：`FFF0` 的 `FFF1` 通知 / `FFF2` 无响应写；`FFC0/FFC1` 认证写 `AT+BOND=<6 位数字>\r\n`（唯一非读写入，每次连接一次）；读帧 `AA 55 02 20 21`（系数，一次）与 `AA 55 02 22 23`（实时）。
  - 只读门：`ReadOnlyGate`；不要新增任何其它写入。
- **链路管理（复用 `lib/ble/ev_ble_controller.dart`）**：自动连接默认开、持久化（`ble_auto_connect`）；BMS 与控制器各自独立的 session/计数器（`canRunLink` 守卫）；BMS 重连退避 **3/6/12/15 s**、控制器 **1/2/4/8/15 s**；BMS 连接后/断连时写诊断日志、连接 RSSI、每 60 s 的连接中 RSSI（`_logConnectedRssi` 异步，不阻塞轮询）；连续失败 ≥4 次后每 150 s 一次 4 s 广播探测（`_probeAdvertisementsIfDue`，日志 `广播探测：彦阳 …；控制器 …`）。**这些是 Android 0.9.1+34/36 的稳定性/诊断改动，iOS 可保留共享部分**。
- **Android-only 不要移植**：`requestConnectionPriority`、MTU 247 的 Android 调优（`_tuneAndroidBmsLink`）、BMS 无响应写（`_useBmsWriteWithoutResponse`）、`RideKeepAlive`、`AppUpdater` 安装、FGS 相关分支。iOS 上 BLE 用 `flutter_blue_plus` 现有路径即可（iOS 自动协商 MTU，FBP 的 `requestMtu` 不是 iOS 必需）；**`EvBleController` 里 `Platform.isAndroid` 的代码不要改成通用**。
- **车速**：`speedKmh = |rpm| × circumferenceMm × 60 / 1_000_000`；只有 0–160 km/h 有效；`rpm` 取 `LingboRealtimeReading.rpm` 绝对值。
- **轮周**（`lib/car/car_metrics.dart`）：范围 800–2200 mm；默认 **1402 mm**；预设 `110/70-12 → 1402`（默认）、`100/80-12 → 1420`、`90/90-12 → 1426`、`80/90-12 → 1371`；键 `ev_ride_wheel_preset`、`ev_ride_wheel_circumference_mm`。
- **新鲜度/在线**（`lib/car/car_telemetry.dart`）：控制器 >2.5 s 视为陈旧；BMS >6 s 视为陈旧；陈旧数据不显示为主数字/不参与续航与积分；状态：实时/连接中/陈旧/离线。
- **功率**：优先 BMS 的 `packVoltage × current`；BMS 不可用才用控制器的 `busVoltage × busCurrent`；绝不跨源混用。负功率（能量回收/充电）有符号显示。
- **剩余能量/续航（重要修正）**：`SOC% × (designCapacityAh ?? 78.0) × packVoltage / 1000`；**BMS 的 `remainingCapacityAh` 仅在 >0 且小于该值时才采用**（本车该寄存器恒为 78 Ah）；缺 SOC → 无续航（显示 `--`/数据不足）。电耗优先实测（`measuredWhPerKm`），否则默认 **50 Wh/km**；续航 = `floor(remainingKwh / (whPerKm / 1000))`；来源文案 `实测 xx Wh/km` / `默认 50 Wh/km` / `数据不足`。
- **告警**：SOC ≤20% 警告、≤10% 严重；温度 ≥75°C 警告、≥85°C 严重；BMS `alarmBits` 与控制器 `faultBits` 用现有协议映射/中文文案；告警不阻断仪表；当前代码未单独记录 `[alarm]` 日志（设计里的后续项）。
- **今日实测能耗**：BMS 电压×电流的梯形积分（`EvBleController._integrateBmsEnergy`，每日持久化）；用于电池页展示；**不是**骑行记录的 `energyWh`。

### 3.2 页面与视觉（复用 `lib/car/car_dashboard_page.dart`、`car_settings_page.dart`、`car_home_page.dart`）

Android 布局/内容以 `docs/superpowers/specs/2027-01-01-aio5-aio6-inspired-dashboard-optimization.md` §4 为准；当前实现可直接照抄，参考截图在 `docs/ios-handoff/`：

- **总览**：SOC 环（40–48 pt，未知不画进度；低 SOC 变色）、预计续航 + 来源、实时功率（来源 BMS/控制器不混源）；2×3 瓦片：电池总压、电池电流、单体压差、MOS 温度、控制器温度、电机温度；底部小字“车速/挡位/RPM”；无时钟；无油门开度；**不放“纯本地”胶囊**（页脚“纯本地 · 只读数据 · 无云端”保留）。
- **电池**：SOC/总压/电流/状态；24 串单体柱状图（`_CellBarsPainter`）+ 最低/最高/压差（3 位小数）；容量/SOH/次数（循环）；MOS 温度；告警；今日实测能耗。
- **电机**：挡位、转速、换算车速、母线电压/电流、控制器功率、**相电流（推断）**（`phaseCurrentAmps`；不与油门开度挂钩）、控制器/电机温度、故障码文本。
- **行程**：本次卡（里程/时长/均速/最高/能耗/电耗，重置本次）；今日卡（同字段，重置今日）；预计续航卡片（来源）；GPS 卡片；骑行记录卡（历史/清空）；说明文字（见 §6.7 的平台化文案）。
- **横屏**：45/55 分栏 + 左侧 rail（骑行/设置），页面胶囊仍放顶部；竖屏底部 tab 骑行/设置；IndexedStack 保证旋转不重建连接（当前 Flutter 已由 `configChanges`/布局切换处理）。
- **设置**：`AppScreenTitle('设置', '离线车机 · 只读数据')`；分组：车辆连接（蓝牙设备、车速校准）/ 诊断与关于（测试记录、关于与只读声明）/ 辅助与后台（后台记录、GPS 辅助）/ 诊断日志上传（自动上传、立即上传）/ 应用更新（**iOS 隐藏**）。蓝牙设备子页用共享 `BluetoothSettingsPage`；iOS 的 `storageLabel` 用「钥匙串」/「本机安全存储」。
- **关于与只读声明**：`CarAboutPage`（只读与隐私、本地存储、纯车机模式）；纯本地、不登录、数据只来自蓝牙；测试记录只在本机，开启上传才会发到用户自己的 N1。
- **安全区/设备差异**：iOS 有刘海/灵动岛和底部 Home 指示条，使用 `SafeArea`（现有 Material 页面已有）；竖屏 390×844、430×932、横屏、1.3× 字号都要测；深色/浅色都保持现有色板（`lib/ui/app_theme.dart`）。Material 组件在 iOS 上可用；若要做 iOS 原生视觉是额外任务，不在本次对齐范围。

![总览（竖屏）](ios-handoff/overview-portrait.png)
![总览（横屏）](ios-handoff/overview-landscape.png)
![电池页](ios-handoff/battery.png)
![行程页（含骑行记录/GPS 卡片）](ios-handoff/trip.png)
![设置·辅助与后台](ios-handoff/settings-background.png)

> 截图来自 Android 0.9.1+31（四页布局）与 +35（行程/设置文案）；后续版本只改了文案/记录行为，四页结构未变。只作 iOS 布局/信息层级参考。

### 3.3 行程与骑行记录（`lib/car/trip_computer.dart`）

- **计时**：生产环境 1 秒 `Timer`；`TripComputer(autoTick: false)` 供测试/回放。
- **样本**：控制器 `speedKmh`（有效 0–160，新鲜）；BMS `packVoltageVolts × currentAmps`（新鲜）。
- **本次 / 今日**：App 启动为一个本次会话；本次可在“重置本次”清零；今日按本地日历日（`ev_trip_day`）持久化，跨日清零。
- **积分**：相邻 tick 间隔 >5 秒视为缺口，不积分（不补零）；速度只计 `> 0.5 km/h` 的移动；距离 = 速度 × dt；能量 = BMS 功率 × dt（Wh，负值归 0）；今日/本次同时累计最大速度、行驶时间（移动秒）。
- **一程（骑行记录）**：第一次移动样本开启；只在该程移动时累计里程/移动时间/最高/能量（停车尾段不把能量算进该程的 Wh/km）；**连续 180 秒无移动样本** → 结算；满足 `distanceKm ≥ 0.2` 且 `movingMs ≥ 30 s` 才保存到历史；`endedAt` 为最后一次移动时间；最多保留 **20** 条（最新在前）；`resetSession`/`resetToday`/关闭（dispose）时结算符合条件的进行中骑行。
- **今日累计持久化**：`ev_trip_day`、`ev_trip_distance_km`、`ev_trip_moving_ms`、`ev_trip_max_speed_kmh`、`ev_trip_energy_wh`（约每 5 秒节流落盘）。
- **进行中快照**：`ev_ride_in_progress` **每秒**落盘（`RideRecord` 形态：`startedAt/endedAt/distanceKm/movingMs/maxSpeedKmh/energyWh`，`endedAt` = 最后移动时间）；下次启动若快照仍满足 0.2 km/30 s 则结算进历史并清掉快照；不满足则丢弃；历史在 `ev_ride_records`（JSON 数组）。**iOS 后台原生采集时 Dart 可能不在跑，原生日志/回放是后台时段的真相，不要只依赖这个快照**（见 §6.2）。
- **电耗学习**：`measuredWhPerKm`：今日里程 ≥2 km 且能量 >0 → 今日 `energy/distance`；否则本次里程 ≥2 km → 本次 `energy/distance`；否则 null（用默认 50）。**只用于预计续航与“实测电耗”，不写回云端**。
- **重置/清空**：重置本次只清本次；重置今日清零今日 + 本次（`resetToday`）；清空骑行记录只清历史（今日/本次保留）；删除不可恢复。`clearRideRecords()`。
- **日志**（`[trip]` 类别，`TestLog`）：启动时“行程开始：今日 … / … Wh，历史 N 条”；“保存骑行：… km，… 分，平均 … km/h，最高 … km/h，电耗 … Wh/km”；“恢复上次未结算的骑行：…”；“重置本次行程（今日累计保留）”；“重置今日累计与本次行程”；“清空骑行记录”。
- **iOS 注意**：当前 `TripComputer` 直接读 `EvBleController` 的实时读数并由 Timer 驱动；**iOS 后台回放需要把积分核心改成可接收带时间戳样本的形态**（建议：新增 `ingestSamples`/`replay` 入口，使前台 tick 与后台回放共用同一套累计规则；Android 现有 1s tick 行为保持不变，用测试锁定）。不能靠 iOS 后台 Dart Timer。

### 3.4 GPS 辅助（`lib/car/gps_service.dart` + `gps_telemetry.dart`，默认关）

- 设置开关 `ev_gps_enabled`（默认 false）；**首次开启才申请定位权限**；拒绝不影响其它功能；`GpsState`：off/serviceDisabled/permissionDenied/permissionDeniedForever/waiting/active/error；等待 15/30/60/120 秒的文案/日志；丢失 >10 s 转等待；定位成功日志只写精度/速度/方向/海拔，**不写经纬度**；仅本机使用，不上传。
- 参数（Android 现状）：`LocationAccuracy.high`、`distanceFilter: 0`、`intervalDuration: 1 s`、`forceLocationManager: true`（**iOS 不能传 `AndroidSettings`**）。
- **iOS 实现**：用 `AppleSettings`（或通用 `LocationSettings`）高精度、1 s；`Info.plist` 增加 `NSLocationWhenInUseUsageDescription`；**不申请 Always、不开启 location 后台模式**（本次只支持前台 GPS；Android 也只用“仅在使用时允许”，后台同样不采集 GPS）；geolocator 14.2.0 的 iOS 插件由 Swift Package Manager 引入；`NSLocationAlways...` 不要随便加（会改变审核/权限提示）。
- 方向/海拔/GPS 速度/精度/控制器速度对照、轮周建议（`gpsSuggestedWheelCircumference`）：GPS 与控制器速度都 ≥15 km/h、精度 ≤25 m、比值 0.85–1.18、轮周 800–2200；在车速校准弹层显示“GPS 辅助参考”并可一键采用（`CarSettingsPage` 的 `_WheelCalibrationSheet`）。
- **iOS 后台提醒**：App 进后台后，“仅在使用时允许”的定位会被系统停止；锁屏后台记录期间 GPS 不会更新，UI 显示等待/不可用即可（不要伪造）。

### 3.5 后台记录（功能行为；iOS 实现见 §6.2）

- 设置“后台记录（锁屏/切后台继续）”，键 `ev_background_recording`，**默认开**；关闭后恢复锁屏即暂停 BLE/行程。
- Android 实现（仅供参考，不移植）：`CarHomePage` 监听 `EvBleController`，当 `backgroundRecording && (bmsWanted || controllerWanted)` 时启动 `RideKeepAliveService`（`evreadonly/ride_keepalive` 通道），服务是 `connectedDevice` 前台服务 + `PARTIAL_WAKE_LOCK`，常驻通知“骑行记录中 / 正在本机记录里程、时速与电耗”；`EvBleController._onBackground` 在该条件下**不断开 BLE、不让 `_foreground=false`**；回前台 `_onForeground` 保持原链接；通知权限拒绝仍启动服务（通知隐藏）；启动失败回前台重试；`MainActivity.onDestroy`（Back 退出）停止服务；任务划掉由 `stopWithTask` 停止。
- iOS 必须实现同样的**用户行为**：锁屏/切后台后（默认开启）保持 BMS/控制器数据与行程记录；关开关/手动断开则不保持；回前台接续，缺口不造假。实现方式不同：iOS 用原生 CoreBluetooth 引擎 + 回放（§6.2），**没有**前台服务/常驻通知/通知权限；所以 iOS 的设置副标题与行程提示不要写“通知栏显示骑行记录中 / 建议允许通知”（见 §6.7）。
- 已知边界：Android 任务被划掉时 FGS 停止，进行中快照下次启动恢复（符合条件的）；iOS 原生日志回放覆盖后台时段；若系统强杀/重启，回放可恢复的部分如实入账，缺口不补零。

### 3.6 设置、关于、诊断与上传

- **测试记录**：`TestLog.instance`（`[yyyy-MM-dd HH:mm:ss.SSS] [category] message`，最多 1200 行；`TestLogPage` 复制/清空；文件 `ev-readonly-test-log.txt`，通过 `evreadonly/diagnostics` 的 `documentsPath` 写 Documents）。iOS 的 AppDelegate 已有该通道；车机版沿用。当前实际分类：`session/lifecycle/ui/gps/update/ble/bms/controller/scan/select/trip`（`[alarm]` 是设计里的后续项，当前未单独记录）。
- **诊断上传**（`lib/car/diagnostic_uploader.dart`，可选）：`http` POST 到 `https://pc.tajiaozaizai.top/evlogs/upload`（默认 `kDiagnosticUploadEndpoint`，可 `--dart-define=EV_LOG_ENDPOINT=...`）；`Authorization: Bearer <EV_LOG_TOKEN>`；JSON `{device, appVersion, capturedAt, log}`；响应 `{"ok":true}` 才算成功；默认自动上传开（`ev_diag_upload_enabled`），每 60 秒检查一次、内容变化才传；手动“立即上传” force；未配置 token/endpoint 时 UI 显示未配置（不崩）。**当前 device 常量硬编码为 `android-car`，iOS 要改成 `ios-car`**（或按平台/配置注入；N1 的查询/历史按 device 区分，需与 N1 侧确认）。iOS 上 60 秒 Timer 在后台/挂起时不保证运行，只在前台/被唤醒时上传；不要承诺后台持续上传。
- **Token**：绝不写入仓库/日志。Android CI 用 GitHub secret `EV_LOG_TOKEN`（`.github/workflows/android-apk.yml`）；iOS 工作流目前**没有**注入，需增加（见 §6.6）。本机开发可用 `--dart-define=EV_LOG_TOKEN=...` 或 `--dart-define-from-file`；token 在开发机的 `C:\dev\android-keys\evlogs-token.txt`（**不要把内容贴到日志/文档/提交**）。默认 endpoint 不是秘密，但不要公开 APK/token。
- **关于页/设置文案**：iOS 用“钥匙串”措辞（`BluetoothSettingsPage(storageLabel: '钥匙串')`），Android 用“安全存储”；其余纯本地声明复用。
- **N1 与 Android 的关系**：`/evlogs/app/latest`、`/evlogs/app/download` 是 Android APK 自更新；iOS 不使用；iOS 分发见 §3.7/§6.6。

### 3.7 应用更新（iOS 不做自更新）

- Android 的 `AppUpdater`（`/app/latest` 取 `versionCode/sha256/size/notes`；`/app/download` 下载 APK；`evreadonly/updater` 原生校验签名/包名/版本并调起安装器；`CarHomePage` 自动检查并在 SnackBar/状态条提示“新版本”；设置里有“应用更新”卡）。**iOS 没有 APK/安装器通道**。
- iOS 车机版：**隐藏“应用更新”分组**、跳过 `AppUpdater.start()`/自动检查与 SnackBar；设置里保留版本号展示即可；发布走 CI unsigned IPA / SideStore（或 TestFlight，若用户有开发者账号）。若要“有新版提示”，只能提示到下载页，不做自动下载/安装。不要复用 N1 的 APK URL。
- 版本：`feat/android-port` 的 `pubspec.yaml` 是 `0.9.1+36`（共享分支）；`main` 是 `0.9.1+25`。iOS 车机版要单独发版时再定版本号（建议在 iOS 分支统一改，避免与 Android 冲突）；iOS 的 CFBundleShortVersionString/CFBundleVersion 由 Flutter 的 `version` 派生。

---

## 4. 关键常量 / 存储键 / 日志速查

| 项 | 值/键 |
|---|---|
| 轮周 | 默认 1402（110/70-12）；预设 100/80-12=1420、90/90-12=1426、80/90-12=1371；范围 800–2200；`ev_ride_wheel_preset`、`ev_ride_wheel_circumference_mm` |
| 新鲜度 | 控制器 2.5 s；BMS 6 s |
| 告警阈值 | SOC 20/10%；温度 75/85°C |
| 默认电耗 | 50 Wh/km；设计容量兜底 78 Ah |
| 行程 | tick 1 s；缺口 >5 s 不计；移动 >0.5 km/h；一程 ≥0.2 km 且 ≥30 s；无移动 180 s 保存；最多 20 条 |
| 今日键 | `ev_trip_day`、`ev_trip_distance_km`、`ev_trip_moving_ms`、`ev_trip_max_speed_kmh`、`ev_trip_energy_wh` |
| 记录键 | `ev_ride_records`、`ev_ride_in_progress` |
| BLE/设置键 | `ble_auto_connect`、`bms_remote_id`/`bms_remote_name`、`controller_remote_id`/`controller_remote_name`（见 `EvBleController` 的 `_prefs*` 常量）、`ev_background_recording`、`ev_gps_enabled`、`ev_diag_upload_enabled`、`bms_design_capacity_ah`、`range_energy_day`/`range_energy_wh`、`ev_dashboard_page`（仪表页记忆，见 `car_dashboard_page.dart` 的 `_prefsPage`） |
| 日志 | `TestLog` 1200 行；实际使用的分类 `session/lifecycle/ui/gps/update/ble/bms/controller/scan/select/trip`（`[alarm]` 仍是设计里的后续项，当前未单独记录）；文件 `ev-readonly-test-log.txt`（Documents） |
| 诊断上传 | `POST https://pc.tajiaozaizai.top/evlogs/upload`；Bearer；`{device, appVersion, capturedAt, log}`；Android `device=android-car` → iOS 改 `ios-car` |
| BLE UUID | 彦阳 FFE0/FFE1/FFE2；凌博 FFF0/FFF1/FFF2 + FFC0/FFC1（`AT+BOND` 认证） |
| 包名/Bundle | `io.github.mswudy.evreadonly`（如与云端版共存需另定 `.car` target/bundle） |

---

## 5. 文件复用地图（基于 `feat/android-port`）

| Android 车机文件 | iOS 处理 | 说明 |
|---|---|---|
| `lib/protocol/**` | **直接复用** | 两端共享；只读白名单/解析不变 |
| `lib/car/car_metrics.dart`、`car_telemetry.dart`、`gps_telemetry.dart` | **直接复用** | 纯 Dart 计算/派生模型，现有 `test/car/**` 可跑 |
| `lib/car/trip_computer.dart` | **复用 + 扩展** | 规则见 §3.3；iOS 需加“带时间戳样本回放”入口，且保留 `ev_ride_in_progress` 恢复；`[trip]` 日志复用 |
| `lib/car/gps_service.dart` | **复用 + iOS 分支** | `AndroidSettings(forceLocationManager: true)` 不能用于 iOS；按平台用 `AppleSettings`；Info.plist 加 WhenInUse；不启用后台定位 |
| `lib/car/car_dashboard_page.dart`、`car_app.dart`、`car_home_page.dart` | **复用 + 平台门控** | UI/布局复用；`CarHomePage` 的 `RideKeepAlive`/`AppUpdater`/`_verifyKeepAliveOnResume` 在 iOS 换/跳过；`_onBackground` 语义在 iOS 不同 |
| `lib/car/car_settings_page.dart` | **复用 + 文案/入口调整** | 隐藏“应用更新”；后台记录/GPS 文案按 iOS 改（无通知栏、无屏幕常亮提示）；蓝牙设备子页 `storageLabel` 用钥匙串；关于页复用 |
| `lib/ble/ev_ble_controller.dart` | **复用 + 扩展 iOS 原生接管钩子** | `Platform.isAndroid` 的 BMS 调优/MTU 不要移植；后台记录分支在 iOS 必须改成“交给原生引擎”；`backgroundRecording` 开关、自动连接、会话守卫、RSSI/广播探测可保留（探测在 iOS 前台可用，后台由引擎负责） |
| `lib/ride/ride_keepalive_android.dart` | **不要用于 iOS** | Android 前台服务通道；iOS 用新的 `ride_capture` 桥接 |
| `lib/car/app_updater.dart` | **iOS 不使用** | `evreadonly/updater` 是 Android 原生；N1 `/app/latest` 是 APK 元数据；隐藏入口/禁用实例 |
| `lib/car/diagnostic_uploader.dart` | **复用 + 设备标签** | `kDiagnosticUploadDevice` 改为可注入/平台值（iOS `ios-car`）；CI 注入 `EV_LOG_TOKEN`；后台 Timer 不保证 |
| `lib/diagnostics/test_log.dart` | **直接复用** | iOS AppDelegate 已有 `documentsPath`（Documents） |
| `lib/ui/bluetooth_settings_page.dart`、`settings_widgets.dart`、`app_theme.dart`、`test_log_page.dart`、`about_page.dart` 等 | **复用** | 车机设置/蓝牙子页依赖现有共享组件；`storageLabel` 平台化；旧云端页 `lib/ui/ride_page.dart` 等不改/仍归云端版 |
| `lib/ride/ride_capture_spike.dart` + `ios/Runner/AppDelegate.swift` 的 `RideCaptureSpike` | **iOS 专属；评估后升级/替换为正式引擎** | 目前是 QA 探针（`timer`/`chain`，`Documents/ride-spike-*.jsonl`）；正式引擎蓝图见旧设计 §5；通道 `evreadonly/ride_capture` |
| `lib/background/background_tasks.dart`、云端 `lib/cloud/**` | **车机版不初始化** | 纯车机构建不跑签到 BGTask/云端；云端版保留 |
| `lib/main.dart` | **改入口** | `CAR_EDITION` 定义 + iOS 分流；车机模式跳过 `_setupBackgroundTasks()` |
| `ios/Runner/**`、`Info.plist`、`ios-unsigned-ipa.yml` | **iOS 专属改造** | 原生引擎、Info.plist 定位 key、构建参数、EV_LOG_TOKEN、真机验证 |
| `test/car/**`、`test/ble/**`、`test/android_platform_test.dart`、`test/**` 的共享部分 | **复用/新增 iOS 测试** | 共享测试在 iOS 分支继续全绿；新增后台桥接/回放/平台门控测试 |
| `android/**`、`docs/android-local-build.md` | **Android 专属** | 不改；参考 FGS 行为即可 |

---

## 6. iOS 平台专项

### 6.1 必须做的平台门控（Android 行为保持不变）

1. **`lib/main.dart`**：见 §1.3；`CAR_EDITION` 构建开关；车机模式不初始化云端/签到 BGTask。
2. **`lib/car/car_home_page.dart`**：
   - `_syncKeepAliveFromBle` / `_runKeepAliveSync` / `_verifyKeepAliveOnResume` / `dispose` 的 `RideKeepAlive`：仅在 Android 调用；iOS 改为调用 iOS 采集桥（§6.2），不要再调用 `evreadonly/ride_keepalive`（会返回 false 并写“后台记录服务：启动失败”日志）。
   - `AppUpdater _appUpdater`：iOS 不创建/不自动检查/不弹 SnackBar（`_onUpdaterChanged` 等）；`CarSettingsPage` 隐藏应用更新分组。
   - `_wasBackgrounded` 的更新检查逻辑：iOS 可保留，但更新器已禁用。
3. **`lib/ble/ev_ble_controller.dart`**：
   - `_onBackground` 的“后台记录保持连接”分支**仅 Android**；iOS 后台必须释放 FBP 并让原生引擎接管（旧设计 §5.2/§5.3 的 pre-arm、`captureActive` 门控、自动连接在非前台跳过）。不要指望 Dart Timer 在 iOS 后台运行。
   - `backgroundRecording` 开关（默认开）保留，作为 iOS pre-arm/停止原生的条件之一；`setBackgroundRecording` 日志/`ev_background_recording` 键可复用。
   - Android-only 调优保持 `Platform.isAndroid` 判断；不要让 iOS 走 `requestConnectionPriority`/无响应写等路径。
4. **`lib/car/gps_service.dart`**：平台分支选择 `AppleSettings`/`LocationSettings`；不要传 `AndroidSettings`；`forceLocationManager` 仅 Android；权限申请走 geolocator 的 iOS 实现；Info.plist 加 `NSLocationWhenInUseUsageDescription`。
5. **`lib/car/diagnostic_uploader.dart`**：`kDiagnosticUploadDevice` 平台化（iOS `ios-car`）；确保 token 由 `EV_LOG_TOKEN` 注入；iOS 上传只在前台/被唤醒，不承诺后台。
6. **文案**：见 §6.7；`car_settings_page.dart` 的后台记录副标题/底部说明，`car_dashboard_page.dart` 行程页底部说明目前包含“通知栏显示‘骑行记录中’/建议允许通知”——iOS 要改成原生后台的说法（例如“锁屏/切后台继续记录（系统蓝牙后台）；耗电会增加”）。
7. **不要改坏 Android**：每次改共享 Dart 后跑全量 `flutter test`（414 项）与 `flutter analyze`；Android 相关逻辑需有 `Platform.isAndroid` 或可注入策略，测试不能依赖运行平台（主机测试默认非 iOS，需用显式注入/`@visibleForTesting` 策略）。

### 6.2 iOS 后台采集（最大风险，原生 CoreBluetooth）

**为什么不能照搬 Android**：iOS 没有前台服务；`bluetooth-central` 只在 CoreBluetooth 回调到来时把被挂起的 App 唤醒（约 10 s 处理时间），**计时器不会唤醒挂起的 App**。我们的两条链路都是“请求→应答”：BMS 写 FC03 才有回包、控制器写 0x22 才有 0x22。所以稳定态必须由**回调接续请求**（事件链），不能用 Dart 1 s Timer 或原生计时器驱动。仓库里已有可直接抄/验证的 `RideCaptureSpike`（`chain` 模式）与旧设计 §5 的完整规则。

**开工前验证（优先）**
- 确认 `RideCaptureSpike` 是否已在真机跑过（锁屏 10–15 分钟，`timer` vs `chain`）；结果是否满足：`chain` 连续 ≥10 分钟有帧、控制器帧最长间隔 ≤10 s、BMS basic/status 成对帧最长间隔 ≤15 s、无写队列卡死、无明显异常耗电。若没有结果，先按旧设计 §9.0 跑探针（需要真 iPhone、车通电在蓝牙范围内）。
- 不通过 → 停下并按旧设计 §12 由用户选兜底（仅前台记录；或最简“尽力而为”且如实标缺口）；**不要把未验证的后台能力写进 UI/记录宣传**。

**正式方案（摘要，细节以旧设计 §5 为准）**
1. **原生引擎**（建议新文件 `ios/Runner/RideCaptureEngine.swift`，单例；`CBCentralManager(delegate:queue:options:[CBCentralManagerOptionRestoreIdentifierKey: "io.github.mswudy.evreadonly.ride-capture"])`；**在 `didFinishLaunchingWithOptions` 中、Flutter 之前创建**，实现 `centralManager(_:willRestoreState:)`；`Info.plist` 保留 `bluetooth-central`；不要给 FlutterBluePlus 开 `restoreState`，避免两个 central 争同一外设）。
2. **pre-arm**：Dart 在前台把配置交给原生（BMS/控制器外设 UUID、读取帧 base64、`controllerBond`、时间参数）；原生自己监听 `didEnterBackgroundNotification`，在 armed 且条件满足时用 `beginBackgroundTask` 覆盖连接/认证阶段；不依赖 Dart 的 `paused` 回调时效。Dart 在 `paused/hidden` 强制落盘并释放 FBP 链接（取消订阅/断开，但不清除设备/wanted/学习），在 `resumed` 先停原生 → 读/回放日志 → 恢复 FBP/自动连接。
3. **armed 条件**（与 Android 用户行为对齐，建议）：`backgroundRecording` 为真 且 有保存的 BMS/控制器 且 `(bmsWanted || controllerWanted)`（或当前至少一路在线/有活动行程）；关闭开关、手动断开、自动连接关闭等→ disarm。iOS 无后台扫描，只用已保存外设 `retrievePeripherals`。
4. **事件链**：BMS 写 basic → `FFE1` 收到完整响应后写 status → 收到 status 后写下一轮 basic；控制器写 0x22 → `FFF1` 通知后写下一帧；不依赖计时器稳态（超时/断档/停止在回调里按时间戳判断）；BMS 用带响应写（FFF2 在 iOS 是带响应），控制器 FFF2 无响应写；`controllerBond` 只经 FFC1 写（带响应），认证事件只记 `event: auth`，不记 hex。
5. **原生日志**：JSON Lines，append-only，`seq`、`wallMs`、`ch`(bms/controller/engine)、`dir`(tx/rx/evt)、`hex`/`event`；写 Application Support 的 `ride_capture/capture-<id>.jsonl`（或与旧设计一致）；不写密码/账号/位置；每次采集一个文件，停止后保留 `lastCapture` 供 Dart 回放；重启/状态恢复时追加同一路径。
6. **停止/重连**：断连回调里重连（有限次）；无帧/无运动/最长时长等按旧设计在**回调中**判断；回前台即停原生并保留日志。**与 Android 的差异需用户拍板**：Android 后台保持链路直到手动断开/关开关（不因无运动自动停），旧 iOS 设计是 10 分钟无运动/3 小时上限停止。建议要么与 Android 对齐（一直保持，仅在控制器长时间无帧时重连/停止），要么明确写入 UI/文档；不要让用户以为“锁屏 52 分钟后没记录是系统限制”却又在 Android 上不同。
7. **Dart 回放与 TripComputer**：回到前台/下次启动必须先消费未读的原生日志（即使 App 被杀后在后台重启，日志还在）。按原始帧用 `YanyangProtocol`/`LingboProtocol` 解析成带时间戳的样本，喂给与前台共用的积分核心（推荐给 `TripComputer` 加 `ingestSamples`/`replay` 入口），再恢复前台实时采样；`>5 s` 缺口不积分；不伪造连续；`[trip]` 日志保留；符合条件的骑行按 §3.3 规则保存。`ev_ride_in_progress` 快照只在 Dart 活着时每秒写，后台时段以原生日志为准。
8. **FBP 门控**：原生 `active/armed` 期间，Dart 在后台不得自动连接/扫描/抢外设；`EvBleController.start()`、`_onForeground`、自动连接在 `captureActive` 或 App 非 `resumed` 时跳过（旧设计 §5.2/§5.3）；回前台按协调器顺序（停原生 → 回放 → 重连 FBP）；原生与 FBP 不能同时持有同一外设。`stopCapture`/`disarm` 幂等。
9. **Keychain**：`controllerBond` 存原生 Keychain（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`，锁屏可读）；`disarm/stop` 清除；日志绝不写密码。
10. **Channel**：现有探针是 `evreadonly/ride_capture`（`spikeStart/spikeStop/spikeStatus`）；正式接口可沿用旧设计 §5.3 的 `armCapture/disarmCapture/stopCapture/status/clearLog`（或另起名，不要和探针混淆）。Dart 侧新增桥接（可注入 fake 供测试）。
11. **iOS 通知/权限**：车机版后台记录**不需要**通知权限/常驻通知；不要写“通知栏显示骑行记录中”。`Info.plist` 保持 `bluetooth-central`；不需要 `location` 后台模式（GPS 是前台可选）。
12. **测试**：模拟/真机；原生引擎的真机验收见 §8；Dart 侧加“回放日志→记录/今日/学习”的纯逻辑测试（用固定 raw 样本，断言缺口/停车/最高/电耗与 Android 规则一致）；桥接用 mock MethodChannel 测试 armed/stop/回前台顺序与平台门控。

### 6.3 需要用户拍板的后台差异

- 无运动停止：Android 不自动停（直到手动断开/关开关）；旧 iOS 设计 10 分钟无运动/3 小时上限。推荐： iOS 与 Android 对齐或给更长上限，并在 UI/文档写清；不要让“后台记录”在锁屏停车 10 分钟后悄悄失效。
- 是否要“任务被系统结束/重启后继续后台采集”：iOS 的 CoreBluetooth 状态恢复 + 原生日志可以尽力恢复，但不保证用户强杀后继续；旧设计已写明，不承诺 100%。Android 划掉任务会停 FGS（由快照恢复符合条件的进行中骑行）。
- 若探针不通过：选择旧设计 §12 的兜底（仅前台 / 尽力而为并标缺口 / 其它硬件方案）；不要静默降级。

### 6.4 GPS（iOS）

- 见 §3.4；`Info.plist` 加 `NSLocationWhenInUseUsageDescription`；只前台；不申请 Always/不启用 `location` 后台模式；`AppleSettings` 或 `LocationSettings`；不写坐标日志；GPS 卡片在无定位时显示等待/重试/打开系统设置；`forceLocationManager` 仅 Android。
- 外接/后台 GPS 不在范围；若用户要锁屏后也记录 GPS 轨迹：需要 `NSLocationAlwaysAndWhenInUseUsageDescription` + `UIBackgroundModes` 加 `location` + 后台权限流程（并考虑 iOS 审核/耗电）；Android 当前同样不做后台 GPS。这是后续需求，先确认。

### 6.5 诊断上传（iOS）

- `DiagnosticUploader` 复用；`device` 改为 `ios-car`（或可配置）；`EV_LOG_TOKEN` 通过构建参数/CI secret 注入；endpoint 默认 `https://pc.tajiaozaizai.top/evlogs`（HTTPS 可用）；iOS 前台自动上传/手动上传；后台 Timer 不保证；不要显示 token；N1 的 `/evlogs/latest?device=ios-car` 可用于远程看日志（需与 N1 侧确认 device 标签）。
- Android CI `.github/workflows/android-apk.yml` 已使用 `EV_LOG_TOKEN`；iOS workflow 需要加同名 secret/参数（见 §6.6）。本机 token 文件在开发机的 `C:\dev\android-keys\evlogs-token.txt`，**不要提交/打印**。

### 6.6 CI / 构建 / 分发

- 现有 `.github/workflows/ios-unsigned-ipa.yml`：`macos-15-intel`、Flutter 3.50.4、`flutter analyze` + `flutter test`、`flutter build ios --release --no-codesign --dart-define=ZEEHO_* ...`、ad-hoc 签名 → unsigned IPA artifact / Release。**只触发 `main` 推送和 `v*` tag，当前不注入 `EV_LOG_TOKEN`，不构建 `CAR_EDITION`**。
- iOS 车机版：新增/改造一个工作流或 job（例如 `ios-car-unsigned-ipa.yml`，触发 `feat/ios-car`、`feat/android-port` 或手动）：
  - `flutter build ios --release --no-codesign --dart-define=CAR_EDITION=true --dart-define=EV_LOG_TOKEN="${{ secrets.EV_LOG_TOKEN }}"`；
  - 车机构建不需要 ZEEHO 凭据；保留云端工作流不动；
  - 继续用 unsigned/ad-hoc IPA + SideStore/iloader 安装（或 TestFlight，由用户决定）；ad-hoc 签名/重写 BGTask IDs 的逻辑照旧（车机版没有 BGTask 签到，但保持可行）；
  - 版本/包名：决定是否与云端版共存（新 target/bundle id）；否则同一 bundle id 的安装会覆盖云端版；`pubspec.yaml` 版本在共享分支上先不要乱改，发版前统一。
- SPM 工程没有 Podfile：`flutter pub get` 生成插件包；`geolocator` 的 iOS 端自动引入；`Info.plist` 定位 key 必须加；如果 `flutter build ios` 报插件/部署目标问题，核对 `IPHONEOS_DEPLOYMENT_TARGET=15.0` 与生成的 Swift package。
- 目前 Android 车机版有 `EV_LOG_TOKEN` 的 Android CI；iOS 侧只做自己工作流，不改 Android 工作流。
- 构建本机要求 macOS + Xcode；本仓库在 Windows 上只能读代码/跑 Dart 测试，不能构建 iOS。真机验证必须用 iPhone（iOS 15+）。

### 6.7 文案（iOS 与 Android 的差异）

| Android 文案（`car_settings_page.dart` / `car_dashboard_page.dart`） | iOS 车机版建议 |
|---|---|
| 后台记录副标题：“锁屏/切后台继续 BLE 与行程统计；通知栏显示‘骑行记录中’，耗电会增加” | “锁屏/切后台继续记录（系统蓝牙后台）；耗电会增加” |
| 行程页说明：“开启后台记录：锁屏/切后台会继续记录（建议允许通知，以便看到‘骑行记录中’）；断连超过 5 秒的时段不计。” | “开启后台记录：锁屏/切后台会继续记录（系统蓝牙后台）；断连超过 5 秒的时段不计。” |
| 蓝牙设备页 `storageLabel: '安全存储'` | `'钥匙串'`（或“本机安全存储”） |
| 设置底部：“车机模式不登录极核账号…更新只从你的 N1 下载并校验签名。” | 去掉“更新只从 N1 下载并校验签名”（iOS 无应用内更新；保持“纯本地、只读、测试记录只在本机/开启上传才到你的 N1”） |
| 应用更新分组 | iOS 隐藏；保留版本信息 |
| 关于/只读声明 | 复用，但把“安全存储”换成 iOS 习惯措辞（钥匙串）；不要出现“iOS 不允许…”之类旧云端版文案 |
| 日志/GPS 相关 | 不出现“通知栏/后台服务/前台服务”字样；后台记录用“系统蓝牙后台”表述 |

- 纯本地车机版不要用旧云端版 README/DESIGN 的“锁屏停止、回前台恢复”“转速代替时速”等描述；车机版自己的文档/关于页写清“本地优先、支持后台记录（iOS 为系统蓝牙后台，尽力而为）、GPS 可选仅前台、TPMS 未接”。

### 6.8 iOS 测试策略

- 主机/CI：全量 `flutter analyze` + `flutter test`（414 项）+ 新增 iOS 相关测试：
  - `TripComputer` 回放：固定 raw 日志/样本 → 记录/今日/最高/电耗/缺口与 Android 测试同规则；`ev_ride_in_progress` 恢复；`[trip]` 日志。
  - 平台门控：`CAR_EDITION` / 非 Android 下不创建 AppUpdater、不调用 `RideKeepAlive`；`GpsService` 平台设置选择（可注入）；`DiagnosticUploader` device 值；`main.dart` 入口（可抽成纯函数/可测试）。
  - 后台桥：mock MethodChannel 测试 `arm/disarm/stop/status` 调用顺序、回前台回放、FBP 释放/重连门控（旧设计 §5.2 顺序）。
  - 布局：iPhone 390×844、430×932、横屏、1.3× 字体；四页 + 设置 + 行程 + 关于；SafeArea。
- 真机（必须，iPhone + 车）：
  1. 打开 App（车机版），授予蓝牙；设置里选彦阳/凌博、输入 6 位密码（只存 Keychain）；连接；四页数据/告警/新鲜度/续航正确；自动连接开/关；断开。
  2. 行程：骑一小段（>30 s、>0.2 km）；停车 3 分钟后记录出现；Wh/km 合理；今日/本次；重置/清空；删除确认；≥2 km 后“实测电耗”进入续航来源。
  3. 后台：**先**在车旁连接两路，锁屏 10–15 分钟（车停止或慢速、手机不动）；解锁检查行程/记录/日志（原生 raw 日志与 `[trip]`），对比是否覆盖、是否有缺口；再测“锁定后直接放口袋骑行”与“锁屏后不动 15 分钟再骑”等场景；与 Android 行为对照。
  4. GPS：室外前台 1–2 分钟看 GPS 卡片/方向/海拔/速度/精度与轮周建议；拒绝权限/系统关闭的提示；后台不采集（不应显示假数据）。
  5. 诊断：测试记录落盘/复制/清空；上传（有 token 时）到 N1，`/evlogs/latest?device=ios-car` 可读；无 token 时显示未配置；日志无 token/密码/经纬度。
  6. 权限/边界：拒绝蓝牙/定位；蓝牙关闭再打开；强杀后重启：原生日志回放/缺口；与云端版共存/覆盖行为（按最终决定）。
- 证据要求：analyze/test 输出、iOS 构建日志/CI run、IPA 名称/版本/SHA、真机型号/iOS 版本、四页+设置截图、锁屏后台记录与日志、GPS 截图、N1 上传证据；无法验证的项如实列。

---

## 7. 建议里程碑（iOS）

| 阶段 | 内容 | 验收 |
|---|---|---|
| M0 起步 | 从 `feat/android-port` 切 `feat/ios-car`；`CAR_EDITION` 入口；平台门控（`RideKeepAlive`/`AppUpdater`/`GpsService` 暂不启用/安全降级）；iOS 能构建出四页车机界面 | iOS 构建成功；主机 414 测试仍绿；车机 Shell 在 iOS 真机可打开、BLE 可连（前台）；无 Android 日志/更新通道报错 |
| M1 前台对齐 | 四页/设置/关于 UI 在 iPhone 竖/横/1.3× 正常；行程/记录/轮周/告警/续航；BLE 连接/自动连接/断开；`TestLog` | 与 Android 前台功能一致；新增 iOS 布局/逻辑测试；真机骑行一小段有记录 |
| M2 后台（高风险，先探针） | 确认/重跑 `RideCaptureSpike`；正式原生引擎 + pre-arm/事件链/日志/回放；`TripComputer` 样本回放；FBP 门控；iOS 后台开关语义 | 锁屏 10–15 分钟真机有连续 raw 帧；回前台/重启回放后行程正确、缺口如实；开关/手动断开/回前台流程正确；失败则按用户选择兜底并如实说明 |
| M3 GPS + 上传 + CI | `AppleSettings`、Info.plist key、GPS UI；device=`ios-car`、CI 注入 `EV_LOG_TOKEN`、iOS 车机构建 workflow、unsigned IPA/SideStore | 室外前台 GPS 可用（或确认硬件问题）；N1 能收到 iOS 日志；CI 产出 IPA；0 token 泄露 |
| M4 收尾 | 文案平台化、关于/README/DESIGN 车机版说明、截图、真机清单、版本/分发决定 | analyze/test 全绿；真机验收清单通过；文档/发布记录齐全 |

- 共享文件（`lib/main.dart`、`car_home_page.dart`、`ev_ble_controller.dart`、`trip_computer.dart`、`car_settings_page.dart`、`gps_service.dart`、`diagnostic_uploader.dart`、`pubspec.yaml`）改动要小步、带 Android 回归；Android 车机版当前已稳定在 +36，不要引入 Android 行为回归。
- iOS 原生引擎/`ios/**`、`Info.plist`、iOS workflow 归 iOS 侧；Android 侧不需要再动（如果 iOS 需要共享 Dart 的新入口，两边都要跑测试）。

---

## 8. iOS 验收清单（必须）

- [ ] `flutter analyze` 干净；`flutter test` 全绿（含共享 414 + 新增 iOS 测试）。
- [ ] iOS 车机构建（`CAR_EDITION=true`）可安装运行；四页 + 设置/关于与 Android 0.9.1+36 对齐；iPhone 竖/横/1.3× 无溢出；无 Android 文案/通道报错（无“通知栏/前台服务/安全存储”等）。
- [ ] BLE：扫描/选择/密码（Keychain）/自动连接/断开；彦阳+凌博实时数据；新鲜度/告警/续航修正/轮周；只读白名单不变。
- [ ] 行程/记录：自动开始/停车结束（3 分钟）/≥0.2 km 且 ≥30 s/20 条/重置/清空/删除确认/`ev_ride_in_progress` 恢复/≥2 km 实测电耗；`[trip]` 日志。
- [ ] 后台记录：默认开；锁屏 10–15 分钟原生采集有帧；回前台/重启回放正确；关闭开关/手动断开/自动连接关闭时不采集；缺口不补零；“任务被系统杀掉”行为如实（不承诺强杀后继续）；探针/兜底决策记录在案。
- [ ] GPS（可选）：默认关；首次开启才申请权限；前台方向/海拔/速度/精度；轮周建议；拒绝/关闭系统定位提示；不写坐标；后台不采集不造假。
- [ ] 诊断：测试记录落盘/复制/清空；上传（有 token）到 N1、`ios-car` 设备标签；无 token 未配置；无 token/密码/经纬度泄露。
- [ ] 应用更新：iOS 隐藏/不可用；不访问 `/app/latest`/`/app/download`；不尝试安装 APK。
- [ ] 分发：iOS 车机 workflow 构建 unsigned IPA（或约定的 TestFlight）；版本/包名/共存策略按用户决定；CI 注入 `EV_LOG_TOKEN`（如需要）。
- [ ] 文档：iOS 车机版构建/权限/后台限制/GPS/日志/N1 说明；README/DESIGN 的旧云端文案不被误用到车机版（或明确区分）。

---

## 9. 待你（用户）确认的决策

1. **iOS 车机版与极核云端版的关系**：只发纯车机版，还是两者并存？若并存，是否新增独立 target/bundle id（如 `…evreadonly.car`）和显示名，以便同一台 iPhone 同时安装？默认建议：先保留云端版 + `CAR_EDITION` 构建模式；确认后再决定是否共存。
2. **探针状态/后台验收**：`RideCaptureSpike` 是否跑过、结果如何？愿不愿意在真机上做锁屏 10–15 分钟的验证？如果 `chain` 事件链无法持续，按旧设计 §12 选兜底（仅前台 / 尽力而为并标缺口 / 其它硬件方案）。
3. **后台无运动停止策略**：与 Android 对齐（保持到手动断开/关闭开关）还是保留旧 iOS 的 10 分钟无运动/3 小时上限？会影响锁屏停车后再骑的记录连续性。
4. **后台 GPS**：当前 Android/iOS 都只支持前台 GPS；若需要锁屏轨迹/后台方向，iOS 需加 `NSLocationAlwaysAndWhenInUseUsageDescription` + `location` 后台模式（Android 需 `ACCESS_BACKGROUND_LOCATION` + location 类型 FGS）。是否在本轮做？
5. **版本/分发**：iOS 车机版版本号、bundle id、SideStore unsigned IPA 还是 TestFlight（是否需要 Apple 开发者账号）；是否要和云端版共存。
6. **TPMS**：仍缺传感器品牌/型号/协议；iOS 同步也不显示胎压假数据；待用户提供后再做（两端同一数据源）。
7. **N1**：是否允许新增 `device=ios-car` 标签；`EV_LOG_TOKEN` 是否已有/需要新建 GitHub secret；iOS CI 是否用同一 N1。
8. **iOS 是否要应用内更新提示**（不能自装；只能跳转下载页）——建议不做，隐藏应用更新。

---

## 10. 参考

- 车机版设计与用户取舍（在 `feat/android-port`）：`docs/superpowers/specs/2027-01-01-aio5-aio6-inspired-dashboard-optimization.md`（§4 布局、§5 数据/续航、§8 分阶段、§10 拍板）。
- 旧 iOS 骑行/原生后台设计（**原生后台架构仍有效**；产品规则/UI 以本文与 Android 当前代码为准）：`docs/superpowers/specs/2027-01-01-local-ride-speed-records-native-background-design.md`（§5.2 pre-arm/交接、§5.3 通道、§5.4 事件链/日志、§9.0 探针、§12 兜底）。
- 旧 iOS 信息架构设计/计划：`docs/superpowers/specs/2027-01-01-information-architecture-daily-flow-design.md`、`docs/superpowers/plans/2027-01-01-information-architecture-daily-flow.md`（历史参考）。
- Android 交接（平台历史）：`docs/android-parallel-development-handoff.md`；Android 构建/真机记录：`docs/android-local-build.md`（在 `feat/android-port`）。
- 车机版代码：`lib/car/**`、`lib/ble/ev_ble_controller.dart`、`lib/protocol/**`、`lib/ride/ride_capture_spike.dart`、`lib/diagnostics/test_log.dart`、`lib/ui/` 共享组件、`android/app/src/main/kotlin/.../MainActivity.kt` / `RideKeepAliveService.kt`（仅 Android 参考）。
- iOS 现有：`ios/Runner/AppDelegate.swift`（`RideCaptureSpike`、`evreadonly/diagnostics`、工作管理）、`ios/Runner/Info.plist`、`ios/Runner.xcworkspace`、`.github/workflows/ios-unsigned-ipa.yml`、`lib/ride/ride_capture_spike.dart`。
- 车机版提交：`69f98de`（四页/遥测/前台行程）、`ee594c3`（续航修正）、`47b50a8`（GPS/骑行记录）、`b188f72`（BLE 稳定化/诊断）、`84c65c7`（后台锁屏 FGS）、`e993ce3`（RSSI/广播探测/行程日志）。
- 截图（本目录 `ios-handoff/`）：`overview-portrait.png`、`overview-landscape.png`、`battery.png`、`trip.png`、`settings-background.png`（Android 0.9.1+31/+35 的布局/文案参考）。
- 工作区（开发者本机、非仓库）还有：Android 真机长测日志/截图在 `reports/android/`；N1 端点 `pc.tajiaozaizai.top`；token 在 `C:\dev\android-keys\evlogs-token.txt`（**不要打印/提交**）。

---

*本文与 `feat/android-port` 上 Android 0.9.1+36 的代码同步；若代码行为与本文冲突，以代码 + 最新 Android 测试为准，并更新本文。*
