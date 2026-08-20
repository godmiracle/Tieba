## Why

当前搜索页把“搜索贴吧”实现为精确吧信息查询，把“搜索帖子”实现为必须指定贴吧的吧内查询，无法覆盖官方移动端搜索中的精确贴吧、相关贴吧和跨吧帖子结果。真实接口返回结构也与现有解码器不一致，导致 Fixture 测试通过不能证明手工搜索可用。

现在需要在保留现有帖子/贴吧详情导航和已提交查询分页边界的前提下，把搜索能力调整为官方风格的综合搜索，并用真实接口形态和确定性测试闭合这条链路。

## What Changes

- 新增匿名搜索贴吧接口适配，支持精确贴吧和模糊相关贴吧结果。
- 新增匿名跨吧帖子搜索接口适配，支持全吧搜索和可选当前贴吧范围。
- 将搜索结果拆分为综合、贴吧、帖子三个范围；综合范围同时展示贴吧区块和帖子区块。
- 更新搜索领域模型和 JSON 解码，保留贴吧、帖子、作者、时间、吧 ID、主题 ID 和楼层 ID 等导航所需字段。
- 重做搜索页输入栏和范围切换，增加清除、取消、关键词高亮、分区加载/空态/错误态和分页入口。
- 从首页进入搜索默认综合；从贴吧详情进入搜索默认当前贴吧内帖子搜索。
- 保留现有原生贴吧主题列表和原生帖子详情导航，不在本变更中伪造匿名“关注”写操作。
- 为接口解码、提交快照、重复提交、分页隔离、综合结果和真机 UI 入口补充测试。

## Capabilities

### New Capabilities

- `official-style-search`: 提供精确贴吧、相关贴吧、跨吧帖子和综合搜索结果，以及对应的输入、分页、错误和导航行为。

### Modified Capabilities

- 无。

## Impact

- 代码：`Tieba/Features/Search/SearchView.swift`、`Tieba/Domain/ReadOnlyModels.swift`、`Tieba/Data/TiebaReadOnlyClient.swift`、`Tieba/Data/TiebaMobileReadOnlyRequestBuilder.swift`、`Tieba/Data/TiebaReadOnlyResponseDecoder.swift`。
- 测试：`TiebaTests/TiebaTests.swift`、`TiebaUITests/TiebaUITests.swift`，必要时扩展 `Tieba/UITestingFixture.swift`。
- 网络：继续使用匿名只读请求；新增官方移动端搜索 JSON 路由适配，不保存账户材料，不引入新依赖。
- 不改变登录、账户关注写操作、帖子详情内容加载和首页推荐流。
