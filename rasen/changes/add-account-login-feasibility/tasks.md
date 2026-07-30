## 1. 官方登录能力调查与受限配置

- [ ] 1.1 在不记录账号、密码、Cookie、重定向参数或页面正文的前提下，调研并在一台已解锁真机上人工确认官方 HTTPS 登录起始页、必要的同源/重定向 host、是否有可匹配 callback、验证码/设备验证表现，以及可用的最小只读会话校验路线；验收：将“已确认/待确认/不可用”及非敏感观察写入变更 work `research/`，未确认项不进入生产配置。
- [x] 1.2 新增版本化 `VerifiedAccountLoginConfiguration` 与允许 host/Cookie 名称/校验 capability 的表示；验收：缺少任一经证实的配置时只能返回不可用状态，配置不包含真实会话值、账号、密码或猜测 endpoint。
- [ ] 1.3 为账户 Web 容器定义 HTTPS allowlist、外部 Scheme/下载/新窗口拦截和一次性 nonpersistent data-store 生命周期；验收：该容器与 `ThreadWebView` 和默认 Web store 不共享，终止路径可请求清除其数据。

## 2. 账户会话领域、安全存储与状态机

- [x] 2.1 新增最小 `AccountSession`、候选会话、验证结果/错误和 `AccountSessionStoring` 协议；验收：会话内容没有可打印的描述、日志或 UI 表示，匿名 read-only 协议不依赖该类型。
- [x] 2.2 实现 Keychain 会话存储与内存 fake；验收：生产存储使用固定 service/account 标识和 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`，支持覆盖、读取、删除和可区分的锁定/失败错误，不向 UserDefaults 或文件降级。
- [x] 2.3 实现可注入的 `AccountLoginPresenting`、`AccountSessionValidating` 和主线程 `AccountLoginModel`；验收：覆盖 signed-out、presenting、needs-verification、validating、authenticated、cancelled、unavailable、locked、failed、expired 的合法转换，只有验证成功才保存并认证。
- [x] 2.4 实现启动恢复与退出清理协调器；验收：恢复必须再次只读验证，网络暂时失败不删除已有会话，明确认证失效和用户退出会同时删除 Keychain 与账户 Web 数据且不影响本机资料库。

## 3. 官方托管登录界面与门控集成

- [ ] 3.1 新增专用官方登录 SwiftUI/WebKit 呈现层；验收：只显示已验证的官方 HTTPS 页面和取消操作，不自建凭据表单，不读取/显示网页 DOM，不自动打开外部应用，候选会话仅按已验证白名单移交验证器。
- [x] 3.2 将同一个账户登录模型注入 `AppRootView`、“关注”和“消息”门控页；验收：未登录入口可用户主动启动流程，流程状态文案准确，已认证状态仍仅显示“功能即将开放”而不请求/展示关注或消息业务。
- [x] 3.3 增加需要确认的退出操作与可访问性标识；验收：取消、验证中、不可用、失效、锁定、已认证和退出状态可被 VoiceOver 区分，退出后立即回到未登录门控。

## 4. 隔离测试、fixture 与真机验证

- [x] 4.1 添加单元测试，覆盖 Keychain protocol fake、最小会话保存/删除、锁定、状态机所有转换、验证成功/拒绝/网络失败、恢复与退出清理顺序；验收：测试不含真实凭据、会话值、官方网页加载或远程账户请求。
- [x] 4.2 添加匿名隔离回归测试；验收：`TiebaAPIClient`、`TiebaMobileReadOnlyRequestBuilder`、`URLSessionTiebaReadOnlyClient`、推荐/热榜/论坛/读帖请求仍使用无 Cookie 策略，账户 session 不可被注入这些调用链。
- [x] 4.3 扩展 Debug UI fixture 和 UI 测试，使用 fake 模拟启动、取消、验证码/设备验证提示、不可用、已认证、失效和退出；验收：关注/消息不显示受保护内容，fixture 不加载官方页面或持久化真实 session。
- [x] 4.4 执行 iPhoneOS generic build、相关单元/UI 测试、`rasen validate --strict`、敏感关键词和 Git diff 检查；验收：记录实际执行结果与未执行项。
- [ ] 4.5 在用户手动控制的已解锁真机上进行官方登录可行性人工验证；验收：仅记录登录页是否可打开、取消、验证码/设备验证、回调或候选会话、只读校验、重启恢复和退出清理的非敏感结果；若其中任一步不能验证，保持对应不可用/待验证状态，不启动账户业务。

## 实施记录（2026-07-30）

- 已实现安全默认值：当前没有真机确认的官方起始页、回调、允许域、最小材料与只读校验路由，因此生产 `VerifiedAccountLoginConfiguration` 为缺失状态，登录入口明确显示“当前版本无法验证官方登录”，不会发起猜测网络请求或打开网页。
- 已实现可注入状态机、Keychain 最小会话存储、临时数据清理协议、启动时一次性会话恢复、门控 UI、fake-only 单元/UI fixture 和 HTTPS allowlist 策略；未实现的官方 WebKit 容器和网络验证 adapter 仍由 1.1 的非敏感真机调查结论门控。
- 验证：iPhoneOS build、test package、6 个账户状态机单元测试、1 个匿名会话隔离测试和 1 个账户门控 UI fixture 均在“哥谭之王”真机通过；未使用真实账户，未打开官方登录页。
