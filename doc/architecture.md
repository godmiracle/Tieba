# 架构与约束

- `AppRootView` 统一路由和账户代次；保留原 Tab、Theme 与依赖注入。
- `Domain` 领域结构和 `TiebaReadOnlyServing`/认证服务协议。公开列表/详情/搜索依赖现有匿名客户端及 decoder；不读取真实账户 Keychain。
- `Data` 请求构建、精确边界、SwiftProtobuf/JSON 解码；认证服务单独持有经官方页面验证的会话。新功能不增加私有通用 URL 或签名逻辑。
- `Features` SwiftUI + MainActor Observation 模型；ForumThreadsModel 管理页码、加载代次、去重/错误；ProfileLibraryModel 管理持久化历史，筛选只属本机；ThreadReading 重用服务器 fragment 图片 URL，本地展示全屏/缩放，不下载 APK、媒体或加入外部解析服务。
- 测试：依赖注入 Fake/Debug fixture，不触发生产网络；发布前编译+单测+UI回归+真机（有授权时）。不以装机或编译代替测试。
- 已知遗留：搜索代次和固定查询、用户数据损坏保护及恢复、楼中楼和媒体结构、各类列表性能待渐进修复。参见 roadmap。
