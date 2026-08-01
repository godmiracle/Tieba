## 1. 官方登录能力调查与受限配置

- [ ] 1.1 在不记录账号、密码、Cookie、重定向参数或页面正文的前提下，调研并在一台已解锁真机上人工确认官方 HTTPS 登录起始页、必要的同源/重定向 host、是否有可匹配 callback、验证码/设备验证表现，以及可用的最小只读会话校验路线；状态：登录完成页已由用户在 App 内观察，等待真实 iOS 最小校验结果。
- [x] 1.2 新增版本化 `VerifiedAccountLoginConfiguration` 与允许 host/Cookie 名称/校验 capability 的表示；验收：缺少任一经证实的配置时只能返回不可用状态，配置不包含真实会话值、账号、密码或猜测 endpoint。
- [x] 1.3 为账户 Web 容器定义 HTTPS allowlist、外部 Scheme/下载/新窗口拦截和账户专属持久 `WKWebsiteDataStore.default()` 生命周期；`ThreadWebView` 继续使用独立 `nonPersistent` store，只有显式退出/过期才清理账户 Web 数据。

## 2. 账户会话领域、安全存储与状态机

- [x] 2.1 新增最小 `AccountSession`、候选会话、验证结果/错误和 `AccountSessionStoring` 协议；验收：会话内容没有可打印的描述、日志或 UI 表示，匿名 read-only 协议不依赖该类型。
- [x] 2.2 实现 Keychain 会话存储与内存 fake；验收：生产存储使用固定 service/account 标识和 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`，支持覆盖、读取、删除和可区分的锁定/失败错误，不向 UserDefaults 或文件降级。
- [x] 2.3 实现可注入的 `AccountLoginPresenting`、`AccountSessionValidating` 和主线程 `AccountLoginModel`；验收：覆盖 signed-out、presenting、needs-verification、validating、authenticated、cancelled、unavailable、locked、failed、expired 的合法转换，只有验证成功才保存并认证。
- [x] 2.4 实现启动恢复与退出清理协调器；验收：恢复必须再次只读验证，网络暂时失败不删除已有会话，明确认证失效和用户退出会同时删除 Keychain 与账户 Web 数据且不影响本机资料库。

## 3. 官方托管登录界面与门控集成

- [x] 3.1 新增专用官方登录 SwiftUI/WebKit 呈现层；生产候选进入账户专用 `/c/s/login` 最小校验，结果未成功前不开放 profile/follow。
- [x] 3.2 将同一个账户登录模型注入 `AppRootView`、“关注”和“消息”门控页；验收：未登录入口可用户主动启动流程，流程状态文案准确，已认证状态仍仅显示“功能即将开放”而不请求/展示关注或消息业务。
- [x] 3.3 增加需要确认的退出操作与可访问性标识；验收：取消、验证中、不可用、失效、锁定、已认证和退出状态可被 VoiceOver 区分，退出后立即回到未登录门控。

## 4. 隔离测试、fixture 与真机验证

- [x] 4.1 添加单元测试，覆盖 Keychain protocol fake、最小会话保存/删除、锁定、状态机所有转换、验证成功/拒绝/网络失败、恢复与退出清理顺序；验收：测试不含真实凭据、会话值、官方网页加载或远程账户请求。
- [x] 4.2 添加匿名隔离回归测试；验收：`TiebaAPIClient`、`TiebaMobileReadOnlyRequestBuilder`、`URLSessionTiebaReadOnlyClient`、推荐/热榜/论坛/读帖请求仍使用无 Cookie 策略，账户 session 不可被注入这些调用链。
- [x] 4.3 扩展 Debug UI fixture 和 UI 测试，使用 fake 模拟启动、取消、验证码/设备验证提示、不可用、已认证、失效和退出；验收：关注/消息不显示受保护内容，fixture 不加载官方页面或持久化真实 session。
- [x] 4.4 执行 iPhoneOS generic build、相关单元/UI 测试、`rasen validate --strict`、敏感关键词和 Git diff 检查；验收：记录实际执行结果与未执行项。
- [ ] 4.5 在用户手动控制的已解锁真机上进行官方登录可行性人工验证；当前阶段先验证真实 iOS 头的 `/c/s/login`，仅记录登录页是否可打开、取消、验证码/设备验证、校验成功/失败类别、重启恢复和退出清理的非敏感结果；若校验未成功，保持 profile/follow 不可用。

## 实施记录（2026-07-30，历史基线）

- 已实现安全默认值：当前没有真机确认的官方起始页、回调、允许域、最小材料与只读校验路由，因此生产 `VerifiedAccountLoginConfiguration` 为缺失状态，登录入口明确显示“当前版本无法验证官方登录”，不会发起猜测网络请求或打开网页。
- 已实现可注入状态机、Keychain 最小会话存储、账户网页数据清理协议、启动时一次性会话恢复、门控 UI、fake-only 单元/UI fixture 和 HTTPS allowlist 策略；当日仍由 1.1 的非敏感真机调查结论门控官方 WebKit 容器和网络验证 adapter（后续记录已更新 WebKit 会话策略）。
- 验证：iPhoneOS build、test package、6 个账户状态机单元测试、1 个匿名会话隔离测试和 1 个账户门控 UI fixture 均在“哥谭之王”真机通过；未使用真实账户，未打开官方登录页。

## 实施记录（2026-07-31）

- 生产登录默认启用 App 内 WebKit + Keychain；登录候选只进入账户专用 `/c/s/login`。
- 请求保留 TiebaLite route/body 参考字段，但移除 Android User-Agent 与 Android-only headers，使用 `Tieba-iOS/12.64.1.1`；profile/follow 暂不接入。
- 账户成功会话要求完整 `user.id/name/portrait` 与 `anti.tbs`；恢复校验成功会先回写刷新后的 Keychain 会话，写入失败不会显示已认证。
- 待执行：用户自行完成登录后的真实 iOS 最小请求真机验证；不记录会话值。当前仅确认 BDUSS/STOKEN 有值、BDUSS_BFESS 未发现；实际 Cookie domain 尚未确认，生产继续要求 exact `baidu.com`。

## 实施记录（2026-07-31，会话持久化）

- `AccountOfficialLoginPresenter` 通过可注入 `AccountWebsiteDataStoreProviding` 延迟取得并复用 `WKWebsiteDataStore.default()`；重复打开登录页不会重新创建或清空 WebKit 会话。测试使用固定 store provider，不打开真实页面或发起网络请求。
- `AccountLoginModel` 的取消、导航失败、不可用、候选拒绝、网络失败和验证成功路径均不清理官方 WebKit 数据；仅恢复时明确过期/拒绝以及用户显式退出调用 Keychain + WebKit 清理。
- 代码审查确认 `ThreadWebView` 仍使用 `.nonPersistent()`，当前没有其它 `default` store 使用者；账户清理使用全部 website data types，不影响帖子阅读器。若后续新增 default store 使用者，需先拆分 store 和清理边界。
