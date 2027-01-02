# iOS 车机版：后台（锁屏）记录、5 分钟无运动自动停与后台 GPS

状态：**已实现，待在 0.9.2+39 真机复核**（2027-01-02）。本文记录为什么改掉了交接文档里"必须原生事件链引擎"的路线，以及现在的实际行为。

## 1. 真机实测（0.9.2+37，2027-01-02）

### 1.1 锁屏 22 分钟测试（16:54:49 → 17:17:06，用户确认屏幕锁定/黑屏）

| 项目 | 结果 |
|---|---|
| 彦阳 BMS | 368 条读数，最大间隔 15.9 秒，**全程在线**、无断连事件 |
| 凌博控制器 | 605 条读数，最大间隔 8.3 秒；**断开 4 次**后自动重连 |
| GPS | 锁屏窗口内没有定位点；16:55:01 报 `PositionUpdateException`（当时尚未实现后台 GPS） |
| 行程保存 | 无（全程停车，未产生骑行记录） |

控制器 4 次断开均为 `reason=6 The connection has timed out unexpectedly`，发生在停车、RPM=0 时：

- 16:55:13 → 16:55:16 恢复（2.2 秒）
- 16:59:21 → 16:59:26 恢复（5.4 秒）
- 17:03:11 → 17:03:17 恢复（6.1 秒）
- 17:16:59（紧挨解锁）→ 解锁后重连

前三次间隔 3 分 50 秒–4 分 08 秒；第四次间隔 13 分 48 秒。断开前读数正常，断后 App 自动重连并重新 `AT+BOND` 认证，数据接着来。**BMS 一直在线，所以不是 iOS 把 App 挂起**——这更像凌博控制器自己的 BLE 空闲休眠。

### 1.2 这之前 16:31–16:46 的测试（含骑行）

- 两个后台窗口（16:37:52 → 16:43:37 共 345 秒；16:44:03 → 16:46:27 共 144 秒）里控制器读数分别 160/67 条，最大间隔 2.7 秒；骑行段（16:42:29–16:43:32、16:44:12–16:45:53）就是在后台窗口内被记录的。
- 16:40:39 保存了一条骑行：0.47 km、2 分钟、平均 13 km/h、最高 31 km/h、电耗 35.2 Wh/km；保存动作发生在后台窗口内。
- BMS 有一次 44.6 秒缺口（16:44:36 `writeCharacteristic` 超时，16:45:11 恢复），其余正常。
- **没有活跃连接时 iOS 仍会挂起 App**：15:35:31 → 16:21:40 约 46 分钟没有任何日志/读数；16:21:44 → 16:31:26 又停了约 10 分钟。两次连接超时都是回到前台（16:31:26）后才打出来的——即后台不会跑重连循环。
- 当时 GPS 只在前后台边界有定位点，后台期间报 `PositionUpdateException`（多次）。

## 2. 结论（修订交接文档的 M2 方案）

1. **连接中的锁屏记录，现有 Dart + FlutterBluePlus（`bluetooth-central` + 后台记录开关）已经够用**：只要轮询持续产生 BLE 收发事件，App 在锁屏期间就一直被系统保持可运行，2 次长测（约 6 分钟与 22 分钟）都记录了控制器读数；不需要原生事件链引擎，也不需要重装旧探针 `RideCaptureSpike`（timer/chain 对照没有跑；如实记录）。
2. **一旦没有活跃连接，iOS 仍会挂起 App**：断链后的后台重连、自动扫描都不可靠，要回前台才继续。
3. **凌博控制器静置时会自己断开**（前三次约每 4 分钟一次，`reason=6`），App 自动重连 2–6 秒恢复；骑行段没有见过控制器掉线。BMS 不受影响。
4. **5 分钟无运动自动停** 和 **后台 GPS** 当时还没做，本次补上（见下）。

## 3. 实现

### 3.1 5 分钟无运动自动停（iOS）

