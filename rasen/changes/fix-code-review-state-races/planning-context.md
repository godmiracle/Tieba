# Planning Context

## User intent

用户要求："帮我进行修复"。上下文是上一轮对 Tieba 项目的只读 code review；本 change 负责把已确认的高优先级代码问题修复并完成验证，不把真实登录可行性或真实网络验收伪装成已完成。

## Confirmed findings to investigate and repair

1. `AccountLoginModel.startLogin()` 没有进行中的登录保护；`AccountOfficialLoginPresenter` 只保存一个 checked continuation，重复触发可能让前一次调用永久等待。入口包括原生详情和本地收藏页面。
2. `HotFeedModel.refresh()` 在多个 await 后无 request generation 检查，主题切换期间可能由旧刷新响应覆盖当前主题和帖子。
3. `SearchModel.loadMore()` 使用可编辑的实时 query/forumName，但编辑条件不会使旧 requestToken 失效，可能把新条件分页追加到旧结果。
4. `ForumThreadsModel.reload()` 缺少并发/代次保护，重复刷新可能由旧响应覆盖新响应。
5. 热榜、推荐流、原生详情等刷新失败且已有内容时，当前实现保留旧内容但缺少清晰的用户可见 refresh error/retry 语义；修复必须保留旧内容，不能误清空。
6. 账户消息无服务端 ID 时的 fallback ID 包含 page/index，分页重叠或排序移动时无法稳定去重。
7. 本地浏览记录快照没有保存 forumID，可能影响从历史详情进行账户收藏操作。

## Scope constraints

- 采用现有 SwiftUI + `@MainActor` 模型架构，修改范围尽量小，不重写数据层。
- 只修复代码能够确认的问题；官方登录真实 iOS 校验、真实匿名接口 smoke、真机 UI 行为仍作为未完成验收，不在本 change 中虚构完成。
- `ThreadWebView` 的退役清理与原生详情分页规格漂移需要单独审查；除非 planner 证明是本 change 的直接必要条件，不纳入本次实现。
- 必须补充针对并发、重复触发、条件变更后分页、已有内容刷新失败和消息去重的确定性测试。
- 必须运行项目构建、测试或可解释的环境阻断检查、`git diff --check` 与 `rasen validate --changes --strict`。

## Evidence already available

- Current worktree was clean before this change.
- `xcodebuild build` and `build-for-testing` for the iOS generic device target passed with signing disabled and SwiftProtobuf 1.38.1.
- The previous review identified exact source locations; planner must re-read current files before deciding scope.
