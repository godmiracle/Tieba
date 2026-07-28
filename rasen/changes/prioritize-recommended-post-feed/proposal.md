## Why

首页默认停在热榜，且“推荐”仍是推荐贴吧卡片，和用户期待的“推荐帖子优先、热榜也是帖子流”不一致。TiebaLite 的参考实现表明存在个性推荐帖子接口，但当前 iOS 项目没有已验证的匿名请求契约或响应解码，必须先以真实匿名只读证据确认可行性，不能把推荐贴吧伪装为推荐帖子。

## What Changes

- **BREAKING**：首页分段顺序改为“推荐、热榜”，冷启动默认选择“推荐”。
- 新增个性推荐帖子流：只在匿名请求契约和响应形态经实际验证后，展示可直接进入现有原生帖子详情的 `ThreadSummary` 列表。
- 保持热榜为独立的热门话题加热门帖子流，继续使用现有 `HotFeedModel`；不与推荐帖子混排。
- 为推荐帖子定义首次加载、下拉刷新、加载更多、空态、失败重试和无重复追加语义；接口不可用或协议不匹配时明确显示不可用状态，不回退为推荐贴吧。
- 将现有系统推荐贴吧从首页推荐分段迁出：本变更不删除其数据层或吧内下钻能力，但不再把它作为首页“推荐”的替代内容；其后续入口归属另行规划。
- 增加请求构造、解码、模型和 UI fixture/真机验收，且不复制 TiebaLite 的 Android 身份字段、账户令牌、签名、认证或私有实现。

## Capabilities

### New Capabilities
- `anonymous-personalized-post-feed`: 经验证的匿名个性推荐帖子请求、解码、分页与失败边界。
- `recommended-post-home-section`: 首页优先展示推荐帖子，并与热榜及已迁出的推荐贴吧语义隔离。

### Modified Capabilities
- `app-navigation-shell`: 首页默认内容分段与展示顺序从“热榜、推荐贴吧”改为“推荐帖子、热榜”。
- `anonymous-hot-feed`: 热榜在首页中变为第二分段，但其热门帖子、分类和刷新契约保持不变。

## Impact

- 预计影响 `TiebaMobileReadOnlyRequestBuilder`、`TiebaReadOnlyClient`、`TiebaReadOnlyResponseDecoder`、`ReadOnlyModels`、首页模型/视图、fixture 与单元/UI 测试。
- 新数据源须经真实匿名只读探针确认；若未通过，该外部验证门阻止将其声明为可交付的生产推荐流。
- 已打开 PR #1（`replan-tiebalite-navigation`）已交付首页/账户门控/原生详情路由；本变更以其合并后的代码为基线，在独立分支与 PR 中交付，不重写其账户门控或读帖数据层。
