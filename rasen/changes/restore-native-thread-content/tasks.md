## 1. 原生读帖路径

- [x] 1.1 使热门流的 `ThreadSummary` 入口进入 `NativeThreadDetailView`；验收：详情不出现 `web-reading-surface` 或外部浏览上下文。
- [x] 1.2 使推荐贴吧的吧内帖子入口进入同一 `NativeThreadDetailView`；验收：两个入口的详情表面与加载/失败语义一致。
- [x] 1.3 保持原生详情使用公开匿名 `TiebaReadOnlyServing.fetchPosts`、原生加载/内容/空态/失败/重试和稳定排序；验收：不新增 WebView 回退、Cookie、私有协议或访问控制绕过。

## 2. 退役网页阅读路线

- [x] 2.1 从所有用户可达导航和测试成功条件中排除 `ThreadWebView` / `web-reading-surface`；验收：热门与推荐吧 fixture 路径均断言 `native-thread-detail` 存在、`web-reading-surface` 不存在。
- [ ] 2.2 审计并删除无引用的 `ThreadWebView`、WebKit 阅读配置、规则和用户脚本；验收：全仓无产品路径引用，工程构建通过，历史网页失败证据仍只保留在 work 目录。状态：等待确认无诊断/测试依赖后执行。

## 3. 测试与真机验收

- [x] 3.1 增加/更新原生详情的模型、fixture 与路由测试；验收：覆盖热榜和推荐吧内帖子两个入口、原生状态与网页表面排除，且不依赖远程网络。
- [x] 3.2 在 iPhone Air 上执行指定 fixture UI 测试；验收：推荐 → 推荐吧 → 吧内帖子 → `native-thread-detail` 及三处账户门控通过。证据：2026-07-28，1/1 通过，24.384 秒；这只证明路由，不证明真实网络正文。
- [ ] 3.3 在已解锁 iPhone Air 上分别从真实热门流和真实推荐吧帖子验证原生详情；验收：记录真实楼层是否可见。未见正文、空态、服务端拒绝或环境失败时保存最小脱敏证据并保持未完成。状态：尚无本路线的真实网络正文正向证据。
- [ ] 3.4 对最终原生路径执行相关构建、单元/UI 测试、静态检查、`rasen validate --strict` 与 Git diff 检查；验收：只勾选实际通过项目。状态：已有构建、fixture 真机、strict validate 与 diff 检查证据；最终 WebKit 清理后的回归测试待执行。
