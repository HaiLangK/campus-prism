# 校园待办 Prism 0.5.0 验收记录

2026-12-27 · Android 本地测试发行版 · com.campus.campus_prism · versionCode 5

## 安装与返回上一版

使用同签名的 0.5.0 APK 直接覆盖安装。不要卸载或清除应用数据。原版 0.4.0 和源码归档均保留。系统拒绝了原包的 `install -r -d`，返回 INSTALL_FAILED_VERSION_DOWNGRADE。专用「0.4.0-回退版」由旧源码归档重建，仅把 pack/build.gradle.kts 的 versionCode 从 4 提到 5，显示版本仍为 0.4.0。需要回退时用该包覆盖，恢复新版时再用 0.5.0 覆盖。模拟器已通过两次同码替换，厂商安装器可能限制同码安装。若被拒绝，请保留已装版本。回退保留当前数据库，不会撤销已经发生的数据修改。

## 先复查旧版，再升级

仅使用一次性 Medium_Phone_API_37.0 模拟器 emulator-5584，合成记录与图片。未连接真机、读取真实 QQ 消息或调用付费 AI。默认测试分辨率 720×1600，密度 280 dpi。以下截图与简要日志随源码存放在 acceptance/。

| 场景 | 观察结果 |
| --- | --- |
| 修改代码前的基线 | 0.3.0 写入合成记录后以 install -r 覆盖原版 0.4.0，详情和附图保留。[旧版](acceptance/before.png) · [种子](acceptance/seed.txt) |
| 0.4.0 和 0.5.0 通知 | 授予模拟器监听权限，dumpsys 确认服务绑定。通过同签名 instrumentation 直接向监听回调注入合成 StatusBarNotification，群过滤、头像排除、重复投递、闲聊待确认、队列与跨 6 秒补图合并通过。[旧版](acceptance/base.txt) · [新版](acceptance/inbox5.txt) · [状态](acceptance/settingsFinal5.png)。日志中的 v0.4.0 为原测试名，不代表被测包版本。未覆盖真实 QQ 到系统再到回调的完整链路。 |
| 两版提醒 | 授权通知后创建 18 秒后到期、提前量为零的任务及立即完成的对照任务。系统 RTC_WAKEUP 非精确闹钟触发，通知栏可见，点击打开正确详情。两轮有效提醒共 2 条记录，对照为 0。旧版 UTC 01:12:46.529 到期，约 01:13:00 观察到，新版 01:23:48.014 到期，至 01:24:02 已观察到。约 2 秒轮询，不能保证准点。[旧版](acceptance/alarm4.png) · [新版](acceptance/alarm5.png) · [详情](acceptance/detail5.png) |
| 升级与回退 | 旧版增加 1,000 条合成任务后显示 1,003 条未完成，覆盖至新版计数一致。提醒测试后新版 → 专用回退版 → 新版均显示 1,004 条。[旧版长列表](acceptance/long4.png) · [回退](acceptance/back4.png) · [恢复](acceptance/return5.png) |
| 异常恢复 | 手工构造过期待处理批次及损坏 JSON 行，模拟进程中断后的持久状态。恢复后队列清空，新增记录仅一次，1,000 条任务仍在，坏行跳过并原样保留。[查询结果](acceptance/check.txt) 按顺序为剩余队列、恢复数、批量任务、坏行、有效提醒、已完成任务提醒。未在写入途中实际断电。 |
| 布局 | [正常浅色](acceptance/return5.png) · [正常深色](acceptance/dark5.png) · [小屏浅色](acceptance/lightSmall5.png) · [小屏深色](acceptance/compact5.png)。小屏 640×1280、320 dpi，即 320×640 dp，字体 140%。检查页面未见溢出，小屏使用短标签，首条记录位置较低，需要滚动查看更多。 |

## 本轮实现与性能

- 保留 vendor/prism_ui 原版导航、开关、ElasticPress 跟手反馈和子页过渡。列表改用留白、细分隔线和状态色点，去除分段控件和日期行的嵌套玻璃，简化输入框和按钮轮廓。窄屏允许元数据换行。
- PageView.builder 和 SliverList.builder 按需构建。缓存排序、日期与日历标记，大快照超过 96,000 字符移到隔离线程解析。保存、删除、设置使用增量更新，串行同步避免旧返回覆盖新状态。完整刷新仍需读取全量快照，尚未实现数据库分页。
- 合并 100 ms 内的原生刷新信号，后台推迟界面读取。将闹钟全量协调从每次读取移至首次加载和启动、更新等恢复时机。触发前复核任务与权限、渠道，发送成功后再记账。调度失败保留本地修改。按群替换延迟任务，队列出队和写入同一事务，限制去重表清理频率。保留 SQLite v2、偏好及附图存储。
- dumpsys meminfo 单次 TOTAL PSS 样本，1,003 条未完成时旧版 327,086 KB，新版 103,201 KB，回退再升级后 1,004 条时 106,253 KB。启动后采样时机和缓存状态有差异，仅作观察，不据此推算固定节省比例。未测实际耗电、帧率、长时 Doze、整机重启和厂商后台策略。
- 连续覆盖后立即强停并拉起，曾有一次约 61 秒停在启动画面，重启应用恢复，原因未确定。随后每次强停等待 1 秒再 am start -W，三次冷启动 TotalTime 为 767、739、709 ms，未复现。仍需关注快速重装后的首次启动。

## 验证与复现

1. 工具版本及构建步骤见 README.md。本次使用 Flutter release AOT、stage.py、Gradle 8.11.1 离线 assembleRelease。minSdk 26，targetSdk 35，包含 arm64-v8a、armeabi-v7a、x86_64。使用本地 Android debug 签名，仅供测试。源码不含签名私钥，其他机器新生成的密钥无法直接覆盖。
2. `flutter test --no-pub` [14/14 通过](acceptance/full.txt)，含增量更新及 300 条任务小屏深浅色滚动测试。`flutter analyze --no-pub` 无错误、警告，3 条 material.dart 图标导入弃用提示，涉及 main.dart、delta_test.dart 和 widget_test.dart。构建后 `java -cp "pack/build/tmp/kotlin-classes/release;pack/stage/deps/kotlin-stdlib-2.0.21.jar" smoke/CheckCampus.java` 通过。
3. 仅在空白一次性模拟器上复现。安装同签名应用后，使用 `adb -s emulator-5584 shell cmd notification allow_listener com.campus.campus_prism/.CampusListener` 和 `adb -s emulator-5584 shell pm grant com.campus.campus_prism android.permission.POST_NOTIFICATIONS`。运行 smoke/run.ps1。专项测试分别复制 smoke 到独立临时目录，用 fixtures 下对应 InboxTest.java 覆盖副本入口后运行。load 写入千条任务，alarm 写入提醒，recovery 注入异常，重启应用后 check 查询。切勿对个人数据运行。
4. apksigner 验证 v2 签名，证书 SHA-256 三包一致 `5521080a53bd43d79e477fd6015bc30e6b904442e0c24bc50ff712a1bed9f3ec`。新版通过 `zipalign -c -P 16 4`。

| APK | SHA-256 |
| --- | --- |
| 校园待办-Prism-0.5.0.apk | 2aeb63a3b4b1adac2e5514fa783340e39b0b39cc25234e27adafd23b8a5efafa |
| 校园待办-Prism-0.4.0-回退版.apk | d64f8d4ec8dfba6fe8788651ad8ebc38612250d6e9bab852ea9431645c0e58e3 |
| 校园待办-Prism-0.4.0.apk | 37288cfdac43d0c44e61a457e63842af6dcd9c5c359028eff1d14f77ccfed504 |
