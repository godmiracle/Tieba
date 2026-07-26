## Why

当前帖子详情直接显示完整贴吧网页，网页导航、活动和 App 下载引导会与帖子正文混在一起，阅读体验不像 iOS 应用。匿名热门接口只返回帖子摘要；需要在不登录、不调用非公开签名接口的前提下，将公开帖子页中的可读内容提取后以原生界面呈现。

## What Changes

- 新增匿名公开帖子内容提取能力：受控地从已加载的同源 HTTPS 贴吧页面读取标题、作者/时间、楼层正文与可安全加载的图片地址。
- 将帖子详情从完整网页展示改为原生 SwiftUI 阅读页；网页仅作为不可见的数据获取容器，不展示其导航、活动、广告或 App 下载引导。
- 新增明确的加载、空内容、提取失败和受限状态；失败时不回退为显示完整网页，也不自动打开贴吧 App、商店或 Safari。
- 保留用户明确选择“在 Safari 中打开”的恢复路径，以及既有的封闭导航策略。

## Capabilities

### New Capabilities

- `native-thread-content-extraction`: 从公开、同源的贴吧 HTML 中受控提取并校验匿名只读帖子内容。

### Modified Capabilities

- `thread-reading`: 将帖子详情的默认呈现由内嵌完整网页改为原生内容阅读界面。

## Impact

- 影响 `Tieba/Domain`、`Tieba/Data`、`Tieba/Features/ThreadReading` 与相应 Swift Testing 测试；热门流和四入口导航不改变。
- 使用 `WKWebView` 仅加载已允许的 HTTPS 贴吧页面并执行受限内容提取，不新增第三方依赖、账户、Cookie 伪造、私有 API 或写操作。
- 公开网页 DOM 不是稳定 API；选择器变化、风控页或页面结构差异可能导致原生详情不可用，必须以应用内失败状态和真机验证处理。
