# HANDOFF: fix-code-review-state-races — implementer-1

## 当前状态

- 已立即停止实现；没有回滚任何现有修改，没有启动 agents 或长时间命令。
- 当前 `git status --short`：
  - `M Tieba/Features/HotFeed/HotFeedModel.swift`
  - `M Tieba/Features/HotFeed/RecommendedPostFeedModel.swift`
  - `.rasen/` 和 `rasen/changes/fix-code-review-state-races/` 为未跟踪的 Rasen 状态/规划目录。
- `tasks.md` 未被本次会话勾选，Rasen apply 进度仍为 0/18。
- 本次未运行测试、构建、`git diff --check` 或 `rasen validate --changes --strict`。

## 已存在的 HotFeedModel 修改

文件：`/Users/v/XBP/Tieba/Tieba/Features/HotFeed/HotFeedModel.swift`

- 增加 `refreshError`，用于保存刷新失败文案。
- 增加 `requestGeneration`，并在初始加载、刷新、选题请求开始时推进代次。
- `refresh()` 在 `fetchTopics()` 和 `fetchThreads()` 返回后检查当前代次；旧响应不能覆盖主题、帖子或成功状态。
- 刷新失败时保留已有 `threads`，设置 `lastRefreshSucceeded = false` 和 `refreshError`；当前成功刷新清除错误。
- `selectTopic()` 抽出 `requestTopic()`，为选题请求增加代次和主题 ID 检查。
- `retry()` 能在已有内容但刷新失败时重新刷新；空内容路径使用代次参数加载初始内容。
- 空主题响应改为抛出 `TiebaAPIError.emptyTopics`，避免直接索引空数组。

## 已存在的 RecommendedPostFeedModel 修改

文件：`/Users/v/XBP/Tieba/Tieba/Features/HotFeed/RecommendedPostFeedModel.swift`

- 增加 `refreshError`。
- 初始加载的重试等待、首屏替换和分页请求增加 `requestGeneration` 检查。
- 刷新成功清除 `refreshError`；当前刷新失败保留已有帖子并设置错误，空内容仍进入失败态。
- `retry()` 在已有内容且有刷新错误时走刷新路径。
- 已有的刷新可使进行中的追加结果失效，当前代码通过代次检查丢弃旧追加响应。

## 已发现的潜在问题

- `RecommendedPostFeedModel.loadMore()` 的 `defer { isLoadingMore = false }` 没有检查捕获的 generation；旧分页晚返回时仍可能修改新请求的 loading 状态。应改为只在 generation 仍当前时清理。
- 两个模型虽然已有 `refreshError`，但 `HotFeedView.swift` 尚未显示“刷新失败但保留旧内容”的可见错误/重试入口；推荐流也同样没有对应刷新错误横幅。
- `HotFeedModel` 的当前 diff 没有补充对应确定性竞态测试；已有修改不能视为已验证。
- 现有 diff 尾部有一处多余空白行（在 `RecommendedPostFeedModel.swift` 的 `loadMore()` 末尾），应在后续 diff 检查中处理。
- 这些修改是在本会话开始前就存在的；不要用 reset/checkout 覆盖，先按当前工作树继续审查。

## 未完成模块

按 `/Users/v/XBP/Tieba/rasen/changes/fix-code-review-state-races/tasks.md`，以下均未完成：

1. `ForumThreadsModel`/`ForumThreadsView` 的刷新 generation、旧内容保留、错误和重试。
2. `NativeThreadDetailModel`/`NativeThreadDetailView` 的刷新/分页代次保护及可见刷新错误/重试；不得修改 `ThreadWebView`。
3. `AccountLoginModel` 与 `AccountOfficialLoginPresenter` 的模型级单飞、共享完成状态、成功/失败/取消/WebKit 启动失败清理。
4. `AccountLoginTests.swift` 中的并发登录和每条终止路径确定性测试。
5. `SearchModel` 已提交 mode/forumName/query 快照、旧分页失效和匹配上下文追加；对应 `TiebaTests.swift` 测试。
6. `AuthenticatedTiebaClient` 无服务端 ID 消息的稳定回退 ID；不能包含 page/index/排序位置。
7. `AuthenticatedAccountStateModels` 的消息合并去重测试，包括重叠页、移动排序、服务端 ID 和不同无 ID 消息。
8. `LocalThreadSnapshot` 的可选 `forumID` 持久化、旧快照兼容和混合格式测试；保留现有 storage key。
9. focused tests、项目 build/build-for-testing、`git diff --check`、`rasen validate --changes --strict` 及最终真实设备/网络验收边界记录。

## 下一步

1. 先读取 `planning-context.md`、`proposal.md`、`design.md`、`specs/request-state-integrity/spec.md`、`tasks.md`，然后保留并审查上述两份现有 diff。
2. 用 `apply_patch` 按模块完成剩余实现，优先修正推荐流旧请求 loading 清理和两个 HotFeed 可见刷新错误入口，再做 Forum/Native、登录、搜索、消息身份、历史兼容。
3. 每个模块补确定性交错测试后再勾选对应 task；最后只运行有界的 focused checks，再进行 diff 与严格 Rasen 校验。

返回标记：`HANDOFF`
