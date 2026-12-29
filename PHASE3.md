# 校园待办 Prism 第三阶段（v0.3.0）开发计划与进度记录

## 阶段目标

在保留原版 Prism UI 风格与 v0.1.0 / v0.2.0 本机 SQLite 数据完全兼容的前提下，完成第三阶段 v0.3.0 功能与测试开发：

1. **通知附图本地保存与详情预览**（过滤头像、支持窗口与延迟合并、删除清理、绝不上传）
2. **待办详情通过 Android 日历插入界面让用户确认添加日程**（不申请 `WRITE_CALENDAR` / `READ_CALENDAR` 权限）
3. **旧版数据兼容导入方案**（JSON 粘贴 / SAF 文件选择 `.json` 与只读 `.db`，预演预览后确认写入、自动去重、仅使用模拟数据测试）
4. **自动化测试、版本号（0.3.0+3）与文档更新**

## 实际完成进度

- [x] **纯 Kotlin 核心模块（JDK 可直接 JVM 测试）**
  - `android/app/src/main/kotlin/com/campus/campus_prism/NoticeAttachmentFilter.kt`：实现头像与小图标过滤策略（尺寸阈值 `<120px`、`<=256px` 正方形头像、透明圆角头像、`sameAsLargeIcon` 相似度过滤）、通知接收条件过滤及 60 秒延迟合并判定（`APPEND_TO_EXISTING` / `HYDRATE_IMAGE_PLACEHOLDER`）。
  - `android/app/src/main/kotlin/com/campus/campus_prism/NoticeInbox.kt`：保留原有 4 参 `accept` 兼容，新增带 `imageHash` 的 5 参重载以支持同图去重、图片先行与后续主题文本合并、单条最多 9 图限制及待提交图片路径追踪 `pendingImagePaths()`。
  - `android/app/src/main/kotlin/com/campus/campus_prism/CalendarIntentSpec.kt`：实现日程参数规范转换，定时日程优先使用 `endAt`（默认 1 小时），全天日程按本地日期转换 UTC 零点起止边界，剥离占位地点与本地图片路径。
  - `android/app/src/main/kotlin/com/campus/campus_prism/LegacyRecordMapper.kt`：实现 Prism v0.1/v0.2/v0.3 与旧版 `QQNoticeTodo` 字段兼容映射（`title`/`summary`/`rawContent`/`location`/`startTimeMillis`/`endTimeMillis`/`category`/`groupName`/`isCompleted`/`parseSource` 等）、标签归类、时间戳解析与 SHA-256 去重指纹生成。

- [x] **Android 平台适配层（不新增外部依赖与敏感权限）**
  - `android/app/src/main/kotlin/com/campus/campus_prism/NoticeMediaStore.kt`：仅从 `EXTRA_PICTURE`、`EXTRA_PICTURE_ICON`（API 31+）和 `EXTRA_MESSAGES`（`image/*` URI）提取附图；仅将 `largeIcon` 用于视觉相似度对比而不保存；压缩保存 JPEG 到私有目录 `filesDir/notice_images/`；提供沙箱路径校验 `isManagedPath`、引用计数安全删除 `deleteUnreferenced` 与孤儿文件清理 `cleanupOrphans`。
  - `android/app/src/main/kotlin/com/campus/campus_prism/LegacyStorageBridge.kt`：支持解析 Prism JSON、旧版待办/通知 JSON、单条记录或数组，以及通过 SAF 只读读取旧版 SQLite `.db` 文件（拷贝到 `cacheDir` 只读解析后立即删除临时文件）；提供预演计划 `planImport` 与去重统计。
  - `android/app/src/main/kotlin/com/campus/campus_prism/MainActivity.kt`：
    - `Store` 保持原有 `items(id, data)` 表结构完全兼容；`parse` 补充保存 `endAt` 与 `images`；`save` 与 `delete` 自动清理已移除或无引用的本地附图；`commitNoticeBatch` 实现 60 秒内延迟合并与图片占位回填。
    - 新增 MethodChannel：`calendar`（`Intent.ACTION_INSERT` + `CalendarContract.Events.CONTENT_URI`）、`importPreview`、`importCommit`、`pickImportFile`（`Intent.ACTION_OPEN_DOCUMENT`）。
    - `CampusListener` 先按目标群关键词匹配再提取附图，过滤头像并执行去重与延迟合并。
  - `android/app/src/main/AndroidManifest.xml`：确认未申请 `WRITE_CALENDAR` / `READ_CALENDAR` 或外部存储权限，仅在 `<queries>` 中补充日历插入 Intent 声明。

