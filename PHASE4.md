# 校园待办 Prism 第四阶段（v0.4.0）开发计划与验收记录

## 阶段主题与目标

在保留原版 Prism UI 液态玻璃风格、原有包名（`com.campus.campus_prism`）、调试签名与 v0.1.0–v0.3.0 本机 SQLite 数据及附图完全兼容的前提下，完成第四阶段 v0.4.0 开发与验收：

1. **后台通知可靠性**：持久化待处理队列、事件/内容双重去重、防不同主题错误合并、服务断连重连与重启恢复、HyperOS 适配及清晰的状态排查入口（不绕过系统权限）。
2. **智能待办解析**：区分截止时间、活动开始时间、地点、报名要求与普通闲聊；对时间不明确、多时间冲突、低置信度或闲聊进入「待确认」不凭空猜测；AI 网络失败自动回退本地规则并保留原文。
3. **日常使用体验**：今日 / 即将截止 / 已逾期 / 全部视图与紧急度排序、本地关键词搜索、快速完成与液态玻璃撤销条、快捷编辑、本地定时提醒与防重复提醒机制；新增界面全面沿用原版 Prism UI 液态玻璃组件。
4. **数据安全与兼容**：v0.3.0 无损覆盖升级、本地附图零上传、API Key 仅存本机应用私有目录（`allowBackup="false"`）支持长期保留与随时清除、不连接真机/不读取真实 QQ/不调用付费 AI，保留 v0.3.0 可回退版本。

---

## 实施内容清单

### 1. 纯 Kotlin 核心模块（JVM 可直接单测）

- **`android/app/src/main/kotlin/com/campus/campus_prism/NoticeAnalyzerResult.kt`**
  - 向后兼容扩展结构化字段：`timeKind`（`deadline`/`event`/`unknown`）、`deadlineMillis`、`eventStartMillis`、`registrationInfo`、`confidence`、`needsConfirmation`、`confirmReason`、`isChitchat`、`hasClock`。
- **`android/app/src/main/kotlin/com/campus/campus_prism/RuleBasedAnalyzer.kt`**
  - 扫描通知内全部日期/时间候选并结合上下文区分**截止时间**与**活动开始时间**，单条通知可同时保留两者并以较早的行动节点作为主日程时间。
  - 收紧绝对日期正则，避免将绩点（如 `3.5`）、版本号或房间号（如 `J1-20`）误判为日期。
  - 新增普通闲聊检测（`收到`、`好的`、`谢谢老师`、`哈哈`、短寒暄等）与模糊时间检测（`待定`、`另行通知`、`近期`等），多时间冲突或低置信度均自动标记 `needsConfirmation=true` 并输出中文 `confirmReason`，绝不猜测时间。
  - 扩展校园地点识别（含腾讯会议号/雨课堂/教楼编号）及报名/参与要求提取。
- **`android/app/src/main/kotlin/com/campus/campus_prism/NoticeAttachmentFilter.kt` & `NoticeInbox.kt`**
  - 新增 `NoticeTargetMatcher` 支持多群多关键词同时监听（支持换行/中英文逗号/分号/顿号分隔与自动去重，完全兼容旧版单关键词配置）；多群并发消息按群名隔离合批与延迟合并，绝不串群。
  - 扩展新主题前缀识别（`【`、`[通知]`、`各位同学`、`关于`、`紧急通知`、`转发` 等），在 6 秒合批与 60 秒延迟合并中防止新主题与前一条无关通知错误合并；补充说明（`补充`/`更正`/`地点：`/`时间：`/`链接` 等）与纯附图仍可正常合并。
  - `NoticeInbox` 新增 `drainAll()`，用于在服务断连或销毁前将内存暂存批次完整刷入 SQLite 持久化队列。
- **`android/app/src/main/kotlin/com/campus/campus_prism/NoticeReliability.kt`**（新增）
  - 实现事件级指纹 `eventFingerprint`、内容级指纹 `contentFingerprint` 与 12 小时去重窗口判断。
  - 实现断连恢复窗口 `shouldRecoverActiveNotification`：仅允许补收晚于 `targetSetAt` 且在断连后（最多回看 30 分钟）的匹配状态栏通知，严格不读取历史消息。
  - 实现 `ListenerHealthSnapshot` 四态诊断（`NO_TARGET`/`NO_PERMISSION`/`DISCONNECTED`/`CONNECTED`）、系统已授权监听列表检查及 Xiaomi / HyperOS 识别。
- **`android/app/src/main/kotlin/com/campus/campus_prism/ReminderPlanner.kt`**（新增）
  - 计算定时待办提前提醒时间及全天待办提醒时刻，支持单条任务覆盖（跟随默认 / 关闭 / 准时 / 15 分 / 30 分 / 1 小时 / 1 天）。
  - 生成确定性 `triggerKey`（`taskId@triggerMinute`）与稳定 `requestCode`，配合已触发集合防止重复提醒；已完成、未加入待办或过期时间自动跳过。

### 2. Android 平台与后台层

