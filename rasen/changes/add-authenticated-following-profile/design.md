## Context

`add-account-login-feasibility` 已建立专用 WebKit 登录容器、Keychain 账户会话和 `/c/s/login` 校验器；当前生产根视图已配置该链路，且其 `AccountSession` 只封装最小凭据。`AppRootView` 的“关注”是 `AccountGatedTabView`，“我的”是 `ProfileLibraryView` 的本机浏览记录，并在认证后显示账户资料和账户收藏。匿名 `TiebaReadOnlyServing`、`TiebaMobileReadOnlyRequestBuilder` 与 `URLSessionTiebaReadOnlyClient` 必须继续保持无 Cookie 的 ephemeral 边界。

本机 TiebaLite 源码已确认 Android 客户端的契约：`LoginPage` 完成登录只读取 `BDUSS` 和 `STOKEN`；`BDUSS_BFESS` 只在后续混合网页请求的 Cookie 组装中出现，不是登录完成条件。登录校验 `POST /c/s/login` 返回 `user.id/name/portrait` 和 `anti.tbs`，请求使用 `bdusstoken=BDUSS|`、V11 客户端版本和 `SortAndSignInterceptor` 的 `MD5(sortedRaw + "tiebaclient!!!")` 签名。当前账户资料为 `POST /c/u/user/profile`，包含 `stoken`、`tbs`、`uid`、`is_from_usercenter=1`、`need_post_count=1`、`page=1`、`pn=1`；已关注吧为 `POST /c/f/forum/like`，包含公共 `BDUSS`、`page_no`、`page_size`、当前 `uid`，且在查看自身时 `friend_uid/is_guest` 不发送。其关注吧响应含 `error_code/error_msg/has_more` 与 `forum_list.non-gconforum[]` 的 `id/name/avatar/slogan/level_*`。账户收藏使用 `POST /c/f/post/threadstore` 读取，使用 `POST /c/c/post/addstore` 和 `POST /c/c/post/rmstore` 添加/取消；添加数据为 `tid`/`pid`/`status` 数组，取消需要 `tid`/`fid`/`tbs`/`stoken`/`user_id`。

已在同一已解锁 iPhone 上完成无凭据恢复：应用校验结果为 `valid`，个人资料页显示服务器返回的 UID、显示名和关注/粉丝计数；关注页显示真实已关注贴吧列表。设备诊断仅记录结果类别，不保存或输出 Cookie、tbs 或请求响应原文。

## Goals / Non-Goals

**Goals:**
- 登录成功后，在“我的”显示只读的当前账号摘要，在“关注”显示已关注贴吧；两者均可刷新、重试并准确表达空态、网络失败和认证过期。
- 登录成功后，在“我的”显示账户收藏；列表可刷新/分页，详情页添加或取消收藏仅在服务器成功后更新。
- 将 `BDUSS`、`STOKEN`、登录校验得到的 `tbs`、当前 UID 限制在账户域，所有需要持久化的会话材料只存在 Keychain；SwiftUI、日志、fixture、错误文案与匿名模块只看经过脱敏的领域模型。
- 已关注吧选择复用 `ForumThreadsView → NativeThreadDetailView`；不复制匿名网络客户端，也不将会话注入它。
- 退出或账户请求明确失效后，同步清除账户资料、关注吧和账户收藏的内存状态；本机浏览记录保持不变。

**Non-Goals:**
- 关注/取关、发帖、回帖、签到、编辑个人资料、消息/通知、粉丝、会贴、上传及收藏之外的其它远程写操作。
- 复制 Android 的 device ID、IMEI、OAID、UA/签名伪装，或把完整 Android V12 公共请求实现迁入 iOS。
- 对未经真机验证的 endpoint、状态码、字段或 protobuf/form 编码宣称生产可用；不通过网页 DOM、URL 参数或 Cookie 值向 UI 暴露凭据。

## Decisions

