# Tieba 长期维护规范

## 通用 iOS 阅读类 App 规范

- 修改代码或进行 Code Review 前，必须先阅读本仓库的 [iOS 原生阅读类 App 设计与开发规范](docs/ios-ux-standard.md)，按任务相关条目进行验收；不适用、未验证及项目例外明确记录。
- 主规范：`godmiracle/iOS-Standards` 的 `ios-ux-standard.md`。本地副本是可离线阅读的版本化快照，与主规范字节一致；当前 **v1.0**，源提交 `aa2e56b86b0c122e8f8b02ea339f368622d43c27`，SHA-256 `e0cab7e8a00ed91fd6cf97053e011b26aa8d0242ebad32d8511e9c03844ab0d2`。
- 项目特有规则（配色、最低系统、平台契约、数据边界）继续以本项目文档和用户最新确认为准。规范变更只通过独立文档 PR 同步；禁止把同步视为自动改写旧功能、引入共享依赖或未经确认合并发布的授权。

- 用户目标：SwiftUI 原生阅读客户端，优先浏览体验、稳定性与日常可用性；保留 iOS 27 当前最低版本及现有导航，不擅自迁移核心架构。
- 高内聚、低耦合、单一职责，优先 Apple 原生框架，已有 SwiftProtobuf 合约不重复实现；无明确收益不重构、不新增大型依赖。
- 先阅读 README、doc/ 项目现状、rasen 变更与规格；每次开发核实真实 API/模型与边界，匿名读取和认证会话严格隔离。不得使用真实凭据测试、绕过验证、模拟账号身份、提交私人会话。
- 功能包含加载、空、异常及重试等真实状态；保留既有行为；用 Fixture 验证 UI，核心逻辑自动化测试。优先用户授权真机验证；只有用户明确授权后才使用模拟器，禁止默认启动、创建或重跑模拟器；编译成功不等于交付已验。
- 独立分支、PR，功能与大量重构分别提交；合并、正式发布、核心架构变更、大型依赖与新的开发签名须用户确认。CI 产物、环境或权限变化另行说明。
- 维护 `doc/roadmap.md`、`doc/architecture.md`、`doc/changelog.md`；重要版本全面审查，只有实质性进展或阻塞需要用户决策时通知。
- 参考项目 GPL-3.0-only，仅借鉴可公开观察的功能与交互并独立实现，未经确认不复制源代码、资源或变更本项目许可证。

- 构建与测试统一使用 T7 持久项目目录：`/Volumes/T7/DevSSD/DotDevelopment/CurrentDerivedData/Tieba`（唯一 DerivedData，复用其 SourcePackages）以及 `/Volumes/T7/DevSSD/DotDevelopment/CurrentTestResults/Tieba/<unique>.xcresult`；构建前检查内置及 T7 可用空间，空间不足先暂停并报告，不擅自使用内置/tmp 新建或反复构建，不清理用户文件和设备资料。