- **`android/app/src/main/kotlin/com/campus/campus_prism/MainActivity.kt`**
  - `campus.db` 升级至 schema version 2：**完全保留原有 `items(id, data)` 表不变**，通过 `CREATE TABLE IF NOT EXISTS` 新增 `pending_queue`、`dedup_log`、`reminder_fired` 三张辅助表，确保 v0.1.0–v0.3.0 数据与附图无损升级。
  - `CampusListener` 收到匹配通知后先经 `eventFingerprint` 去重，合并后立即写入 `pending_queue`；在 `onCreate`、`onListenerConnected`、`onListenerDisconnected`、`onDestroy` 及应用打开时自动持久化或补录队列，断连时在已授权前提下调用官方 `NotificationListenerService.requestRebind`。
  - `commitNoticeBatch` 增加内容指纹去重（若用户手动删除条目允许新通知再次入库）及智能自动入待办门禁（`needsConfirm`/`isChitchat`/`confidence < 65`/`timeKind == "unknown"` 强制进入待确认，不自动加入待办）。
  - 新增标准 MethodChannel：`rebindListener`、`flushQueue`、`openAppSettings`、`openBatterySettings`、`openNotificationSettings`、`requestNotificationPermission`；支持点击提醒通知直接跳转打开对应待办详情（`openTaskId`）。
- **`android/app/src/main/kotlin/com/campus/campus_prism/ReminderSystem.kt`**（新增）
  - `ReminderScheduler` 管理通知渠道 `campus_todo_reminders` 与 `AlarmManager` 调度（无精确闹钟权限时自动安全降级 `setAndAllowWhileIdle`，不申请绕过权限、不抛异常）。
  - `CampusReminderReceiver` 触发前原子写入 `reminder_fired`（`INSERT OR IGNORE`）并复查任务未完成，彻底杜绝重复提醒。
  - `CampusBootReceiver` 响应 `BOOT_COMPLETED`、`MY_PACKAGE_REPLACED`、`TIME_SET`、`TIMEZONE_CHANGED`，自动补录残留队列、重建提醒并请求已授权监听重连。
- **`android/app/src/main/AndroidManifest.xml`**
  - 仅新增标准权限 `POST_NOTIFICATIONS` 与 `RECEIVE_BOOT_COMPLETED`，注册 `CampusReminderReceiver` 与 `CampusBootReceiver`；未新增日历读写或外部存储权限。

### 3. Flutter 数据层与 Prism UI 界面

- **`lib/data.dart`**
  - `Task` 向后兼容扩展 `timeKind`、`deadlineAt`、`eventAt`、`registration`、`confidence`、`needsConfirm`、`confirmReason`、`isChitchat`、`remindMinutes`，新增 `isOverdueAt`、`isUpcomingAt`、`matchesQuery` 与 `sortTasks`。
  - 升级 `buildAiRequestBody` 与 `parseAiResponseJson`（仍绝不包含 `images` 或密钥），新增 `refineWithFallback` 实现网络错误或未配置密钥时自动回退本地规则并保留原文。
- **`lib/main.dart` & `lib/panel.dart`**
  - 待办页新增液态玻璃 `SegmentedControl` 四视图（今日 / 即将截止 / 已逾期 / 全部）、逾期提醒条、带平滑展开/收起动画的顶部液态玻璃搜索栏、卡片快捷编辑图标，以及勾选完成后的底部悬浮**液态玻璃撤销条**（4 秒内可一键撤销）；待办 / 通知箱 / 设置三个主标签页支持 `PageView` 横向平滑滑动切换动画。
  - 设置页「本地待办提醒」默认提前时长与全天提醒时刻（及待办编辑页单条提醒）改用与 FlClash 同源的液态玻璃弹出菜单（`PopupAnchor` + `PopupMenu` + `PopupValueText`），紧凑利落。
  - 新增 [theme_page.dart](lib/theme_page.dart) 实现 FlClash 同款「主题」二级页面（`CardPageRoute` 推入）：包含实时微型手机预览卡、主题模式（自动/浅色/深色）、纯黑模式（OLED 纯黑）、主题色彩色点矩阵与配色风格（鲜明/轻染/柔和/单色）、选项卡动画（滑动/淡入）、液态玻璃（无/标准/极致）与文本缩放；全应用色调与卡片层级由 `seededColorScheme(...).toPureBlack(...)` 与 `SurfaceLevel` 统一驱动。
  - 通知箱新增「全部 / 待确认 / 已加入」筛选、待确认原因与闲聊徽标、待处理队列计数提示及「状态与排查」入口。
  - 设置页新增「本地待办提醒」配置卡（开关、提前时长、全天提醒时刻、系统通知权限引导）与「监听状态与故障排查」面板（实时诊断状态、一键重连与队列补录、应用详情/电池优化/通知使用权快捷入口及 HyperOS 四步排查清单）。
  - 底部弹出卡片（`SnapSheetRoute`）改为透明承载于 `ElevatedSurfaceTheme` 统一表面并按需自适应高度，彻底消除暗色/纯黑模式下弹窗底部的色差块；「QQ 群监听」卡片支持多群多关键词标签管理（批量添加、单条移除、清空与保存）。
  - 二级页面采用与 FlClash 同源的双模式过渡：详情、状态与排查、旧版导入使用 `BaseNavigator.push`（`CardPageRoute`）弹簧卡片推进与边缘右滑返回；新建/编辑待办、粘贴通知、QQ 群监听、AI 设置、删除确认与错误提示使用 `showFormSheet`（`SnapSheetRoute` + `SheetDragHandle`）从下方弹出的弹簧卡片模式并支持跟手下拉关闭；全屏附图使用 `FadePageRoute`。
