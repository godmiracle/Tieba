## Why

当前首页、贴吧帖子列表和原生帖子详情主要依赖系统默认外观；在深色模式下，大面积深色背景会让连续浏览帖子显得压迫，且正文缺少独立的阅读节奏控制。现在原生详情已经成为主要读帖路径，适合把视觉层统一为可读、可调的阅读主题。

## What Changes

- 增加“跟随系统 / 护眼浅色 / 深色阅读”三种主题选择，并持久化用户选择。
- 为首页、贴吧列表和帖子详情引入统一的背景、表面、正文、次要文字、分隔线和强调色语义 token。
- 将护眼浅色设为默认阅读主题：使用暖灰米色背景、深灰正文和低饱和青绿色强调色，避免纯黑/纯白大面积铺底。
- 优化原生帖子详情的正文排版、行距、楼层间距、摘要和元数据层级，同时保留 Dynamic Type 和系统无障碍语义。
- 优化首页帖子行、贴吧帖子行和热榜卡片的背景与选中态，使列表与详情主题保持一致。
- 不改变帖子数据、导航、登录、收藏或接口行为。

## Capabilities

### New Capabilities

- `ergonomic-reading-theme`: 为内容浏览和帖子阅读提供自适应、护眼且可切换的视觉主题与排版规则。

### Modified Capabilities

- 无

## Impact

- 受影响代码：`Tieba/Features/ThreadReading/NativeThreadDetailView.swift`、`Tieba/Features/HotFeed/HotFeedView.swift`、`Tieba/Features/ForumThreads/ForumThreadsView.swift`，以及新增的主题状态/token 文件。
- 受影响资源：`Tieba/Assets.xcassets` 中的强调色或主题颜色资源。
- 受影响测试：主题选择持久化、默认主题、主题切换和正文样式的 View/Model 可验证行为。
- 不引入网络 API、第三方依赖或数据迁移；主题偏好只保存在本地。
