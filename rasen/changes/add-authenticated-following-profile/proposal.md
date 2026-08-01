## Why

用户已完成官方登录，当前“关注”仍只显示门控、“我的”仍只显示本地资料库，登录后的账户价值没有兑现。需要以既有已验证账户会话为唯一凭据边界，先交付只读的个人资料和已关注贴吧。

## What Changes

- 新增账户专用客户端与领域模型：获取当前登录用户资料、已关注贴吧列表、账户收藏列表及其分页/过期/错误结果。
- “我的”在已认证时展示远端个人资料摘要和贴吧账户收藏，同时继续保留本机浏览记录；帖子详情中的收藏/取消收藏调用账户接口成功后才更新 UI，“关注”展示已关注贴吧，并可复用既有吧内帖子列表与原生读帖路线。
- 认证失效或退出时立即清空内存中的账户资料与关注吧数据，回到准确的登录门控；匿名内容客户端不接收账户会话。
- 首先在已解锁真机上以不重新输入账号的方式重开官方登录页，观察持久 WebKit 会话及最小 `/c/s/login` 校验结果；仅在该观察建立已认证上下文后，再依次验证资料、关注吧和收藏路径。全过程只记录结果类别和字段结构，不记录会话值。

## Capabilities

### New Capabilities
- `authenticated-account-profile`: 经过认证的当前用户资料摘要、加载状态与失效清理。
- `authenticated-followed-forums`: 已关注贴吧的只读列表、分页、重试和既有论坛阅读导航。
- `authenticated-favorites`: 账户收藏列表、分页、详情页添加/取消和失效清理。

### Modified Capabilities
- `app-navigation-shell`: 已认证时“关注”“我的”切换到对应账户只读内容，未认证、验证中或失效时仍保持账户门控。

## Impact

影响 Account 域/数据层、`AppRootView`、账户门控视图、资料库视图，以及新的账户资料/关注吧/收藏 SwiftUI 模型与测试。账户请求只能使用已验证的 `AccountSession`、独立 ephemeral `URLSession` 和专用请求构造；不修改 `TiebaReadOnlyServing`、匿名 request builder 或除收藏 add/remove 外的远程写操作。
