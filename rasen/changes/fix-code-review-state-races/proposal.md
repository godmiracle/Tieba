## Why

当前代码审查确认多个 `@MainActor` 异步模型只在部分路径检查请求代次或输入上下文。重复登录会覆盖 checked continuation，旧刷新/分页响应可能写回新条件，缺少服务端 ID 的消息无法稳定去重，而历史快照丢失 `forumID` 会削弱账户收藏操作；现在修复可先建立可由确定性测试证明的状态与数据完整性边界。

## What Changes

- 为官方登录建立单飞策略；重复入口不会启动第二个 WebKit 流程，也不会覆盖或遗留已有 continuation。
- 为热榜、推荐流、贴吧主题列表和原生详情的刷新/加载补齐请求代次或并发保护；主题、分页和详情只接受当前请求的结果。
- 为热榜、推荐流、贴吧主题列表和原生详情在已有内容刷新失败时保留旧内容，并提供明确的刷新错误与重试入口；不得清空旧内容或把失败标成成功。
- 让搜索分页绑定最近一次提交的模式、贴吧名和关键词；编辑条件或提交新条件后，旧分页结果不得追加。
- 让缺少服务端 ID 的账户消息使用不依赖 `page`/`index` 的稳定回退身份，使分页重叠和排序移动仍可去重。
- 将 `forumID` 写入本地浏览记录快照；读取缺少该字段的旧快照时按 `nil` 兼容，不破坏既有历史记录。
- 增补重复登录、交错刷新、条件变更分页、已有内容刷新失败、消息重叠去重和历史 `forumID` 的确定性测试，并列出构建、测试、静态检查与严格 Rasen 校验命令。

### Scope boundaries

- 本 change 只覆盖当前源码可确认的状态、并发、请求上下文和本地数据完整性问题；不重写网络层、WebKit 登录协议或帖子详情数据层。
- 官方登录真实 iOS 校验、真实匿名接口 smoke、真实账户/网络内容和真机 UI 手势闭环不是完成条件；fixture、构建成功或 HTTP 成功不得替代这些验收。
- `ThreadWebView` 退役清理和原生详情分页规格漂移单独审查，不纳入本 change，除非实现阶段证明其为上述修复的直接必要条件。

## Capabilities

### New Capabilities

- `account-login-concurrency`: 一次只允许一个可完成的官方登录尝试，重复触发不会让任何调用永久等待。
- `request-state-integrity`: 内容刷新、主题切换和分页只提交当前请求代次的结果；已有内容刷新失败时保留内容并提供可理解的重试状态。
- `search-pagination-context`: 搜索分页只能追加到与最近一次提交相同的模式、贴吧名和关键词结果集。
- `authenticated-message-identity`: 账户消息在缺少服务端 ID 时仍使用跨页、跨排序稳定的回退身份。
- `browsing-history-forum-context`: 本地浏览记录持久化重新打开帖子所需的 `forumID`，并兼容旧快照。

### Modified Capabilities

- 无。现有热门流和原生阅读规格已经要求刷新失败保留内容并提供恢复路径；本 change 将其落实为状态/身份契约并覆盖遗漏的竞态边界，不改变匿名访问、登录安全边界或阅读路线。

## Impact

- 主要代码范围：`Tieba/Features/Account/AccountLoginModel.swift`、`Tieba/Features/Account/AccountOfficialLoginView.swift`、`Tieba/Features/HotFeed/HotFeedModel.swift`、`Tieba/Features/HotFeed/RecommendedPostFeedModel.swift`、`Tieba/Features/HotFeed/HotFeedView.swift`、`Tieba/Features/ForumThreads/ForumThreadsView.swift`、`Tieba/Features/Search/SearchView.swift`、`Tieba/Features/ThreadReading/NativeThreadDetailModel.swift` 与相关视图。
- 数据完整性范围：`Tieba/Data/Account/AuthenticatedTiebaClient.swift`、`Tieba/Features/Account/AuthenticatedAccountStateModels.swift`、`Tieba/Features/ProfileLibrary/LocalProfileLibrary.swift`。
- 测试范围：`TiebaTests/TiebaTests.swift`、`TiebaTests/AccountLoginTests.swift`，必要时扩展现有 deferred/fake services；不新增生产依赖，不改变账户材料边界或本地存储键名。
