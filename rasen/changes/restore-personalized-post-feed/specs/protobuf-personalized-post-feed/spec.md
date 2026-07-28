## ADDED Requirements

### Requirement: 经过真实验证的 protobuf 推荐帖子请求
系统 SHALL 仅在 iOS 项目请求构造器的真实匿名探针成功后，请求个性推荐帖子。该请求 SHALL 使用经探针确认的 `https://tiebac.baidu.com/c/f/excellent/personalized?cmd=309264` 路径、protobuf multipart `data` 消息和经验证字段集合；不得携带 Cookie、BDUSS、STOKEN、账户令牌、Android 身份字段或未验证的签名。

#### Scenario: 首次探针成功
- **WHEN** 实施者以项目拥有的匿名安装标识发送 `load_type=1`、`pn=1` 的 protobuf 请求，且 HTTP 成功、`PersonalizedResponse.error.errorno` 为零并存在至少一条可恢复 `thread_list` 条目
- **THEN** 系统将该请求字段集合、响应结构和脱敏结果记录在 change work directory，并允许生产推荐流使用同一构造器

#### Scenario: 探针被拒绝或协议不匹配
- **WHEN** 探针返回 `110001`、鉴权/挑战、非成功 HTTP、protobuf 解码失败、顶层错误或需要禁止的账户/Android 身份材料
- **THEN** 系统 SHALL 不启用真实推荐帖子流，并保持专属失败状态而不显示热榜或推荐贴吧作为替代

### Requirement: 个性推荐响应映射
系统 SHALL 将已验证 `PersonalizedResponse.data.thread_list` 中的每个可恢复 `ThreadInfo` 映射为 `ThreadSummary`。映射 SHALL 至少使用正 ID、标题或首帖文本、吧名、作者、回复数、创建时间和可用赞数；可选头像缺失时 SHALL 使用空头像，单条不可恢复数据 SHALL 被跳过。

#### Scenario: 推荐响应包含可恢复与损坏条目
- **WHEN** 顶层 protobuf 响应成功且列表同时包含有效帖子、缺少 ID 的条目和没有标题/首帖文本的条目
- **THEN** 系统仅展示有效帖子，且不会因损坏条目使整页失败

#### Scenario: 顶层业务错误
- **WHEN** `PersonalizedResponse.error.errorno` 非零
- **THEN** 系统 SHALL 抛出包含服务码和安全错误信息的读取错误，并展示可重试失败态

#### Scenario: 成功响应无可恢复帖子
- **WHEN** 顶层响应成功但没有任一 `ThreadInfo` 可映射
- **THEN** 系统 SHALL 展示推荐空态，而不是伪造帖子或将该响应当作协议成功内容

### Requirement: 推荐帖子刷新和分页
系统 SHALL 使用独立推荐页状态管理首次加载、刷新和分页。首次加载与刷新 SHALL 请求 `load_type=1,pn=1`；追加 SHALL 请求 `load_type=2,pn=nextPage`，仅在探针确认可继续且不存在并发请求时执行。

#### Scenario: 刷新推荐帖子
- **WHEN** 用户对已有推荐帖子执行刷新且第一页返回可恢复帖子
- **THEN** 系统以新第一页替换旧列表、重置页码与去重集合并结束刷新状态

#### Scenario: 追加失败或重复
- **WHEN** 下一页请求失败或返回已显示的帖子 ID
- **THEN** 系统 SHALL 保留现有列表、仅呈现追加错误，并且不重复显示已有帖子

#### Scenario: 继续下滑加载下一页
- **WHEN** 用户在存在下一页的推荐帖子列表中继续下滑至接近末尾
- **THEN** 系统 SHALL 自动触发一次受并发保护的 `load_type=2` 下一页请求；加载中、刷新中、已无下一页或追加失败时不得重复请求。追加失败后，系统 SHALL 仅在用户选择重试后清除该失败并重新请求；系统保留手动“加载更多”与重试入口。

#### Scenario: 刷新与追加互斥
- **WHEN** 推荐流正在追加下一页且用户发起刷新，或正在刷新且列表接近末尾
- **THEN** 系统 SHALL 忽略相反方向的请求，直到当前请求完成，以避免旧分页结果追加到已刷新列表
