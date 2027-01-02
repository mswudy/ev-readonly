# ev-readonly Android 车机版 0.9.1 详细技术文档

> 版本范围：**0.9.1+42 → 0.9.1+46**（+43/+44/+45/+46 已发布；+42 为内部构建）
> 日期：2027-01-02
> 分支：`feat/android-port`（仓库 `C:\dev\ev-readonly-android`）
> 真机：华为 nova 5z（SPN-AL00，adb 序列号 `TVFUT20324003436`，物理分辨率 1080×2340，逻辑约 360×739，无 SIM、Wi‑Fi 在线、**无气压计**）
> 包名：`io.github.mswudy.evreadonly`
> 文档性质：需求 / 设计 / 实现 / UI / 测试 / 真机验证 / 日志分析 / 发布运维 的完整交付说明

---

## 目录

- [0. 摘要](#0-摘要)
- [1. 需求](#1-需求)（功能需求 FR-01 ~ FR-10、非功能需求、范围外）
- [2. 技术栈与工程结构](#2-技术栈与工程结构)（依赖、文件清单、对象关系）
- [3. 数据与存储](#3-数据与存储)（GPS/遥测 JSONL、骑行记录、偏好、隐私、TestLog）
- [4. 代码实现详解](#4-代码实现详解)（逐模块：API、算法、代码片段、UI、测试）
  - 4.1 应用入口与主题 · 4.2 CarHomePage 与设置 · 4.3 GPS 服务与首页 GPS 行 · 4.4 轨迹模型/高德地图/坐标转换 · 4.5 全屏轨迹页 · 4.6 遥测与趋势图 · 4.7 行程页与仪表卡片 · 4.8 骑行历史详情 · 4.9 指标下钻 · 4.10 全屏仪表 · 4.11 横屏自动全屏 · 4.12 海拔融合 · 4.13 BMS/控制器重连退避
- [5. UI / UX 设计](#5-ui--ux-设计)（视觉基线、页面规格、文案、空态、截图、无障碍）
- [6. 关键流程 / 时序](#6-关键流程--时序)
- [7. 测试与质量](#7-测试与质量)（命令、563 项、测试矩阵、踩坑）
- [8. 真机验证与日志分析](#8-真机验证与日志分析2027-01-02)（安装、验收矩阵、两次骑行、BMS 时间线/RSSI）
- [9. 发布与运维](#9-发布与运维)（版本产物、N1、升级/回滚、监控）
- [10. 已知问题、限制与后续建议](#10-已知问题限制与后续建议)
- [11. 附录](#11-附录)（常量公式、环境、提交、adb 命令、分析脚本、术语、相关文档）

---

## 0. 摘要

本阶段在原有“纯本地、只读”的 Android 车机仪表基础上，完成并上线了以下能力：

| 编号 | 能力 | 版本 | 状态 |
|---|---|---|---|
| FR-01 | 首页 GPS 信息（海拔 / 方向 / 精度） | +42 / +43 | 已实现、真机验证 |
| FR-02 | 行程页真实地图底图轨迹 + 全屏轨迹页（高德底图，WGS‑84→GCJ‑02） | +42 内部（OSM 底图不可达）→ +43 高德 | 已实现、真机验证 |
| FR-03 | 今日趋势图（功率 / 母线电流 / 海拔）与本机遥测历史 | +42 / +43 | 已实现、真机验证（有数据/无数据两种状态） |
| FR-04 | 骑行历史详情（汇总 + 轨迹 + 趋势） | +42 / +43 | 已实现、真机验证 |
| FR-05 | 指标下钻底部面板（电池 / 控制器 / GPS / 协议状态） | +42 / +43 | 已实现、真机验证 |
| FR-06 | 全屏横屏仪表（手动按钮） | +42 / +43 | 已实现、真机验证 |
| FR-07 | 日间高对比（强光模式） | +42 / +43 | 已实现、真机验证 |
| FR-08 | 海拔平滑 + 气压计兼容融合（有气压计才启用） | +44 | 已实现；GPS 路径真机验证；气压计路径由单测注入覆盖（nova5z 无气压计） |
| FR-09 | 横屏自动进入全屏仪表（转回竖屏自动退出） | +45 | 已实现、真机日志验证 |
| FR-10 | BMS / 控制器“活跃会话掉线后重置重连退避” | +46 | 已实现、已装真机；掉线恢复效果待下次骑行日志确认 |

关键数字：

- 全量自动化测试：**563 项全部通过**（+46 时点）；`flutter analyze` 无问题。
- 最新 APK：**0.9.1+46**，56,176,510 字节，SHA‑256 `8e4370ecb75f8e6fc32e20ff8cef7b51c493af3a3285e072ba609528fa8d3499`。
- 真机已装：versionCode **46**（`adb install -r` 成功，启动正常、无 FATAL）。
- N1 应用内更新通道：`https://pc.tajiaozaizai.top/evlogs/app/latest` → 0.9.1+46，HTTPS 下载 SHA 校验通过。
- 提交：`5622eaa`（+43）、`f7c5980`（+44）、`4053379`（+45）、`e3796ea`（+46）。

> 重要背景：+42 最初用 OpenStreetMap 瓦片，真机在中国大陆网络下不可达（底图只有网格线），因此 +43 改用**高德地图**瓦片，并新增坐标转换。后续文档一律以 +43 及以后为准，+42 仅作历史记录。

---

## 1. 需求

### 1.1 原始用户需求

第一阶段（+42/+43）：

1. 首页加 GPS 信息（海拔 / 方向 / 精度）。
2. 行程加真实地图底图轨迹。
3. 趋势图（功率 / 母线电流 / 海拔）。
4. 骑行历史详情（汇总 + 轨迹 + 曲线）。
5. 指标下钻详情（电池 / 控制器 / GPS / 协议状态）。
6. 全屏横屏仪表 / 日间高对比。

第二阶段（+44/+45/+46，在本阶段中途追加）：

7. 海拔是否用气压计更准？→ 先做 GPS 海拔滤波，并把气压计做成“有传感器才启用”的兼容增强（+44）。
8. 横屏的时候应该自动变成全屏（+45）。
9. 新日志显示电池保护板仍会断联 → 分析日志并修复可改进的部分（+46）。

### 1.2 功能需求与验收标准

#### FR-01 首页 GPS 信息

| 项 | 内容 |
|---|---|
| 位置 | 骑行页 → 总览：在 `_SmallSpeedLine`（车速/挡位/RPM 小字行）下方 |
| 内容 | 有定位：`海拔 {altitudeText} · {headingText} · 精度 {accuracyText}`，例如 `海拔 约 29 m · 东北 43° · 精度 ±5 m` |
| 状态 | GPS 未开启：`海拔 -- m · GPS 辅助未开启`；已开启未定位：`海拔 -- m · {status}`（如“等待 GPS 定位…”） |
| 图标 | 定位中 `Icons.terrain_rounded`（主题主色），否则 `Icons.location_off_rounded` |
| 约束 | 不显示原始坐标；海拔为滤波/融合后的值，+45 起文案带「约」 |
| 验收 | 真机首页出现该行；竖屏/横屏均不溢出；测试 `gps_quick_row_test.dart`、`car_mode_test.dart` |

#### FR-02 真实地图底图轨迹

| 项 | 内容 |
|---|---|
| 入口 | 行程页「最近轨迹」卡片（今日卡之后、预计续航卡之前）；点「大图」或卡片 → 全屏轨迹页 |
| 数据 | 当天本机 GPS 轨迹按时间间隔 >5 分钟切段后的**最新一段**（`RideTrack.latestSegment`） |
| 卡片内容 | 标题「最近轨迹」+ 「大图」按钮；OSM→高德底图预览（不可拖动，避免抢走纵向滚动）；统计行：`轨迹点 N　时长 X　海拔 约 a–b m`；空态文案“开启 GPS 辅助并骑行后，这里会显示最近一段轨迹和高德地图底图（需联网）。” |
| 大图页 | AppBar 标题「骑行轨迹」；交互式地图高 420；「轨迹概览」四项：轨迹点 / 时长 / 海拔范围（约 a–b m）/ GPS 里程（2 位小数，单点显示 `--`）；底注“底图 © 高德地图（需要联网）；轨迹坐标只保存在本机。” |
| 地图绘制 | 自动相机适配全部点；折线（宽 4、白色描边 1.5、主色）；起点标记「起」（绿色 `0xFF2E7D32`）、终点「终」（红色 `0xFFC62828`，>1 点才显示）、当前位置圆点（蓝心 + 白环 + 红圈，24×24）；右下角 `© 高德地图`；单点有提示“仅 1 个定位点，暂无轨迹线” |
| 坐标系 | 本机存储与全部业务数据保持 WGS‑84；只在绘制时 `wgs84ToGcj02()` 转 GCJ‑02 以贴合高德底图 |
| 网络 | 底图瓦片需联网；不联网时轨迹线/标记仍可显示（瓦片空白）；测试用 `showTiles:false` 或内存 `TileProvider`，不访问真实网络 |
| 验收 | 真机显示高德中文地名、道路与轨迹贴合；+43 真机截图（观兴市场/皇帝酒店一带）；`track_map_test.dart`（10 项）、`china_coords_test.dart`（3 项）、`ride_track_test.dart`（18 项） |

#### FR-03 今日趋势与遥测历史

| 项 | 内容 |
|---|---|
| 采集 | App 运行期间（含后台记录服务存活期间）每秒采样一次（1 Hz），从当前 `CarTelemetry` + GPS 海拔取值 |
| 存储 | 本机 `ev-readonly-telemetry-YYYY-MM-DD.jsonl`（本地日历日），队列串行追加，坏行跳过 |
| 展示 | 行程页「今日趋势」卡片（位于「最近轨迹」之后）；标题「今日趋势」，副标题时间范围与点数（如 `19:35:26 – 19:43:53 · 120 点`）；三条迷你折线：功率 W（橙）、母线电流 A（蓝）、海拔 m（绿）；每条显示最小/最大值与单位；未连接 BMS/控制器时功率/电流显示「暂无数据」，海拔仍可用 |
| 空态 | 无任何数据时显示“开始骑行并记录几秒后，这里会显示功率、母线电流和海拔曲线”（卡片级 `emptyText`）；`RideTrendCharts` 默认空态为「暂无趋势数据」 |
| 点数上限 | 今日卡片 `maxPoints: 120`、图高 52；历史详情 `maxPoints: 240`、图高 64；默认 60、高 56 |
| 验收 | 真机卡片有 56/120 点后出现曲线（海拔）；21:29–21:40 骑行 641 个 1 Hz 样本，功率最大 2608.1 W、母线电流最大 38.8 A；`telemetry_history_test.dart`（17 项）、`trend_charts_test.dart`（11 项） |

#### FR-04 骑行历史详情

| 项 | 内容 |
|---|---|
| 入口 | 行程页「骑行记录」每条记录（带 chevron，整行可点）→ `RideHistoryDetailPage` |
| 数据窗口 | 记录 `startedAt − 5 s` 到 `endedAt + 5 s`，分别读取本机 GPS 轨迹与遥测历史 |
| 页面结构 | AppBar「骑行详情」→ 汇总卡（开始日期时间、里程大字、时长、平均速度、最高速度、能耗、电耗）→ 「骑行轨迹」标题 + 高 300 地图 + 底注 → 趋势卡「这次骑行的趋势」（`RideTrendCharts(maxPoints: 240, chartHeight: 64)`） |
| 空态 | 无轨迹：卡片“这次骑行没有本机轨迹 / 轨迹只在 GPS 辅助开启并成功定位时保存……”；无趋势：“这次骑行没有趋势数据 / 应用每秒在本机记录功率、母线电流和海拔；从升级到支持趋势记录的版本后的骑行才会出现曲线。”（两者独立判断） |
| 可测试性 | 构造参数 `gpsSamples` / `telemetrySamples` 可直接注入预加载数据，避免在 widget build 里做真实文件 IO |
| 验收 | 真机历史详情（0.95 km/3 分、轨迹地图、旧骑行显示无趋势空态）；`ride_history_detail_page_test.dart`（2 项） |

#### FR-05 指标下钻

| 项 | 内容 |
|---|---|
| 触发 | 总览 6 个指标卡（电池总压/电池电流/单体压差/MOS 温度/控制器温度/电机温度）、电池页 6 个、电机页 6 个均可点；`_MetricTile` 右上角 chevron + `Semantics(button: true)` |
| 形态 | `showModalBottomSheet`：`isScrollControlled:true`、`useSafeArea:true`、拖拽柄、顶部圆角 28、遮罩标签「关闭指标详情」；内容最大高度 86% 屏高 |
| 头部 | 标题「指标详情」，副标题“只读快照 · 下滑或点击外部关闭”，右侧 `SourceBadge(label: '只读', icon: lock)` |
| 分区 | 「连接与协议」：BMS 链路、控制器链路、BMS 设备、控制器设备、BMS 最后更新、控制器最后更新 + 协议事实卡（彦阳 BMS 只读 FC03；凌博控制器 AA55 只读 0x22 实时帧 + 0x20 标定帧）；「电池」：SOC、总压、电流、MOS 温度、SOH、循环次数、剩余/设计容量、单体最低、单体最高、单体压差、告警、运行状态；「控制器 / 电机」：车速、挡位、RPM、母线电压、母线电流、控制器功率、相电流、控制器温度、电机温度、故障、帧长度；「GPS」：GPS 状态、海拔、**海拔来源**（+44 新增：气压计（GPS 校准）/ GPS 滤波）、方向、GPS 速度、定位精度 |
| 缺失值 | 统一 `--`；每个分区按实时性给“数据不足”说明，绝不拿旧值顶替（`CarTelemetry.from` 已把离线/过期读数置空） |
| GPS 刷新 | 传入 `gps` 时 GPS 分区用 `AnimatedBuilder` 监听服务，面板打开期间实时刷新 |
| 隐私 | 不读取、不显示密码、token、原始经纬度；GPS 旁有 `_GpsPrivacyNote` |
| 验收 | 真机点“电池总压”弹出面板，显示连接中状态、设备名 YY‑AE4S‑DFE4 / LBMC‑87078F、只读协议说明；`metric_detail_sheet_test.dart`（5 项，断言坐标不出现在 widget 树） |

#### FR-06 全屏横屏仪表（手动）

| 项 | 内容 |
|---|---|
| 入口 | 首页状态条右上角 `Icons.fullscreen_rounded`（tooltip「全屏仪表」，36×36 紧凑按钮），总览/电池/电机/行程任意页均可见 |
| 路由 | `Navigator.push(MaterialPageRoute → FullscreenDashboardPage(ble, gps, trip, wheelCircumferenceMm))`，与 CarHomePage 共享同一批实例，行程统计不停 |
| 系统 UI | 进入：`SystemChrome.setPreferredOrientations([landscapeLeft, landscapeRight])` + `SystemUiMode.immersiveSticky`；退出/销毁：恢复全部方向 + `edgeToEdge`；全部 try/catch（测试/无通道平台不崩） |
| 布局 | 深色高对比座舱（纯黑背景 `#000000`、面板 `#101315`、边框 `#3F464A`、白字、青色点缀 `#5CFFE1`）。横屏且高度 ≥300 用三列：左 `flex 5` 速度面板；中 `flex 6` 2×2（SOC / 预计续航 / 实时功率 / 今日里程+时长）；右 `flex 3` 四格（海拔 / GPS 方向 / 保护板状态+状态文本 / 控制器状态+故障文本）；横屏空间不足或竖屏用可滚动堆叠布局；文字缩放上限 1.2 |
| 顶栏 | 左上关闭按钮（key `fullscreen-close`，图标 `fullscreen_exit_rounded`，46×44，tooltip「退出全屏」）+ 标题「全屏仪表」；系统返回键同样退出 |
| 数据刷新 | `AnimatedBuilder` 合并监听 `ble / gps / trip / wheelCircumferenceMm` |
| 验收 | 真机横屏三列座舱、沉浸式无系统栏；返回后恢复 1080×2340 竖屏与系统栏；`fullscreen_dashboard_test.dart`（13 项，含多尺寸无溢出与系统 UI 调用捕获） |

#### FR-07 日间高对比（强光模式）

| 项 | 内容 |
|---|---|
| 入口 | 设置 → 显示 →「日间高对比（强光模式）」开关（副标题“白底黑字、加粗数字；适合白天强光下看清仪表”） |
| 持久化 | `SharedPreferences` key `ev_high_contrast`；`CarThemeController`（ChangeNotifier）负责 load/set |
| 主题 | `buildHighContrastTheme({dark=false})`：纯白背景/纯黑文字/黑描边/深青主色；深色版近黑背景/纯白文字/亮青主色；字号、间距、圆角、最小触控尺寸与常规主题一致，只改配色与字重（display/headline/title 多为 w800，body w600，label w700/800）；分隔线 1.4px；卡片 elevation 0 |
| 接线 | `CarApp` 变 StatefulWidget，内部创建 `CarThemeController`，`AnimatedBuilder` 重建 `MaterialApp`：高对比开启时 `theme: buildHighContrastTheme()`、`themeMode: ThemeMode.light`；否则常规亮/暗色（`ThemeMode.system`） |
| 验收 | 真机开启后设置/总览变为白底黑粗字与更粗分隔线，关闭恢复；`high_contrast_test.dart`（8 项，含 WCAG 对比度断言）、`car_theme_controller_test.dart`（2 项） |

#### FR-08 海拔平滑 + 气压计兼容融合

| 项 | 内容 |
|---|---|
| 问题 | 原海拔直接取 `Location.getAltitude()`（WGS‑84 椭球高），垂直噪声大：+43 第一次骑行原始轨迹出现 −36–37 m 的尖刺；室内也显示 0 m |
| GPS 滤波 | 5 点滑动中值（去单点跳变）+ EMA（α=0.4）；垂直精度（`hasAltitudeAccuracy` 且 `altitudeAccuracy>0`）差于 40 m 的样本丢弃并保持上次估计 |
| 气压计 | `sensors_plus 7.1.1` 的 `barometerEventStream(SensorInterval.normalInterval)`，`CarHomePage` 以 `GpsService(useBarometer: true)` 开启；无传感器的机型由插件抛 `NO_SENSOR`，记一次“气压计不可用（无气压传感器），海拔使用 GPS 滤波”并回退 GPS 滤波 |
| 融合 | 首个气压读数用滤波后 GPS 海拔做绝对锚点（无 GPS 时记住气压，待首个定位校准）；之后按 ISA 公式 `44330.77 × (1 − (p/p0)^0.190263)` 由气压变化得相对高度并 EMA（α=0.25）平滑；每次 GPS 按 2% 增益缓慢拉回；连续 5 次 GPS 与气压偏差 >80 m 重新锚定；单次气压跳变 >30 m 视为异常丢弃；气压 >15 s 无读数回退 GPS，恢复后重锚 |
| 写入 | `GpsService._altitudeM` = 融合值；写入 GPS JSONL 的 `altitudeM` 与遥测 `altitudeM` 都是融合后的值；经纬度仍为原始 WGS‑84 |
| UI | `altitudeText` 改为 `约 x m`；轨迹卡片/轨迹页海拔范围 `约 a–b m`；指标详情 GPS 区新增「海拔来源」 |
| 验收 | 21:29–21:40 骑行 GPS 616 点、滤波后 4.0–36.8 m、1 秒最大变化 3.1 m（旧原始值尖刺消失）；nova5z 启动日志出现一次无气压计回退；`altitude_fusion_test.dart`（15 项）、`gps_service_test.dart` 新增 4 项 |

#### FR-09 横屏自动全屏

| 项 | 内容 |
|---|---|
| 行为 | 骑行页（总览/电池/电机/行程任一页）把手机转成横屏（系统自动旋转开启）→ 自动进入沉浸式全屏仪表；转回竖屏 → 自动退出；全屏中关闭/返回 → 停在本横屏分栏仪表，本次横屏不再自动弹回；回竖屏后再转横屏会再次自动进入 |
| 入口开关 | `CarApp(autoFullscreenOnLandscape: true)`（默认 true，生产开启）→ `CarHomePage` → `CarDashboardPage`；测试可关（`background_recording_test.dart` 传 false） |
| 自动模式 | `FullscreenDashboardPage(lockOrientation: false, autoExitOnPortrait: true)`：不锁方向（保留设备自动旋转，以便转回竖屏），仍 `immersiveSticky`；`MediaQuery.orientationOf == portrait` 时 post-frame `maybePop` |
| 手动模式 | 顶部按钮 `lockOrientation: true`、`autoExitOnPortrait: false`：仍强制横屏 + 沉浸，返回恢复竖屏 |
| 防误触发 | 仅骑行页处于选中（`isActive`，因为设置页在 IndexedStack 中常驻）；应用需为 `resumed`；每个横屏会话只自动触发一次；`_fullscreenRouteOpen` 防重入 |
| 日志 | `[ui] 横屏自动进入全屏仪表`、`[ui] 转回竖屏，自动退出全屏仪表` |
| 验收 | 真机日志：21:29:55.768 自动进入 → 21:40:45.444 转竖屏自动退出（全屏骑行约 10 分 50 秒）；`car_mode_test.dart` 新增旋转用例；`fullscreen_dashboard_test.dart` 新增 2 项 |

#### FR-10 BMS / 控制器重连退避修复

| 项 | 内容 |
|---|---|
| 问题 | `_runBms` / `_runController` 的连续失败计数 `attempt` 只在 `_connectBmsOnce` / `_connectControllerOnce` 正常返回时清零，而掉线走异常路径永远走不到；活跃数分钟的会话掉线后仍按累计次数等满 15 s（日志“第 27 次连接/读取失败”）才重连 |
| 修复 | catch 中先判断掉线前是否 `LinkPhase.active`，是则 `attempt = 0`，再记错误日志；退避改由纯函数 `reconnectDelaySeconds(attempt, baseSeconds, maxShift, maxSeconds=15)` 计算：BMS base 3 / maxShift 3 → 3/6/12/15 s；控制器 base 1 / maxShift 4 → 1/2/4/8/15 s |
| 效果 | 活跃会话掉线后 BMS 3 s、控制器 1 s 即重连（而非 15 s）；21:38 类掉线恢复从约 25 s 缩短到约 12–13 s（3 s 退避 + 连接约 7.8 s + MTU/服务发现/识别约 2 s） |
| 限制 | 不能消除 BMS 自身 6–10 s 无响应与 −97 dBm 弱信号造成的掉线 |
| 验收 | 单测 5 项（退避序列、attempt≤0 钳制、两个循环的源码断言）；+46 已装真机；真实掉线恢复效果待下次骑行日志验证 |

### 1.3 非功能需求

| 编号 | 要求 | 实现方式 |
|---|---|---|
| NFR-01 | 纯本地、只读、无云端 | 车机模式不登录极核账号；仅 BLE 只读帧（彦阳 FC03、凌博 0x22/0x20）；无云控制器 import |
| NFR-02 | 位置隐私 | 原始坐标只写入应用私有 Documents 下的 GPS JSONL；不写 TestLog、不上传；UI 不显示坐标；地图瓦片请求会携带视野位置给高德（仅瓦片 URL，不含轨迹文件） |
| NFR-03 | 性能 | 1 Hz 采样；趋势图用纯 `CustomPainter`（无第三方图表库）；下采样上限 60/120/240 点；地图预览不可交互；GPS 海拔融合为 O(窗口) 纯内存计算；遥测/轨迹写入串行队列，不阻塞 UI |
| NFR-04 | 离线降级 | 地图无网络仅缺底图，轨迹/标记照常；气压计缺失回退 GPS 滤波；GPS 关闭/等待显示 `--`；数据缺失统一 `--` 并说明“数据不足” |
| NFR-05 | 兼容性 | Android 9/10 真机验证；`SystemChrome` 调用全部 try/catch（Android 15/16 上沉浸式可能只隐藏状态栏，不影响返回恢复）；`sensors_plus` 无传感器错误可捕获 |
| NFR-06 | 可测试性 | 纯 Dart 模型可单测；`GpsService` 注入 `GpsTrackStore` / `clock` / `pressureStream`；`RideHistoryDetailPage` 注入预加载样本；`RideTrackMap` 支持 `showTiles:false` 与 `tileProvider`；BLE 退避公式为静态纯函数 |
| NFR-07 | 无障碍与可读性 | `Semantics` 合并 GPS 行/指标卡标签；`button: true` 标注可点卡片；数字用 tabular figures；高对比主题全部色对做 WCAG 对比度测试；全屏文字缩放上限 1.2；卡片值 `FittedBox(scaleDown)` 防溢出 |
| NFR-08 | 可维护性 | 每个功能拆独立文件（见 §2.2）；算法参数集中在 `AltitudeFusion` 构造参数；版本发布带 notes；文档与技能沉淀 |

### 1.4 范围外 / 明确未做

- 不接高德/百度/Google 导航 SDK，**无转弯导航、路线规划、语音播报**；当前只是真实地图底图 + 本机轨迹展示。
- 不向云端上传轨迹/遥测/骑行记录；旧云端版不在 Android 车机模式内。
- 不修改 BMS / 控制器固件，不改变其 BLE 广播参数（仅 app 侧重连策略）。
- 不显示原始经纬度、密码、token。
- 不引入第三方图表库；不引入导航 key 配置。
- 不做 iOS 端改动（iOS 车机版在另一条工作线）。

---

## 2. 技术栈与工程结构

### 2.1 技术栈与依赖

| 组件 | 版本 / 说明 |
|---|---|
| Flutter / Dart | 项目既有工具链（`C:\dev\flutter`，Flutter 3.50.x），`material_ui` 为项目内 UI 导入兼容层 |
| 地图 | `flutter_map: ^8.4.0`、`latlong2: ^0.10.1`（+42 新增） |
| 传感器 | `sensors_plus: ^7.1.1`（+40 已有；+44 起使用其 `barometerEventStream`，无需新增插件） |
| 定位 | `geolocator: ^14.2.0`（`getPositionStream`，`AndroidSettings(accuracy: high, distanceFilter: 0, intervalDuration: 1s, forceLocationManager: true)`） |
| 存储 | `shared_preferences`（偏好/骑行记录快照/高对比开关）；应用私有 Documents 下 JSONL 文件 |
| 原生 | 既有 `MainActivity` 平台通道（`diagnostics`、`ride_keepalive`、安装器等）；+42～+46 未新增原生通道（气压计使用 sensors_plus 自带通道） |
| 构建 | `flutter build apk --release --dart-define-from-file=C:/dev/android-keys/diag-upload.json --suppress-analytics` |
| 目标 SDK | `minSdk=24`、`targetSdk=36`（versionCode 43/44/45/46） |

### 2.2 文件清单（本阶段新增/修改）

**新增（`lib/car/`）**

| 文件 | 职责 |
|---|---|
| `gps_quick_row.dart` | 首页 GPS 行（海拔/方向/精度 或 状态） |
| `ride_track.dart` | `RideTrack` / `RideTrackSegment`：切段、时长、海拔范围、haversine 距离、区间过滤 |
| `track_map.dart` | `RideTrackMap`：flutter_map + 高德瓦片 + 折线/标记/相机适配/署名/空态 |
| `ride_track_page.dart` | 可交互全屏轨迹页 + 「轨迹概览」 |
| `ride_history_detail_page.dart` | 骑行历史详情页（汇总 + 轨迹 + 趋势，含空态） |
| `telemetry_history.dart` | `TelemetrySample`、`TelemetryHistoryStore`（JSONL）、`TelemetryRecorder`（1 Hz） |
| `trend_charts.dart` | `RideTrendCharts`、`TrendLinePainter`、`prepareTrendSamples` |
| `metric_detail_sheet.dart` | `showMetricDetailSheet()` + `MetricDetailSheet` 四分区面板 |
| `fullscreen_dashboard.dart` | `FullscreenDashboardPage` 全屏座舱（三列/堆叠、系统 UI、自动模式） |
| `high_contrast.dart` | `buildHighContrastTheme({bool dark})` 与高对比色板常量 |
| `car_theme_controller.dart` | `CarThemeController`（`ev_high_contrast` 持久化） |
| `china_coords.dart` | `wgs84ToGcj02()`、`isOutOfChina()`、`LatLon` |
| `altitude_fusion.dart` | `AltitudeFusion`、`barometricAltitudeDeltaM()` |

**修改（`lib/car/`、`lib/ble/`）**

| 文件 | 修改点 |
|---|---|
| `car_app.dart` | StatefulWidget + `CarThemeController` + 高对比主题切换；新增 `autoFullscreenOnLandscape`（默认 true） |
| `car_home_page.dart` | 创建 `TelemetryRecorder` 并 start/dispose；`GpsService(useBarometer: true)`；传 `themeController`、`autoFullscreenOnLandscape`、`isActive` |
| `car_dashboard_page.dart` | 接收 `telemetryRecorder` / `autoFullscreenOnLandscape` / `isActive`；总览接入 `GpsQuickRow`；指标卡 `onTap` + chevron + `showMetricDetailSheet`；行程页新增 `_TrackCard`、`_TrendCard`、可点击 `_RideHistoryCard`；状态条全屏按钮；`_openFullscreen({auto})` 与 `_syncAutoFullscreen()` |
| `car_settings_page.dart` | 新增「显示」区与日间高对比开关（接收 `CarThemeController?`） |
| `gps_service.dart` | `AltitudeFusion` 集成；`useBarometer` / `pressureStream`；`barometerActive`；`_startBarometer/_onPressure`；`altitudeText` 带「约」；清理路径取消气压订阅并 reset |
| `gps_track.dart` | `GpsTrackStore.loadDay()` / `loadRange()`（跳过坏行、按时间排序、等写入队列） |
| `ride_track.dart` 等 | （新增，见上） |
| `lib/ble/ev_ble_controller.dart` | `reconnectDelaySeconds()`；`_runBms/_runController` 活跃会话掉线时 `attempt = 0` |

**测试新增**

`test/car/`: `altitude_fusion_test.dart`、`car_theme_controller_test.dart`、`china_coords_test.dart`、`fullscreen_dashboard_test.dart`、`gps_quick_row_test.dart`、`high_contrast_test.dart`、`metric_detail_sheet_test.dart`、`ride_history_detail_page_test.dart`、`ride_track_test.dart`、`telemetry_history_test.dart`、`track_map_test.dart`、`trend_charts_test.dart`；`test/ble/ble_reconnect_backoff_test.dart`。
修改：`gps_service_test.dart`（新增 4 项 + tearDown 落盘等待）、`gps_track_test.dart`、`car_mode_test.dart`、`fullscreen_dashboard_test.dart`、`background_recording_test.dart`、`metric_detail_sheet_test.dart`、`ride_history_detail_page_test.dart` 等。

### 2.3 运行期对象关系

```
CarApp (Stateful, Theme)
 └─ MaterialApp (theme/darkTheme/themeMode ← CarThemeController)
     └─ CarHomePage (Stateful, WidgetsBindingObserver)
         ├─ EvBleController (BLE 采集: BMS/控制器)
         ├─ TripComputer (行程/历史记录，共享 WheelCircumference ValueNotifier)
         ├─ GpsService (定位流 → AltitudeFusion；轨迹 JSONL；GpsSample 流)
         ├─ TelemetryRecorder (1 Hz: CarTelemetry + gps.altitudeM → TelemetrySample → JSONL)
         ├─ DiagnosticUploader / AppUpdater / RideMotionDetector / RideKeepAlive
         ├─ IndexedStack:
         │   ├─ CarDashboardPage (isActive=_index==0, autoFullscreenOnLandscape)
         │   │   ├─ 总览/电池/电机/行程 四页 PageView
         │   │   ├─ GpsQuickRow(gps)
         │   │   ├─ _TrackCard → RideTrackMap(预览) / RideTrackPage(大图)
         │   │   ├─ _TrendCard → RideTrendCharts(recorder.todaySamples)
         │   │   ├─ _RideHistoryCard → RideHistoryDetailPage(record)
         │   │   ├─ _MetricTile(onTap) → showMetricDetailSheet(telemetry[, gps])
         │   │   └─ _StatusStrip(全屏按钮) → FullscreenDashboardPage
         │   └─ CarSettingsPage (显示 → 高对比开关 → CarThemeController)
         └─ 方向: 竖屏 Scaffold(底部 TabBar) / 横屏 Scaffold(SafeArea + 左轨 Rail)
```

数据归属：`EvBleController` 持有 BLE 读数；`TripComputer` 持有里程/时长/能量/历史记录；`GpsService` 持有当天 GPS 样本与实时位置；`TelemetryRecorder` 持有当天遥测样本；`CarTelemetry.from(...)` 是只读快照工厂，离线/过期数据变 null。

---

## 3. 数据与存储

### 3.1 GPS 轨迹 JSONL

路径：`<app Documents>/ev-readonly-gps-YYYY-MM-DD.jsonl`（真机 adb 路径 `/sdcard/Android/data/io.github.mswudy.evreadonly/files/Documents/`；`documentsPath` 由原生诊断通道返回应用私有外部目录，不是公共 `/sdcard/Documents`）。
文件按**本地日历日**命名；`append()` 按写入时的 `_clock()` 选日文件；`loadDay(day)` 读取该本地日全部样本；`loadRange(start,end)` 遍历区间触及的每日文件并按记录时间做**闭区间**过滤。记录时间 `time` 为 UTC ISO‑8601 字符串。

| 字段 | 类型 | 说明 |
|---|---|---|
| `time` | string | 记录时间，UTC ISO‑8601（`DateTime.toUtc().toIso8601String()`） |
| `latitude` / `longitude` | double | 原始 WGS‑84 坐标（本机私有文件，不上传） |
| `speedKmh` | double? | GPS 速度 km/h（`position.speed * 3.6`，要求 `hasSpeed`、有限、≥0） |
| `headingDeg` | double? | 方向角（`hasHeading`、有限、0–360） |
| `altitudeM` | double? | 海拔：+44 起为 `AltitudeFusion` 输出（GPS 滤波或气压融合）；此前为原始 GPS 海拔 |
| `accuracyM` | double? | 水平定位精度（米） |

示例：
```json
{"time":"2027-01-02T10:16:27.000Z","latitude":22.847330135497646,"longitude":113.2413067815971,"speedKmh":0.27426603734493255,"headingDeg":244.625732421875,"altitudeM":-11.57575504368654,"accuracyM":20.0}
```

读取容错：`GpsSample.tryParse` 对非映射、缺时间、非数值/非有限坐标、越界经纬度（lat 超出 ±90、lon 超出 ±180）返回 null；`loadDay/loadRange` 跳过坏行，按 `recordedAt` 排序（同时间保持文件顺序）；`loadDay` 先 `await _queue` 等待队列中的写入完成。目录为空/不可用是安静的无操作（测试/不支持平台）。

### 3.2 遥测 JSONL

路径：`<app Documents>/ev-readonly-telemetry-YYYY-MM-DD.jsonl`，按每条样本自身时间的**本地日历日**选文件。写入由 `TelemetryHistoryStore.append()` 串行队列完成（`_queue = _queue.then(...).catchError(...)`），坏行跳过。`loadDay([day])`、`loadRange(from, to)`（`from <= time < to`，读取窗口触及的每日文件，结果按时间升序）。

| 字段 | 来源（`TelemetryRecorder._capture`） | 说明 |
|---|---|---|
| `time` | `_clock()` | 采样时刻，UTC ISO |
| `powerW` | `telemetry.powerWatts` | 车机功率（CarTelemetry 口径：BMS 优先，无 BMS 时控制器功率；始终按有限值处理） |
| `busCurrentA` | `controller.busCurrentAmps` | 控制器母线电流 |
| `busVoltageV` | `controller.busVoltageVolts` | 控制器母线电压 |
| `speedKmh` | `telemetry.speedKmh` | 车机速度（RPM×轮周换算） |
| `socPercent` | `telemetry.socPercent` | BMS SOC（离线/过期时 null） |
| `bmsCurrentA` | `bms.currentAmps` | BMS 电流（离线/过期时 null） |
| `altitudeM` | `altitudeProvider()` = `_gps.altitudeM` | +44 起为融合后海拔；GPS 未开启/无定位时 null |
| `controllerTempC` | `controller.controllerTemperatureC` | 控制器温度 |
| `motorTempC` | `controller.motorTemperatureC` | 电机温度 |
| `rpm` | `controller.rawRpm` | 控制器原始转速 |

示例（截断）：
```json
{"time":"2027-01-02T21:38:20.000Z","powerW":535.64,"busCurrentA":6.96,"busVoltageV":76.9,"speedKmh":...,"socPercent":null,"bmsCurrentA":null,"altitudeM":15.36,"controllerTempC":28,"motorTempC":25,"rpm":...}
```
> 注意：BMS 掉线窗口内 `socPercent` 与 `bmsCurrentA` 为 null，`powerW`/`busCurrentA` 仍由控制器给出；BMS 恢复后功率口径切回 BMS，数值可能出现阶跃（见 §8.3）。

`TelemetrySample.tryParse` 仅要求 `time` 是合法字符串；缺字段或非有限值变 null；`toJson` 对非有限值写 null。`TelemetryRecorder` 构造参数：`telemetryProvider`、`altitudeProvider`、`store`、`clock`、`autoTick`（默认 true）、`interval`（默认 1 s，可注入测试）。`tick()`：取时间 → 跨日清空内存并换日键 → `_capture(now)` → 加入 `_todaySamples` → `notifyListeners()` → `await _store.append(sample)`。`start()`：恢复当天持久化样本（按时间戳去重合并，避免重复）→ 启动周期 Timer（可多次调用安全）。`dispose()` 取消 Timer。

### 3.3 骑行记录（既有 `TripComputer`，本阶段只读使用）

- `RideRecord`：开始/结束时间、里程、运动时长、能耗、最高/平均速度、电耗（Wh/km）等。
- 保存规则（真机日志/空态文案验证）：移动超过 0.2 km、持续 30 秒以上；停车 **3 分钟**（`_idleFinishSeconds = 180`）后自动保存一程；关闭 App 或重置时结算符合条件的进行中骑行；进行中骑行每秒快照到 `ev_ride_in_progress` 以便下次启动恢复。
- 例如日志：`[trip] 保存骑行：1.78 km，8 分，平均 13 km/h，最高 25 km/h，电耗 46.4 Wh/km`（20:34:49，对应 20:20–20:30 的骑行）。
- 历史列表最多保留最近若干条（界面提示与既有记录逻辑为准；本阶段未改动保存算法）。

### 3.4 偏好键

| key | 用途 |
|---|---|
| `ev_high_contrast` | 日间高对比（+42） |
| `ev_dashboard_page` | 上次选中的仪表子页（既有） |
| `ev_gps_enabled` | GPS 辅助开关（既有） |
| `ev_ride_wheel_circumference_mm` / `ev_ride_wheel_preset` | 轮周校准（既有） |
| `ev_ride_in_progress` | 进行中骑行快照（既有） |
| `ev_background_recording` | 后台记录开关（既有） |

### 3.5 隐私与安全边界

- 坐标只出现在：GPS JSONL（应用私有 Documents）、内存中的 `GpsSample`、地图绘制（仅传给地图控件/瓦片请求）。**不写入 TestLog、不上传**；TestLog 中只记精度/速度/方向/海拔/状态。
- 遥测 JSONL 仅本机，不上传（诊断日志上传只发 TestLog 文本）。
- 指标面板/全屏/GPS 行不显示经纬度、密码、token。
- 地图底图请求会访问高德服务器（`wprd01.is.autonavi.com`），请求 URL 含当前地图视野的瓦片 x/y/z；不传轨迹文件。无网络时轨迹线仍显示。
- 高对比偏好仅本机 SharedPreferences。

### 3.6 TestLog 与上传（既有机制，分析时须知）

- 应用内 TestLog 是 **1200 行环形缓冲**；上传器约每 60 秒把当前 1200 行发到 N1；切后台/网络差时可能间隔数分钟，期间被覆盖的日志行无法恢复。
- 因此在 N1 日志里看到的 BMS/GPS 样本空档，可能是真实断流，也可能是日志覆盖；**遥测 JSONL 是 1 Hz 完整记录**，用于交叉验证（见 §8）。
- N1 路径：`/var/lib/evlogs/android-car-SPN-AL00-606e21/history/YYYYMMDD-HHMMSS-xxxx.json` 与 `latest.json`；JSON 字段 `device/appVersion/capturedAt/bytes/lines/log`。

---

## 4. 代码实现详解

> 以下代码引用为便于理解摘录的关键片段/签名；完整实现见对应源文件（路径相对 `lib/car/` 或 `lib/ble/`）。

### 4.1 应用入口与主题（`car_app.dart`、`car_theme_controller.dart`、`high_contrast.dart`）

`CarApp` 由 `StatelessWidget` 改为 `StatefulWidget`：

```dart
class CarApp extends StatefulWidget {
  const CarApp({super.key, required this.ble, this.clock,
    this.autoFullscreenOnLandscape = true});
  final EvBleController ble;
  final DateTime Function()? clock;
  final bool autoFullscreenOnLandscape;
}
class _CarAppState extends State<CarApp> {
  late final CarThemeController _themeController;
  @override void initState() { super.initState(); _themeController = CarThemeController();
    unawaited(_themeController.load()); }
  @override void dispose() { _themeController.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => AnimatedBuilder(
    animation: _themeController,
    builder: (context, _) => MaterialApp(
      title: 'EV Readonly', debugShowCheckedModeBanner: false,
      theme: _themeController.highContrast ? buildHighContrastTheme()
                                          : buildAppTheme(Brightness.light),
      darkTheme: buildAppTheme(Brightness.dark),
      themeMode: _themeController.highContrast ? ThemeMode.light : ThemeMode.system,
      home: CarHomePage(ble: widget.ble, clock: widget.clock,
        themeController: _themeController,
        autoFullscreenOnLandscape: widget.autoFullscreenOnLandscape),
    ));
}
```

`CarThemeController`：`static const prefsKey = 'ev_high_contrast'`；`load()`（读偏好，异常吞掉保持默认 false）；`setHighContrast(bool)`（先更新内存并 `notifyListeners`，再尽力写 SharedPreferences，失败不影响当前会话）；`dispose()` 置 `_disposed`。测试 `car_theme_controller_test.dart` 用 `SharedPreferences.setMockInitialValues` 验证默认值与持久化。

`high_contrast.dart`：

| 常量 | 亮色（`dark:false`） | 暗色（`dark:true`） |
|---|---|---|
| background | `#FFFFFF` | `#000000` |
| surface | `#FFFFFF` | `#0D0F10` |
| fill | `#E9E9E9` | `#1A1D1F` |
| text | `#000000` | `#FFFFFF` |
| textMuted（secondary） | `#1C1C1E` | `#E0E4E6` |
| outline / outlineVariant | `#000000` / `#4A4A4A` | `#FFFFFF` / `#AEB4B7` |
| primary / onPrimary | `#004F47` / `#FFFFFF` | `#66FFE3` / `#000000` |
| secondary | `#00417A` | `#8AD4FF` |
| error / onError | `#B00020` / `#FFFFFF` | `#FF9A9A` / `#000000` |

实现：以 `buildAppTheme(brightness)` 为基底（沿用字号、字距、字体、圆角、按钮最小尺寸、卡片/对话框/输入框形状），只 `copyWith` 颜色方案、文本主题字重、按钮/输入/分隔线/卡片样式，并关闭阴影与 surfaceTint。`ColorScheme.fromSeed(seedColor: accent, brightness: brightness)` 后 `copyWith` 全部关键颜色。测试 `high_contrast_test.dart` 对每组前景/背景算 WCAG 对比度，要求明显高于常规主题。

### 4.2 CarHomePage（`car_home_page.dart`）与设置页

- 构造：`CarHomePage({required ble, clock, themeController, autoFullscreenOnLandscape = false})`；生产由 `CarApp` 传 true。
- `initState()` 创建顺序（+44 后）：
```dart
_wheelCircumferenceMm = ValueNotifier<int>(kCarDefaultWheelCircumferenceMm);
_trip = TripComputer(ble: ble, wheelCircumferenceMm: _wheelCircumferenceMm);
_gps = GpsService(useBarometer: true);          // +44：有气压计的手机自动融合
_clock = widget.clock ?? DateTime.now;
_telemetry = TelemetryRecorder(
  telemetryProvider: () => CarTelemetry.from(
    ble: ble, wheelCircumferenceMm: _wheelCircumferenceMm.value,
    measuredWhPerKm: _trip.measuredWhPerKm),
  altitudeProvider: () => _gps.altitudeM,       // 融合后的海拔
  clock: _clock,
);
```
  随后启动 `_motion.start()`、`_backgroundCheckTimer`（5 秒周期）、`ble.start()`、`unawaited(_gps.start())`、`unawaited(_telemetry.start())`。`dispose()` 中 `_telemetry.dispose()`（在 `_appUpdater.dispose()` 之后、`_gps.dispose()` 之前）。
- 底部结构：`LayoutBuilder` 判断 `landscape = maxWidth > maxHeight`；`IndexedStack(index: _index, children: [CarDashboardPage(...), CarSettingsPage(...)])`，方向切换不重建、不重连 BLE；竖屏是 `Scaffold(body: SafeArea(bottom:false), bottomNavigationBar: _CarTabBar)`；横屏是 `Scaffold(body: SafeArea(child: Row([_CarRail, VerticalDivider, Expanded(body)])))`。
- 传给 Dashboard：`autoFullscreenOnLandscape: widget.autoFullscreenOnLandscape`、`isActive: _index == 0`；传给设置页：`themeController: widget.themeController`、`gps` 等。
- 既有后台保活/自动停/GPS 生命周期逻辑保留（`_syncKeepAliveFromBle`、`_runKeepAliveSync`、`_verifyKeepAliveOnResume`、`didChangeMetrics` 方向日志等）。

`CarSettingsPage` 新增构造参数 `CarThemeController? themeController`，在原有「辅助与后台」之后插入：

```dart
if (themeController != null) ...[
  const SectionHeader(title: '显示'),
  AppCard(padding: ..., child: Column(children: [
    SettingsSwitchRow(
      icon: Icons.contrast_rounded,
      title: '日间高对比（强光模式）',
      subtitle: '白底黑字、加粗数字；适合白天强光下看清仪表',
      value: themeController!.highContrast,
      onChanged: (value) => themeController!.setHighContrast(value),
    ),
  ])),
],
```

### 4.3 GPS 服务与首页 GPS 行（`gps_service.dart`、`gps_quick_row.dart`）

`GpsService` 既有行为（节选）：`start()` 读取/使用 `initiallyEnabled` 或偏好 `ev_gps_enabled`，加载当天轨迹后按需 `_startListening()`。`_startListening()`：检查定位服务/权限 → 设置 `GpsState.waiting` → `Geolocator.getPositionStream(locationSettings: AndroidSettings(accuracy: LocationAccuracy.high, distanceFilter: 0, intervalDuration: 1s, forceLocationManager: true))` 订阅 `_onPosition` → 启动 5 秒健康检查（5 秒无定位 → waiting；10 秒 → 信号丢失）→ **`_startBarometer()`**（+44）。

+44 构造参数：

```dart
GpsService({
  bool? initiallyEnabled, GpsTrackStore? trackStore, DateTime Function()? clock,
  this.useBarometer = false,          // 生产 CarHomePage 传 true
  this.pressureStream,                // 测试可注入 hPa 流
}) : ... _altitude = AltitudeFusion();
```

关键字段/属性：`_altitude`（`AltitudeFusion`）、`_pressureSubscription`、`_barometerActive`、`_barometerUnavailableLogged`。公开 `bool get barometerActive`。

`_onPosition(Position position)` 核心（+44）：

```dart
_fixAt = DateTime.now();
_accuracyM = (position.accuracy.isFinite && position.accuracy > 0) ? position.accuracy : null;
_speedKmh = (position.hasSpeed && ... >= 0) ? position.speed * 3.6 : null;
_headingDeg = (position.hasHeading && ... 0..360) ? position.heading : null;
final rawAltitude = position.hasAltitude && position.altitude.isFinite ? position.altitude : null;
final verticalAccuracy = (position.hasAltitudeAccuracy && position.altitudeAccuracy.isFinite
    && position.altitudeAccuracy > 0) ? position.altitudeAccuracy : null;
if (rawAltitude != null) {
  _altitudeM = _altitude.addGps(rawAltitude,
      verticalAccuracyM: verticalAccuracy, at: _clock());
} else {
  _altitudeM = _altitude.value ?? _altitudeM;
}
_barometerActive = _altitude.barometerActive;
_fixCount++;
// 写入 GpsSample（altitudeM 为融合后的 _altitudeM），append 到当天 JSONL 并合并到 todaySamples
```
随后若状态非 active 则 `_setState(GpsState.active, 'GPS 已定位')`，否则 `_notify()`；定位日志每 15 秒最多一条：“定位成功（第 N 次更新）：精度 ±x m，速度 y km/h，方向 …, 海拔 约 z m”（不记坐标）。

气压订阅：

```dart
void _startBarometer() {
  if (!useBarometer || _pressureSubscription != null) return;
  try {
    final source = pressureStream ?? barometerEventStream(
        samplingPeriod: SensorInterval.normalInterval).map((e) => e.pressure);
    _pressureSubscription = source.listen(_onPressure, onError: (Object error) {
      _barometerActive = false;
      _pressureSubscription = null;
      if (!_barometerUnavailableLogged) {
        _barometerUnavailableLogged = true;
        _log('气压计不可用（${_barometerErrorText(error)}），海拔使用 GPS 滤波');
      }
    }, cancelOnError: true);
  } catch (error) { /* 同上，不崩 */ }
}
void _onPressure(double pressureHpa) {
  if (_disposed || !_enabled) return;
  final next = _altitude.addPressure(pressureHpa, at: _clock());
  if (next != null) _altitudeM = next;
  _barometerActive = _altitude.barometerActive;
}
```
`_barometerErrorText`：含 `NO_SENSOR`/`Sensor not found` → `无气压传感器`；含 `MissingPluginException` → `当前环境不支持`；否则错误 runtimeType。**nova5z 实测**：`[gps] 气压计不可用（无气压传感器），海拔使用 GPS 滤波`（每次进程启动记一次）。

清理：`_stopListening()`、`suspendForBackgroundIdle()`、`dispose()` 都会取消 `_pressureSubscription`、`_altitude.reset()`、`_barometerActive = false`；`suspendForBackgroundIdle` 同时在 `_altitudeM = null`。`_startListening()` 每次重新订阅气压（若传感器可用）。

`altitudeText`：`altitudeM == null ? '--' : '约 ${altitudeM!.round()} m'`（+44 起）；`altitudeM` getter 仍要求 `active`（状态 active 且最近 5 秒内有定位）。`accuracyText` `±x m`；`headingText` 走 `gpsHeadingText`（如 `东北 43°`）；`speedText` `x.x km/h` 或 `--`。

`GpsQuickRow`（`gps_quick_row.dart`）：

```dart
final text = !enabled
    ? '海拔 -- m · GPS 辅助未开启'
    : active
    ? '海拔 ${gps.altitudeText} · ${gps.headingText} · 精度 ${gps.accuracyText}'
    : '海拔 -- m · ${gps.status}';
```
`Padding(horizontal:4)` + `Semantics(label: text, excludeSemantics: true)` + Row（图标 16 + 6 间距 + Expanded 文本，`maxLines:1, ellipsis`，12.5px、w600、`tabularFigures`）。接入位置：`_OverviewPage` 横屏左列（`_SmallSpeedLine` 下）、竖屏（`_SmallSpeedLine` 下）。`car_dashboard_page.dart` 的 `_GpsCard` 与 `FullscreenDashboardPage` 也直接显示 `gps.altitudeText`（带「约」）。

测试：`gps_service_test.dart` 新增
1. `GPS altitude spikes are smoothed and the smoothed value is saved`（先 5×21 m，再 +100 m 尖刺 → 显示仍「约 21 m」、最后一条样本 altitude≈21；随后 10×80 m 持续变化 → 跟随到 70–80）；
2. `GPS fixes with poor vertical accuracy are ignored`（`hasAltitudeAccuracy:true, altitudeAccuracy:80` → 121 m 被丢弃，保持约 21 m）；
3. `barometer readings drive altitude with GPS as the absolute anchor`（注入 broadcast 流：1000 hPa 锚定 21 → 0.1 hPa 步进 50 次降到 995 → 稳定「约 63 m」→ 关闭 GPS 后 `barometerActive=false`、`altitudeText='--'`，后续气压不再更新显示）；
4. `a phone without a barometer logs once and falls back to filtered GPS`（`Stream.error(PlatformException(code:'NO_SENSOR'))` → 日志含“气压计不可用（无气压传感器）”、仍显示约 21 m）。
`tearDown` 加 `await store.loadDay(now);` 等写入队列结束，修复 Windows 删除临时目录时的偶发占用失败。

### 4.4 轨迹模型（`ride_track.dart`）与高德底图/坐标转换（`track_map.dart`、`china_coords.dart`）

`haversineDistanceMeters(lat1, lon1, lat2, lon2)`：地球半径 `6371000.0` m，标准 haversine 公式，`a.clamp(0.0,1.0)` 防浮点误差。

`RideTrackSegment(samples: Iterable<GpsSample>)`：构造时按 `recordedAt` 稳定排序，`samples` 不可变；`isEmpty/isNotEmpty/sampleCount`；`start/end`；`duration = end - start`（空段 Duration.zero）；`minAltitudeM/maxAltitudeM` 忽略 null/非有限值；`distanceM` 累加相邻 haversine；`distanceKm`。

`RideTrack.fromSamples(samples, {gapThreshold = 5 分钟})`：
- 过滤：经纬度有限、lat∈[−90,90]、lon∈[−180,180]；按时间稳定排序；
- 顺序扫描，相邻样本时间差 **严格大于** 5 分钟 → 切新段；相同时间戳不切；
- 空输入返回空段列表；构造 `RideTrack(segments, gapThreshold)`，段按开始时间排序。
- `sampleCount/samples/firstSegment/latestSegment/start/end/duration/distanceM/samplesInRange(start,end)`（闭区间，start>end 返回空）/`inRange(start,end)`（保留区间并重新切段）。
- 用途：行程页 `RideTrack.fromSamples(gps.todaySamples).latestSegment` 取“最近一段”。

`china_coords.dart`：

```dart
const double _a = 6378245.0;                       // Krasovsky 长半轴
const double _ee = 0.00669342162296594323;         // 偏心率平方
bool isOutOfChina(lat, lon) => lon < 72.004 || lon > 137.8347 || lat < 0.8293 || lat > 55.8271;
LatLon wgs84ToGcj02(double latitude, double longitude) {
  if (isOutOfChina(latitude, longitude)) return LatLon(latitude, longitude);
  var dLat = _transformLat(longitude - 105.0, latitude - 35.0);
  var dLon = _transformLon(longitude - 105.0, latitude - 35.0);
  final radLat = latitude / 180.0 * math.pi;
  var magic = math.sin(radLat); magic = 1 - _ee * magic * magic;
  final sqrtMagic = math.sqrt(magic);
  dLat = (dLat * 180.0) / ((_a * (1 - _ee)) / (magic * sqrtMagic) * math.pi);
  dLon = (dLon * 180.0) / (_a / sqrtMagic * math.cos(radLat) * math.pi);
  return LatLon(latitude + dLat, longitude + dLon);
}
```
`_transformLat/_transformLon` 为标准 GCJ‑02 非线性偏置。测试向量（`china_coords_test.dart`，容差 1e‑7）：

| WGS‑84 | GCJ‑02 |
|---|---|
| 22.5431, 114.0579 | 22.540382814, 114.063013999 |
| 22.847, 113.241 | 22.844202743, 113.246305908 |
| 39.908823, 116.39747 | 39.910226498, 116.403713582 |
| 31.2304, 121.4737 | 31.228457738, 121.478223059 |

另断言伦敦/东京境外不变；深圳偏移量 200–800 m。

`RideTrackMap` 构造参数：

| 参数 | 默认 | 说明 |
|---|---|---|
| `samples` | 必填 | 本地 `GpsSample` 列表；空 → `_EmptyTrack`（浅灰底 `0xFFF1F4F7`，图标 route，文案“暂无 GPS 轨迹 / 开启 GPS 后会自动记录当天轨迹”），不构建 FlutterMap |
| `height` | 220 | 卡片高度 |
| `borderRadius` | 16 | 圆角 |
| `showTiles` | true | false 不创建 `TileLayer`（完全离线，测试用） |
| `interactive` | true | false → `InteractiveFlag.none`；行程页预览传 false，大图/详情 true |
| `currentPosition` | null | 额外坐标，参与相机适配，画蓝心白环红圈 |
| `onTap` | null | 回调 `(LatLng point)` |
| `tileProvider` | null | 测试注入内存瓦片 |
| `polylineColor` | 主题 primary | 折线颜色 |
| `fitPadding` / `fitMaxZoom` | `EdgeInsets.all(32)` / 17 | 相机适配参数 |

实现要点：
- `build`：复制样本并按时间排序；空 → 空态；否则 `_buildMap`。
- 点坐标经 `_mapPoint(lat,lon)` → `wgs84ToGcj02` 后 `LatLng`（折线、markers、相机适配、currentPosition 均用转换后的坐标）；原始样本不变。
- `FlutterMap(MapOptions(initialCenter: points.first, initialZoom: 15, initialCameraFit: CameraFit.coordinates(coordinates: fitPoints, padding: fitPadding, maxZoom: fitMaxZoom), minZoom: 2, maxZoom: 19, backgroundColor: 0xFFE9EDF0, interactionOptions: ..., onTap: ...))`。
- 图层顺序：`TileLayer`（仅 showTiles）→ `PolylineLayer`（>1 点；`strokeWidth:4`、主色、白描边 `borderStrokeWidth:1.5`）→ `MarkerLayer` → 单点提示 chip → `SimpleAttributionLayer(bottomRight, 白底 80% 透明, 深色文字 10px)` 文案 `© 高德地图`。
- 标记 key：`ValueKey('ride-track-start')`（「起」，绿色 28×28）、`ValueKey('ride-track-end')`（「终」，红色 28×28，>1 点才显示）、`ValueKey('ride-track-current')`（24×24 当前点）。
- 瓦片：`rideTrackMapTileUrl = 'https://wprd01.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=7&x={x}&y={y}&z={z}'`（style 7 标准路网，中文标注；`maxNativeZoom: 19`；`userAgentPackageName: 'io.github.mswudy.evreadonly'`）。

**底图选型过程（+42 → +43）**：+42 使用 `https://tile.openstreetmap.org/{z}/{x}/{y}.png`，真机（手机 Wi‑Fi 直连）底图只有 flutter_map 默认 tile 边框网格；随后用手机浏览器 + 本机 HTTP 页面逐源探测（PC `adb reverse tcp:8088 tcp:8088`，手机访问 `http://127.0.0.1:8088/tiles.html`，`<img onload/onerror>` 标注结果）：

| 候选 | 手机端结果 |
|---|---|
| OSM `tile.openstreetmap.org` | 挂起/加载不出（国内网络不可达） |
| Carto `basemaps.cartocdn.com/light_all` | 返回占位图 “API KEY REQUIRED” |
| 高德 `wprd01`/`webrd01` style 6/7/8 | 256×256 正常（style 7 路网，中文标注） |
| Esri World Street Map | 可加载（未采用，中文/本地化不如高德） |
| 高德 `wprd01` style 6 | 卫星影像（未采用） |

> 注意：PC 经代理可访问 OSM（DNS 解析到 `198.18.x.x`），手机不可达；不能用 PC 侧可访问或手机 `ping`（ICMP 可能被忽略）下结论。

`track_map_test.dart`（10 项）：空态无地图/无瓦片/高度 220；单点 → 一个 marker + 提示 + 署名；多点 → 折线/起终 marker/相机适配坐标等于 GCJ 转换值；排序+可选当前点；showTiles=true 时 URL 为高德、自定义 tileProvider 原样传入、`headers['User-Agent'] == 'flutter_map (io.github.mswudy.evreadonly)'`；交互开关；onTap 回调坐标；离线 `pumpAndSettle` 可稳定；高度/圆角可配。

### 4.5 全屏轨迹页（`ride_track_page.dart`）

`RideTrackPage({samples, title='骑行轨迹', showTiles=true})`，`StatelessWidget`：
- `Scaffold(appBar: AppBar(title), body: SafeArea(ListView(padding: fromLTRB(16,8,16,24))))`。
- 第一个子项：`RideTrackMap(samples, height: 420, showTiles, interactive: true, currentPosition: samples.last, borderRadius: 20)`。
- 「轨迹概览」卡片：`padding:16`、圆角 20、`surfaceContainerHighest` 底 + 0.6 透明 outlineVariant 边框；`Wrap(spacing:22, runSpacing:12)` 四项 `_TrackFact`：轨迹点、时长（`carDurationText`）、海拔范围（`约 a–b m`）、GPS 里程（`distanceKm` 2 位小数；单点 `--`）。`_TrackFact` 标签 12px `bodySmall`，值 `titleSmall` w800 + tabular figures。
- 底注：`底图 © 高德地图（需要联网）；轨迹坐标只保存在本机。`

### 4.6 遥测与趋势图（`telemetry_history.dart`、`trend_charts.dart`）

`TelemetryHistoryStore`：构造 `{directoryResolver, clock}`；`filePrefix='ev-readonly-telemetry-'`、`fileSuffix='.jsonl'`；`dayKeyFor(time)`（本地 `YYYY-MM-DD`）、`fileNameForDay(dayKey)`；`append(sample)` 串行队列；`loadDay([day])`；`loadRange(from, to)`（`from <= time < to`，逐日读）；`_parseLines` 跳过坏 JSON 行。无目录/无文件安静返回空。

`RideTrendCharts`：

| 参数 | 默认 | 说明 |
|---|---|---|
| `samples` | 必填 | `List<TelemetrySample>` |
| `title` | `'骑行趋势'` | 头部标题；`showHeader=false` 可隐藏 |
| `timeRange` | null | `DateTimeRange<DateTime>`（闭区间过滤） |
| `maxPoints` | 60 | 下采样上限（0/负数=不限；1=只留最新） |
| `chartHeight` | 56 | 每条折线高度（>0 断言） |
| `emptyText` | `'暂无趋势数据'` | 所有序列都无数据时的整体空态 |
| `showHeader` | true | 是否显示标题/时间范围/点数 |

三条序列：

| 序列 | 单位 | 小数位 | 亮色线 | 暗色线 | 取值 |
|---|---|---|---|---|---|
| 功率 | W | 0 | `#E65100` | `#FFB74D` | `sample.powerW` |
| 母线电流 | A | 1 | `#1565C0` | `#64B5F6` | `sample.busCurrentA` |
| 海拔 | m | 1 | `#2E7D32` | `#81C784` | `sample.altitudeM` |

处理：`_filteredSorted`（时间范围过滤 + 升序）→ `_downsample`（等步长取样，始终保留首尾；`maxPoints==1` 只留最新）。每个序列：对**全部过滤后样本**算真实 min/max（标签用），对**下采样后行**提取 plot 值（null 为非有限/缺测）。`hasAnyData` 为 false 时渲染 `emptyText`（高 `chartHeight*2`）；否则显示时间范围标签 `HH:mm:ss – HH:mm:ss · N 点`（跨天带 `MM-dd ` 前缀）以及每个序列：颜色圆点 8×8 + 名称 + 单位；值行 `最小 x 单位 · 最大 y 单位`（小数位按序列）；无数据的单个序列显示「暂无数据」（高 `chartHeight`）；有数据画 `CustomPaint(TrendLinePainter(values, lineColor, fillColor = lineColor 14% alpha, gridColor = outlineVariant 55% alpha))`。

`TrendLinePainter`（public，供测试/复用）：
- 画 3 条水平网格线（顶部 0.5、中线、底部 height−0.5），1px；
- 计算非 null/有限值的 min/max；全空直接返回；
- 纵向留白：全平线取 `max(|high|*0.1, 1.0)` 上下扩，否则上下各 8% 扩；标签仍显示真实 min/max；
- x：`count==1 ? width/2 : width*index/(count-1)`；y：`height - (value-low)/(high-low)*height`；
- 断开段：连续非 null 段分别绘制；单点画圆（半径 `strokeWidth*1.2`）；多点为折线（`strokeWidth` 默认 2，圆头圆角、抗锯齿）+ 到基线的闭合填充路径（`fillPaint`）；`clipRect` 防溢出；
- `shouldRepaint` 比较 values（`listEquals`）、颜色、gridColor、strokeWidth。

`prepareTrendSamples(samples, {timeRange, maxPoints=60})` 为公开辅助（过滤/排序/下采样），测试覆盖。

### 4.7 行程页与仪表卡片（`car_dashboard_page.dart`）

`CarDashboardPage` 构造（+45）：`{ble, wheelCircumferenceMm, trip, gps, telemetryRecorder, appUpdater, onOpenSettings, autoFullscreenOnLandscape=false, isActive=true}`。

结构：`AnimatedBuilder`（监听 ble / wheel / trip / gps / telemetryRecorder / appUpdater）→ `LayoutBuilder`（`landscape = maxWidth > maxHeight`；先 `_syncAutoFullscreen(landscape)`）→ `Column[ _StatusStrip, _PagePills(总览/电池/电机/行程), 告警条, Expanded(PageView(_controller, children: 4 页)) ]`。子页下标持久化到 `ev_dashboard_page`。`PageView` 切换用 `animateToPage(220ms, easeOutCubic)`。

- `_StatusStrip`：左侧 `_LinkChip('保护板', telemetry.bmsLink)`、`_LinkChip('控制器', telemetry.controllerLink)`（Wrap）；有更新时显示「新版本 ›」；右侧全屏 `IconButton(tooltip:'全屏仪表', icon: fullscreen_rounded, 22, compact 36×36)`（`onOpenFullscreen != null` 才显示）。
- `_OverviewPage`（+42 修改）：6 个 `_MetricTile`（电池总压、电池电流、单体压差、MOS 温度、控制器温度、电机温度），`onTap: openDetail → showMetricDetailSheet(context, telemetry: telemetry, gps: gps)`；横屏两列布局（左 flex 11：`_EnergyHero`、`_SmallSpeedLine`、`GpsQuickRow`；右 flex 12：可滚动 `_MetricGrid(columns:2)` 或 `_CarEmptyCard`），竖屏 `SingleChildScrollView` 顺序：`_EnergyHero` → `_SmallSpeedLine` → `GpsQuickRow` → 指标网格/空卡。
- `_MetricTile`（+42 改造）：`InkWell(onTap)` + `Semantics(label:'$label $value', button:onTap!=null)`；`Container(minHeight:64, padding h13 v9, radius 16, surfaceContainerHighest, 0.6 outlineVariant)`；标签行：12.5px w600 + 可点时右侧 `Icons.chevron_right_rounded`(16)；数值：`FittedBox(scaleDown)` + 22px w800 tabular figures。
- 电池页 / 电机页同样把 `_tiles()` 改成 `_tiles(BuildContext context)`，每个 tile 的 `onTap` 调用不带 gps 的 `showMetricDetailSheet(context, telemetry: telemetry)`。
- `_TripPage`（+42/+43 扩展）：构造 `{telemetry, trip, gps, telemetryRecorder, landscape, backgroundRecording}`。生成卡片：`sessionCard`（本次）、`todayCard`（今日）、`rangeCard`（预计续航/电耗）、`gpsCard`（GPS 辅助）、`historyCard`（骑行记录，带 `onOpen` → push `RideHistoryDetailPage(record, telemetryStore: telemetryRecorder.store)`）、`trackCard`（最近轨迹）、`trendCard`（今日趋势）。顺序（竖屏与横屏的 Column 一致）：**本次 → 今日 → 最近轨迹 → 今日趋势 → 预计续航 → GPS 辅助 → 骑行记录 → 说明文字**（横屏/竖屏嵌套布局与既有相同）。轨迹取自 `RideTrack.fromSamples(gps.todaySamples).latestSegment`，`trackSamples = latest?.samples ?? []`；点「大图」push `RideTrackPage(samples: trackSamples)`。
- `_TrackCard`：容器 `padding fromLTRB(14,10,14,12)`、radius 20、surfaceContainerHighest、0.6 outlineVariant 边框；标题行 `Icons.route_rounded`(18, primary) + 「最近轨迹」15px w700 + Spacer +（非空时）`TextButton.icon(open_in_full_rounded 15, '大图', padding h8, minSize 0×32, shrinkWrap)`；非空时下方 `RideTrackMap(samples, height: landscape ? 170 : 220, showTiles: true, interactive: false, currentPosition: samples.last, onTap: onOpen, borderRadius: 16)` + 统计行 `轨迹点 {sampleCount}　时长 {carDurationText}　海拔 {约 a–b m}`；空态：图标 `location_searching_rounded` + 文案“开启 GPS 辅助并骑行后，这里会显示最近一段轨迹和高德地图底图（需联网）。”。
- `_TrendCard`：容器 `padding 16/14`、radius 20、surfaceContainerHighest；`RideTrendCharts(samples: recorder.todaySamples, title: '今日趋势', maxPoints: 120, chartHeight: 52, emptyText: '开始骑行并记录几秒后，这里会显示功率、母线电流和海拔曲线')`。
- `_RideHistoryCard`（+42 改造）：构造 `{trip, onOpen}`；每条记录用 `InkWell(onTap: () => onOpen!(record))` 包裹，标题行右侧 chevron(18)；时间标签：当天「今天 HH:mm–HH:mm」，否则「M-d HH:mm–HH:mm」；统计行 `里程 · 时长 · 平均 x km/h · 最高 y km/h`，下一行 `能耗 z Wh · 电耗 w Wh/km`；空列表文案：“还没有骑行记录。移动超过 0.2 km、持续 30 秒以上，并在停车 3 分钟后自动保存一程；关闭 App 或重置时会结算符合条件的进行中骑行。”；右上「共 N 条 · 仅本机」；底部“清空记录”带确认对话框。

### 4.8 骑行历史详情页（`ride_history_detail_page.dart`）

构造：`{required RideRecord record, TelemetryHistoryStore? telemetryStore, GpsTrackStore? gpsStore, bool showTiles = true, List<GpsSample>? gpsSamples, List<TelemetrySample>? telemetrySamples}`。
- `initState` 触发 `late final Future<_RideDetailData> _future = _load();`
- `_load()`：若 `gpsSamples != null || telemetrySamples != null` → 直接使用注入样本（另一个缺省为空列表）；否则 `from = record.startedAt - 5s`、`to = record.endedAt + 5s`，分别 `gpsStore.loadRange(from,to)`、`telemetryStore.loadRange(from,to)`；异常各自吞掉返回空列表。
- `build`：`Scaffold(appBar: AppBar(title: '骑行详情'), body: SafeArea(FutureBuilder))`；加载中 `CircularProgressIndicator`；数据就绪后 `ListView(padding fromLTRB(16,8,16,24))`：
  - `_RideSummaryCard(record)`：圆角 20 卡片，`dateTime` 行（本地 `yyyy-MM-dd HH:mm` `bodySmall` w600）；里程大字 `carTripDistanceText(record.distanceKm)`（34px w800 tabular）右对齐时长 `carDurationText(movingMs)`；四项 `_SummaryFact` 两列两行：平均速度（`avg==null ? '--' : '{round} km/h'`）、最高速度（`{round} km/h`）、能耗（`{round} Wh`）、电耗（`{toStringAsFixed(1)} Wh/km` 或 `--`）；`_SummaryFact` 标签 12px w600 `onSurfaceVariant`、值 17px w700 tabular。
  - 无 GPS → `_EmptyDetailCard(route_rounded, '这次骑行没有本机轨迹', '轨迹只在 GPS 辅助开启并成功定位时保存。可以检查当天的 GPS 记录或下一次骑行时保持 GPS 开启。')`；否则标题「骑行轨迹」（`titleSmall` w700）+ `RideTrackMap(samples: data.gps, height: 300, showTiles, interactive: true, currentPosition: data.gps.last, borderRadius: 20)` + 底注“底图 © 高德地图（需要联网）；轨迹仅保存在本机。”。
  - 无遥测 → `_EmptyDetailCard(show_chart_rounded, '这次骑行没有趋势数据', '应用每秒在本机记录功率、母线电流和海拔；从升级到支持趋势记录的版本后的骑行才会出现曲线。')`；否则圆角 20 容器（padding 16/14，surfaceContainerHighest，0.6 边框）内 `RideTrendCharts(samples: data.telemetry, title: '这次骑行的趋势', maxPoints: 240, chartHeight: 64)`。

测试：`ride_history_detail_page_test.dart` 2 项。注意（踩坑）：widget 测试中不要在 `testWidgets` 的 build 流程里直接做真实文件 IO（会挂住）；该测试最终用注入样本 + `setSurfaceSize(Size(800,1600))` 让整页可见后断言「行程汇总/轨迹/趋势」与空态。第一次实现曾因 `pumpAndSettle` 等真实 IO 失败/挂起而排查（`tester.runAsync` 等），最终以注入样本解决；页面本身的生产路径仍用真实 IO。

### 4.9 指标下钻（`metric_detail_sheet.dart`）

```dart
Future<void> showMetricDetailSheet(BuildContext context,
    {required CarTelemetry telemetry, GpsService? gps}) {
  final theme = Theme.of(context);
  return showModalBottomSheet<void>(
    context: context, isScrollControlled: true, useSafeArea: true,
    showDragHandle: true, clipBehavior: Clip.antiAlias,
    backgroundColor: theme.colorScheme.surface,
    barrierLabel: '关闭指标详情',
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => MetricDetailSheet(telemetry: telemetry, gps: gps),
  );
}
```
`MetricDetailSheet` 结构：`ConstrainedBox(maxHeight: MediaQuery.sizeOf(context).height * 0.86)` → `Column[头部, Flexible(SingleChildScrollView(padding fromLTRB(20,0,20,16+底部安全区)))]`；头部 `padding fromLTRB(20,0,16,8)`：左侧标题「指标详情」21px w700 + 副标题“只读快照 · 下滑或点击外部关闭”12.5px；右侧 `SourceBadge(label:'只读', icon: lock_outline_rounded)`。正文顺序：`SectionHeader('连接与协议')` → `_buildConnection()`；`SectionHeader('电池')` → `_buildBattery()`；`SectionHeader('控制器 / 电机')` → `_buildController()`；`SectionHeader('GPS')` → `_buildGps()`。

`_MetricSection` 渲染 `_MetricGrid`（`_MetricRow` 每行 label 左 / value 右，缺省值 `--`）与 note；`_MetricData.isMissing` = `value == '--' || value.contains('--')`。各分区行与 note 规则见 §1.2 FR‑05。

- 连接分区的备注：BMS/控制器任一为 null → “数据不足：BMS、控制器 当前未实时（离线、连接中或读数已过期），对应设备与更新时间以 -- 显示，不使用旧值顶替。”；都实时但设备名缺失 → “数据不足：未读取到设备名，以 -- 显示。”；否则无 note。协议事实卡 `_ProtocolFactsCard`：彦阳 BMS（FC03 只读，不发送写参数指令）+ 凌博控制器 AA55（0x22 实时帧 + 0x20 标定帧）两条 `_ProtocolFact`。
- 电池分区：BMS 为 null → “数据不足：电池保护板离线、连接中或读数已过期，以下 -- 不使用旧值顶替。”；否则有字段缺失 → “数据不足：部分电池字段当前无读数，缺失项统一以 -- 显示。”
- 控制器分区：控制器为 null → “数据不足：控制器离线、连接中或读数已过期，以下 -- 不使用旧值顶替。”；否则有缺失 → 部分缺失提示。
- GPS 分区：`gps == null` 时静态行「GPS 状态=未开启 / 无数据」等；`gps != null` 时 `AnimatedBuilder(animation: gps)` 实时：GPS 状态、海拔（带「约」）、**海拔来源**（+44：气压计（GPS 校准）/ GPS 滤波）、方向、GPS 速度、定位精度；note：未开启→“数据不足：GPS 辅助未开启，无海拔、方向、速度与精度。”；已开启未 active→“数据不足：尚未获得有效定位（或信号已丢失），具体原因见 GPS 状态。”；否则有字段 `--`→部分缺失提示；`extra: _GpsPrivacyNote`（不展示任何位置点）。
- 触发：总览 `_tiles(context)` 的 `openDetail()` 传 gps；电池页/电机页每卡 `openDetail()` 不传 gps。
- 测试（5 项）：打开面板显示分区与实时值；空 telemetry 不崩、`--` 与数据不足说明；链路已连但寄存器缺失逐字段 `--` + 部分数据提示、不编造（不显示 63%/2 挡）；显式传入关闭的 GPS 显示未开启；active GPS 显示状态/约 21 m/东北 63°/18.0 km/h/±5 m，且 widget 树中不出现 `30.123456`、`120.654321`、`latitude`、`longitude`。

### 4.10 全屏仪表（`fullscreen_dashboard.dart`）

构造（+45）：

```dart
const FullscreenDashboardPage({
  super.key, required this.ble, required this.gps, required this.trip,
  required this.wheelCircumferenceMm, this.onClose,
  this.lockSystemUi = true, this.lockOrientation = true,
  this.autoExitOnPortrait = false,
});
```
- `lockSystemUi`：是否进入时做沉浸、退出时恢复；widget 测试可 false。
- `lockOrientation`：手动模式 true（锁横屏）；自动模式 false（保留设备自动旋转，以便转回竖屏）。
- `autoExitOnPortrait`：自动模式 true（竖屏时自动 pop）；手动 false。

生命周期/系统 UI：

```dart
Future<void> _enterFullscreen() async {
  if (widget.lockOrientation) {
    try { await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[
      DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]); } catch (_) {}
  }
  try { await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky); } catch (_) {}
}
Future<void> _restoreSystemUi() async {
  try { await SystemChrome.setPreferredOrientations(DeviceOrientation.values); } catch (_) {}
  try { await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge); } catch (_) {}
}
```
`initState` 若 `lockSystemUi` → `_enterFullscreen()`；`didUpdateWidget` 监测 `lockSystemUi` 变化；`dispose` 若 `lockSystemUi` → `_restoreSystemUi()`。关闭：`_handleClose()` 若有 `onClose` 调之，否则 `Navigator.maybePop(context)`；顶栏关闭按钮 key `ValueKey('fullscreen-close')`。

自动退出（+45）：`build` 开头若 `autoExitOnPortrait && MediaQuery.orientationOf(context) == Orientation.portrait && !_autoExitScheduled` → 设 `_autoExitScheduled=true` 并 post-frame：仍竖屏则记 `[ui] 转回竖屏，自动退出全屏仪表` 并 `Navigator.maybePop(context)`，否则复位标志。

`build`：`Theme(data: buildHighContrastTheme(dark: true), child: Scaffold(backgroundColor: _kBackground, body: SafeArea(child: AnimatedBuilder(animation: Listenable.merge([ble,gps,trip,wheelCircumferenceMm])) → LayoutBuilder → Column[_TopBar(onExit), Expanded(child: split ? clamped text scale _SplitCockpit : SingleChildScrollView(_StackedCockpit))])))`。`landscape = constraints.maxWidth > constraints.maxHeight`；`split = landscape && constraints.maxHeight >= 300`。

配色常量（文件内私有）：`_kBackground #000000`、`_kPanel #101315`、`_kPanelBorder #3F464A`、`_kTrack #2B3134`、`_kText #FFFFFF`、`_kMuted #D7DBDD`、`_kAccent #5CFFE1`、`_kOnAccent #000000`、`_kWarning #FFD60A`、`_kDanger #FF7A70`；标签 `_kLabelStyle` 13px w800 letterSpacing 0.6；数值 `_valueStyle` 默认 32px w900 tabular；`_panelDecoration(radius 20, border 1.2)`。

三列布局（`_SplitCockpit`，`Padding fromLTRB(12,6,12,12)`，Row）：
- `Expanded(flex:5, _SpeedPanel(telemetry))`：大号车速（`km/h` 标签）、挡位 chip、保护板/控制器连接状态 chip（无数据时截图为“车速 -- km/h”占位、挡位 --、保护板/控制器 连接中）。
- 中列 `Expanded(flex:6, Column[Row(SOC卡, 预计续航卡), Row(实时功率卡, 今日里程卡+今日时长 hint)])`：`_SocTile`（环形/进度条 + SOC%）、`_ValueTile(label, value, hint?)`。
- 右列 `Expanded(flex:3, Column[海拔, GPS 方向, 保护板状态卡, 控制器状态卡])`：`_MiniStat(label,value)`、`_StatusBlock(label, link, detail)`（BMS detail = `bms==null ? '--' : bmsStateText`；控制器 detail = `faultText`）。
- 间距 10（列间/行间 10，右列四格间 6）；列等分内部卡片用 `Expanded` 保证不溢出。
- `_StackedCockpit`：竖屏/矮横屏：SOC 卡、预计续航、实时功率、今日里程、今日时长、海拔、GPS 方向、保护板/控制器状态等以可滚动布局呈现（`landscape` 参数用于列数/尺寸微调）。
- 顶栏 `_TopBar`：`Padding fromLTRB(8,4,12,0)`；`IconButton(key: fullscreen-close, tooltip:'退出全屏', iconSize:28, tight 46×44, icon: fullscreen_exit_rounded, color white)` + 2 间距 + `Expanded(Text('全屏仪表', 17px w800, white, letterSpacing 0.4))`。

测试（`fullscreen_dashboard_test.dart`，13 项）：多尺寸（851×393、640×360、480×320、1024×600、2360×1080、竖屏等）渲染关键文本（车速/挡位/SOC/预计续航/实时功率/今日里程/海拔/GPS 方向/保护板/控制器）且无溢出；showTiles 无关；关闭按钮调用 onClose / 无 onClose 时 pop；`lockSystemUi:true` 捕获 `SystemChrome.setPreferredOrientations`（先 landscapeLeft/Right）与 `setEnabledSystemUIMode(immersiveSticky)`，销毁恢复全部方向 + edgeToEdge；`lockSystemUi:false` 不发任何平台调用；**+45 新增**：自动模式（`lockOrientation:false, autoExitOnPortrait:true`）不锁方向但仍 immersive、销毁恢复 edgeToEdge；`autoExitOnPortrait` 在设备切到竖屏后自动 pop 回上一页。

### 4.11 横屏自动全屏（+45，跨 `car_app.dart` / `car_home_page.dart` / `car_dashboard_page.dart` / `fullscreen_dashboard.dart`）

参数链：`CarApp(autoFullscreenOnLandscape=true)` → `CarHomePage(autoFullscreenOnLandscape)` → `CarDashboardPage(autoFullscreenOnLandscape, isActive: _index == 0)`。

Dashboard 状态字段：`bool _autoFullscreenShown = false;`（本横屏会话是否已自动处理）、`bool _fullscreenRouteOpen = false;`（路由防重入）。

```dart
void _openFullscreen({bool auto = false}) {
  if (!mounted || _fullscreenRouteOpen) return;
  if (auto) { try { TestLog.instance.add('ui', '横屏自动进入全屏仪表'); } catch (_) {} }
  _fullscreenRouteOpen = true;
  unawaited(Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => FullscreenDashboardPage(
      ble: widget.ble, gps: widget.gps, trip: widget.trip,
      wheelCircumferenceMm: widget.wheelCircumferenceMm,
      lockOrientation: !auto, autoExitOnPortrait: auto,
    ),
  )).whenComplete(() => _fullscreenRouteOpen = false));
}

void _syncAutoFullscreen(bool landscape) {
  if (!landscape) { _autoFullscreenShown = false; return; }
  if (!widget.autoFullscreenOnLandscape || !widget.isActive ||
      _autoFullscreenShown || _fullscreenRouteOpen) return;
  final lifecycle = WidgetsBinding.instance.lifecycleState;
  if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
  _autoFullscreenShown = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || _fullscreenRouteOpen) return;
    if (!widget.isActive) { _autoFullscreenShown = false; return; }
    _openFullscreen(auto: true);
  });
}
```
在 `LayoutBuilder` 中算出 `landscape` 后调用 `_syncAutoFullscreen(landscape)`（不直接 push，避免 build 期导航）。

行为状态表：

| 场景 | 结果 |
|---|---|
| 竖屏骑行页 → 手机转横屏（自动旋转开） | 本横屏会话第一次 build：`_autoFullscreenShown=true` → post-frame push 自动全屏（`lockOrientation:false, autoExitOnPortrait:true`） |
| 自动全屏中 → 转回竖屏 | 页面检测 MediaQuery portrait → post-frame `maybePop` → 回竖屏普通界面；Dashboard 的 `landscape=false` 时 `_autoFullscreenShown=false` 复位 |
| 自动全屏中 → 点关闭或按返回（仍横屏） | pop 回普通横屏分栏仪表；`_autoFullscreenShown` 保持 true → 本横屏不再自动弹回；可点顶部全屏按钮手动进入 |
| 关闭自动全屏后仍在横屏 → 再点顶部全屏按钮 | `_openFullscreen()` 手动模式：`lockOrientation:true`，锁横屏+沉浸；返回恢复（`_fullscreenRouteOpen` 复位） |
| 在横屏普通仪表 → 转竖屏 → 再转横屏 | `landscape=false` 时复位 → 再次自动进入 |
| 在设置页（`isActive=false`）转横屏 | 不触发（IndexedStack 中 Dashboard 常驻，必须判断 `isActive`） |
| 应用后台（lifecycle != resumed）转横屏 | 不触发；回到前台后若仍横屏，下一次 build 触发（`_autoFullscreenShown` 仍 false） |
| 自动全屏打开瞬间切到设置（frame 前） | post-frame 回调检查 `!widget.isActive` → 复位 `_autoFullscreenShown=false`，不进入 |

测试：`car_mode_test.dart` 把原「landscape has a split dashboard and rail navigation」改为“landscape auto-opens fullscreen; closing returns to the split dashboard”（先断言 `全屏仪表`、`预计续航`、`77 km`，点 `fullscreen-close` 后回到 `总览/电池/电机/行程` 与分栏内容）；新增“rotating to landscape opens fullscreen automatically and portrait exits it”（393×851 → 851×393 → 回 393×851，断言 `全屏仪表` 出现/消失）；`fullscreen_dashboard_test.dart` 新增 2 项（见 §4.10）；`background_recording_test.dart` 三处 `CarApp` 传 `autoFullscreenOnLandscape: false`（默认测试画面 800×600 是横屏，避免自动全屏干扰后台服务测试）。

### 4.12 海拔融合（`altitude_fusion.dart`）与 GPS 接入（详见 §4.3）

`barometricAltitudeDeltaM(pressureHpa, referencePressureHpa) = 44330.77 * (1 - (p/p0)^0.190263)`（无效/非正压返回 0；1000→995 hPa ≈ +42.3 m，→900 hPa ≈ +879.8 m，1005 hPa ≈ −42.1 m）。

`AltitudeFusion` 构造（默认值）：

| 参数 | 默认 | 作用 |
|---|---|---|
| `gpsWindowSize` | 5 | GPS 中值窗口（点数） |
| `gpsEmaAlpha` | 0.4 | GPS EMA 系数（0–1] |
| `maxGpsVerticalAccuracyM` | 40 | 垂直精度阈值（米）；null 不限；超过则丢弃该 GPS 海拔（保持原估计） |
| `baroEmaAlpha` | 0.25 | 气压相对高度 EMA 系数 |
| `gpsCorrectionGain` | 0.02 | 每次 GPS 对气压高度的修正比例 |
| `maxBaroStepM` | 30 | 单次气压读数造成的高度跳变上限（超过丢弃） |
| `baroStaleAfter` | 15 s | 气压读数过期阈值 |
| `largeGpsErrorM` | 80 | 认为 GPS 与气压“大偏差”的阈值 |
| `largeGpsErrorsToRecalibrate` | 5 | 连续几次大偏差后重锚 |

状态：`_gpsWindow`（ListQueue）、`_gpsEma`、`_baroBaselinePressureHpa`、`_baroBaselineAltitudeM`、`_baroAltitudeM`、`_lastPressureHpa/_lastPressureAt`、`_pendingPressureHpa`、`_baroStale`、`_largeGpsErrors`。公开 `value`（baro 活跃且未过期 → 气压高度；否则 GPS 滤波值）、`gpsFilteredM`、`barometerActive`、`reset()`、`addGps(alt, {verticalAccuracyM, at})`、`addPressure(hpa, {at})`、`isStaleAt(at)`。

`addGps` 流程：
1. 非有限 → 返回当前 value；垂直精度 > 阈值 → 丢弃，返回当前 value（不改窗口/EMA）。
2. 窗口加入 alt，长度 > N 弹头；排序取中值（偶数取中间两数平均）；`_gpsEma = 旧 == null ? median : 旧 + α*(median − 旧)`。
3. 若尚无气压基线且存在 `_pendingPressureHpa` → 用该气压与当前 GPS 滤波值锚定（`_anchor`）。
4. 若无基线 → 返回 value（= GPS 滤波）。
5. 若气压已过期（`_baroStale` 或 `at` 与 `_lastPressureAt` 差 > `baroStaleAfter`）→ 标记过期，返回 GPS 滤波值。
6. 否则计算 `diff = gps − baro`：`|diff| > 80` → 大偏差计数 +1，达到 5 → `_anchor(最后气压, gps, at)`（重锚），计数清零；否则计数清零并修正：`correction = diff * 0.02`，`_baroBaselineAltitudeM += correction`，`_baroAltitudeM += correction`。
7. 返回 `value`。

`addPressure` 流程：
1. 非有限/≤0 → 返回当前 value；记录 `_lastPressureHpa`（与 at）。
2. 无 GPS 滤波值 → 存 `_pendingPressureHpa`，返回 value。
3. 无基线 / 已过期 / 无气压高度 → `_anchor(p, gps, at)`：`baselineP=p`、`baselineAlt=gps`、`baroAlt=gps`、`stale=false`、`largeErrors=0`、`lastP=p`、`lastPressureAt=at ?? 旧值`。
4. 否则 `raw = baselineAlt + Δ(p, baselineP)`；若 `|raw − baroAlt| > maxBaroStepM` → 视为异常丢弃（不改 baroAlt；`lastP/lastPressureAt` 已记录，传感器仍视为活着）。
5. 否则 `baroAlt += α*(raw − baroAlt)`；返回 value。

`GpsService` 接入后：`_altitude` 在停用/后台自动暂停/销毁时 reset；`_onPosition` 用 `_clock()` 作为 at；`_onPressure` 传 `_clock()`；气压事件不单独 notify（UI 以 1 Hz GPS 定位的 notify 刷新；遥测 1 Hz 直接读 `_gps.altitudeM`）。

测试 `altitude_fusion_test.dart`（15 项）：
- GPS：首个定位原样；5 点中值拒绝 500 m 单点尖刺且不残留；垂直精度 60>40 丢弃、null 精度不拒绝；稳定爬升 0→40 平滑跟随（>34 且 ≤40）；NaN/Infinity 忽略。
- 气压：锚定 21 m 后 1000→995 hPa（允许大步长）单步平滑上升、30 次收敛 63.3±2；1005 hPa 下降到 58±3；900 hPa 尖刺被忽略（默认 30 m 步长上限）；慢修正：气压漂到 >55 后单次 GPS 仅修正约 2%、400 次 GPS 收敛回 21±1.5；持续大偏差：0.5 hPa/次降到 980 hPa（>120 m）后连续 5 次 GPS 重锚回 21±0.5；气压 >15 s 过期 → GPS 回退、下一次气压重锚 21；先气压后 GPS：记住 1000 hPa，首个 GPS 30 校准，再降到 995 收敛 72±3；非法气压（NaN/0/−5）忽略；`reset()` 清空。
- 公式：1000→1000 0；995→+42.3±0.5；900→+879.8±3；1005→−42.1±0.3。

实测效果（+45 骑行 21:29–21:40，见 §8.3）：GPS 616 点海拔 4.0–36.8 m，1 秒内最大变化 3.1 m（+43 时原始数据 −36~37 m 且尖刺明显）；无气压计时 GPS 的分钟级慢漂移仍存在（5.6→30.3→36.8→11.9→4.0 m）。

### 4.13 BMS / 控制器重连退避（+46，`lib/ble/ev_ble_controller.dart`）

修改前（两个链路同样的错误模式）：

```dart
// _runBms
var attempt = 0;
while (_canRunBms(session)) {
  try {
    _bmsPhase = LinkPhase.connecting; ...
    await _connectBmsOnce(session);      // 只有“正常返回”才会走到下面
    attempt = 0;
  } catch (e) {
    ...
    _log('bms', '第 ${attempt + 1} 次连接/读取失败：$_bmsError');
  }
  attempt++;
  final delaySeconds = math.min(15, 3 << math.min(attempt - 1, 3));
  await Future<void>.delayed(Duration(seconds: delaySeconds));
}
```
问题：`_connectBmsOnce` 在连接成功后进入读取循环，掉线时**抛异常**，永远不“正常返回”，`attempt = 0` 不可达；因此 `attempt` 从 App 启动起单调递增，一旦 ≥4 就永远按 15 s 退避（日志显示 21:38:14 掉线是“第 27 次”、21:38:29.9 才开始重连）。控制器链路同构（21:41:10 日志“第 27 次”）。

修改后：

```dart
} catch (e) {
  if (!_isCurrentBms(session)) break;
  final wasActive = _bmsPhase == LinkPhase.active;
  if (wasActive) attempt = 0;             // 活跃会话掉线：重新从第 1 次计
  ...
  _log('bms', '第 ${attempt + 1} 次连接/读取失败：$_bmsError');
}
attempt++;
final delaySeconds = reconnectDelaySeconds(attempt, baseSeconds: 3, maxShift: 3);
```
控制器：`final wasActive = _controllerPhase == LinkPhase.active; if (wasActive) attempt = 0;`，退避 `reconnectDelaySeconds(attempt, baseSeconds: 1, maxShift: 4)`。

新静态纯函数（@visibleForTesting）：

```dart
static int reconnectDelaySeconds(int attempt,
    {required int baseSeconds, required int maxShift, int maxSeconds = 15}) {
  final shift = (attempt - 1).clamp(0, maxShift);
  final delay = baseSeconds << shift;
  return delay > maxSeconds ? maxSeconds : delay;
}
```
- BMS：3/6/12/15/15…；控制器：1/2/4/8/15/15…；attempt≤0 钳制到第一档（3 或 1）。
- 连续连接失败（尚未达到 active 就失败）仍累计并升级退避；只有真正工作过（`LinkPhase.active`：已解码有效读数）的会话掉线才重置。
- 日志变化：活跃会话掉线后再失败会显示“第 1 次连接/读取失败”，并 3 s/1 s 后就出现“开始连接”。

测试 `test/ble/ble_reconnect_backoff_test.dart`（5 项）：BMS 退避序列 `[3,6,12,15,15,15]`；控制器 `[1,2,4,8,15,15]`；attempt=0 → 3；源码断言 `_runBms` 含 `final wasActive = _bmsPhase == LinkPhase.active;`、`if (wasActive) attempt = 0;` 并使用 `reconnectDelaySeconds(` + `baseSeconds: 3,` + `maxShift: 3,`；`_runController` 同理（`baseSeconds: 1,`、`maxShift: 4,`）。

预期效果与限制见 §8.4 / §10。

## 5. UI / UX 设计

### 5.1 视觉基线（沿用既有 `lib/ui/app_theme.dart`）

- **间距**：4 pt 基准 `AppSpace`：`xxs=2, xs=4, sm=8, md=12, lg=16, xl=20, xxl=24`。
- **圆角**：指标卡 16、大卡片/地图容器 20、底部面板顶部 28；按钮 pill。
- **总览主卡**：深青渐变 `kHeroStart #0B1F22 → kHeroEnd #163B37`，点缀 `kHeroAccent #6FE3D3`、警告 `kHeroWarning #FFB454`、文字 `kHeroText #F5FBFA`、弱化 `kHeroMuted 70%`；亮/暗色模式一致（像小仪表盘）。
- **常规卡片**：`surfaceContainerHighest` 底 + `outlineVariant` 60% 透明 1px 边框，圆角 20（卡片）/16（小指标块）；无重阴影。
- **字体**：系统字体；数值用 `FontFeature.tabularFigures()`；关键数值 w800/w900；标签 12–12.5px w600 `onSurfaceVariant`。
- **颜色语义**：青绿主色（亮色 `#0E8F85` 深一点、暗色更亮）；链接状态：实时绿/连接中黄/过期红/离线灰（既有 `CarLinkState`）；无数据统一 `--`。
- **触控**：主要按钮最小 44pt（既有主题）；全屏按钮 36×36 compact；指标卡最小高 64、整卡可点。
- **高对比**：纯白/纯黑、加粗字重、黑色描边、1.4px 分隔线（详见 §4.1）。

### 5.2 页面与组件 UI 规格

#### (1) 总览（骑行 → 总览）
- 顶部状态条：`● 保护板 实时/连接中/离线`、`● 控制器 …`（Wrap，间距 12/4）；有更新时「新版本 ›」chip；右侧**全屏图标**（36×36）。
- 页签胶囊：`总览 / 电池 / 电机 / 行程`（选中青绿底白字，未选中浅灰底）。
- 主卡 `_EnergyHero`：左侧圆形 SOC 环（`--` 或百分比），右侧「预计续航 / 实时功率」两行（值 + “数据不足”副文案）。
- 小字行 `_SmallSpeedLine`：`车速 -- km/h · 挡位 -- · -- rpm`（12.5px 级别）。
- **GPS 行**：地形图标 + `海拔 约 29 m · 东北 43° · 精度 ±5 m`；GPS 未开/等待分别为 `海拔 -- m · GPS 辅助未开启` / `海拔 -- m · 等待 GPS 定位…`（可带“已等待 N 秒”）。
- 指标网格：两列 `电池总压 / 电池电流 / 单体压差 / MOS 温度 / 控制器温度 / 电机温度`，每卡右上 chevron，点击弹指标详情。
- 未连接时显示 `_CarEmptyCard`（「连接车辆 / 前往设置」）；底部固定“纯本地 · 只读数据 · 无云端”。
- 横屏：左右两列（左主卡+GPS 行，右可滚指标网格）；竖屏：纵向滚动。

#### (2) 电池 / 电机页
- 电池：`_CellCard` 单体电压条/列表 + 6 指标卡（剩余/设计容量、SOH、循环次数、MOS 温度、告警、今日实测能耗），每卡可点 → 指标详情（不传 gps）。
- 电机：`_MotorHero` + 6 指标卡（母线电压、母线电流、控制器功率、相电流、控制器温度、电机温度），可点 → 指标详情。

#### (3) 行程页（骑行 → 行程）
从上到下（竖屏；横屏为同顺序的可滚动/分栏布局）：
1. **本次** 卡：标题「本次」副题「App 启动以来」，大里程 + 时长，四宫格「平均速度 / 最高速度 / 能耗 / 电耗」，「重置本次」（确认对话框：只清零本次，不影响今日）。
2. **今日** 卡：副题 `本机记录 · 支持后台`（或 `· 仅前台`），同样四宫格，「重置今日」（确认：清零今日并重置本次）。
3. **最近轨迹** 卡：`路线图标 + 最近轨迹 + 大图`；高德底图预览（不可拖动，高 220；横屏 170）；统计行 `轨迹点 N　时长 X　海拔 约 a–b m`；空态如 §1.2。
4. **今日趋势** 卡：`今日趋势` + 时间范围/点数 + 三条曲线（功率 W 橙、母线电流 A 蓝、海拔 m 绿；最小/最大标签）；空态“开始骑行并记录几秒后，这里会显示功率、母线电流和海拔曲线”。
5. **预计续航** 卡：`预计续航` 与 `电耗（默认 50 Wh/km）` 或 `实测电耗`。
6. **GPS 辅助** 卡：方向 / 海拔 / GPS 速度 / 定位精度四项；说明“控制器速度 -- km/h；轮周校准页可对比两者获得周长建议。”；未授予“始终”权限时出现按钮「允许始终定位（锁屏记录 GPS）」。
7. **骑行记录** 卡：右上 `共 N 条 · 仅本机`；每条：时间（今天 HH:mm–HH:mm）、chevron、里程/时长/均速/最高速、能耗/电耗；底部「清空记录」（确认对话框）。
8. 说明文字：后台记录说明 + “断连超过 5 秒的时段不计。里程由控制器转速与后轮周长换算，载重/胎压/磨损会让实际值有约 ±2–3% 差异。”
- 浮动底栏（竖屏）：骑行 / 设置两个 Tab；横屏为左侧 Rail（图标 + 文本）。

#### (4) 骑行轨迹（大图页）
- AppBar「骑行轨迹」；高 420 可拖动/缩放地图（高德底图、折线、起/终/当前点、署名）。
- 「轨迹概览」卡片：`轨迹点 / 时长 / 海拔范围 / GPS 里程` 四项（Wrap，间距 22/12）。
- 底注：“底图 © 高德地图（需要联网）；轨迹坐标只保存在本机。”

#### (5) 骑行详情
- AppBar「骑行详情」→ 汇总卡（日期时间 + 34px 里程 + 时长 + 平均/最高/能耗/电耗）→「骑行轨迹」标题 + 高 300 地图 + 底注 → 趋势卡（三条曲线，高 64，最多 240 点）或空态卡；无轨迹/无趋势独立显示。

#### (6) 指标详情（底部弹层）
- 顶部拖拽柄；标题「指标详情」+“只读快照 · 下滑或点击外部关闭”+ 右侧「🔒 只读」徽标。
- 分区标题（SectionHeader）：「连接与协议」「电池」「控制器 / 电机」「GPS」。
- 行样式：左标签（`onSurfaceVariant`），右值（w700、tabular）；缺失为 `--`；每行最小高度一致，可滚动；内容最大 86% 屏高；底部适配安全区。
- 协议事实卡（浅青底圆角）：彦阳 BMS「只读：仅用 FC03 读取寄存器，不发送写参数指令。」；凌博控制器 · AA55「只读：0x22 实时帧 + 0x20 标定帧」。
- 底部说明：数据不足原因；GPS 分区末尾隐私提示（不展示任何位置点/坐标）。
- 弹层可在打开期间实时刷新 GPS 行（AnimatedBuilder）。

#### (7) 全屏仪表
- 深色高对比座舱（见 §4.10）：顶栏 `⛶ 全屏仪表`；横屏三列：大速度 + 挡位 + 保护板/控制器状态；中列 2×2（电量环/预计续航/实时功率/今日里程+时长）；右列四格（海拔、GPS 方向、保护板状态、控制器状态）。竖屏/矮屏幕为可滚动堆叠。无系统状态栏/导航栏（immersiveSticky）。
- 退出：左上角图标或系统返回；自动模式转回竖屏自动退出。

#### (8) 设置 → 显示
- 卡片一行：圆形半对比图标 +「日间高对比（强光模式）」+ 副标题“白底黑字、加粗数字；适合白天强光下看清仪表”+ 开关（`SettingsSwitchRow`）。
- 其它设置分区保持原样：车辆连接（蓝牙设备、车速校准）/ 诊断与关于（测试记录、关于与只读声明）/ 辅助与后台（后台记录、GPS 辅助）/ 显示（新增）/ 诊断日志上传 / 应用更新。

### 5.3 文案清单（精确字符串）

| 位置 | 文案 |
|---|---|
| GPS 行（有定位） | `海拔 {约 x m} · {方向} · 精度 {±x m}` |
| GPS 行（未开启） | `海拔 -- m · GPS 辅助未开启` |
| GPS 行（等待） | `海拔 -- m · {status}` |
| 轨迹卡片空态 | `开启 GPS 辅助并骑行后，这里会显示最近一段轨迹和高德地图底图（需联网）。` |
| 地图空态 | `暂无 GPS 轨迹` / `开启 GPS 后会自动记录当天轨迹` |
| 单点提示 | `仅 1 个定位点，暂无轨迹线` |
| 地图署名 | `© 高德地图` |
| 轨迹底注 | `底图 © 高德地图（需要联网）；轨迹坐标只保存在本机。`（历史详情为 `……轨迹仅保存在本机。`） |
| 轨迹卡片统计 | `轨迹点 N　时长 X　海拔 约 a–b m` |
| 趋势卡标题 | `今日趋势`（历史详情 `这次骑行的趋势`；默认 `骑行趋势`） |
| 趋势空态（行程卡） | `开始骑行并记录几秒后，这里会显示功率、母线电流和海拔曲线` |
| 趋势空态（默认） | `暂无趋势数据` |
| 单序列无数据 | `暂无数据` |
| 趋势值行 | `最小 x 单位 · 最大 y 单位` |
| 历史详情无轨迹 | 标题 `这次骑行没有本机轨迹`；说明 `轨迹只在 GPS 辅助开启并成功定位时保存。可以检查当天的 GPS 记录或下一次骑行时保持 GPS 开启。` |
| 历史详情无趋势 | 标题 `这次骑行没有趋势数据`；说明 `应用每秒在本机记录功率、母线电流和海拔；从升级到支持趋势记录的版本后的骑行才会出现曲线。` |
| 骑行记录空态 | `还没有骑行记录。移动超过 0.2 km、持续 30 秒以上，并在停车 3 分钟后自动保存一程；关闭 App 或重置时会结算符合条件的进行中骑行。` |
| 指标详情 | `指标详情` / `只读快照 · 下滑或点击外部关闭` / `只读` |
| 数据不足（连接） | `数据不足：BMS、控制器 当前未实时（离线、连接中或读数已过期），对应设备与更新时间以 -- 显示，不使用旧值顶替。` |
| 数据不足（电池） | `数据不足：电池保护板离线、连接中或读数已过期，以下 -- 不使用旧值顶替。` |
| 数据不足（控制器） | `数据不足：控制器离线、连接中或读数已过期，以下 -- 不使用旧值顶替。` |
| 协议说明 | `只读：仅用 FC03 读取寄存器，不发送写参数指令。` / `只读：0x22 实时帧 + 0x20 标定帧。` |
| 海拔来源 | `气压计（GPS 校准）` / `GPS 滤波` |
| 气压计不可用日志 | `气压计不可用（无气压传感器），海拔使用 GPS 滤波` |
| 全屏标题/提示 | `全屏仪表` / tooltip `退出全屏` / 按钮 tooltip `全屏仪表` |
| 自动全屏日志 | `横屏自动进入全屏仪表` / `转回竖屏，自动退出全屏仪表` |
| 高对比开关 | `日间高对比（强光模式）` / `白底黑字、加粗数字；适合白天强光下看清仪表` |
| 底部声明 | `纯本地 · 只读数据 · 无云端` |

### 5.4 空态 / 加载 / 错误态总表

| 场景 | 呈现 |
|---|---|
| GPS 未开 / 等待 / 定位丢失 | GPS 行 `--` + 状态文案；总览/电池/电机/行程里的 GPS 卡、指标详情 GPS 分区同步 |
| 无 GPS 轨迹 | 地图卡片显示空态图标+文案；轨迹页无入口（`大图` 仅非空显示） |
| 无遥测 | 今日趋势卡显示 `emptyText`；历史详情显示无趋势空态卡 |
| 单条数据 | 趋势画点不画线；轨迹显示单点提示 chip 与单个「起」标记 |
| 数据缺失（BMS/控制器离线） | 指标卡 `--`；指标详情对应分区 `--` + 数据不足说明；趋势对应序列「暂无数据」；全屏状态 chip 显示「连接中/离线/过期」 |
| 地图无网络 | 底图瓦片空白/网格，轨迹折线、标记、署名仍在；不影响轨迹统计 |
| 无气压计 | 启动日志记一次回退；指标详情海拔来源显示「GPS 滤波」 |
| 无历史记录 | 骑行记录卡空态文案 |
| 历史详情加载中 | 居中 `CircularProgressIndicator` |
| BMS 掉线 | 状态 chip 变「连接中」/「离线」；趋势 SOC/BMS 电流空，功率仍由控制器给；自动重连（+46 更快） |
| 高对比开启 | 全局白底黑字粗体；关闭恢复；不影响布局 |

### 5.5 截图清单（真机）

截图目录：`C:\Users\上汤芥菜\Documents\deepseek-harness\default-workspace\reports\android\nova5z-ui\`

| 文件 | 内容 |
|---|---|
| `42-overview.png` | +42 总览：GPS 行（`海拔 0 m · 北 20° · 精度 ±5 m`）、指标卡 chevron、全屏按钮 |
| `42-metric.png` | 指标详情底部面板（连接与协议、设备名、只读说明） |
| `42-tiletest3.png` | 手机浏览器瓦片源可达性测试：高德 style 6/7/8 正常、OSM 挂起、Carto 要求 API key |
| `43-trackhead.png` | +43 行程页：「最近轨迹」高德底图（观兴市场/皇帝酒店）+ 轨迹点/时长/海拔；「今日趋势」 |
| `43-trackpage.png` | 「骑行轨迹」大图页：高德底图 + 轨迹概览（4275 点、1h14m、约 −4–37 m、GPS 里程 1.93 km） |
| `43-historydetail.png` | 「骑行详情」：0.95 km/3 分汇总 + 该时段轨迹 + 无趋势空态 |
| `43-fullscreen.png` | 全屏横屏仪表 2340×1080：大速度、电量、预计续航、实时功率、今日里程、海拔、GPS 方向、保护板/控制器状态 |
| `43-settings2.png` / `43-highcontrast.png` | 设置 → 显示 → 高对比开关；高对比开启后的设置页（纯白/黑粗字/粗分隔线） |
| `43-hc-overview.png` | 高对比下的总览页（白底黑粗字、GPS 行、指标卡） |
| `43-restored.png` | 关闭高对比后恢复常规主题的总览 |
| `43-home.png` / `43-settings.png` | 行程页加载后/设置页初始 |
| `46-home.png` | +46 启动后的总览（高对比状态、GPS 已定位、连接中） |
| `42-now.png` 等 | 华为安装器风险提示/验证码流程（见技能 `huawei-realdevice-apk-install-and-tile-probe`） |

### 5.6 响应式与无障碍

- 方向：竖屏 360×739/780 与横屏 744×360 均验证；横屏骑行页有左侧 Rail，竖屏底部 TabBar；`IndexedStack` 保持状态，旋转不断 BLE。
- 全屏页：`split = landscape && maxHeight >= 300`；矮横屏/竖屏改堆叠滚动；`MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2)` 防大字溢出；所有卡片 `Expanded` 定高。
- 指标卡数值 `FittedBox(scaleDown, centerLeft)`；chevron 只在可点时出现；`Semantics(label: '$label $value', button: onTap != null, excludeSemantics: true)`。
- GPS 行语义化整行文本；轨迹页/指标面板用 AppBar + 可滚动列表；弹层 `barrierLabel` 供读屏关闭。
- 高对比测试按 WCAG 计算对比度；图标/文字配色都取自 ColorScheme，避免硬编码（全屏座舱与高德署名除外，均为固定高对比色）。

---

## 6. 关键流程 / 时序

### 6.1 App 启动
1. `main.dart`（Android）→ `CarApp(ble: EvBleController(), ...)`。
2. `_CarAppState.initState`：创建 `CarThemeController`，异步 `load()`（`ev_high_contrast`）；`build` 根据高对比/系统亮暗选主题。
3. `CarHomePage.initState`：创建 `ValueNotifier(wheel)`、`TripComputer`、`GpsService(useBarometer: true)`、`TelemetryRecorder`（注入 `CarTelemetry.from(...)`、`_gps.altitudeM`、`_clock`）、`RideMotionDetector`、`BackgroundRecordingGuard`、`DiagnosticUploader`、`AppUpdater`；注册生命周期/监听；`ble.start()`；`_gps.start()`（读偏好，若开启则监听定位）；`_telemetry.start()`（恢复当天 JSONL + 启动 1 Hz Timer）。
4. `ble` 自动连接已选设备（日志“自动连接已选设备（App 启动）”）；GPS 首次定位后日志“定位成功（第 1 次更新）…海拔 约 x m”；若 `useBarometer` 且无传感器 → 日志“气压计不可用（无气压传感器），海拔使用 GPS 滤波”一次。
5. 界面显示 `CarHomePage`（IndexedStack 两个页面，初始骑行页/总览；上次子页从 `ev_dashboard_page` 恢复）。

### 6.2 GPS 开启 / 定位 / 记录
1. 用户在设置/GPS 卡打开 GPS 辅助（或已开启启动）→ `_startListening()`：检查定位服务与权限（`ACCESS_FINE_LOCATION`；后台“始终”另算）→ 状态 `waiting` → 订阅 `getPositionStream`（高精度、1 s、距离过滤 0、forceLocationManager）→ `_startBarometer()`。
2. 每次定位 `_onPosition`：更新精度/速度/方向；`AltitudeFusion.addGps(raw, verticalAccuracy, at)` → `_altitudeM`；构造 `GpsSample`（原始经纬度 WGS‑84 + 融合海拔）；`_trackStore.append(sample)`（串行写 JSONL）；`_rememberLiveSample`（必要时按天滚动）；状态置 `active` 并 `notifyListeners`。
3. 健康检查每 5 s：5 s 无新定位 → `waiting`（“定位信号丢失，等待重新定位…”），≥10 s 日志；等待文案按 15/30/60/120 s 升级，并在这些秒数写日志。
4. 后台/锁屏：前台服务 + `location` 类型继续定位（+40 既有）；后台 5 分钟无运动自动停 → `suspendForBackgroundIdle()`（取消定位/气压订阅、清空实时值、保留偏好）；回前台 `resumeAfterBackgroundIdle()` → 重新监听并重订气压。
5. 关闭 GPS：`setEnabled(false)` → 策略取消定位与气压订阅、`_altitude.reset()`、状态 off。

### 6.3 遥测 1 Hz
`TelemetryRecorder` Timer 每 1 秒 `tick()`：取 `now = _clock()`；若 `dayKey(now) != _dayKey` 则换日并清空内存列表；`_capture(now)`：`CarTelemetry.from(ble, wheel, measuredWhPerKm)` → `powerW=telemetry.powerWatts`、`busCurrentA/busVoltageV/rpm/温度` 取 controller、`speedKmh`、`socPercent`、`bmsCurrentA` 取 bms、`altitudeM=_gps.altitudeM`；加入 `_todaySamples`；`notifyListeners()`（今日趋势卡随之刷新）；`await _store.append(sample)` 写 JSONL（按样本本地日期）。

### 6.4 轨迹生成与展示
1. `GpsService.todaySamples` = 当天文件样本 + 实时样本（按 `instant|lat|lon` 去重、排序；跨日自动丢弃旧日并异步加载新日）。
2. 行程页每次 build：`RideTrack.fromSamples(gps.todaySamples)` → 按 >5 分钟切段 → `latestSegment` 即“最近轨迹”。
3. `_TrackCard` 用 `RideTrackMap`（不可交互）预览，统计来自 `RideTrackSegment`（海拔范围、点数、时长）。
4. 点「大图」→ `RideTrackPage(samples: latest.samples)`，可拖动/缩放；`RideTrackMap` 内部把 WGS‑84 坐标转 GCJ‑02 后绘制，相机 `CameraFit.coordinates` 自动适配所有点+当前点。
5. 地图瓦片由 flutter_map `TileLayer` 向高德请求（`wprd01...style=7&x/y/z`）；无网络时仅瓦片缺失，轨迹仍在。

### 6.5 骑行结束保存与历史详情
1. `TripComputer` 每秒 tick：根据控制器速度/轮周累计里程、能量、速度峰值；停车达到 3 分钟（`_idleFinishSeconds=180`）→ `_finishRide(endAt: 上次移动时间)` → 生成 `RideRecord` 并保存到历史（要求移动 >0.2 km、持续 ≥30 s 等既有条件）；日志 `[trip] 保存骑行：x km，x 分，平均 x km/h，最高 x km/h，电耗 x Wh/km`。
2. 进行中每秒快照 `ev_ride_in_progress`；App 启动/重置/关闭时结算符合条件的快照。
3. 行程页「骑行记录」显示 `trip.rideRecords`（按时间倒序，标题“今天/ M-d”）；点某条 → `RideHistoryDetailPage(record, telemetryStore: recorder.store)`。
4. 详情页 `_load()`：时间窗口 `[startedAt−5s, endedAt+5s]`；`GpsTrackStore.loadRange` 与 `TelemetryHistoryStore.loadRange` 各自读取（异常/无文件→空列表）；页面先汇总，再按数据有无显示轨迹地图与趋势图或对应空态。

### 6.6 手动全屏 / 横屏自动全屏
- 手动：顶部全屏按钮 → `_openFullscreen()` → `FullscreenDashboardPage(lockOrientation:true, autoExitOnPortrait:false)`；进入时 `setPreferredOrientations(landscapeLeft/Right)` + `immersiveSticky`；返回/关闭 pop → dispose 恢复全部方向与 edgeToEdge。
- 自动：见 §4.11 状态表；进入/退出日志“横屏自动进入全屏仪表 / 转回竖屏，自动退出全屏仪表”。

### 6.7 海拔融合
见 §4.3 + §4.12。时序：(a) 有气压计：GPS 定位 → 滤波 GPS；气压事件 → 首个锚定（GPS 基准）→ 后续相对高度 EMA → 每个 GPS 慢修正/大偏差重锚；气压断流 >15 s → 回退 GPS，恢复即重锚。(b) 无气压计：仅 GPS 中值+EMA+垂直精度门限。

### 6.8 BMS 连接 / 掉线 / 重连
1. `_runBms(session)`：先断开旧设备 → 循环 `_connectBmsOnce(session)`（connect 15 s → MTU 247（Android 尽力）→ discoverServices → 找 FFE0/FFE1/FFE2 → 订阅通知 → 读连接 RSSI → 识别 0x003F → 读取循环：`_bmsQuery(0x0001, 79, 158)` + `_bmsQuery(0x0050, 80, 160)` → `YanyangProtocol.decodeB` → 更新 `_bmsReading`/能量积分/日志 → 500 ms 间隔）。
2. 查询超时：`_bmsQuery` 最多两次尝试，每次写（带响应写，5 s 写超时）+ 等通知 3 s；超时记“查询 0xXXXX 超时（3 秒未收到完整回应），保留连接并重试一次”；仍失败抛异常。
3. 写特征 GATT 133 等异常 → `_connectBmsOnce` 记录“连接中断：…；已连接=…；断开原因=…”并 rethrow → finally 取消通知/断开 → `_runBms` catch：+46 若掉线前 active 则 attempt=0，记“第 1 次连接/读取失败”，等待 `reconnectDelaySeconds(attempt, base 3, shift 3, cap 15)` → 重新连接。
4. 控制器同理（`_runController` 基础退避 1 s、4 次方封顶 15 s；连接流程含 AT+BOND 认证、订阅 FFF1、请求实时帧 0x22、200 ms 周期，5 s 无帧超时）。
5. 后台/前台自动停与 `suspendForBackgroundIdle` 只影响采集服务，链路会话由 `canRunLink` 守卫（会话号独立，BMS 与控制器互不取消）。

---

## 7. 测试与质量

### 7.1 命令与结果

```powershell
$env:PUB_CACHE='C:\dev\pub-cache'; $env:Path="C:\dev\flutter\bin;C:\dev\git\cmd;$env:Path"
Set-Location C:\dev\ev-readonly-android
flutter analyze --suppress-analytics        # 无问题
flutter test --suppress-analytics           # 563 项通过（+46 时点）
flutter test test\car\altitude_fusion_test.dart   # 15 项
flutter test test\ble --suppress-analytics  # 26 项（+46 时点）
```

| 版本 | 测试数（全量通过） | analyze |
|---|---|---|
| +42（OSM 底图） | 533 | 无问题 |
| +43（高德底图 + 坐标转换） | 536 | 无问题 |
| +44（海拔融合） | 555 | 无问题 |
| +45（横屏自动全屏） | 558 | 无问题 |
| +46（重连退避） | **563** | 无问题 |

### 7.2 测试文件与关注点

| 测试文件 | 数量 | 覆盖要点 |
|---|---|---|
| `test/car/gps_quick_row_test.dart` | 2 | 有定位文案（海拔/方向/精度）、未开启/等待状态与 `--`、语义标签 |
| `test/car/gps_track_test.dart`（扩展） | — | JSON 序列化/坏行；`loadDay`/`loadRange` 排序、闭区间、跨日、目录注入、写入队列等待 |
| `test/car/gps_service_test.dart`（扩展 +4） | —（含原有） | 既有 GPS 行为；+44 四类：尖刺平滑并入库、垂直精度丢弃、注入气压流驱动到「约 63 m」、NO_SENSOR 回退且只记一次日志；tearDown 等写入队列 |
| `test/car/ride_track_test.dart` | 18 | 切段（>5 分钟）、排序、非法坐标过滤、时长/距离（haversine）、海拔 min/max（忽略空/非有限）、`samplesInRange`/`inRange`、空输入 |
| `test/car/track_map_test.dart` | 10 | 空态/单点/多点、GCJ‑02 坐标与相机适配、marker key、排序与当前点、瓦片 URL/User-Agent/注入 provider、交互开关、onTap、离线 settle、高度/圆角 |
| `test/car/track_map_test.dart` 中的测试瓦片 | — | `_FakeTileProvider` 返回内存 1×1 透明 PNG，不触网 |
| `test/car/china_coords_test.dart` | 3 | 4 组参考向量、境外不变、深圳偏移 200–800 m |
| `test/car/telemetry_history_test.dart` | 17 | `TelemetrySample` 解析/序列化/非法值；store append/loadDay/loadRange、坏行、跨日、队列串行；Recorder 1 Hz、注入 clock、autoTick=false 手动 tick、跨日清空、恢复去重、dispose 停表 |
| `test/car/trend_charts_test.dart` | 11 | 空态文案、三序列标签/单位、最小/最大值、时间范围标签、下采样首尾保留、单序列空显示「暂无数据」、窄宽/大字无溢出、深/浅色、`prepareTrendSamples` 过滤排序下采样 |
| `test/car/ride_history_detail_page_test.dart` | 2 | 预加载样本：汇总+轨迹+趋势标题/底注/“约 21 m”；空样本：无轨迹与无趋势空态（`setSurfaceSize(800,1600)` 保证全部可见） |
| `test/car/metric_detail_sheet_test.dart` | 5 | 打开面板与分区/实时值、空 telemetry、缺寄存器不编造、GPS 关闭、GPS active（`约 21 m`、来源「GPS 滤波」、坐标不出现） |
| `test/car/fullscreen_dashboard_test.dart` | 13 | 多尺寸座舱内容与无溢出、竖屏堆叠、关闭按钮/onClose/pop、系统 UI 调用顺序与恢复、`lockSystemUi:false` 零调用、自动模式不锁方向但沉浸、`autoExitOnPortrait` 竖屏自动 pop |
| `test/car/high_contrast_test.dart` | 8 | 高对比色板与常规主题 WCAG 对比度、亮/暗、文字字重、组件颜色、无溢出 |
| `test/car/car_theme_controller_test.dart` | 2 | 默认 false、设置并持久化、读取已存偏好 |
| `test/car/altitude_fusion_test.dart` | 15 | 见 §4.12 的 15 项清单 |
| `test/ble/ble_reconnect_backoff_test.dart` | 5 | 退避序列、attempt 钳制、_runBms/_runController 源码断言 |
| `test/car/car_mode_test.dart`（修改） | — | 竖屏总览/电池电机行程页、**横屏自动全屏→关闭回分栏**、**竖屏→横屏自动进入→转竖屏自动退出**、后台记录开关、轮周校准 |
| `test/car/background_recording_test.dart`（修改） | — | 3 处 `CarApp` 传 `autoFullscreenOnLandscape:false`，专注前台服务逻辑 |
| 其余既有测试文件（widget_test、ui_resilience_test、ride_fusion_test、ble 系列等） | — | 全部继续通过 |

### 7.3 测试设计要点与踩坑

1. **地图不触网**：`RideTrackMap(showTiles:false)` 或注入 `TileProvider`（返回 `MemoryImage` 透明 PNG）；测试中不断言真实瓦片内容，只断言 `TileLayer.urlTemplate`、注入的 provider 同一性、`User-Agent` 头。
2. **坐标转换断言**：测试用 `wgs84ToGcj02()` 计算期望 `LatLng`，并额外断言折线首点≠原始 WGS‑84 坐标、原始样本未被改写。
3. **widget 测试中的真实文件 IO**：`RideHistoryDetailPage` 生产路径在 `FutureBuilder` 里做文件读取；直接在 `testWidgets` 里 pump 会挂起/失败。最终通过构造参数注入预加载样本解决；`_load()` 在注入时完全不触碰文件。页面测试用 `tester.binding.setSurfaceSize(Size(800,1600))` 让长页面全部可见后再断言。
4. **Windows 删除临时目录占用**：`gps_service_test` 新增用例产生大量异步 `append`，`tearDown` 立即 `delete(recursive:true)` 偶发 `PathAccessException (errno 32)`；修复为 `await store.loadDay(now)` 先等 `_trackStore` 的写入队列落盘再删除。
5. **传感器无插件/无传感器**：`GpsService` 默认 `useBarometer:false`，现有测试不受影响；`CarHomePage` 生产显式开启。无传感器用注入 `Stream.error(PlatformException(code:'NO_SENSOR', message:'Sensor not found'))` 验证回退日志与只记一次。
6. **BLE 逻辑测试**：`canRunLink`、`reconnectDelaySeconds` 做纯函数测试；循环内部用源码断言（正则截取方法体）确认 `active` 掉线重置计数与退避调用——与既有 `ble_android_bms_tuning_test.dart` 风格一致（真实链路行为由 N1 日志验证）。
7. **系统 UI 调用**：`fullscreen_dashboard_test.dart` 用 `TestDefaultBinaryMessenger` mock `SystemChannels.platform`，记录 `SystemChrome.setPreferredOrientations` / `setEnabledSystemUIMode` 的实参并断言顺序与恢复值。
8. **自动全屏与测试视口**：`flutter test` 默认 800×600 是横屏，`CarApp` 默认 `autoFullscreenOnLandscape:true` 会触发自动全屏；因此只测后台服务的 `background_recording_test.dart` 显式关掉；`car_mode_test.dart` 的横屏用例改为先断言自动全屏、关闭后再断言分栏仪表。
9. **widget 测试里的周期定时器**：`CarApp` 测试结束用 `_disposeApp`（pump `SizedBox.shrink` + pump）以取消 TripComputer 等周期 Timer，避免 pending timer 报错。
10. **海拔融合数值断言**：对气压测试为穿越 0.5 hPa 步进/单次 5 hPa 跳变等场景分别构造 `AltitudeFusion(maxBaroStepM: 100)` 或小步进，明确区分“传感器异常跳变（默认 30 m 上限）”与“正常气压变化”；数值容差 0.3–3 m，边界（attempt=0、NaN/∞/0/−5 hPa）单独覆盖。
11. **TDD/红绿**：`altitude_fusion_test.dart` 先写失败测试再实现；第一次实现曾因 `_gpsFilteredM` 字段名不存在、`double?` 算术、气压 5 hPa 步长被 30 m 守卫拒绝等问题红灯，逐一修正后 15 项全绿。

### 7.4 需求 → 测试覆盖矩阵（摘要）

| 需求 | 主要自动化覆盖 | 真机/日志证据 |
|---|---|---|
| FR-01 | gps_quick_row_test、gps_service_test、car_mode_test、metric_detail_sheet_test | +42/+43 总览截图、+45 骑行日志（海拔 约 10/12/15 m） |
| FR-02 | ride_track_test、track_map_test、china_coords_test、gps_track_test | +43 截图 `43-trackhead/43-trackpage`、高德瓦片加载 |
| FR-03 | telemetry_history_test、trend_charts_test、ride_history_detail_page_test | 21:29–21:40 遥测 641 点/功率 2608 W、今日趋势截图 |
| FR-04 | ride_history_detail_page_test、ride_track_page（无单独测试文件，地图/轨迹模型已覆盖） | `43-historydetail.png`、历史记录保存日志 |
| FR-05 | metric_detail_sheet_test、car_mode_test（点击 tile） | `42-metric.png`、+43 真机打开 |
| FR-06 | fullscreen_dashboard_test、high_contrast_test | `43-fullscreen.png`、返回恢复竖屏截图 |
| FR-07 | high_contrast_test、car_theme_controller_test | `43-settings2/43-highcontrast/43-hc-overview/43-restored.png` |
| FR-08 | altitude_fusion_test、gps_service_test(+4) | +45 骑行 GPS 海拔 4.0–36.8 m/1 s 最大变化 3.1 m；+46 启动日志气压计回退一次 |
| FR-09 | car_mode_test（旋转）、fullscreen_dashboard_test（自动模式/自动退出） | 21:29:55→21:40:45 自动全屏/自动退出日志（全屏约 10 分 50 秒） |
| FR-10 | ble_reconnect_backoff_test | +45 日志：活跃会话掉线“第 27 次”→等 15 s；+46 已安装，待新日志验证“第 1 次”/3 s |

---

## 8. 真机验证与日志分析（2027-01-02）

### 8.1 设备与安装

- 设备：nova5z（SPN-AL00），adb 序列号 `TVFUT20324003436`，无 SIM、Wi‑Fi 在线；系统无气压传感器。
- 安装方式：`adb install -r build\app\outputs\flutter-apk\app-release.apk`。华为安装器流程（固定经历）：系统安装器“风险提示”→ 点「继续安装」→ 华为应用市场 `InstallDistActivity` 风险页勾选“已了解…”并点「继续安装」→ 短暂“智能检测中”→ 滑块验证码（拼图，需看截图算位移）→「安装成功」→「完成」；随后 force-stop 应用市场/旧 App 并启动。具体坐标/滑动记录见技能 `huawei-realdevice-apk-install-and-tile-probe`。
- 版本时间线（N1 上传日志的 `appVersion` + `capturedAt`，UTC 转本地）：+43 记录截至 21:01:56；+44 覆盖 21:02:49–21:15:45；+45 覆盖 21:16:23–21:41:19；手机本地日志显示 `App 启动（车机模式）`：21:02:45 与 21:16:19 分别开始运行 +44 和 +45（由谁触发安装未在本会话记录；+43 与 +46 为本会话 adb 安装）。+46 于 21:51:17 启动、versionCode 46。

| 版本 | 时间 | 安装/发布 | 结果 |
|---|---|---|---|
| +42 | 19:33–19:35 | adb 安装；**未发布** | 运行正常、GPS 行/指标下钻/趋势/历史详情/全屏/高对比可用；**OSM 底图空白** |
| +43 | 19:42（重新安装） | adb；发布 N1 | 高德底图正常；20:20–20:30 实测骑行 |
| +44 | 21:02 起运行 | 发布 N1 | 海拔滤波/气压计融合；日志确认海拔约 x m、无气压计回退 |
| +45 | 21:16 起运行 | 发布 N1 | 横屏自动全屏（实测 21:29:55→21:40:45）；21:29–21:40 实测骑行 |
| +46 | 21:51 | adb 安装；发布 N1 | 启动正常、无 FATAL；气压计回退日志一次；更新检查显示当前 0.9.1+46 |

### 8.2 功能真机验收矩阵（+42～+46）

| 功能 | 验证方法 | 结果 / 证据 |
|---|---|---|
| 首页 GPS 行 | 截图 | `42-overview.png` 显示 `海拔 0 m · 北 20° · 精度 ±5 m`；`43-hc-overview.png` 显示 `海拔 29 m · 东北 43° · 精度 ±5 m`；+45 日志“海拔 约 10/12/15 m” |
| 指标下钻 | 点击「电池总压」→ 截图 | `42-metric.png`：指标详情面板、BMS/控制器“连接中”、设备 `YY-AE4S-DFE4`/`LBMC-87078F`、只读协议说明；+46 时点指标测试仍覆盖 |
| 高德底图轨迹 | 行程页滚动→截图；等待瓦片 | `43-trackhead.png`：观兴市场/皇帝酒店等中文标注、轨迹折线、起/当前点、© 高德地图；轨迹点 4257、时长 1h13m、海拔约 −4–37 m（当时为原始海拔） |
| 大图轨迹页 | 点「大图」→截图 | `43-trackpage.png`：高 420 交互地图 + 轨迹概览（4275 点、1h14m、约 −4–37 m、GPS 里程 1.93 km）；底注 |
| 今日趋势 | 行程页截图 | +42 时 `今日趋势` 56 点：功率/母线电流“暂无数据”、海拔曲线平线；+43 起有 120 点后曲线；21:29–21:40 遥测 641 点含功率/电流/海拔完整数据（本机 JSONL 核对） |
| 骑行历史详情 | 点「骑行记录」第一条→截图 | `43-historydetail.png`：0.95 km/3 分汇总、该时段轨迹地图、无趋势空态（该骑行早于遥测记录上线）；20:34:49 保存的 1.78 km/8 分由日志确认进入历史 |
| 全屏仪表 | 点全屏按钮→截图 | `43-fullscreen.png`（2340×1080，无系统栏）：车速、电量、预计续航、实时功率、今日里程、海拔、GPS 方向、保护板/控制器状态；返回后恢复 1080×2340 竖屏/系统栏（`43-backfromfull/43-restored`） |
| 日间高对比 | 设置→显示→开→截图→关→截图 | `43-highcontrast/43-hc-overview`：白底黑粗字、黑描边、粗分隔线；`43-restored.png` 恢复常规 |
| 横屏自动全屏 | 真机旋转 + 日志 | 日志：21:16:21.436、21:16:57.903、21:17:05.238（安装后短测）；**21:29:55.768 自动进入 → 21:40:45.444 转竖屏自动退出**（骑行全屏约 10 分 50 秒） |
| 海拔滤波/无气压计回退 | 日志 + 本机 JSONL | 启动日志三次（+44 21:02:45、+45 21:16:19、+46 21:51:18）均出现“气压计不可用（无气压传感器），海拔使用 GPS 滤波”；21:29–21:40 GPS 616 点海拔 4.0–36.8 m、1 s 最大变化 3.1 m；+43 首次骑行原始海拔出现 −36–17 m（日志可见样本） |
| 无崩溃 | `adb logcat -d` 检查 | 多次安装后 `FATAL EXCEPTION|AndroidRuntime: Process: io.github.mswudy.evreadonly` 无输出；+46 启动后 `pid=2404`，版本 46 |
| 应用内更新通道 | N1 `/evlogs/app/latest` 与 `/evlogs/app/download` | 每次发布脚本校验 versionCode/sha；+46 发布后 HTTPS 下载 SHA 匹配（56,176,510 字节） |

### 8.3 骑行日志 A（+43，20:20–20:30）

数据来源：N1 上传的 TestLog（每约 1 分钟一份，1200 行环形缓冲；期间有约 7 分钟无上传，部分行被覆盖，统计为可见样本下界）。

- 运动区间（控制器 `RPM>0` 或母线电流 `>3 A`）：**20:20:15.688 → 20:26:36**（之后 20:30:19 又有速度）；控制器日志可见峰值：**RPM 300、母线 29.7 A @ 75.83 V ≈ 2252 W（20:26:20.551）、相电流 103.99 A（20:20:53.701）、控制器温度最高 31 ℃、电机 25 ℃、挡位 3、故障 0x0**。
- BMS：SOC **50%→49%**、总压 **78.6→77.81 V**、最大 BMS 电流 **27.17 A**（20:26:22.647）、单体 **3.209–3.277 V**、告警 0x0、当日实测能耗 **61.65→135.38 Wh（+73.7 Wh）**；随后 20:27:44 读数 138.92 Wh。
- GPS（日志可见 25 个样本，部分被覆盖）：最大 23.3 km/h、精度 ±5 m、海拔 **−36–17 m**（原始 GPS 海拔的尖刺，促使 +44 做滤波）。
- 异常：**20:27:51.146** 查询 0x0001 超时、**20:27:59.668** 查询 0x0050 超时、**20:28:01.673** BMS `writeCharacteristic` GATT 133 断开、**20:28:16.691** 开始重连（等待 15 s；当时显示“第 21 次连接/读取失败”）。控制器全程未断。
- 结算：**20:34:49.473** `[trip] 保存骑行：1.78 km，8 分，平均 13 km/h，最高 25 km/h，电耗 46.4 Wh/km`（该次骑行进入历史，晚于运动结束约 4 分半——后台/计时器节流下保存有延迟）；当日另一次 18:53:44 保存 0.95 km/3 分/35 km/h。
- 更新检查在 20:22:43、20:26:48、20:27:25 报“网络或服务器不可用”，但日志上传同一时段正常（瞬时网络/DNS 切换）。

### 8.4 骑行日志 B（+45，21:29–21:41）—— BMS 仍会断联

数据来源：N1 20:45–21:42 共 **69 份上传**（+43/+44/+45；合并去重 3369 行，范围 18:46:43–21:41:17），并用 adb 从手机 `Android/data/io.github.mswudy.evreadonly/files/Documents/` 拉取 `ev-readonly-telemetry-2027-01-02.jsonl`（1,439,846 字节）、`ev-readonly-gps-2027-01-02.jsonl`（2,032,439 字节）。

#### (1) 运动与数据概况（21:29:39.386 → 21:40:19.499，约 10 分 40 秒）

| 指标 | 值 | 来源 |
|---|---|---|
| 控制器转速峰值 | 遥测 360 rpm（日志可见 354 rpm） | 遥测 1 Hz / controller 日志 |
| 母线电流峰值 | 38.8 A（遥测）；日志可见 33.74 A | 遥测 / 日志 |
| 功率峰值 | 2608.1 W（最小 −35.6 W，滑行/回充为负） | 遥测 |
| 母线下限 | 75.6 V | 遥测 |
| 车速峰值 | 30.3 km/h | 遥测 |
| 相电流峰值 | 112.85 A（日志可见，控制器帧） | controller 日志 |
| 控制器 / 电机温度峰值 | 30 ℃ / 25 ℃ | 遥测 |
| BMS SOC | 49% → 47% | BMS 日志/遥测 |
| BMS 总压 | 76.98 – 78.46 V | BMS 日志 |
| BMS 最大电流 | 33.85 A（遥测 33.9 A） | BMS 日志/遥测 |
| 单体电压范围 | 3.211 – 3.270 V | BMS 日志 |
| 当日实测能耗 | 150.04 → 256.12 Wh（+106.08 Wh） | BMS 日志 |
| MOS 温度 / 告警 / 状态 | 15 ℃ / 0x0 / 放电 | BMS 日志 |
| BMS / 控制器 RSSI | **−85 ~ −101 dBm（均值约 −93.1）** / **−65 ~ −76 dBm（均值约 −70.6）** | RSSI 日志 |
| 遥测样本 | 641 个，1 Hz，**无 >5 s 空档** | 遥测 JSONL |
| GPS 样本 | 616 个，**无 >5 s 空档**；精度 ±5 m（日志子集） | GPS JSONL |
| GPS 海拔（滤波后） | 4.0 – 36.8 m；1 秒内最大变化 3.1 m（尖刺 3.09/2.98/2.65/2.51…） | 遥测/GPS JSONL |

RSSI 采样（每约 60 s 一次；BMS 连接态/重连时）：

| 时间 | BMS (dBm) | 控制器 (dBm) |
|---|---|---|
| 21:30 | −88 | −74 |
| 21:31 | −101 | −71 |
| 21:32 | −98 | −71 |
| 21:33 | −85 | −71 |
| 21:34 | −86 | −68 |
| 21:35 | −100 | −76 |
| 21:36 | −97 | −65 |
| 21:37 | −90 | −72 |
| 21:38（重连时） | −97 | −69 |
| 21:39 | −89 | −69 |

> 结论：**BMS 蓝牙信号明显弱于控制器（约差 15–30 dB，多次 −97 ~ −101 dBm）**。控制器 RSSI 正常（−65 ~ −76 dBm）。

#### (2) BMS 断联时间线

| 时间 | 事件 |
|---|---|
| 21:36:12.754 → 21:36:21.634 | BMS 数据空档 **8.9 s**。21:36:17.670 查询 0x0001 超时；21:36:21.362 查询 0x0050 超时（均“保留连接并重试一次”）；重试后 21:36:21.634 恢复数据，未断开 |
| 21:37:27.423 → 21:37:34.144 | BMS 数据空档 **6.7 s**（无查询超时/断开日志），随后恢复 |
| 21:37:58.594 → 21:38:09.029 | BMS 数据空档 **10.4 s**；21:38:08.701 查询 0x0050 超时 |
| 21:38:09.029 → 21:38:39.977 | BMS 数据空档 **30.9 s**（仅 21:38:09.029 一条读数）：21:38:12.903 查询 0x0001 超时 → **21:38:14.906 `writeCharacteristic` GATT 133 断开**（已连接=true，断开原因 0 SUCCESS）→ 21:38:14.918 “第 27 次连接/读取失败” → **等 15 s** → 21:38:29.919 “开始连接” → 21:38:37.729 connect 返回（已连接=true, MTU=23）→ 21:38:39.008 MTU 247 完成 → 21:38:39.016 BLE 已连接/发现服务 → 21:38:39.136 订阅通知 → 21:38:39.140 连接 RSSI −97 dBm → **21:38:39.977 首帧读数**。断开到数据恢复 **25.07 s** |
| 21:40:59.103 / 21:41:06.903 | 查询 0x0001 超时两次（车辆已停，BMS 电流 0 A / 静置） |
| 21:41:08.907 | BMS 再次 `writeCharacteristic` GATT 133 断开（“第 28 次连接/读取失败”） |
| 21:41:10.137 | 控制器 `LINK_SUPERVISION_TIMEOUT` 断开（2.2 s 后） |

**21:41 那次为什么更像关机/走远而不是骑行中断联**：
- 控制器运动区间在 21:40:19.499 结束；21:40:55 起控制器 RPM 一直是 0；
- 21:41:00.636 BMS 读数已是“静置 / 电流 0.00 A”；GPS 21:41:01 只有 4.4 km/h；
- BMS 与控制器在 21:41:08.9 和 21:41:10.1 先后断开（相距 2 s）——两个独立外设同时失联，符合车辆断电/人离开。

**21:38 那次是真正的骑行断联**：21:38:14.906 断开时控制器仍在运动（RPM 36 → 240，母线约 6–13 A），BMS 直到 21:38:39.977 才恢复，期间 SOC/功率曲线受影响（见下）。

#### (3) BMS 掉线对数据与 UI 的影响

遥测 JSONL 逐秒记录（1 Hz）显示：
- 21:38:15 – 21:38:35：`socPercent` 与 `bmsCurrentA` 为 **null**（BMS 离线/过期），但 `powerW`、`busCurrentA` 仍由控制器给出并连续记录：
  - 21:38:15：powerW −29.46 W、busCurrent −0.38 A（滑行）；
  - 21:38:20：535.64 W / 6.96 A；
  - 21:38:25：870.00 W / 11.34 A；
  - 21:38:30：674.57 W / 8.78 A；
  - 21:38:35：335.89 W / 4.36 A；
  - 21:38:40：BMS 恢复，powerW 回到 BMS 口径 **1042.53 W / 12.5 A**，SOC 47%、BMS 13.42 A。
- 结论：**趋势图的功率/母线电流曲线没有断点**（控制器兜底），但 BMS 掉线期间 SOC 与 BMS 电流曲线缺失；恢复瞬间功率口径从“控制器功率”切回“BMS 功率”，可能出现阶跃（从 336 W 跳到 1042 W 一类）。这属于 `CarTelemetry` 既有“BMS 优先、不混用”的设计结果，不是数据错误。
- 遥测文件在运动段 641 个样本、无 >5 s 空档（即使在 BMS 掉线的 25 秒内仍有每秒样本）。
- UI：状态条/全屏「保护板」从实时变“连接中/离线”；BMS 指标卡显示 `--`；指标详情连接/电池分区给出数据不足说明（不拿旧值顶替）；今日趋势功率/电流继续（控制器），SOC 无曲线。

#### (4) 海拔数据（+44/+45）

- 本段 GPS 616 点（无 >5 s 空档）滤波后海拔 4.0–36.8 m；1 秒最大变化 3.1 m。逐分钟范围（遥测）：
  - 21:29 5.6–15.5；21:30 6.0–12.0；21:31 12.7–30.3；21:32 28.4–36.8；21:33 21.4–32.2；21:34 19.0–28.6；21:35 11.9–28.2；21:36 9.7–11.8；21:37 10.2–15.5；21:38 9.3–15.5；21:39 4.0–15.9；21:40 10.9–17.6。
- 解读：+44 的中值+EMA 已去掉 +43 时 −36 m 这类尖刺（单秒变化 ≤3.1 m），但**没有气压计的机型无法消除 GPS 垂直方向的慢漂移**（数分钟内 5.6→30.3→36.8→11.9→4.0 m 的起伏）；这属于硬件限制，有气压计的机型将由气压计相对高度平滑（§4.12）。
- 历史数据不会回溯修正：当天上午由 +43 写入的原始海拔样本仍保留原值；+44 之后新写入的样本才是滤波后的值。

### 8.5 +46 真机安装与启动验证

- 安装：21:51 `adb install -r`（+45→+46），华为安装器流程通过；`dumpsys package` → `versionCode=46`；`pid=2404`；当前焦点 `MainActivity`；`adb logcat` 无 `FATAL EXCEPTION`。
- 启动日志（手机本机 TestLog）：
  - `21:51:17.740 [session] App 启动（车机模式）`
  - `21:51:17.979 [gps] 已加载当天本机轨迹 9568 个定位点`
  - `21:51:17.980 [bms]/[controller] 启动连接流程…`
  - `21:51:18.035 [ui] 方向切换：竖屏（360×739）`
  - `21:51:18.057 [gps] 气压计不可用（无气压传感器），海拔使用 GPS 滤波`
  - `21:51:19.707 [gps] 定位成功（第 1 次更新）：精度 ±30 m，速度 0.0 km/h，方向 北 0°，海拔 约 0 m`
  - `21:51:22.732 [update] 检查更新（当前 0.9.1+46）` → `已是最新版本（服务器 0.9.1+45）`（未发布前，正常）
- 截图 `46-home.png`：+46 运行后的总览（高对比状态、GPS 已定位、保护板/控制器连接中）。

### 8.6 日志与数据文件位置（分析产物）

| 路径 | 内容 |
|---|---|
| `reports\android\nova5z-45\history\` | N1 拉取的 69 份上传 JSON（20:45–21:41） |
| `reports\android\nova5z-45\events_21.txt` | 21:00 后的连接/断开/超时/生命周期/UI 事件（295 行） |
| `reports\android\nova5z-45\bms_analysis.txt` | 版本时间线、运动窗口与峰值、BMS 空档/断开/超时/生命周期统计 |
| `reports\android\nova5z-45\bms_raw_windows.txt` | 21:36:08–26、21:37:24–40、21:37:56–21:38:45、21:40:55–21:41:17 的原始日志（JSON 文件所在目录为 `history`） |
| `reports\android\nova5z-45\local\telemetry-2027-01-02.jsonl` | 手机本机遥测（1,439,846 字节，6294 行，19:35:26–21:42:11） |
| `reports\android\nova5z-45\local\gps-2027-01-02.jsonl` | 手机本机 GPS 轨迹（2,032,439 字节，9568 行，18:16:27–21:42:11） |
| `reports\android\nova5z-43\` | 20:20–20:30 骑行的 4 份 N1 日志与调试副本 |
| `reports\android\nova5z-46\local-test-log.txt` | +46 启动后的手机 TestLog（176KB，21:51 拉取） |
| `reports\android\nova5z-ui\*.png` | 全部真机截图（见 §5.5） |
| `C:\dev\ev-tools\notes-43.txt` … `notes-46.txt` | 各版本发布说明（会随 `latest.json` 下发给手机应用内更新） |

## 9. 发布与运维

### 9.1 版本产物（APK 备份在 `reports\android\`）

| 版本 | 大小（字节） | SHA‑256 | 状态 / 关键内容 | 备份文件 |
|---|---|---|---|---|
| 0.9.1+42 | 56,160,126 | `a04fae9b38c623a6cc269b5606aa063fb5f6f46fddadd18a553303176fcf8620` | 内部构建，未发布；OSM 底图（真机不可达）；GPS/趋势/历史/下钻/全屏/高对比 | `ev-readonly-v0.9.1-42-ui-track.apk` |
| 0.9.1+43 | 56,160,126 | `8b9143603c799a603cbf7c44edcc81cae3b6cd783ec766daa93a9432a4ee2f56` | 高德底图 + WGS‑84→GCJ‑02；已发布、adb 安装 | `ev-readonly-v0.9.1-43-ui-track.apk` |
| 0.9.1+44 | 56,176,510 | `388d3dd3618934ecc4f1895fc481de90396fb07fa692d386e6d8daf0cefa7d8b` | 海拔滤波 + 气压计融合；已发布 | `ev-readonly-v0.9.1-44-altitude.apk` |
| 0.9.1+45 | 56,176,510 | `66ce171b2735968594d47e4f5ea850e574be601c5b41598a6acc730214a5dbd9` | 横屏自动全屏；已发布 | `ev-readonly-v0.9.1-45-auto-fullscreen.apk` |
| 0.9.1+46 | 56,176,510 | `8e4370ecb75f8e6fc32e20ff8cef7b51c493af3a3285e072ba609528fa8d3499` | BMS/控制器活跃会话掉线重置退避；已发布、adb 安装 | `ev-readonly-v0.9.1-46-bms-backoff.apk` |

> +44/+45 与 +43 的字节数差异来自 DART 代码变化后的编译产物（并非绝对大小规则）；+44～+46 同为 56,176,510 字节但 SHA 各不相同。

### 9.2 发布到 N1（应用内更新通道）

```powershell
& 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -NoProfile -ExecutionPolicy Bypass `
  -File 'C:\dev\ev-tools\publish_ev_update.ps1' `
  -Apk 'C:\dev\ev-readonly-android\build\app\outputs\flutter-apk\app-release.apk' `
  -VersionCode 46 -VersionName '0.9.1' -NotesFile 'C:\dev\ev-tools\notes-46.txt'
```
脚本行为：
1. 用 `aapt2 dump badging` 校验 APK 的 `versionCode` 与参数一致；计算 SHA‑256 与字节数；
2. `scp` APK 与 `latest.json` 到 N1 `/tmp`，再 `install -o evlogs -g evlogs -m 0644` 到 `/var/lib/evlogs/app/ev-readonly-{N}.apk` 与 `/var/lib/evlogs/app/latest.json`，并删除其它旧 APK（只保留最新）；
3. 用嵌入 token（`C:\dev\android-keys\evlogs-token.txt`，Bearer，不打印）请求 `https://pc.tajiaozaizai.top/evlogs/app/latest` 校验 versionCode/sha，并下载 `/evlogs/app/download` 校验 SHA 与字节数；
4. 任何不一致即抛错。

`latest.json` 字段：`ok, versionCode, versionName, fileName, sha256, size, notes, publishedAt`；`notes` 来自 `notes-<N>.txt`，会显示在手机「检查更新」/更新提示里。

### 9.3 N1 目录与入口

| 入口 | 说明 | 当前状态 |
|---|---|---|
| `/var/lib/evlogs/app/latest.json` + `/evlogs/app/latest`、`/evlogs/app/download`（HTTPS，Bearer） | 应用内更新（App 的 `AppUpdater`） | **正常**；+46 发布后版本/大小/SHA 校验通过 |
| `/var/lib/evlogs/app/ev-readonly-46.apk` | 当前 APK；`/var/lib/evlogs/app` 下仅保留最新 | 56,176,510 字节，SHA `8e4370ec…` |
| `/var/lib/evlogs/shortdl/ev.apk` | 符号链接 → `../app/ev-readonly-46.apk` | 已更新（+43/+44/+45/+46 均随之更新） |
| `http://192.168.5.242:8080/ev.apk` | 局域网临时下载（shortdl 静态服务） | **正常**；+46 下 SHA 一致（56,176,510 字节） |
| `https://pc.tajiaozaizai.top/ev` | 公网短链（之前 302 到 `/evlogs/app/b/<bootstrap-key>`，用于还没有更新器的旧包引导安装） | **目前 403**：N1 `/etc/caddy/Caddyfile` 在 21:48 被其它操作改动、已不含 `/ev` 与 `/evlogs/shortdl` 路由（不是本次发布造成；Caddyfile 中仅剩 `/evlogs/* → 127.0.0.1:8091` 与其余 → 8090）。需要时由负责 N1 网关的人恢复；应用内更新不依赖它 |
| 端口 8080 服务 | 独立于 Caddy 的 shortdl 静态服务 | 正常（局域网验证用） |

> `/ev` 的历史：+28 起用随机 bootstrap-key 引导旧包下载，验证后曾删除 key；本次会话 19:47、21:08 验证时 `/ev` 还能 200（说明当时 Caddyfile 仍配置该路由）；21:48 后被其它会话改动移除。后续不要再假设 `/ev` 可用，也不要在未确认的情况下改 N1 Caddy 配置。

### 9.4 手机升级方式

- **adb**：`adb install -r build\app\outputs\flutter-apk\app-release.apk`（覆盖安装，保留数据；华为安装器需人工过风险提示/验证码，流程见 §8.1 与技能）。
- **应用内更新**：设置 → 应用更新 → 检查更新；下载后校验签名与 SHA、调起系统安装器（要求手机能访问 `pc.tajiaozaizai.top`，家里 Wi‑Fi 的 DNS 曾无法解析该域名，需移动数据；本次骑行途中 20:22/20:26/20:27 更新检查报“网络或服务器不可用”但日志上传正常，属瞬时网络问题）。
- 降级：应用内更新只向前；如需回滚旧 APK，可 `adb install -r -d <旧 APK>`（系统允许降级安装；若用普通 `-r` 会因 versionCode 较低失败），或使用版本号更高的回滚构建。请保留 §9.1 的备份 APK。

### 9.5 发布说明

- `C:\dev\ev-tools\notes-42.txt` 未生成（+42 未发布）；`notes-43.txt`、`notes-44.txt`、`notes-45.txt`、`notes-46.txt` 已写入并在发布时随 `latest.json` 下发。
- 发布说明要点：功能清单、底图切换说明（OSM→高德、坐标转换、联网/隐私）、已知未做（导航）、测试数量、真机验证结论、SHA/字节数、N1 校验结果。

### 9.6 运维监控建议

1. 每次骑行后从 N1 拉取新上传（`/var/lib/evlogs/android-car-SPN-AL00-606e21/history/`），或 adb 拉取本机 JSONL/TestLog（见 §11.D）。
2. 关注日志：
   - `[bms] 连接中 RSSI=`（是否持续 < −95 dBm）；
   - `[bms] 查询 0x0001/0x0050 超时` 频率；
   - `[bms]/[controller] 连接中断` 的类型（`writeCharacteristic GATT 133`、`LINK_SUPERVISION_TIMEOUT`、`connect Timed out`）；
   - +46 后掉线后是否出现“第 1 次连接/读取失败”且「开始连接」约 3 s（BMS）/1 s（控制器）内出现；
   - `[trip] 保存骑行` 是否及时（静止 3 分钟后；后台可能延迟）；
   - `[gps] 气压计不可用…` 是否每进程只出现一次；`海拔 约 x m` 数值范围；
   - `[ui] 横屏自动进入全屏仪表` / `转回竖屏，自动退出全屏仪表` 是否成对出现。
3. 用遥测 JSONL 统计空档/功率口径切换，用 GPS JSONL 统计海拔异常点。

---

## 10. 已知问题、限制与后续建议

| # | 问题/限制 | 证据 | 影响 | 现状 / 建议 |
|---|---|---|---|---|
| 1 | **BMS 蓝牙信号弱**（经常 −97 ~ −101 dBm，控制器 −65 ~ −76 dBm） | 21:29–21:40 骑行 RSSI 采样 | BMS 短时无响应（6.7–10.4 s 空档）与偶发 GATT 133 掉线；SOC/BMS 电流曲线缺段；UI 保护板显示连接中/离线 | 应用层无法修复无线链路；+46 把掉线后重连从 15 s 等缩到 3 s。建议把手机放得更靠近电池/座桶做对比测试、检查 BMS 蓝牙天线/模块或加装中继；持续观察 N1 日志 |
| 2 | BMS 自身短时无响应 | 21:36:12–21:36:21、21:37:27–34、21:37:58–21:38:09 空档，其中 0x0001/0x0050 查询超时 | 短时间数据缺失（无断开），UI 数值可能短暂不变/为空 | 未处理（非 App 能修复）；查询重试已存在（3 s 超时后重试一次）。若后续需要，可评估“超时后主动断开重连”策略，但当前无证据显示优于现状 |
| 3 | +46 重连退避真实效果待验证 | 只完成单测 + 安装，未再次骑行 | — | 下次骑行后看 N1 日志：掉线后“第 1 次”、3 s 内“开始连接”、恢复约 12–13 s |
| 4 | **GPS 海拔无气压计时慢漂移** | 21:29–21:40 分钟级 5.6→30.3→36.8→11.9→4.0 m；nova5z 无气压计 | 海拔绝对值仍不可靠（相对变化平滑但随时间漂移） | GPS 中值+EMA 已去除尖刺；有气压计机型用融合；对 nova5z 可考虑更强低通/变化率限制，但会牺牲真实爬升响应；建议把海拔仅作参考（界面已标「约」） |
| 5 | 高德底图端点为网页瓦片（非官方 SDK，无 key），需联网 | `wprd01.is.autonavi.com/appmaptile?...style=7` | 无网络时底图网格化；使用条款/可用性由高德侧决定，长期可能变化 | 轨迹/标记离线仍可用；如需长期稳定可考虑官方地图 SDK（需 key/合规评估）；可在未来做多源回退 |
| 6 | 旧数据不回溯 | +44 之前写入的 GPS/遥测海拔为原始值（如 +43 的 −36–17 m） | 当天旧骑行详情/轨迹仍可能显示尖刺；趋势历史同理 | 文档说明；新写入起生效 |
| 7 | 遥测历史从 +42 才开始 | 历史详情空态文案；`43-historydetail.png` 显示 18:46 骑行无趋势 | 旧骑行无趋势曲线 | 设计如此；空态已解释 |
| 8 | 骑行在后台的保存可能延迟 | 20:20–20:30 骑行在 20:34:49 才落日志（静止 3 分钟后约 4.5 分钟）；21:29–21:40 骑行在 21:51 拉取的本地 TestLog 中未看到保存行（21:40:46 切后台、21:41 车辆断电，App 随后被 +46 安装替换） | 后台/被杀时历史保存时机不确定；进行中快照 `ev_ride_in_progress` 支持下一次启动恢复（需满足既有条件） | 既有 TripComputer 机制；本阶段未改。若用户反馈“骑行没进历史”，需单独排查快照恢复条件 |
| 9 | TestLog 1200 行环形缓冲 | 21:20–21:27 等上传空档导致日志行不可恢复 | 日志中的空档可能是覆盖假象；不能单凭日志断言丢数据时长 | 以 1 Hz 遥测 JSONL 为准；分析脚本按 §11.G |
| 10 | 公网短链 `/ev` 当前 403 | 21:48 后 Caddyfile 被其它操作改动，无 `/ev` 路由 | 旧包引导下载入口不可用；应用内更新/局域网正常 | 不擅自改 N1 网关；需要时恢复路由或手工分发 APK |
| 11 | 全屏沉浸式在 Android 15/16 可能只隐藏状态栏 | 代码对 `SystemChrome` 全部 try/catch；targetSdk 36 | 部分新机型导航栏仍显示 | 返回/竖屏恢复逻辑已保证；真机 nova5z（Android 9/10）验证正常 |
| 12 | 无导航 SDK / 无路线规划 / 无语音 | 需求范围 | 只有真实底图 + 本机轨迹 | 明确未做；如需要另立需求（高德/百度导航 SDK、key、隐私评估） |
| 13 | 指标详情中 GPS 来源/海拔为“约” | `altitudeText` 带「约」 | 用户会看到近似值 | 已在文档/UI 说明；海拔来源行提示 GPS 滤波/气压计 |
| 14 | iOS 端未同步这些 Android 改动 | 分支仅 Android 车机版 | iOS 车机版功能可能落后 | 另线处理 |

### 后续路线建议（按优先级）

1. **BMS 稳定性**：先做手机位置对照实验（车把 vs 座桶/电池旁），若明显改善则建议固定放置/加中继；若仍差，联系 BMS 厂商/检查天线；应用层保持 +46 快速重连，并考虑在“活跃会话短时无响应”时避免连续写超时导致 GATT 133（需更多样本验证）。
2. **海拔**：对有气压计的机型做一次真实骑行验证融合效果；对无气压计机型评估“仅显示相对海拔/爬升”或更平滑策略；把海拔在 UI 上标注「约」的文案延续。
3. **地图**：评估离线瓦片缓存或官方 SDK；至少加一个“底图不可用”的友好提示（非必需）。
4. **骑行记录**：确认后台/强杀后的保存与快照恢复在真机上的表现（可增加 `[trip]` 日志覆盖快照恢复路径）。
5. **测试**：可把本次 N1 合并日志/JSONL 做成固定回放样本，补 BMS 重连行为的回放测试。

---

## 11. 附录

### A. 关键常量与公式

| 名称 | 值 / 公式 | 位置 |
|---|---|---|
| 地球半径（haversine） | 6371000.0 m | `ride_track.dart` |
| 轨迹切段阈值 | > 5 分钟（`defaultGapThreshold`） | `ride_track.dart` |
| 高德瓦片 URL | `https://wprd01.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=1&style=7&x={x}&y={y}&z={z}` | `track_map.dart` |
| 高德署名 | `© 高德地图` | `track_map.dart` |
| 地图 User-Agent | `io.github.mswudy.evreadonly`（flutter_map 请求头为 `flutter_map (io.github.mswudy.evreadonly)`） | `track_map.dart` |
| 相机适配 | padding 32，maxZoom 17；minZoom 2、maxZoom 19、maxNativeZoom 19 | `track_map.dart` |
| GCJ‑02 参数 | `_a = 6378245.0`，`_ee = 0.00669342162296594323`；境外边界 lon 72.004–137.8347、lat 0.8293–55.8271 | `china_coords.dart` |
| 遥测采样 | 1 Hz（`interval = 1 s`） | `TelemetryRecorder` |
| 趋势下采样 | `maxPoints`：今日 120、历史 240、默认 60；保留首尾 | `trend_charts.dart` |
| 海拔 GPS 滤波 | 中值窗口 5、EMA α=0.4、垂直精度阈值 40 m | `AltitudeFusion` |
| 海拔气压融合 | ISA `44330.77 × (1 − (p/p0)^0.190263)`；气压 EMA α=0.25；GPS 修正 2%/次；大偏差 >80 m 连续 5 次重锚；单步跳变 >30 m 丢弃；过期 15 s | `AltitudeFusion` |
| 气压误差量级 | 1000→995 hPa ≈ +42.3 m；1000→900 hPa ≈ +879.8 m；1000→1005 hPa ≈ −42.1 m | `barometricAltitudeDeltaM` |
| BMS 重连退避 | 3/6/12/15 s（base 3，maxShift 3，cap 15）；控制器 1/2/4/8/15 s（base 1，maxShift 4） | `EvBleController.reconnectDelaySeconds` |
| 骑行自动保存 | 静止 180 s（`_idleFinishSeconds = 180`）；移动 >0.2 km、≥30 s 才保存 | `TripComputer`（既有） |
| 高对比 key | `ev_high_contrast` | `CarThemeController` |

### B. 构建环境

```powershell
$env:PUB_CACHE='C:\dev\pub-cache'
$env:JAVA_HOME='C:\dev\jdk-17'
$env:ANDROID_HOME='C:\dev\android-sdk'; $env:ANDROID_SDK_ROOT='C:\dev\android-sdk'
$env:Path="C:\dev\jdk-17\bin;C:\dev\android-sdk\platform-tools;C:\dev\android-sdk\cmdline-tools\latest\bin;C:\dev\flutter\bin;C:\dev\git\cmd;$env:Path"
Set-Location C:\dev\ev-readonly-android
flutter pub get
flutter analyze --suppress-analytics
flutter test --suppress-analytics
flutter build apk --release --dart-define-from-file=C:/dev/android-keys/diag-upload.json --suppress-analytics
```

- 构建日志：`C:\Users\上汤芥菜\Documents\deepseek-harness\default-workspace\reports\android-local-build.log`
- APK 输出：`build\app\outputs\flutter-apk\app-release.apk`
- N1 SSH：`ssh -i C:\dev\ev-tools\n1_keys\id_ed25519 root@192.168.5.242`（仅用于查看/发布）。
- 密钥/令牌路径（不打印内容）：`C:\dev\android-keys\diag-upload.json`、`C:\dev\android-keys\evlogs-token.txt`、`C:\dev\android-keys\ev-bootstrap-key.txt`。

### C. 提交记录（`feat/android-port`）

```
e3796ea fix(android): reset reconnect backoff when an active BMS/controller link drops; 0.9.1+46
4053379 feat(android): auto-enter fullscreen cockpit on landscape; 0.9.1+45
f7c5980 feat(android): smooth GPS altitude and fuse optional barometer; 0.9.1+44
5622eaa feat(android): GPS info, Amap track, trends, history detail, drilldown, fullscreen/high-contrast; 0.9.1+43
5ff6e16 docs(android): record adb verification of local GPS JSONL and lockscreen sampling   （前置提交）
```

（+42 的 OSM 底图改动包含在 `5622eaa` 之前的工作中，+43 提交将其切换为高德并加坐标转换；+42 APK 仅作内部备份。）

### D. 常用 adb / 数据命令

```powershell
$adb='C:\dev\android-sdk\platform-tools\adb.exe'
& $adb devices
& $adb shell dumpsys package io.github.mswudy.evreadonly | Select-String 'versionCode='
# 应用私有 Documents（GPS/遥测/TestLog）
& $adb shell ls -la /sdcard/Android/data/io.github.mswudy.evreadonly/files/Documents
& $adb pull /sdcard/Android/data/io.github.mswudy.evreadonly/files/Documents/ev-readonly-telemetry-2027-01-02.jsonl .
& $adb pull /sdcard/Android/data/io.github.mswudy.evreadonly/files/Documents/ev-readonly-gps-2027-01-02.jsonl .
& $adb pull /sdcard/Android/data/io.github.mswudy.evreadonly/files/Documents/ev-readonly-test-log.txt .
# 崩溃检查
& $adb logcat -d -t 500 | Select-String 'FATAL EXCEPTION|AndroidRuntime: Process: io.github.mswudy.evreadonly'
# 截图
& $adb shell screencap -p /sdcard/x.png; & $adb pull /sdcard/x.png .\x.png
```
（adb 在 Windows 上把“1 file pulled”写到 stderr，PowerShell 可能显示 `[exit code: 1]`，不代表拉取失败；以文件是否存在/大小为准。）

```powershell
# 拉 N1 上传日志（示例：21 点所有上传）
$scp='C:\Windows\System32\OpenSSH\scp.exe'; $key='C:\dev\ev-tools\n1_keys\id_ed25519'
& $scp -i $key -o BatchMode=yes 'root@192.168.5.242:/var/lib/evlogs/android-car-SPN-AL00-606e21/history/20270102-21*.json' .\logs\
# 最近文件
& 'C:\Windows\System32\OpenSSH\ssh.exe' -i $key -o BatchMode=yes root@192.168.5.242 'ls -t /var/lib/evlogs/android-car-SPN-AL00-606e21/history | head -5'
```

### E. 日志/数据分析脚本（复现思路，Python 3）

```python
# 1) 合并 N1 上传日志：去重、按时间排序
import json, glob, re, os
from datetime import datetime
lines = set()
for p in sorted(glob.glob(r'history/*.json')):
    o = json.load(open(p, encoding='utf-8'))
    for l in o['log'].splitlines(): lines.add(l)
def ts(l):
    m = re.match(r'\[(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d+)\]', l); return m.group(1) if m else ''
L = sorted(lines, key=lambda x: (ts(x), x))

# 2) 版本时间线（capturedAt 为 UTC）
for p in sorted(glob.glob(r'history/*.json')):
    o = json.load(open(p, encoding='utf-8'))
    print(os.path.basename(p), o['appVersion'], o['capturedAt'])

# 3) 运动区间：controller RPM>0 或母线电流>3A；BMS 数据空档 >6 s
A, B = '2027-01-02 21:29:39', '2027-01-02 21:40:20'
ctrl = [(ts(l), int(m.group(1)), float(m.group(2)), float(m.group(3)))
        for l in L if A <= ts(l) <= B and (m := re.search(r'RPM=(\d+) 母线=([\d.]+)V/([\d.]+)A', l))]
bms = [ts(l) for l in L if A <= ts(l) <= B and '[bms] SOC=' in l]
T = lambda s: datetime.strptime(s, '%Y-%m-%d %H:%M:%S.%f')
gaps = [(round((T(bms[i]) - T(bms[i-1])).total_seconds(), 1), bms[i-1], bms[i])
        for i in range(1, len(bms)) if (T(bms[i]) - T(bms[i-1])).total_seconds() > 6]
print('BMS gaps:', gaps)

# 4) 本机 JSONL（time 是 UTC；转本地后再与日志时间比较）
#    GPS: fields time, latitude, longitude, speedKmh, headingDeg, altitudeM, accuracyM
#    遥测: fields time, powerW, busCurrentA, busVoltageV, speedKmh, socPercent, bmsCurrentA,
#          altitudeM, controllerTempC, motorTempC, rpm
```

> 本报告中的骑行 A/B 数字即用上述口径 + 遥测/GPS JSONL 统计得出；脚本未入库（一次性分析），数据文件保留在 §8.6 的路径中。

### F. 术语表

| 术语 | 含义 |
|---|---|
| BMS | 电池保护板（彦阳 YY‑AE4S‑DFE4），只读 FC03 寄存器 |
| 控制器 | 凌博 LBMC‑87078F，AA55 协议只读 0x22 实时帧 / 0x20 标定帧 |
| WGS‑84 | GPS 原始坐标/椭球高 |
| GCJ‑02 | 中国大陆地图偏移坐标（高德/腾讯等底图使用） |
| 融合 altitude | `AltitudeFusion` 输出：GPS 绝对锚定 + 气压相对高度（或无气压计时仅 GPS 滤波） |
| 遥测（telemetry） | 每秒采样的功率/母线电流/电压/速度/SOC/BMS 电流/海拔/温度/RPM |
| TestLog | 应用内诊断日志（1200 行环形缓冲，可上传 N1 的 `[tag] 消息` 文本，不含坐标） |
| 活跃会话 | `LinkPhase.active`：已连接并解码出有效读数的 BMS/控制器会话 |
| GATT 133 | Android `GattError` `ANDROID_SPECIFIC_ERROR`，常见于链路异常时的写操作 |
| LINK_SUPERVISION_TIMEOUT | 控制器 BLE 链路监督超时（断开原因 8） |

### G. 相关文档与技能

- 构建与版本历史（含每次验证记录）：`docs/android-local-build.md`（已更新至 +46）。
- 发布说明：`C:\dev\ev-tools\notes-43.txt`、`notes-44.txt`、`notes-45.txt`、`notes-46.txt`。
- 技能库（`~/.dsh/skills/`）：
  - `huawei-realdevice-apk-install-and-tile-probe`：华为真机 adb 安装（风险提示/验证码）+ 手机端瓦片源探测 + 真机验收清单；
  - `ev-readonly-bms-log-triage`：N1/本机日志路径、合并去重、BMS 断联/空档分析口径、+46 修复与已知结论。
- 工程技能：`ui-design`、`superpowers-test-driven-development` 等按工作区 `AGENTS.md` 要求使用。

---

*文档完。若与代码行为不一致，以代码 + 最新 `docs/android-local-build.md` + 真机日志为准，并请同步更新本文。*


