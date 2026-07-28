## Why

用户在真机验收中明确确认：`ThreadWebView` 呈现为 Safari-like 网页，破坏了正常的帖子浏览；`NativeThreadDetailView` 是期望的应用内原生读帖路径。当前实现已让热门流和推荐贴吧内帖子进入原生详情，但本变更的工件仍把受控 `WKWebView` 写成成功路径，造成实现、验收与提交边界冲突。

## What Changes

- **BREAKING**：将帖子详情的当前主路径明确为 `NativeThreadDetailView` + 已有匿名只读 `fetchPosts` 数据服务；热门流和吧内帖子两个入口必须一致进入该路径。
- 将 `ThreadWebView` / 受控 `WKWebView` 从用户可达的读帖成功路径降级为已废弃的历史实验；不得由任何产品入口导航到它，也不得以其呈现作为读帖成功证据。
- 在确认没有剩余产品或诊断依赖后，移除废弃 WebView 实现及其 WebKit 配置；本变更不把移除死代码误写成网络正文验收。
- 保留匿名、公开、只读数据边界；不引入 Cookie、私有协议、签名模拟、验证码绕过或账户能力。
- 真机验收改为验证原生详情在真实网络响应下是否获得并显示真实楼层；fixture 导航通过只证明路径正确，不证明真实正文可用。

## Capabilities

### New Capabilities

无。

### Modified Capabilities

- `thread-reading`: 当前读帖路径为原生详情，并定义真实网络正文验收。
- `native-thread-content-extraction`: 原生模型/服务成为当前主路径，而非未来预留边界。
- `thread-dom-diagnostics`: 仅保留历史 WebKit 失败证据，不再作为现行读帖方案的运行时诊断。
- `web-thread-reading-mode`: 废弃；不再定义用户可达能力，待移除实现。

## Impact

- 影响帖子详情入口、原生详情模型及真实网络验收；不改变首页的热榜/推荐来源、账户门控或登录范围。
- `replan-tiebalite-navigation` 只复用此共享原生详情边界，不拥有其数据层或真实网络正文验收。
