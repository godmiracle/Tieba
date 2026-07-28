# Planning Context

## User intent

重新规划当前 iOS Tieba 项目，参考 TiebaLite 的整体布局，并落实以下信息架构：

- 首页：热榜与系统推荐分开呈现；热榜是全站热度内容，推荐是系统推荐内容。
- 关注：登录后展示用户已关注贴吧的帖子。
- 消息：承载回复、@、赞和系统通知。
- 我的：包含已关注的吧、粉丝、会贴/个人发帖回复、收藏和浏览记录。

## Verified repository findings

- `Tieba/AppRootView.swift` 当前为“关注、发现、消息、我的”四 Tab；发现页接入热门流，其他三个主要为占位。
- `HotFeedView` 已支持热门话题与热门帖子；`RecommendedForumListView` 与 `ForumThreadsView` 已支持匿名推荐贴吧、吧内帖子。
- `NativeThreadDetailView` 和 `NativeThreadDetailModel` 已存在；另有 `restore-native-thread-content` 变更仍待真机真实正文验证及完整验证，不能与本变更耦合。
- `TiebaReadOnlyModels.swift` 已定义搜索请求与多个只读数据模型，但是否存在完整搜索 UI/可用请求链需在规划中核实。
- 当前项目不包含登录、账户关系、消息、收藏或浏览历史的持久化实现。

## Constraints

- 保持最小修改与现有 SwiftUI、Observation、Data/Domain/Features 分层。
- 本变更只规划和实施导航/信息架构以及当前可支持的匿名浏览能力；账户专属数据必须明确登录/接口依赖，不能伪造数据。
- 不修改或勾选 `restore-native-thread-content` 的未完成真机验收任务。
- TiebaLite 仅作产品信息架构与轻量内容优先体验的参考，不复制其源码。

## Planner findings

- `HotFeedView` 已有“热榜/推荐”分段控件，但其导航标题仍为“发现”；推荐分段当前仅展示系统推荐贴吧，并可继续进入 `ForumThreadsView`，因此可以在不新增匿名数据接口的前提下成为首页“推荐”分区。
- `app-navigation-shell` 和 `anonymous-hot-feed` 是仓库内既有基线规格，需以 delta spec 修改它们；账户门控与系统推荐首页分区为新增规格。
- `TiebaReadOnlyServing` 有搜索定义和实现，但当前没有搜索 UI；本变更不应把未规划的搜索入口纳入任务。
- 当前仅有 `PlaceholderTabView`，没有登录状态、关注关系、消息、收藏或浏览记录的数据/持久化实现；规划应明确这些入口的目标和未登录说明，而不是编造内容。
- 实施可以限制在 `AppRootView`、`HotFeedView`、占位/账户门控视图和既有测试；`RecommendedForumListView`、`ForumThreadsView` 与帖子详情链路均可复用，不需要新建账户或首页聚合数据层。