- 仅 iOS；由 `IosIdleStop`（`lib/car/ios_idle_stop.dart`）计时，条件是：`后台记录开关开 && (彦阳或控制器 wanted)`。
- **计时从"开始记录且无运动"起算，任何运动读数都会重置 5 分钟窗口**：控制器新帧（`updatedAt` 变化）换算车速 > 1 km/h，或 GPS 速度 > 3 km/h。重复的 BLE 通知（同一帧）不会延长窗口。
- 计时到期时：若 App 在**前台**不停止（用户正在看仪表），只标记"已超时"；一旦进入后台立即停止（因为 5 分钟无运动已经成立）。若到期时在后台：停止记录。
- **停止动作**：`EvBleController.disconnect()`（清掉 wanted、断开两路 BLE）+ `GpsService.pauseForIdle()`（停后台 GPS，取消定位流）+ TestLog `[lifecycle] 后台记录：停车 5 分钟无运动，已自动停止（回到前台后重新开始）`。连接断开后没有 BLE 事件，App 会被 iOS 挂起。
- **停止后不会在后台自己恢复**；回到前台（`resumed`）时：`GpsService.resumeAfterIdle()` + `ble.connectSelected()` 重新连接两路，并写 `App 回到前台，重新开始后台记录`。即使自动连接开关关闭，也会重新连接（因为停止前正在记录）。
- **无最长时长上限**（没有 3 小时上限）；只要在运动就一直记录。
- 关闭后台记录开关、手动断开 → 计时器解除并清零。
- 阈值与代码位置：`CarHomePage.idleStopAfter` 默认 5 分钟（测试可注入）；运动阈值 1 km/h（控制器）/ 3 km/h（GPS）写在 `_onIosBleForIdle`。
- **没有用陀螺仪/加速度计**（交接里的"可选"）；控制器车速 + GPS 速度判断已够用，且 IMU 也无法唤醒被挂起的 App。

### 3.2 后台 GPS（iOS）

开启条件：**GPS 辅助开 && 后台记录开**（且未被 5 分钟自动停暂停）。

- `gpsLocationSettings(isIOS: true, background: true)`：`AppleSettings(accuracy: high, distanceFilter: 0, pauseLocationUpdatesAutomatically: false, allowBackgroundLocationUpdates: true, showBackgroundLocationIndicator: true)`；前台/未开启后台记录时这两项为 `false`。
- `Info.plist`：`UIBackgroundModes` 加 `location`（保留 `fetch`/`bluetooth-central`）；`NSLocationWhenInUseUsageDescription` 与 `NSLocationAlwaysAndWhenInUseUsageDescription` 已在 M0 加入。
- **权限**：geolocator 的 `requestPermission()` 只会请求 "When In Use"（且已授权时不会再次弹窗），所以新增原生通道 `evreadonly/location_permission` 的 `requestAlways`（`AppDelegate.swift`，`CLLocationManager.requestAlwaysAuthorization()`）；Dart 在"需要后台 GPS 且当前只有 While In Use"时触发一次（每次进程/每次开关重新允许尝试），原生不返回授权结果——真正的状态由 Dart 每 5 秒（健康定时器）和回前台时用 `Geolocator.checkPermission()` 重新读取。
- 拒绝/未升级到 "始终允许"：前台 GPS 照常；`GpsService.backgroundRestricted == true` 时设置页副标题显示"后台 GPS 受限：需在系统设置把定位权限改为“始终允许”"。
- **本地样本**：仅当 `iOS && 后台记录开 && 未被自动停暂停` 时，每个定位点写入 `<Documents>/gps-samples/gps-samples-YYYY-MM-DD.jsonl`（本机日期，一天一个文件），字段：`t`（UTC ISO8601）、`lat`、`lon`、`speedKmh`、`headingDeg`、`altitudeM`、`accuracyM`。存储失败静默忽略，不影响仪表。**不上传、不写 TestLog**（TestLog 只保留精度/速度/方向/海拔等无坐标字段）；`Documents` 开启文件共享，可自行导出。
- 自动停（3.1）会同时暂停定位流；回前台再恢复。关闭 GPS 或关闭后台记录会重设定时流（后台开关变化会重启 geolocator 流以应用新设置）。
- 后台定位指示：后台 GPS 生效时 iOS 会显示系统的蓝色定位指示（`showBackgroundLocationIndicator = true`）。

### 3.3 文案