### 1. 账户专用 client 以受控会话访问器为唯一入口

新增 `AuthenticatedTiebaServing`（或等价账户专用协议）以及独立 `AccountOnlyRequestBuilding`/ephemeral `URLSession`。它只能由 `AccountLoginModel` 或注入的 `AccountSessionAccessing` 获得当前已验证会话；禁止扩展 `TiebaReadOnlyServing`，禁止把 `AccountSession` 或 `URLSession` 传给首页、推荐、热榜、吧内帖子或原生读帖。

账户专用请求在每次 fetch 前确认登录模型仍为 `.authenticated`；请求返回明确认证拒绝时报告专用 `.expired`，由同一所有者清理 Keychain 与账户内存。网络/解析错误不能误清理有效会话。

替代方案是为匿名 client 加可选 Cookie 或在 View 中直接组装请求（拒绝：依赖图和 Cookie 隔离会失效）。

### 2. 登录校验扩展为受保护的账户上下文，而非让后续页面解析凭据

`/c/s/login` 成功结果将被账户域解析为最小 `AuthenticatedAccountContext`：当前 UID、显示名/头像候选及后续资料请求需要的 `tbs`。`tbs` 与 Cookie 同等敏感，必须只保留在 Keychain 中的会话封装内；UID/显示名/头像仅作为可清除的内存资料或经验证会话的非敏感元数据使用。账户页面通过模型输出 `AuthenticatedProfileSummary`、`FollowedForum`，不读取 `AccountSession.materials`。

实现前先为现有 validator 增加 fake JSON/transport 测试，确保只在 `error_code/errorno == 0` 且 UID、`tbs` 可用时建立可消费的账户上下文。真实 iOS 需要的额外普通字段、headers 和服务端成功/过期信号由一次受控真机只读请求验证；任何未确认结果都停在错误/待验证状态。

替代方案是从 WebView 解析资料页或直接从 Cookie 推导 UID/tbs（拒绝：不稳定、扩大网页数据读取范围）。

### 3. 分别建模资料、关注吧与收藏，内存所有权属于登录生命周期

`AuthenticatedProfileModel` 仅负责刷新当前账户资料；`FollowedForumsModel` 负责首屏、下拉刷新、下一页、去重和保留已有列表的分页失败；`AuthenticatedFavoritesModel` 负责收藏首屏、offset 分页、去重和添加/取消。三者在登录代次变化、logout 或 `.expired` 时由根级账户协调器重建或 `clear()`，不持久化到 UserDefaults/文件/匿名缓存。收藏操作先完成账户接口请求，成功后才修改内存集合；失败保留操作前状态。

个人资料显示 UID、用户名、头像以及服务器确实返回且有语义的计数；v1 不把 TiebaLite 的所有 profile 字段当作保证。关注吧的每项至少需要稳定 id/name，头像、slogan、等级只在解码成功时展示。响应缺少字段时显示降级行而非伪造零值。列表可选择 `TiebaRecommendedForum` 适配器以复用 `ForumThreadsView`，但适配不能把“推荐”或“已关注”语义混为一体。

### 4. 导航按认证状态切换，保留本机资料库

`AppRootView` 使用同一个 `AccountLoginModel` 构建账户资料、关注吧和收藏模型。“关注”在认证前/验证中/失效时保留 `AccountGatedTabView`；认证后展示关注吧列表。“我的”在认证后采用账户资料作为顶部分区，并继续嵌入账户收藏与本机浏览记录；认证前仍直接显示 `ProfileLibraryView`。退出只删除远端账户状态，不删除 `LocalProfileLibraryModel`。

“我的收藏”在认证后读取账户服务并进入账户收藏详情；未认证时显示官方登录入口，不回退到旧的本机收藏集合。本机资料库只保留浏览记录，避免把服务器收藏和设备缓存混为一谈。

关注吧行进入现有 `ForumThreadsView`，其请求仍是匿名公开吧内浏览，因而没有账户会话依赖；这条复用边界须在测试中断言。