- **版本与打包配置**：`pubspec.yaml` 更新至 `0.4.0+4`，`pack/build.gradle.kts` 更新至 `versionCode=4`、`versionName="0.4.0"`。

---

## 验收测试记录（2026-12-26）

### 已实际执行并通过的项目

| 验收项 | 执行命令 / 范围 | 结果 | 说明 |
| :--- | :--- | :--- | :--- |
| Flutter 静态分析 | `D:\codex\flutter\bin\flutter.bat analyze` | **0 error（2 条既有 info）** | 仅有既有 `package:flutter/material.dart`（`Icons`）弃用提示，无新增告警或错误 |
| Flutter 单测与 Widget 测试 | `D:\codex\flutter\bin\flutter.bat test` | **11 / 11 全部通过** | 覆盖 HTTPS 校验、AI/日历无附图及旧版兼容、AI 响应解析与网络失败回退、智能排序与搜索、新建/完成/撤销/视图切换、后台诊断与 HyperOS 排查重连、本地提醒设置、附图预览/清理、系统日历插入、旧版导入、FlClash 双模式过渡、搜索展开动画、三标签 `PageView` 滑动、API Key 持久化及外观跟随系统 |
| Kotlin Android 编译 | `gradle.bat -p pack compileReleaseKotlin --offline` | **BUILD SUCCESSFUL** | 所有 v0.4.0 新增与修改 Kotlin 文件零编译错误、零新增告警 |
| JVM 核心规则与回归测试 | `smoke/CheckCampus.java`（11 组断言） | **PASS (`CheckCampus PASS (v0.4.0)`)** | 覆盖截止/活动时间分离、模糊/冲突时间待确认、闲聊拦截、防小数误识别、防新主题误合并、进程回收队列恢复、重投去重、恢复防读历史、本地提醒去重、v0.3.0 升级兼容及多群多关键词隔离监听 |
| 模拟器测试类编译 | `javac ... smoke/InboxTest.java` (Android 35) | **编译通过** | 已同步更新重投去重、闲聊待确认与 v0.4.0 数据表校验 |
| Release APK 离线构建 | `flutter assemble` + `stage.py` + `gradle assembleRelease --offline` | **BUILD SUCCESSFUL** | 含 `lintVitalRelease` 检查通过，输出 `CampusPreview-release.apk`（63,657,685 字节） |
| APK 包名与版本核验 | `aapt dump badging` | **通过** | `package: com.campus.campus_prism`、`versionCode='4'`、`versionName='0.4.0'`、`minSdk=26`、`targetSdk=35` |
| APK 16 KB 对齐检查 | `zipalign -c -P 16 4` | **PASS** | 满足 Android 15+ 16 KB 页面对齐要求 |
| 覆盖升级签名一致性 | `apksigner verify --print-certs` 对比 v0.3.0 与 v0.4.0 | **完全一致** | SHA-256 证书指纹均为 `5521080a53bd43d79e477fd6015bc30e6b904442e0c24bc50ff712a1bed9f3ec` |

### 明确标注待验证项目（未执行）

1. **空白一次性模拟器运行时集成测试（`smoke/InboxTest.java`）**：本次未启动 Android 模拟器，因此未实际执行 `am instrument` 运行时注入测试、未在模拟器中实测 v0.3.0 → v0.4.0 APK 覆盖安装及 `AlarmManager` 定时弹窗触发；需在空白一次性模拟器中运行 `smoke/run.ps1` 补测。
2. **真机与 HyperOS 实机长期后台保活**：按要求未连接任何个人真机，未读取真实 QQ / TIM 群消息，未验证 HyperOS 实机锁屏/清理后台/重启后的系统级重连表现与省电策略交互。
3. **在线付费 AI 接口联调**：按要求未调用任何付费或线上 AI 接口；AI 解析与网络异常回退均通过本地单元测试与模拟异常验证。

---

## 交付产物与回退版本

- **v0.4.0 APK**：
  - `D:\codex\campus_prism\pack\build\outputs\apk\release\CampusPreview-release.apk`
  - `D:\codex\校园待办-Prism-0.4.0.apk`
- **v0.4.0 完整源码包**：`D:\codex\CampusPrism-0.4.0-source.zip`
- **保留的 v0.3.0 可回退版本（原样未修改）**：
  - `D:\codex\校园待办-Prism-0.3.0.apk`
  - `D:\codex\CampusPrism-0.3.0-source.zip`
