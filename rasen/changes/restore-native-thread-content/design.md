## Context

用户真机验收优先于先前方案假设：受控网页阅读器虽然留在应用内，但视觉上仍像内置 Safari，且此前真实页面只显示 App 引导或空骨架。当前代码中的两个实际入口（热门流、推荐吧内帖子）都已导航到 `NativeThreadDetailView`，它通过既有公开、匿名、只读的 `TiebaReadOnlyServing.fetchPosts` 加载楼层。

因此本变更以原生详情为主路径。旧 WebKit DOM probe 与 Safari 截图是“网页路线未达到可读目标”的历史证据，不是原生真实正文成功证据。

## Goals / Non-Goals

**Goals:**

- 使所有 `ThreadSummary` 产品入口一致进入 `NativeThreadDetailView`，呈现原生加载、已加载、空内容、失败和重试状态。
- 保持原生详情只使用已存在的公开匿名只读服务、稳定排序和可注入 fixture/mock。
- 将 `ThreadWebView` 从生产导航中退役，并在不再存在有效依赖后清理 WebKit 专用代码。
- 分开验证“原生详情路由正确”和“真机真实网络楼层可见”。

**Non-Goals:**

- 不恢复 `SFSafariViewController`、`WKWebView` 或网页脚本作为用户读帖回退。
- 不将 fixture、空态或 App 引导伪装为真实帖子正文。
- 不引入认证 Cookie、私有接口、签名、客户端身份模拟、验证码处理或额外页面抓取。
- 不实现回复、分页、图片预览、登录或账户功能。

## Decisions

### 1. 原生详情是唯一产品读帖路径

```text
首页热榜 ───────┐
                ├─ ThreadSummary → NativeThreadDetailView
推荐吧 → 吧内帖子 ┘                    │
                                       └─ TiebaReadOnlyServing.fetchPosts
```

任何可达入口都不得创建 `ThreadWebView`、`SFSafariViewController` 或外部浏览上下文。原生详情负责统一的可访问性标识、加载、内容、空态、失败与重试；数据服务负责公开匿名响应解析。

### 2. WebView 路线退役，而非降级回退

`ThreadWebView` 的存在不再是可用功能承诺。它应从生产路由和测试成功条件中排除，并在确认无剩余生产/测试/诊断调用后删除相关 WebKit 文件、配置与依赖。历史截图与脱敏报告继续留在 work 目录作为决策依据，不要求应用保留一个可达网页表面。

### 3. 真实网络正文采用独立、诚实的验收

fixture UI 测试可断言两个入口均到达 `native-thread-detail` 且没有 `web-reading-surface`，但不能证明服务器返回了真实楼层。真机验收必须从真实热门流及真实推荐吧帖子各至少一次进入原生详情，记录：请求成功/失败、原生内容或空/失败状态，以及是否实际看到楼层文本。只有后者可关闭正文可用性任务；服务端无内容或环境失败均保留未完成。

## Risks / Trade-offs

- [真实匿名服务未返回楼层] → 显示原生空态/失败与重试，保留脱敏证据；不回退网页阅读器。
- [两个入口未来分叉] → 通过共享 `ThreadSummary` 目的地与双入口 UI 测试防回归。
- [删除 WebKit 有隐藏依赖] → 先搜索并验证无生产/测试依赖，再独立提交清理；不与首页信息架构提交混合。
- [接口结构变化] → 在数据层修复解析并补充真实响应 fixture；详情视图不直接猜测或抓取网页。

## Migration Plan

1. 将工件、规格和测试成功条件统一为原生详情路线。
2. 审计所有 `ThreadWebView` / WebKit 引用，保证产品入口为零；保留历史证据于 work 目录。
3. 在单独、可审查的清理提交中删除无引用网页阅读实现和工程依赖。
4. 执行 fixture 双入口路径测试与真机真实网络楼层验收；只记录实际观察结果。
5. 若真实网络仍未返回楼层，保持正文验收未完成，不恢复网页路线。

## Open Questions

- 真机真实网络的 `fetchPosts` 是否在热门和推荐吧两个上下文都稳定返回可显示楼层，仍需实测。
- WebKit 文件是否还被非产品测试或诊断工具引用，需在删除前以全仓搜索和构建确认。
