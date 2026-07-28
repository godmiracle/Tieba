## Why

首页“推荐”已按产品语义位于“热榜”之前，但当前仅以“推荐帖子暂不可用”占位。此前探针只提交 `load_type` 与 `pn` 的表单，遗漏了 TiebaLite 实际采用的 protobuf 协议、`cmd=309264` 和完整请求消息，因而得到 `110001`，没有验证真实可用的帖子通道。

## What Changes

- 新增基于已验证 protobuf 契约的个性推荐帖子请求、响应解码和 `ThreadSummary` 映射；首页默认“推荐”展示真实帖子，而非推荐贴吧或热榜替代内容。
- 使用 TiebaLite `4.0-dev` 的公开协议结构作为参考：`https://tiebac.baidu.com/c/f/excellent/personalized?cmd=309264`、multipart `data` protobuf 与 `PersonalizedRequest` / `PersonalizedResponse` 的字段编号；实现前先在 iOS 项目契约下执行真实探针。
- 引入项目拥有的本地匿名安装标识边界：只生成/持久化本地匿名请求所需的非账户标识；不读取、复制或要求 TiebaLite、Android 或用户账户的 Cookie、BDUSS、STOKEN、client token、IMEI、OAID 或签名。
- 增加独立推荐流模型的首次加载、刷新、分页、去重、真实失败态，替换现有 `RecommendedPostsAvailabilityModel` / 不可用视图的主路径；热榜保持独立。
- 增加 protobuf fixture、请求/解码/模型测试与真机匿名 smoke 验收；协议探针未满足成功证据时，保留真实失败态且不宣称可用。

## Capabilities

### New Capabilities
- `protobuf-personalized-post-feed`: iOS 可验证的 protobuf 个性推荐请求、响应页、帖子映射与分页边界。
- `anonymous-installation-identity`: 仅用于匿名只读请求的项目本地安装标识生命周期与敏感账户隔离。

### Modified Capabilities
- `recommended-post-home-section`: 首页推荐分段从“受限占位”变为独立的真实推荐帖子流，并保留失败语义。
- `app-navigation-shell`: 首页“推荐”默认分段的加载、内容、刷新、分页和错误呈现要求更新；热榜语义不变。

## Impact

- 预计影响 `TiebaMobileReadOnlyRequestBuilder`、`TiebaReadOnlyEndpoint/Serving/Client`、`TiebaReadOnlyResponseDecoder`、只读领域模型、`HotFeedView` 及其现有推荐受限模型、测试 fixture 和 `TiebaTests`。
- 依赖外部贴吧协议的真实探针；成功只证明该版本的本地匿名请求可读，不保证长期可用或服务端个性化稳定。
- 保持 PR #2 的“推荐优先、热榜独立”布局；不回退为 `forumrecommend` 卡片，不改变账户门控、热榜请求或原生详情路由。
