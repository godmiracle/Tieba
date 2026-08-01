## 1. 前置账户会话契约

- [x] 1.1 在一台已解锁真机无凭据重开官方登录页，观察持久 WebKit 会话及既有 `/c/s/login` 最小校验；仅记录官方状态保留和校验结果类别，不记录任何会话值，也不要求再次输入账号。
- [x] 1.2 扩展账户领域模型和 Keychain 序列化，使 `tbs` 与会话材料只在账户域可访问，并提供不含原始材料的当前用户身份/会话代次接口。
- [x] 1.3 为 login validator 的成功、拒绝、网络失败、Keychain 恢复与不泄漏敏感字段添加 fake transport/存储测试。

## 2. 账户专用数据层

- [x] 2.1 新建与 `TiebaReadOnlyServing` 分离的账户专用请求构造、ephemeral client、错误类型及 `AuthenticatedTiebaServing` 协议；断言它只从受保护会话访问器读取会话。
- [x] 2.2 按 TiebaLite 已确认候选契约实现当前资料请求与脱敏领域解码器；用 fixture 覆盖 UID、显示名、头像、可选计数、缺字段与认证失效。
- [x] 2.3 按 TiebaLite 已确认候选契约实现 `/c/f/forum/like` 首屏/分页请求和 `forum_list.non-gconforum` 解码；用 fixture 覆盖空态、has_more、ID 去重、缺可选字段、解析失败与认证失效。
- [x] 2.4 仅在 1.1 已形成经过验证的账户上下文后，在同一已解锁真机由用户控制依次执行资料、关注吧只读请求，记录无敏感的兼容性结论；仅根据结论调整最小参数、成功/失效映射或显示不可用状态。
- [ ] 2.5 按 TiebaLite 已确认候选契约实现 `threadstore`/`addstore`/`rmstore` 请求、`store_thread` 解码和业务错误映射；验收：请求使用受保护账户上下文和 iOS 客户端标识，添加/取消参数及成功条件有单元 fixture 覆盖。（状态：已修改，等待构建和真机业务结果）

## 3. 账户状态与界面

- [ ] 3.1 实现资料、关注吧与账户收藏的 `@Observable` 模型：初始加载、刷新、分页互斥、保留内容的追加失败、认证代次变化清理及明确 expired 回调；收藏写操作在服务端成功后再更新内存。（状态：已修改，等待构建和测试）
- [ ] 3.2 在“我的”接入账户资料头部和服务器收藏列表，并保留 `ProfileLibraryView` 的本机浏览记录、清除操作与原生读帖导航。（状态：已修改，等待 XCUITest 执行）
- [x] 3.3 在“关注”接入关注吧列表、下拉刷新/继续加载与准确空态/错误态；选择条目复用 `ForumThreadsView`。
- [ ] 3.4 调整 `AppRootView` 与账户门控，使未认证/验证中/锁定/过期仍显示门控，logout 或 expired 立即清除远端资料、关注吧和收藏内存且不影响匿名/本机浏览记录。（状态：已修改，等待构建和测试）

## 4. 验证与交付

- [ ] 4.1 添加单元测试：会话边界、资料/关注吧/收藏 decoder、请求字段、收藏服务端成功后状态更新及匿名 client 从不接收会话材料。（状态：已添加，等待测试执行）
- [ ] 4.2 更新 fake-only UI fixture/UI 测试，覆盖登录后“我的”资料、账户收藏、关注吧导航、空态、重试、会话过期与退出。（状态：已修改，等待 XCUITest 执行）
- [ ] 4.3 执行 iPhoneOS generic build、测试包编译、相关单元/UI 测试、`git diff --check` 和 `rasen validate add-authenticated-following-profile --strict`；在设备可用时复测真机登录恢复、资料刷新、关注吧刷新、收藏列表及收藏/取消收藏。（状态：静态 diff 检查已通过；generic build 与测试执行受 CoreSimulatorService 环境故障阻塞）
