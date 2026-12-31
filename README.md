# EV Readonly

纯 iPhone、面向极核 AE4SE 的只读采集 App（Flutter）。当前版本包含**前台 BLE 双链路只读采集**（彦阳 BMS + 凌博控制器）与**极核云端只读数据、短信登录、自动签到、消息/积分、骑行统计、电池/充电与云端胎压**。所有真机字段仍以首次实车/实账号核对为准。

> 非官方项目，与极核 / ZEEHO、彦阳、凌博无关。车辆与控制器只读；所有凭证只保存在本机。

## 已确认的产品范围

- **骑行/车旁（前台）**：BLE 只读采集彦阳 BMS + 凌博控制器；锁屏停止、回前台恢复；BLE 断开自动切到极核云端快照，手动重连蓝牙。
- **远程**：极核云数据（打开 App 时刷新 + 手动刷新），位置/在线等主要字段上主界面，其余字段放“更多数据/调试详情”。
- **极核账号**：手机号 + 短信验证码登录；打开 App 自动签到（+ iOS 允许时后台 best-effort）、签到状态/连续天数、消息/积分查询、骑行记录/里程时长统计。
- **明确不做**：云控车、车辆设置/OTA、后台持续轮询、BLE 胎压直连、ESP32 中转。胎压只展示极核云端只读数据（车辆未绑定传感器时显示“未绑定”）。
- **转速代替时速**：凌博只显示转速（RPM），不做轮周/传动比换算。

## 目标硬件（进行中，尚未实车验证）

| 设备 | 型号 / 版本 |
|---|---|
| 彦阳 BMS | `YY-BCU14-MOS-24S150A-NEC-T`；硬件 1.01、固件 2.47、Boot 1.1；24S 150A |
| 凌博控制器 | `LB260-SE(U)`；软件 250108、硬件 02241120；BLE 加密连接（密码只存本机） |

这两台均不是公开项目已实车验证过的型号；具体 GATT 通道、协议代际与字段需要在真实设备上核对。**在核对前不承诺全字段支持。**

## 只读边界

- 彦阳：只发送白名单 FC03 读寄存器查询帧；不使用 0x11 开关/设置/校准/均衡/控制。
- 凌博：只发送白名单 AA55 查询帧（如 `0x20`、`0x22`）；加密连接时只通过 FFC0 发送 `AT+BOND` 完成认证，不写参数、不自学习、不升级、不控车。
- 最终出站帧在 BLE 发送边界再次校验；不提供任意 raw write 调试入口。
- 极核账号侧的自动签到属于账号动作，不属于车辆控制，与 BLE 只读模块隔离。
- 极核云模块只调用只读接口与登录/签到；不实现解锁、车控、OTA、车辆设置写入、发帖/点赞/分享、领取盲盒、消息标已读或删除等动作；H5 兜底仅为账号签到。

## 构建

- 本机（Windows）开发/测试依赖 Flutter 3.50.4、Dart 3.14.4、Git；未安装 macOS/Xcode，无法本地出 IPA。
- 推送到 `main` 或打 `v*` tag 时，GitHub Actions 的 `macos-15-intel` runner 会运行测试并构建 unsigned/ad-hoc IPA（`.github/workflows/ios-unsigned-ipa.yml`）。
- IPA 由 SideStore 在 iPhone 上重签安装；GitHub 不需要 Apple 证书或任何 Apple 密钥。

## 使用（BLE 版本）

1. 打开 App，授予蓝牙权限；点击“扫描附近蓝牙”。
2. 在扫描结果里把 `YY-AE4S-DFE4` 设为**保护板**、`LBMC-87078F` 设为**控制器**。两台设备的广播服务 UUID 都是 FFF0，所以必须按名称手动选择；也支持在列表里手动选任何设备。
3. 输入凌博的 6 位数字连接密码（只保存到 iOS Keychain；App 不显示、不记录；仅通过 FFC1 的 `AT+BOND` 发给控制器，不发送到网络）。**当前版本要求凌博已启用加密连接且密码为恰好 6 位数字**；若控制器未启用加密连接，本版本的凌博链路不会启动（后续可再加无密码路径）。
4. 点击“连接已选设备”。App 在**前台**连接两台设备：彦阳通过 FFE0/FFE1/FFE2 轮询 FC03 读块；凌博先向 FFC1 写 `AT+BOND=******`（6 位数字，带响应），再订阅 FFF1 并通过 FFF2 以**无响应写**发送 `0x20/0x22` 查询，实时显示 RPM。
5. 锁屏/退到后台时立即断开并停止采集；回到前台自动重连已选设备。蓝牙连接断开时 App 会按 1/2/4/8/15 秒退避重试，并显示原因（如 BMS 休眠、密码/加密未通过）。可在右上角手动断开。

### 只读与安全