- 设置页"后台记录"副标题（iOS）：`锁屏/切后台继续记录（系统蓝牙后台；停车 5 分钟无运动自动停，回前台再开始）；耗电会增加`。
- 设置页"GPS 辅助"副标题（iOS）：未开启时写"后台记录开启时锁屏也记录 GPS（需“始终允许”定位权限）"；开启且权限未升级时显示受限提示；正常时写"后台记录期间锁屏也记录 GPS（仅本机、不上传）"。
- 行程页说明（iOS）：后台记录开启 → `（系统蓝牙后台；停车 5 分钟无运动自动停，回前台再开始）`；GPS 开时追加 `GPS 辅助已开启：后台记录期间锁屏也记录 GPS 样本（仅本机保存，不上传）。`
- 生命周期日志（iOS）：`App 进入后台，后台记录中（系统蓝牙后台，尽力而为）`（不再是 Android 的"前台服务保活"）。

### 3.4 设备码（同日提交 `ab5084f`）

- iOS 每台手机首次启动生成随机 8 位码（`ev_diag_device_code`）→ 上传 `device` 为 `ios-car-<8位>`；设置页"诊断日志上传 → 本机设备码"显示并可复制；N1 `/evlogs/list` 各手机分开。Android 仍 `android-car`。

## 4. 真机复核清单（0.9.2+39）

1. 装 0.9.2+39，打开 App（车通电、两路连上）；确认设置页出现"本机设备码"，N1 `/evlogs/list` 出现 `ios-car-xxxxxxxx`。
2. 开 GPS（若之前只有"使用期间"权限）：确认弹出"始终允许"升级提示；允许后设置页 GPS 副标题不再显示受限。
3. 锁屏 10–15 分钟（车通电、停着）：解锁后拉日志确认：
   - `[gps] 开始监听定位（权限=always…）`；锁屏窗口内有 GPS 定位点；`<Documents>/gps-samples/` 出现当天文件且行数≈窗口秒数；
   - TestLog 上传内容里没有经纬度；
   - BMS/控制器读数持续（控制器静置仍可能每 ~4 分钟断一次并自动恢复）。
4. 5 分钟自动停：锁屏后停车等待 ≥5 分钟（从最后一次运动/上锁起算），日志应出现 `后台记录：停车 5 分钟无运动，已自动停止`、之后不再有读数；解锁回到 App 后出现 `App 回到前台，重新开始后台记录`，两路自动重连、读数恢复。
5. 骑行中锁屏：运动读数会不断重置 5 分钟窗口，骑行期间不应自动停；控制器骑行段应保持连续。
6. 关闭后台记录/关闭 GPS 时：锁屏不记录、后台不定位；设置文案与日志应一致。

## 5. 已知限制

- iOS 系统仍可在低电量、强杀、重启、系统回收时中断；不承诺 100% 连续。
- 后台断链不会自动重连（没有 BLE 事件 → App 被挂起）；回前台才恢复。
- 凌博控制器静置休眠/掉线是控制器侧行为，App 只能自动重连；断开 2–6 秒内的缺口如实不计（TripComputer 缺口 >5 秒不计，能耗积分 >10 秒不计）。
- 未使用 IMU；无后台"停后又动自动恢复"（按用户决定：回前台再开始）。
- 后台 GPS 需要 "始终允许"；用户只给"使用期间"时前台 GPS 正常、后台不记录并提示受限。
- Android 侧尚未对齐（自动停、后台 GPS、每机设备码）；本仓库分支未改 Android 行为。

## 6. 测试（0.9.2+39，456+ 项）

- `test/car/ios_idle_stop_test.dart`：5 分钟计时/仅后台停止/停后不自启/前台超时后进后台立即停/运动重置/重复通知不延长/关闭开关重置。
- `test/car/gps_background_test.dart`：AppleSettings 前后台开关、样本字段与按日文件、无目录静默、仅后台记录时写样本、自动停暂停/恢复、TestLog 不含坐标。
- `test/car/ios_background_recording_test.dart`：CarApp 级：锁屏 5 分钟自动停 → 后台不重启 → 回前台重连；后台运动保持记录；设置页 5 分钟/始终允许文案。
- `test/car/ios_device_code_test.dart` 等设备码测试。
- 相关文件：`lib/car/ios_idle_stop.dart`、`lib/car/gps_sample_store.dart`、`lib/car/gps_service.dart`、`lib/car/car_home_page.dart`、`lib/car/car_settings_page.dart`、`lib/car/car_dashboard_page.dart`、`lib/ble/ev_ble_controller.dart`、`ios/Runner/AppDelegate.swift`、`ios/Runner/Info.plist`。
