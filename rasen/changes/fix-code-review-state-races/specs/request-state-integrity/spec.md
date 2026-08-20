## ADDED Requirements

### Requirement: Content requests commit only current state
热榜、推荐流、贴吧主题列表和原生详情模型 MUST 为会改变内容、主题或分页状态的刷新/加载操作分配可验证的请求代次或等价 token，并且只提交仍属于当前代次、当前主题和当前输入上下文的结果。

#### Scenario: Older refresh finishes after a newer refresh
- **WHEN** a newer refresh starts before an older refresh completes and the older response arrives last
- **THEN** the older response MUST NOT replace the newer content, theme, pagination cursor, loading state, or success state

#### Scenario: Topic or detail context changes while a request is pending
- **WHEN** the user changes the selected topic or detail context before a prior request completes
- **THEN** the prior request result MUST be ignored for the new context

#### Scenario: Refresh fails while existing content is available
- **WHEN** the current refresh request fails after the model already has content
- **THEN** the model MUST retain the existing content, expose an explicit refresh error, and expose a retry path without marking the refresh successful

#### Scenario: A stale failure arrives after a current success
- **WHEN** a current request succeeds and an older request later fails
- **THEN** the older failure MUST NOT clear the successful content or replace the current error state

### Requirement: Official login is single-flight and completion-safe
官方登录入口 MUST 在同一时刻只运行一个可完成的 WebKit 登录流程。重复触发 MUST NOT 启动第二个流程、覆盖已有 continuation 或使任一等待调用永久等待；成功、失败、取消和启动异常 MUST 终结并清理该次进行中的登录状态。

#### Scenario: Two login entries trigger concurrently
- **WHEN**原生详情和本地收藏等两个入口在同一登录流程进行中触发登录
- **THEN**系统 MUST 只启动一个 WebKit 流程，并让两个调用获得同一最终完成结果或同一明确的进行中结果

#### Scenario: A repeated trigger occurs while login is pending
- **WHEN**同一入口重复触发登录且已有登录 continuation 正在等待
- **THEN**系统 MUST 保留原等待者的完成路径，不得覆盖 continuation，也不得创建第二个 WebKit 流程

#### Scenario: Login completes through every terminal path
- **WHEN**登录成功、失败、取消或 WebKit 流程启动异常中的任一路径发生
- **THEN**所有相关等待调用 MUST 结束，进行中状态 MUST 被清理，后续新的登录尝试 MUST 能够重新开始

### Requirement: Search pagination is bound to the last submitted context
搜索结果集 MUST 保存最近一次提交的模式、贴吧名和关键词作为不可变分页上下文；`loadMore()` MUST 只为该上下文及其有效 request token 追加结果，编辑条件或提交新条件 MUST 使旧分页结果失效。

#### Scenario: Search fields are edited before pagination
- **WHEN**用户编辑模式、贴吧名或关键词但尚未提交新搜索，并且旧结果仍可分页
- **THEN**分页 MUST 继续绑定旧的已提交上下文，不能读取编辑中的字段拼接出混合结果

#### Scenario: A new search is submitted while old pagination is pending
- **WHEN**用户提交新模式、贴吧名或关键词，旧分页请求随后返回
- **THEN**旧分页响应 MUST NOT 追加到新结果集，新结果集 MUST 使用新的上下文和 request token

#### Scenario: Pagination response matches the current context
- **WHEN**分页响应返回且其模式、贴吧名、关键词和 request token 都匹配最近一次提交
- **THEN**系统 MUST 只将该响应追加到对应结果集，并更新该结果集的分页状态

### Requirement: Account messages have stable cross-page identities
账户消息 MUST 优先使用服务端 ID 作为身份；缺少服务端 ID 时，系统 MUST 使用不依赖 `page`、数组 `index` 或排序位置的稳定消息字段构造回退身份，以便跨页合并和排序变化仍能确定性去重。

#### Scenario: A message has a server-provided ID
- **WHEN**账户消息包含服务端 ID
- **THEN**去重身份 MUST 使用该服务端 ID，不能因为页码或数组位置变化而改变

#### Scenario: A message has no server-provided ID
- **WHEN**账户消息没有服务端 ID，且同一消息在不同页或不同排序位置返回
- **THEN**两次返回 MUST 产生相同的回退身份并只保留一条逻辑消息

#### Scenario: Overlapping pages contain distinct messages
- **WHEN**相邻分页有重叠消息且也包含新的不同消息
- **THEN**系统 MUST 去除重叠消息，同时保留所有身份不同的新消息

### Requirement: Browsing history snapshots preserve forum context compatibly
新写入的本地浏览记录快照 MUST 保存重新打开帖子所需的 `forumID`；读取缺少 `forumID` 的旧快照时 MUST 将其解释为 `nil`，并保留其余可解码历史字段和记录，不得因旧格式导致读取失败。

#### Scenario: A new history record is persisted
- **WHEN**保存一条带有论坛上下文的浏览记录
- **THEN**快照 MUST 包含对应的 `forumID`，并在重新读取时还原该值

#### Scenario: An old snapshot has no forumID field
- **WHEN**读取保存于本 change 之前且缺少 `forumID` 的历史快照
- **THEN**解码 MUST 成功，将 `forumID` 设为 `nil`，并保留其他历史记录数据

#### Scenario: History records are mixed across formats
- **WHEN**本地数据同时包含带 `forumID` 和不带 `forumID` 的快照
- **THEN**系统 MUST 分别正确还原新旧记录，不得删除旧记录或改变现有存储键名