- 出站数据在 BLE 发送边界再次经过白名单校验；不提供任意 raw write 调试入口，不写入车辆/控制器参数。
- 凌博密码只存于本机 Keychain；错误信息会去除 `AT+BOND=` 后的内容；不写入日志或仓库。
- 本版本包含 BLE 只读采集与前台的链接管理，以及极核云端只读数据/账号功能；不做锁屏后台持续采集。

## 使用（极核云端）

底部导航切到“极核云端”：

1. **App 级凭据（Release 已内置）**：短信发送/登录接口需要官方 App 级签名凭据。GitHub Actions 的发布构建通过仓库 Secrets 注入 `appId`、`appSecret`、登录用 `Basic` 以及 H5 配套凭据（来源见 `THIRD_PARTY_NOTICES.md` 中的参考脚本），所以 **v0.5.0 起的 Release IPA 打开云端页即可直接短信登录**；仓库源码不含这些值，它们只编译进 IPA。也可以在云端页展开并覆盖为自己的凭据；未注入凭据的本地自建构建仍会显示手动录入页。个人账号 token、手机号只保存在 iOS Keychain。若官方轮换应用级凭据，登录/接口会返回 permit error，需要在仓库 Secrets 更新后重新出包，或在云端页填入新凭据。
2. **手机号 + 短信验证码登录**：极核官方为单会话模式，本 App 登录可能把官方 App 顶下线（反之亦然）。登录成功后自动刷新一次数据。
3. **打开即刷新 + 手动刷新**：打开 App 或登录后自动拉取以下只读数据；右上角可手动刷新，任一新增分项失败不会清空其它已取到的数据：
   - `vehicleHomePageV2/{vin}`：在线/离线、总里程、锁状态、数据时间等快照；
   - `vehicle/widgets/{vin}`：BMS 电量 `bmssoc`、续航、电压、停车地址与经纬度/定位时间、车辆名称与图片；
   - `batteryInfo/{vin}`：充电状态、电压、电流、电池温度、电量、续航、今日/本月用电、本月充电量与充电次数；
   - `app/vehicle/tire/monitoring?vinNo=&timePeriodType=1`：前/后轮胎压与温度；`warningType != 0` 或无数值的传感器显示“未绑定”；
   - 未读数/消息、积分、骑行摘要与本月记录、`signin/count` 签到状态。
   主界面显示在线/离线、SOC、续航、总里程、充电、电压、锁状态、地址/坐标与数据时间；“电池与充电”和“胎压（云端）”单独成卡；其余原始字段在“更多数据”里折叠展示（三个接口的数据合并、按来源加 `widgets.` / `batteryInfo.` / `tirePressure.` 前缀，逐个来源过滤加密资料、Wi-Fi、令牌、VIN 等敏感键）。**`batteryLevel` 是电池健康/在位标志（通常恒为 100），不作为电量显示**：快照与电池卡的电量优先取 `batteryInfo` 的 `soc`/`bmssoc`，其次 `vehicle/widgets` 的 `bmssoc`，最后 `vehicleHomePageV2` 的 SOC。**不请求后台定时轮询。**
4. **自动签到**：打开 App 时在会话内自动尝试一次，并注册 iOS **后台 best-effort** 签到（`BGAppRefreshTask`，由系统按使用习惯决定是否/何时运行，不保证每天执行、也不保证准时）。流程与当前官方 H5 签到页一致：先查 App 端签到状态，未签到则 `GET /cfmotoservermine/H5/signin/info?month=YYYY-MM&server_name=SMART` 读当月日历 → `POST /cfmotoservermine/H5/signin?server_name=SMART`（空 body、UUID nonce）→ 再读日历复核并刷新 App 端连续天数；H5 请求被拒时才回退旧的 SMART `/cfmotoservermine/signin` 路径。H5 凭据优先用构建注入/本机缓存，缺失时运行时从签到页 JS 的 `VUE_APP_PRODUCTION_CONFIG` 解析当前生产配置。也可手动点“立即签到”。签到遵守幂等状态，结果以服务端复核为准；失败会显示原因。
   - SideStore/iloader 安装会把 Bundle ID 加上团队后缀（例如 `.SB5J36WU6B`）并同步改写 `BGTaskSchedulerPermittedIdentifiers`；App 启动时用运行时 Bundle ID 生成后台任务标识并传给 Dart 与 AppDelegate，保证两端与 Info.plist 一致。
5. **消息与积分（只读）**：显示未读数、最近消息（只读，不标记已读/不删除）、可用积分；**骑行**：今日与最近一次里程/时长、本月合计与每日记录。

