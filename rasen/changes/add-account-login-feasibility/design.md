## Context

`AppRootView` 目前提供匿名首页、本机“我的”资料库，以及仍使用 `AccountGatedTabView` 的“关注”和“消息”。所有现有内容请求都属于匿名只读边界：`TiebaAPIClient` 使用 ephemeral `URLSession`、`httpCookieAcceptPolicy = .never`、禁用缓存；`TiebaMobileReadOnlyRequestBuilder` 也明确不携带 Cookie、BDUSS、STOKEN 或账户标识。网页读帖继续采用 `.nonPersistent()` 的独立 `WKWebsiteDataStore`；账户登录单独复用 App 的 default store，两者不会共享数据。

规划上下文确认 TiebaLite 的账户路径会打开百度托管登录页并使用会话材料，但本项目尚未验证该站点对 iOS WebKit 是否提供应用可匹配的回调，亦未验证哪些 Cookie（若有）能够代表一个可复用的只读会话。Apple 的 WebKit API 已确认 `WKWebsiteDataStore` 管理与某一 `WKWebView` 关联的 Cookie，并可使用 default/nonpersistent store；`ASWebAuthenticationSession` 的完成回调则依赖服务端导航到可匹配的 callback URL。两项平台能力不证明百度登录页会产生可用回调或可验证会话，因此此变更以真机可行性结论为准，而不是以网页完成加载为准。

## Goals / Non-Goals

**Goals:**
- 让用户从账户门控入口显式启动和取消官方托管登录，并用可测试的状态机准确表达流程结果。
- 在 App 内的账户专属持久 WebKit 容器中检测官方页面所显示的验证码/设备验证，由用户在官方页面完成；只在已验证的只读会话校验成功后建立登录态。取消、失败和重新进入登录页保留该官方页面会话，避免重复登录触发风控。
- 将最小、经过名称/域名白名单的会话材料序列化到 Keychain，使用 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`；应用锁定时不解锁、不回退到不安全存储。
- 通过退出操作同时移除 Keychain 记录和专用 Web 数据；匿名内容管线始终没有账户会话的依赖或访问权。
- 用 fake 呈现器、fake 验证器和内存 session store 测试状态转换，不需要真实账户。

**Non-Goals:**
- 自建账号/密码/验证码输入、读取或记录网页登录 DOM、自动化或规避验证码/风控、伪造设备、抓取浏览器全量 Cookie。
- 在未验证的情况下声明登录成功，或假设 Baidu 登录页会重定向到应用 Scheme / Universal Link。
- 关注流、消息、账户资料、关注吧、粉丝、会贴、收藏同步、发帖、回复、关注/取关、签到或任何远程写请求。
- 改动匿名首页、推荐、热榜、论坛和读帖的 endpoint、请求头、Cookie policy 或本机资料库的数据模型。

## Decisions

### 1. 以“托管页面 + 验证器”而不是 OAuth 回调假设定义登录完成

增加 `AccountLoginPresenting`，其唯一职责是从已审核的 HTTPS 官方起始 URL 打开专用 WebKit 容器，并报告 `cancelled`、`needsUserVerification`、`navigationFailed` 或 `candidateSession`。呈现层既不将 HTML/URL 参数作为身份信息，也不直接把 Cookie 的存在视为成功。`AccountSessionValidating` 接收候选会话并返回已验证的最小会话描述或明确的失效/不可用结果；只有验证成功才更新到 `.authenticated`。

起始 URL、允许 HTTPS host 集合、可捕获的 Cookie 名称集合以及只读验证请求都属于 `VerifiedAccountLoginConfiguration`。它们必须先由一次人工真机调查记录为可复现结果；配置缺失时，UI 呈现“当前版本无法验证官方登录”，不启动猜测的网页登录请求。若站点提供一个经过真机验证的 callback URL，呈现器可以选用 `ASWebAuthenticationSession`；若没有，使用专用 `WKWebView` 的 `WKHTTPCookieStore.getAllCookies`，再按已验证的域名/名称白名单缩减候选。选择逻辑由 capability，而不是代码便利性决定。

替代方案是无条件使用 `ASWebAuthenticationSession`（拒绝：服务端 callback 未确认）；或把默认 `WKWebsiteDataStore` 的所有 Cookie 复制给 `URLSession`（拒绝：会扩大数据范围且会污染浏览状态）。

### 2. 用独立账户会话包、Keychain store 和可观察状态机隔离会话

新增 `AccountSession`（仅版本、白名单 Cookie 值/属性、保存时间和验证状态）及 `AccountSessionStoring`。生产实现为 Keychain，固定 service/account 标识，写入时覆盖同一项；读取、写入和删除均以明确错误返回。实现不得打印 `OSLog`、`description`、断言差异或错误中包含会话值。默认无会话、访问控制受锁影响或 Keychain 错误均收敛到无凭据的 UI 状态；不会把数据降级到 `UserDefaults`、文件、剪贴板或 URL。

`@MainActor @Observable AccountLoginModel` 是单一状态所有者：

```text
signedOut ─start→ presenting ─candidate→ validating ─valid→ authenticated
     ▲             │                  │                 │
     └─ logout ────┼─ cancel ──────────┼─ expired ────────┘
                   └─ failed / needsVerification / unavailable