- [x] **Flutter UI 与数据层（保留原版 Prism UI）**
  - `lib/data.dart`：`Task` 新增向后兼容的 `images`、`endAt`、`timed` 属性；拆分 `buildAiRequestBody`（确保绝不包含 `images`）与 `calendarPayload`。
  - `lib/main.dart`：新增附图全屏预览状态 `previewIndex`、单图移除 `removeAttachment`、日历插入 `addToCalendar`、旧版导入交互 `openImport`/`previewPastedImport`/`pickImportFile`/`confirmImport`、列表卡片附图标识、`PopScope` 返回栈处理及中文 `PlatformException` 错误展示，设置页版本更新至 `0.3.0`。
  - `lib/panel.dart`：详情面板新增本地附图缩略图列表（带“仅本机保存 · 不上传”提示）、全屏缩放预览浮层 `imageOverlay`（支持缩放、翻页与单图移除）、“添加到日历”按钮、删除确认附图清理提示，以及设置页“旧版数据兼容导入”卡片与预演确认弹窗。

- [x] **自动化测试、版本号与文档（全模拟数据）**
  - `test/widget_test.dart`：保留原有用例，新增 AI/日历不含附图与旧版兼容单测、详情附图预览/全屏/移除/删除清理提示与系统日历插入 Widget 测试、设置页旧版数据导入预演/确认/文件选择 Widget 测试。
  - `smoke/CheckCampus.java`：新增头像过滤、图片先行合并与哈希去重、60 秒延迟合并判定、定时/全天日历 UTC 规范、旧版字段映射与指纹去重 JVM 断言。
  - `smoke/InboxTest.java`：补充模拟头像过滤与 60 秒延迟合并附图的空白一次性模拟器用例。
  - `pubspec.yaml` 更新为 `0.3.0+3`，`pack/build.gradle.kts` 更新为 `versionCode=3`、`versionName="0.3.0"`，同步更新 `README.md`。

## 测试与构建状态

> 说明：按指令仅使用项目内文件读写完成代码、测试与文档编写，未在本会话中执行命令行测试、APK 打包或任何设备/模拟器 `adb` 操作，由用户在本机环境执行构建与验收。

### 待用户本地执行的验收步骤

1. **Flutter 静态检查与单测/Widget 测试**
   ```powershell
   D:\codex\flutter\bin\flutter.bat analyze
   D:\codex\flutter\bin\flutter.bat test
   ```
2. **JVM 核心规则与逻辑测试（`smoke/CheckCampus.java`）**
   - 使用 JBR 21 与 Kotlin 2.0.21 编译纯 Kotlin 源码（`NoticeAnalyzerResult.kt`、`RuleBasedAnalyzer.kt`、`NoticeInbox.kt`、`NoticeAttachmentFilter.kt`、`CalendarIntentSpec.kt`、`LegacyRecordMapper.kt`）及 `smoke/CheckCampus.java` 并运行 `CheckCampus`，预期输出 `CheckCampus PASS (v0.3.0)`。
3. **测试 APK 构建（`preview.ps1` 流程）**
   - 配置 `D:\codex\flutter`、JBR 21（`JAVA_HOME`）、本地缓存 Gradle 8.11.1、`ZIG=D:\codex\zig-tools\ziglang\zig.exe` 与 `ANDROID_HOME`，运行 `./preview.ps1`，检查输出 `pack/build/outputs/apk/release/CampusPreview-release.apk`。
4. **未完成 / 留待后续阶段事项**
   - 本会话未实际执行 `flutter test`、`CheckCampus` 与 `preview.ps1` 构建，需由用户本地运行验证并确认无环境/编译问题。
   - 若未来需要直接跨应用迁移，仍需遵守 Android 沙箱限制，推荐在旧版应用内先导出 JSON/DB 备份再通过本版本“旧版数据兼容导入”导入。
## 交付复核（2026-12-26）

接续开发会话后已完成测试及本地打包。修正旧版分类表误识别、关联通知合并、原文字段、重复导入、后台图片处理及预览测试。使用独立模拟器，未连接用户手机。

- Flutter 5 项通过，CheckCampus 通过，InboxTest 模拟通知通过。静态检查仅有 Material 导入弃用提示。
- 0.2.0 覆盖安装保留原记录。模拟原版 Room 数据库两条待办、两条通知，其中一条关联到待办，导入三条合并记录。再次预览新增零条、跳过三条。分类和完成状态正确。
- 验证附图缩略图、全屏预览和移除。Google 日历要求登录，改以测试接收器核对插入请求参数，没有写入日程。真实 QQ 推送、在线 AI 和真实备份未测。
- 使用 Flutter AOT、stage.py、Gradle 8.11.1 离线构建。APK v2 签名与前版一致，16 KB zipalign 检查通过。本地调试证书签名，仅供测试。
