## Why

当前“关注”和“消息”仍然正确地提示需要登录，但项目没有账户会话边界，无法判断官方百度登录页在 iOS 真机上的回调、验证码、Cookie 交接和会话恢复是否可用。先以受限、可撤销的可行性切片验证这条链路，才能避免把未验证的账户假设扩散到后续关注流、消息或远程写操作。

## What Changes

- 新增用户明确触发的官方百度托管登录呈现；应用不提供账号、密码或验证码输入控件。
- 新增可注入的账户会话状态机、登录呈现器、会话验证器和安全存储边界，涵盖未登录、登录进行中、需要人工验证、已登录、登录取消、失败、会话过期和设备锁定时不可读取等状态。
- 使用独立的账户浏览容器和 Keychain 会话存储；退出时删除 Keychain 会话及该账户浏览容器的数据。任何会话内容均不得进入日志、界面、fixture、测试断言或 Git。
- 仅在真机验证出稳定且只读的会话校验请求后接入该校验；在此之前，登录完成只记录为“待验证”，不得把 URL 重定向或 Cookie 存在误判为已登录。
- 将关注、消息的登录门控改为可启动上述可行性流程的准确入口；不解锁关注流、消息流或账户资料业务。
- 保持匿名首页、推荐、热榜、论坛和读帖请求的 `httpCookieAcceptPolicy = .never` 及无账户标识边界不变。

## Capabilities

### New Capabilities
- `account-login-feasibility`: 官方托管登录、受限会话状态、取消/验证码/失效反馈、Keychain 保存与退出清理，以及仅在验证可用时的只读会话确认。

### Modified Capabilities
- `app-navigation-shell`: 关注和消息仍受账户门控，但门控界面提供用户明确触发的登录可行性入口及相应状态，不展示受保护业务内容。

## Impact

- 预计影响 `AppRootView`、`AccountGatedTabView`、新的 Account/Authentication Data 与 Feature 组件、Debug fixture、单元/UI 测试及 iOS 真机人工验证记录。
- 预期使用 `WebKit`、`Security` 和系统 Keychain；不添加第三方登录 SDK，不提交账户资料、密码、Cookie、BDUSS、STOKEN 或真实会话 fixture。
- 匿名 `TiebaMobileReadOnlyRequestBuilder`、`TiebaAPIClient`、`URLSessionTiebaReadOnlyClient` 和既有本机浏览/收藏保持独立，不得接收或读取账户会话。