```

其中 `needsVerification` 只表示官方页要求人工继续，不保存候选会话；`unavailable` 表示尚无已验证配置或校验端点；`locked` 表示 Keychain 受设备锁定保护，待用户解锁后可重新加载。启动恢复先读 Keychain，再通过验证器确认；网络错误不得把上次会话误删为过期，明确的认证拒绝才会清除。

替代方案是 View 直接管理 `WKWebView` 和 `@AppStorage`（拒绝：不能安全存储、注入或区分验证与展示状态）；或直接在“关注”页面创建 URLSession（拒绝：会破坏统一状态及账户隔离）。

### 3. 使用账户专属持久 Web 数据容器，成功后只存经验证的最小会话

每次用户发起登录时复用 App 内账户 presenter 持有的 `WKWebsiteDataStore.default()`，只允许配置中的官方 HTTPS host 和必要的同源跳转。取消、导航失败、候选拒绝、网络错误和再次进入登录页都只结束本次状态机流程，不清理该容器；这样官方页面可以恢复已有登录态，减少重复输入和触发风控的机会。明确的会话过期、用户退出或清理操作才删除账户容器的 Web 数据。当前代码审查确认 `ThreadWebView` 始终使用 `.nonPersistent()`，没有其它 `default` store 使用者，因此清理 `default` store 的全部 website data types 不会影响帖子阅读器；若未来引入其它 default store 使用，必须先拆分数据容器和清理边界。

`DefaultAccountWebsiteDataStoreProvider` 是可注入的 store 工厂：生产延迟取得并复用 `WKWebsiteDataStore.default()`，测试注入固定 store 验证重复 present 不创建新容器，测试不打开真实官方页面或网络。若页面打开 `baidutieba://`、App Store、下载或未审核外站，流程保留在应用内并显示不能继续验证的状态，不会自动跳转外部应用。

在验证器证明某个最小 cookie 集合足以执行一个已知只读校验前，不序列化任何 Cookie。验证器的请求构造与匿名 `TiebaReadOnlyRequestBuilding` 分属不同协议/目录，必须只接受 `AccountSession`，不得向匿名服务暴露会话、也不得把账户 client 注入首页/推荐/热榜/详情。

替代方案是每次登录使用 `.nonPersistent()`（拒绝：会丢失官方登录页会话并迫使用户重复登录）；或把默认 `WKWebsiteDataStore` 的所有 Cookie 复制给 `URLSession`（拒绝：会扩大数据范围且会污染匿名请求）。

### 4. 门控 UI 提供流程入口但不提前交付受保护业务

`AccountGatedTabView` 接收同一 `AccountLoginModel`，对“关注”和“消息”显示各自的未来说明、当前账户状态、显式“使用官方页面登录”按钮和在已认证时的“已验证，功能即将开放”状态。不会在 `.authenticated` 时显示任何关注帖、消息、用户资料或计数；登录入口是为可行性验证服务，不能成为被保护业务已完成的暗示。退出按钮只在已认证/可清理状态显示，并要求确认。

Debug fixture 注入 fake 状态机和内存 Keychain/store，覆盖登录启动、取消、验证中、验证码提示、成功、失效和退出，fixture 绝不加载官方网页或真实会话。

### 5. 本地 TiebaLite 源码提供受限的实现候选，真机登录仍由用户控制

用户确认正式入口必须留在 App 内。已核对本机 `/private/tmp/TiebaLite-source` 的 `LoginPage.kt`：官方起始页 host 为 `wappass.baidu.com`，回到 `tieba.baidu.com` 或 `tiebac.baidu.com` 的 `/index/tbwise/` 路径后，仅取 `BDUSS` 与 `STOKEN`；其只读账户校验使用 `/c/s/login`。本项目据此启用账户专属 `WKWebsiteDataStore.default()`、HTTPS host/path allowlist 和独立账户验证 `URLSession`；`ThreadWebView` 继续使用独立 `nonPersistent` store。

这只是本地参考实现带来的配置证据，未把账号、Cookie、重定向参数、页面 DOM 或响应正文写入文档。实际 iOS WebKit 完成页、验证码/设备验证与账户校验结果必须由用户在已解锁真机上亲自观察；在此之前不宣称登录已经成功。

### 6. 完成页仍需验证时使用值不可见的 DEBUG Cookie 元数据诊断

