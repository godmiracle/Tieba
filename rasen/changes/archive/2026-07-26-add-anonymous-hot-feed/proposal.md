## Why

当前应用仅是 SwiftUI 模板，尚不能浏览贴吧内容。首个可用版本需要在不登录、不提供写操作的前提下，建立匿名热门帖子浏览闭环，并以系统原生组件呈现符合 iOS 26 起 Liquid Glass 设计语言的体验。

## What Changes

- 新增四入口 Tab 结构，其中“发现”提供完整功能，“关注”“消息”“我的”提供明确占位状态。
- 新增匿名热门帖子流，支持分类切换、刷新、加载状态、空状态和错误恢复。
- 新增帖子详情浏览，展示楼主内容和分页回复。
- 新增楼中楼浏览和图片预览。
- 强化应用内帖子网页阅读：拦截并拒绝外部贴吧 App Scheme、下载引导和离开贴吧网页阅读上下文的导航重定向；仅在用户明确选择时交由 Safari 打开。
- 使用当前 iOS 27 SDK 及系统导航、Tab、工具栏和材质能力呈现 Liquid Glass。
- 不新增登录、点赞、收藏、发帖、回复等账户或写操作。

## Capabilities

### New Capabilities

- `anonymous-hot-feed`: 匿名加载和浏览贴吧热门帖子及热门分类。
- `thread-reading`: 匿名阅读帖子正文、分页回复、楼中楼和帖子图片。
- `app-navigation-shell`: 提供 Liquid Glass 四入口导航结构和未开放功能占位状态。

### Modified Capabilities

无。

## Impact

- 影响 SwiftUI 应用入口、主导航、发现页、帖子详情、楼中楼和图片浏览界面，尤其是 `WKWebView` 的导航策略与失败恢复状态。
- 新增贴吧 HTTP/Protobuf 数据访问、请求模型、领域模型和错误映射。
- 依赖百度贴吧非公开匿名接口；接口、参数或 Protobuf 结构变化可能导致功能失效。
- 不涉及账户凭据、服务端写操作或 App Store 发布流程。
