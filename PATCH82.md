# Prism 0.8.2 质量补丁

版本号更新为 `0.8.2+11`（`versionCode=11`），沿用 0.8.1 包名与本机数据格式，无新增依赖，不自动上传监听通知，绝不上传本地附图，继续保持接口与模型隔离以及旧版配置兼容。

## 排查并修复的问题

1. **AI 失败原因被统一吞并、429 耗尽分类不一致**：
   - 0.8.1 中 `retryAi` 在第 3 次（最后一次）遇到 `429` 时会落入通用非 200 分支而非限流耗尽分支；`refineWithFallback` 捕获全部异常后仅提示单一的「AI 提炼请求失败」。
   - 新增结构化 `AiFailure`（继承 `FormatException` 以保持兼容）与 `classifyAiFailure`，精确区分：
     - **限流耗尽 / 超长 Retry-After**（区分共享额度繁忙与个人额度不足）；
     - **认证失败（401 / 403）**（不重试，区分共享凭据失效与个人密钥错误）；
     - **响应超时**（`TimeoutException`、`408`/`504`、连接超时）；
     - **网络连接失败**（DNS / Socket / TLS / HTTP 传输异常）；
     - **模型返回内容异常**（非 JSON、缺少 `choices`/`content`、字段缺失、非法编码或 4xx 异常响应）；
     - **共享凭据不可用 / 未配置密钥 / 非法 HTTPS 接口地址 / 服务端 5xx**。
   - 所有提示均为固定简洁中文文案，绝不拼接服务端响应体、异常详情或任何密钥/请求头。

2. **导航切换后回退提示被异步清空**：
   - 0.8.1 中 `sendAi` 针对多步骤/待处理通知执行 `popToRoot()` 后立即 `openDetail()` 并设置 `notice`，但前一个被关闭路由的 `routeFuture.then` 会在下一微任务把新路由上的 `notice` 清空。
   - 改为按路由序列号与路由栈绑定反馈归属（`_routeStack` + `_feedbackRouteId`），旧路由退出不再覆盖或清空新页面上的回退反馈。

3. **原文保留与离线完成体验补齐**：
   - 确认待办弹窗（`edit`）新增只读「通知原文（已保留，可离线核对）」区块；`parse` / `sendAi` / `refineWithFallback` / `saveTask` 全链路保留 `raw` 原文，AI 回退后用户可直接对照原文离线修改并保存待办。

4. **防重复提交与处理中状态清晰化**：
   - 按钮控件支持 `enabled` 禁用态；AI 提炼进行中（`aiBusy`）禁用提交、编辑、删除等冲突操作并显示「正在 AI 提炼，请稍候…」，文本框置为只读，杜绝连续点击导致的重复请求。

5. **共享 / 个人 / 本地模式展示与防误清个人凭据**：
   - 设置页与粘贴页清晰展示当前 AI 模式（`共享可用` / `已配置` / `仅本地规则` / `去配置` 及模型与隐私说明）。
   - 更换个人接口地址但留空 API Key 时直接拦截提示，既坚持接口隔离又不静默清空原密钥。
   - 已有个人密钥或输入未保存密钥时，点击「切换至共享 AI」先弹出扁平 Prism 确认卡片；确认切换时由 Android 端 `Personal.useShared` 将原 Keystore 加密密钥与接口/模型安全暂存（`savedCustom*`），停用共享转仅本地时亦予以保留，随时可通过「恢复暂存的个人配置」一键切回；仅点击「清除已保存密钥」或保存新密钥时清理暂存。

## 变更文件

- `lib/data.dart`：新增 `AiFailureKind`、`AiFailure`、`AiCaller`、`classifyAiFailure`，修复 `retryAi`/`parseAiResponseJson`/`endpointUri`/`refine`/`refineConfigured`/`refineWithFallback`。
- `lib/main.dart`：支持测试注入 `aiCaller`，修复路由栈反馈绑定、防重复提交、原文保留与版本显示 `0.8.2`。
- `lib/panel.dart`：新增扁平 Prism 反馈横幅、`edit` 原文只读核对区、禁用态按钮、共享/个人/本地模式卡片与切换确认弹窗。
- `android/app/src/main/kotlin/com/campus/campus_prism/Personal.kt`：切换共享模式时安全暂存 Keystore 加密个人凭据，新增 `hasSavedCustom`、`savedCustomModel`、`clearSavedCustom`、`restoreCustom`。
- `android/app/src/main/kotlin/com/campus/campus_prism/MainActivity.kt`：状态透出 `hasSavedCustom`/`savedCustomModel`（不含明文密钥），新增 `restoreCustom` 桥接方法，支持 `keepSavedCustom` 选项。
- `test/shared_test.dart`：在原有 3 项共享测试基础上新增 10 项全模拟单测与 Widget 测试（本文件共 13 项，全套共 39 项）。
- `pubspec.yaml`、`pack/build.gradle.kts`、`README.md`、`PATCH82.md`：版本升级为 `0.8.2+11` 并更新文档。

## 测试与限制说明

- **合成测试覆盖**：全套共 39 项 Flutter 测试（原有 29 项全部保留 + 新增 10 项模拟测试：6 项错误分类与防泄密单测、4 项 UI 交互与边缘场景 Widget 测试），均使用合成数据与本地 mock，不联网、不含真实密钥。

- 主机复验通过。Gemini Neon High 编写主要代码与测试，Codex 复核并修复停用共享后空白保存误删暂存配置的问题，调整 HTTP 客户端创建时机。Flutter 39/39 通过，静态分析仅 3 条既有弃用提示。见 acceptance/tests82.txt。
- API 37 独立模拟器，0.8.1 写入合成个人配置后覆盖升级到 0.8.2。手动取消再确认切换共享、停用、空白保存及恢复个人配置通过。使用 smoke/fixtures/shared82/InboxTest.java 在升级前写入合成数据、升级后校验密钥及模型、接口恢复，见 acceptance/upgrade82.txt。该测试会写入配置，仅在空白测试模拟器运行。
- release 使用原本机调试证书，apksigner 验证通过，版本码 11，不能直接降级覆盖安装原版 0.8.1。APK SHA-256 为 9A620BC1B2C35A104EC83B9E745C48E740E465AED65D9FF39B23BEA771AB4EF8。
- 共享包继承 0.8.1 的共享账户，持有人可提取凭据，不建议公开分发。源码不含共享凭据。未请求线上智谱服务，未测真实配额、真机、真实 QQ。本轮未重新实测提醒和后台投递。