真机已确认能到达贴吧“我的”完成页，但候选仍不完整。下一轮仅在显式 DEBUG 诊断启动参数下，在完成页 Cookie collection 后显示固定候选名称集合中出现字段的 `名称 + 规范化 domain + 非空布尔值`。诊断界面继续保留 WebView 与取消，绝不显示或复制 value，也不写日志、测试 fixture 或 Rasen 记录。

候选名称集合必须与本地 TiebaLite 源码核对：`BDUSS`、`STOKEN` 为其登录完成逻辑使用的最小字段；`BDUSS_BFESS` 仅作为诊断相关字段，因为该源码的 Web cookie 组装也引用它。任何诊断发现都不会自动扩展生产 Cookie policy 或调用 validator；仍需人工确认 exact domain 和最小可验证组合。

### 7. 生产最小校验先采用 iOS 请求头

用户已选择先用真实 iOS 请求头在真机完成最小 `/c/s/login` 校验。TiebaLite 只作为 route/body 契约参考：保留 `bdusstoken=BDUSS|null`、`stoken`、`user_id`（缺少已验证 UID 时显式为空）、空的 `channel_id`/`channel_uid`、`authsid=null` 和 `_client_version` 字段；不复制 Android User-Agent、Android 客户端标识或其它 Android-only headers。当前请求使用项目已有 iOS 版本标识 `12.64.1.1`，User-Agent 为 `Tieba-iOS/12.64.1.1`，并保留接口需要的 `Cookie: ka=open`，同时禁用 URLSession 自动 Cookie。

校验响应只有在业务码为 0 且完整返回 `user.id`、`user.name`、`user.portrait` 和 `anti.tbs` 时才构造可持久化账户会话；会话材料与账户上下文全部进入 Keychain，匿名请求不读取。真机阶段只验证这一条最小请求，profile/follow 业务等待成功结论后再接入。

本轮诊断只确认 `BDUSS`、`STOKEN` 存在且有值，`BDUSS_BFESS` 未发现；用户尚未提供 Cookie 的实际 domain 字符串。因此生产仍只接受规范化后的 exact `baidu.com`，不会因诊断结果放宽到其它 domain；domain 证据仍待真机补充。

## Risks / Trade-offs

- [官方页面没有可匹配 callback，或 WebKit 内登录不产生可用会话] → 先用真机记录该事实；状态保持 `unavailable`/`needsVerification`，不把未经验证的捕获逻辑接入生产认证。
- [验证码、设备验证、频率限制或服务端策略变化] → 只展示官方页面和准确状态，禁止自动重试、规避或设备伪装；人工测试记录不含账号和会话内容。
- [Keychain 在锁屏时不可读] → 使用 `locked` 状态并在用户解锁后重新检查，绝不换用弱存储。
- [账户数据意外泄漏到匿名请求、调试或 fixture] → 类型隔离、构造器不共享、敏感关键词/diff 检查及 fake-only 测试；审查 URLSession/headers 不含会话。
- [退出只删除 Keychain 但遗留 Web 数据] → 登录 presenter 持有可复用的账户专属 default store，显式退出/过期路径均清除所有 Web data types；取消和验证失败不清理，以保留官方登录态；以 fake presenter 和 store-provider 复用测试覆盖。
- [只读验证 endpoint 未稳定] → 只运行 `/c/s/login` 最小真机探针；profile/follow 继续保持未接入，不因失败扩大请求字段或改用 Android 伪装头。

## Migration Plan

1. 先完成官方页面 URL、允许域、callback/cookie 可得性和 `/c/s/login` 最小 iOS 请求的真机调查，生成不含敏感值的结论记录；profile/follow 在该结论前保持未接入。
2. 增加领域状态、Keychain 协议/实现、Web coordinator 与注入式 model，先用 fake 覆盖状态和清理语义。
3. 将模型注入根 Tab 与关注/消息门控，增加无网络的 UI fixture；仍不接入任何账户业务。
4. 对最小会话捕获和验证 adapter 执行 iPhoneOS build、测试与受控真机人工验证；只有验证成功后才继续账户资料和关注吧。
5. 回滚时移除登录入口和账户模块，删除 Keychain item 及专用 Web data；匿名客户端与本机资料库无需迁移且保持可用。

## Open Questions

- 已确认的平台能力：WebKit 提供 per-store cookie 管理；待确认：百度官方登录在项目支持的 iOS 真机上是否产生可读取、可最小化的会话，或可匹配的回调。
- 已确认 TiebaLite 的只读校验 route/body 候选；待确认：真实 iOS 请求头下的成功和失效信号。没有真机结论时不得接入 profile/follow。
- 待确认：账号登录页的官方允许 host / 重定向集合；需要在人工页面测试中记录，不能从现有匿名 endpoint 推断。
- 待确认：产品是否需要在会话恢复前主动显示“设备已锁定”；本变更先定义安全状态而不以后台恢复为目标。