### 5. 先在真实 iPhone 完成无凭据重开会话观察，再按资料、关注吧、收藏顺序建立适配结论

首个真机动作是在设备已解锁、用户不再次输入账号/密码/验证码的前提下重开官方登录页。观察默认 `WKWebsiteDataStore` 是否仍呈现已登录官方状态，以及候选材料是否能经既有最小 `/c/s/login` 校验成为 `.authenticated`；取消、重新打开和网络失败均不得清除该 WebKit 容器。观察记录只包含“官方状态保留/未保留”“应用校验成功/明确拒绝/网络或未知失败”这类结果类别，绝不记录 Cookie、`tbs`、请求体或响应原文。

仅在上述动作形成已认证上下文后，由用户在同一已解锁真机依次手动触发“刷新资料”“刷新关注吧”和“刷新收藏”，并在详情页执行一次收藏/取消收藏，以 `/c/u/user/profile`、`/c/f/forum/like`、`/c/f/post/threadstore`、`/c/c/post/addstore`、`/c/c/post/rmstore` 的顺序确认最小请求兼容性。记录的只有 HTTP/业务成功类别、可解析字段名称、空/分页/失效行为与无敏感响应摘要。若任一路由需要 Android 特有签名或返回未知数据，功能显示准确的“暂不可加载”，不会降级为抓网页或扩大会话/设备信息。

## Risks / Trade-offs

- [TiebaLite 的表单接口在 iOS 返回风控/字段不同] → 先保留 endpoint/field 为候选，使用 fake fixtures 交付结构，真机结果决定 production adapter。
- [资料 route 必须依赖 `tbs` 而既有 login validator 未保留它] → 先扩展受保护账户上下文与校验测试；不从 WebView 或 UI 旁路获取。
- [认证过期与网络失败难区分] → 只将已验证的明确认证拒绝映射 `.expired`；网络超时保留上次内存内容并显示重试。
- [账户数据残留到下一位用户] → logout、expired、session generation 变化均清空两个模型；fixture 覆盖切换次序。
- [复用吧内列表意外携带账户会话] → 使用既有 `TiebaReadOnlyServing` 注入并新增请求边界测试。
- [收藏写接口成功但本地状态提前变化] → 统一由 `AuthenticatedFavoritesModel` 在 await 成功后提交内存变更，并用失败 fake 覆盖状态保持。

## Migration Plan

1. 在已解锁真机无凭据重开官方登录页，先得到持久 WebKit 会话保留和 `/c/s/login` 最小校验的无敏感结论；没有经过验证的 authenticated context 时不启用账户内容。
2. 加入账户专用领域/请求/解码/model 以及 fake 测试，维持匿名协议不变。
3. 接入“关注”和“我的”条件导航；验证 logout/expired 清除和本机浏览记录保留。
4. 仅在会话校验成功后，对同一真机按资料、关注吧、收藏顺序执行只读刷新和收藏写操作；根据实际结果只调整账户 adapter。
5. 回滚时移除账户 profile/followed/favorites UI 和专用 client；调用既有 logout 清理 Keychain，匿名与本机资料库无迁移。

## Open Questions

- 已验证：`/c/u/user/profile` 与 `/c/f/forum/like` 在 iOS 账户 client 的最小表单、`BDUSS` 公共参数和 TiebaLite 签名下可返回可解析数据。
- 已验证：个人资料可稳定展示 UID、显示名、关注数和粉丝数；关注吧响应可解析 `forum_list.non-gconforum` 并按 ID 去重。
- 已实现待真机确认：收藏请求 builder、`store_thread` 解码、详情页添加/取消和账户收藏内存生命周期；生产接口的实际业务成功/风控结果仍需真机操作确认。
- 已完成：生产根视图已使用经真机验证的登录配置；DEBUG 诊断入口不参与生产路径。