> 已知限制：登录令牌过期后需重新短信登录（不尝试未验证的刷新接口）；内置的 App 级凭据是应用共享凭据而非个人账号，官方可能轮换或加强风控，届时需要更新 Secrets 或在云页覆盖；H5 凭据已与本机实测到的线上 H5 2.97.68 生产配置核对一致（2027-01-01），但手机登录、真实字段与签到 POST 仍需实账号验证；骑行/消息/积分字段解析采用多候选字段名；后台签到由系统调度、可能长时间不运行；不做后台定时轮询与后台 BLE 采集。
>
> 新增的 `vehicle/widgets`、`batteryInfo` 与云端胎压字段映射来自用户提供的 Scriptable v2.1 参考脚本与单元测试；真实账号返回值的差异（例如定位时间格式、胎压是否绑定、部分字段是否下发）仍以手机上实测为准。缺字段显示 `--`，不会用 `batteryLevel` 冒充电量，也不做参考脚本里的“按电压估算 SOC”（那需要用户自报电压曲线参数）。

> 真机验证辅助：默认启动在“骑行”标签。iOS 的 `ProcessInfo.arguments` 经只读诊断通道 `evreadonly/diagnostics` 暴露给 Dart；用开发者通道传入启动参数 `-evStartTab cloud`（或 `-evStartTab=cloud` / `--ev-start-tab=1`），App 首次就直接显示“极核云端”标签，例如 `pymobiledevice3 developer dvt launch "<bundle id> -evStartTab cloud"`。该参数只影响首屏标签，不改变权限、能力或数据行为（iOS 上 `Platform.environment` 为空，因此不使用环境变量）。

## 许可证与第三方

- 本项目代码：**MIT**，见 `LICENSE`。
- 协议事实参考：maibms（MIT）、Cockpit（MIT）等；NinebotDash 仅作协议事实/思路参考，不复制、不衍生其 GPL 代码，保持净室实现。
- 极核接口事实参考公开的 App 3.0.6 接口文档（lswlc33/zeeho-3d-models PR #2，无许可证）、Higanoneko/ZEEHO-AutoSign README（无许可证）以及用户提供的 Scriptable 单账号 v2.1 参考脚本；仅取协议事实/登录与签到路径，代码为独立实现。参考脚本里的应用级凭据通过 GitHub Secrets 在发布构建时注入，不写入仓库源码。详见 `THIRD_PARTY_NOTICES.md`。
- `flutter_blue_plus` 遵循其自身许可证：个人/非营利/教育免费；营利组织或营利性个人商业使用需自行取得商业许可。本项目的 MIT 许可不替代该许可。
- iOS 后台任务调度使用 `workmanager`（MIT）。
- 不提交任何真实 token、短信验证码、VIN、设备 MAC/序列号、蓝牙连接密码、抓包原文或个人日志。

## 状态

- [x] 方案调研与 GitHub 验证
- [x] 开发环境（Windows Flutter/Dart/Git）
- [x] GitHub 仓库与 CI 工作流骨架
- [x] 真实设备 GATT 通道确认（nRF Connect 截图，见需求文档 v1.11）
- [x] 彦阳只读协议层（FC03 + B 布局 + 测试）
- [x] 凌博只读协议层（AA55 编解码、6 位数字 AT+BOND 载荷校验、只读白名单）
- [x] 前台双 BLE 连接管理（扫描/选设备/Keychain 密码/断线退避/前后台暂停恢复）
- [x] 极核云纯 Dart 客户端与测试（App 签名/H5 签名、登录、车辆、签到、消息、积分、骑行、H5 凭据 JS 解析）
- [x] App 双标签 UI：骑行页 + 极核云端页（凭据/短信登录/快照/签到/消息积分/骑行）
- [x] iOS 后台 best-effort 签到（workmanager/BGAppRefreshTask；已编译验证，真机调度待测）
- [x] 发布构建注入 App 级凭据（GitHub Secrets → `--dart-define`，源码不含密钥）与 H5 签到路径对齐（UUID nonce、`server_name=SMART`、空 body）
- [x] 通过 iloader 实机签名安装成功（v0.5.0；已启动，真机上已发出短信验证码请求；输入验证码登录仍待用户本人完成）
- [x] 后台任务标识按运行时 Bundle ID 生成，适配 SideStore/iloader 的团队后缀
- [x] 云页补充只读数据：`vehicle/widgets`、`batteryInfo`、云端胎压（BMS 电量、地址/坐标、电压、电流、温度、充电状态与用量统计、前后胎压；真实账号字段待核对）
- [x] v0.6.0 main 构建（未打 tag；是否发布 v0.6.0 等实账号验证与用户确认）
- [ ] 真机读数对照（BMS 24S 字段与凌博 RPM，等待实车测试）
- [ ] 极核账号实账号验证（短信登录、实际字段、H5 签到路径；凭据已注入，待用户手机实测）
- [ ] iOS 后台签到真机验证（系统可能不按预期触发）
- [ ] IPA 经 SideStore 真机安装验证
