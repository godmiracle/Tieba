## 1. 协议探针与匿名身份验证门

- [x] 1.1 在不修改首页成功状态前，扩展仅调试/测试可调用的项目请求构造器探针：目标为 `POST https://tiebac.baidu.com/c/f/excellent/personalized?cmd=309264`，`x_bd_data_type=protobuf` 与 multipart `data`；按 `PersonalizedRequest(data=1)` / `PersonalizedRequestData` 的已知字段编号编码 `load_type=1`、`pn=1` 及设计文档列出的常量字段。验收：探针复用未来生产构造器，且不使用 form-only 请求。
- [x] 1.2 实现并注入 `AnonymousInstallationIdentityProviding`，仅提供项目本地随机、可重置的非账户安装值；验收：请求、测试和重装/重置路径均不读取 Cookie、BDUSS、STOKEN、client token、IMEI、OAID 或浏览器/账户存储。
- [x] 1.3 使用真实 iPhone 对 1.1 的 protobuf 请求完成匿名探针，脱敏记录 URL/命令、字段名、HTTP/内容类型、protobuf解析、`errorno`、可恢复条目数量和第二页观察至 `work/research/`。验收：仅在 HTTP 2xx、`errorno=0`、至少一条可映射帖子且未要求禁止材料时通过；否则记录失败并保留不可用 UI，不进行成功流接线。状态：2026-07-29 已在 iPhone Air 完成 V12 对齐匿名探针；refresh `(1,1)` 11 条、load-more `(2,2)` 12 条可恢复帖子，`errorno=0`；证据见 `work/research/personalized-protobuf-anonymous-probe.md`。

## 2. 推荐 protobuf 数据层

- [x] 2.1 在 1.3 通过后，向 `TiebaReadOnlyEndpoint`、`TiebaReadOnlyServing`、`URLSessionTiebaReadOnlyClient` 和 mock 增加独立的 `PersonalizedPostPageRequest` / `TiebaPersonalizedPostPage`。验收：热榜服务和其请求契约未变化。
- [x] 2.2 以 SwiftProtobuf 添加最小 `PersonalizedResponse` / data / metadata 消息，并复用或最小扩展 `TBProtoThreadInfo` 解码已验证的字段（必要时含 `agree_num=124`）。验收：顶层 `error`、`thread_list=2`、单条损坏和零可恢复数据有确定处理，不引入完整 Android proto 移植。
- [x] 2.3 将可恢复 `ThreadInfo` 映射为 `ThreadSummary`：ID、标题/首帖文本、摘要、吧名、作者、回复、赞和时间；验收：头像仅在真实响应证明字段可用时映射，不能推测的字段使用现有安全默认值。

## 3. 推荐流与首页迁移

- [x] 3.1 新增 `RecommendedPostFeedModel`，实现首次/刷新 `load_type=1,pn=1`、追加 `load_type=2,pn=nextPage`、去重、并发保护、空态和追加失败保留内容。验收：继续加载仅遵循 1.3 确认的分页规则；未确认则不无限请求。
- [x] 3.2 用推荐帖子列表、加载、空态和错误态取代 `RecommendedPostsAvailabilityModel` / `RecommendedPostsUnavailableView` 的主入口，并保持推荐默认、热榜第二且独立。验收：失败时不出现推荐贴吧卡片或热榜帖子。
- [x] 3.3 使推荐帖子复用 `ThreadRow` 风格并导航到 `NativeThreadDetailView`。验收：fixture 点击推荐帖子出现 `native-thread-detail`，且没有 `web-reading-surface`。
- [x] 3.4 在推荐列表接近末尾时自动触发受并发保护的下一页加载，并保留手动加载、失败重试与无更多状态。验收：fixture 下滑前不展示第二页、继续下滑仅追加一次；追加失败后不自动重试，用户手动重试后才重新请求；刷新与追加互斥，已无更多时不再请求。

## 4. 自动化与真机验收

- [x] 4.1 添加确定性 protobuf 请求/响应 fixture 与单元测试。验收：覆盖 URL/`cmd`/multipart data、禁止身份材料、顶层错误、部分坏条目、映射、刷新替换、分页去重及追加失败保留。
- [x] 4.2 更新 Debug UI fixture，覆盖默认推荐成功列表、刷新/追加、推荐失败态、热榜隔离与原生详情。验收：UI fixture 不依赖真实服务或账户。
- [ ] 4.3 在 iPhone Air 执行 fixture UI 测试和真实匿名 smoke：启动默认推荐、刷新、按已验证规则加载更多、打开一条推荐帖子并切换热榜。验收：记录真实结果；若协议门失败，记录失败证据并只验收真实失败态，不将该变更标为“推荐帖子已恢复”。状态：2026-08-01 推荐分页/原生详情 focused XCUITest 在 iPhone Air 1/1 通过；匿名接口 smoke 的历史证据仍为 2026-07-29（refresh 11 条、load-more 12 条），本轮直接 smoke 受 CoreSimulatorService / simdiskimaged 阻断，热榜切换未在该 focused 用例中复测。
- [ ] 4.4 执行相关 build、单元/UI 测试、静态检查、`rasen validate --strict` 与 `git diff --check`。验收：仅提交本变更文件；不修改账户门控、原生详情实现或热榜请求语义。状态：`swiftc -frontend -parse`、`git diff --check`、两个严格规格校验和 focused XCUITest 通过；独立 iPhoneOS build、全量测试及当前匿名 smoke 受 CoreSimulatorService / simdiskimaged 阻断。
