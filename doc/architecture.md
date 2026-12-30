# 架构与约束

- `AppRootView` 统一路由和账户代次；保留原 Tab、Theme 与依赖注入。
- `Domain` 领域结构和 `TiebaReadOnlyServing`/认证服务协议。公开列表/详情/搜索依赖现有匿名客户端及 decoder；不读取真实账户 Keychain。
- `Data` 请求构建、精确边界、SwiftProtobuf/JSON 解码；认证服务单独持有经官方页面验证的会话。新功能不增加私有通用 URL 或签名逻辑。
- `Features` SwiftUI + MainActor Observation 模型；ForumThreadsModel 管理页码、加载代次、去重/错误；ProfileLibraryModel 管理持久化历史，筛选只属本机；ThreadReading 重用服务器 fragment 图片 URL，本地展示全屏/缩放，不下载 APK、媒体或加入外部解析服务。
- 测试：依赖注入 Fake/Debug fixture，不触发生产网络；发布前编译+单测+UI回归+真机（有授权时）。不以装机或编译代替测试。
- 已知遗留：搜索代次和固定查询、用户数据损坏保护及恢复、楼中楼和媒体结构、各类列表性能待渐进修复。参见 roadmap。

- 推荐/吧内列表媒体：ThreadListMediaDecoder 复用现有两个匿名路由 ThreadInfo 明确媒体字段（契约见 [list-media-contract.md](list-media-contract.md)）；ThreadListMedia 区分小图、图库预览、原图及明确视频。SwiftUI ThreadListMediaCard 的正文链接与媒体按钮独立，复用原生详情图库/播放器；预览只加载小图、匿名临时流式限额、同 URL 合并、离屏取消与 ImageIO 降采样缓存，无逐卡详情请求或自动播放。其余未验证来源保持原表现，历史记录不新保存媒体链接。

### 图库与楼中楼（0.1.2 候选）

`NativeThreadCommentsModel` 仅以服务端稳定 ID 和已验证父楼去重/关联，真实页码或已知总页数表示可继续读取。一次重叠或空页不视为末页，连续两次无新增才暂停；手动读取、取消及失败重试沿用现有服务。

`ThreadGalleryDisplayPolicy` 将 SwiftUI 分页标签与实际图片解码窗口分离（当前及相邻页）；`ThreadGalleryDisplayImage` 保留预览，当前页根据 `ReadingThemeStore` 独立偏好选择已验证的原图；`ThreadGalleryOriginalDecoder` actor 复用 `ThreadOriginalImageStore` 的原文件边界，以 4096 长边的有界静态栅格呈现，原始文件由下载服务拥有并即时清理，分享/保存原图不使用缩放栅格。动画原图不静默降级为首帧；失败保留既有预览。切换/关闭取消原图任务、清理状态，不触及账户或相册授权。

### 公开推荐流头像（0.1.3）

`TiebaPublicPortrait` 只解析当前响应明确提供的 `ThreadInfo.author`（现有字段 18）内的 `User.portrait`（现有字段 5）。百度[公开文档](https://openauth.baidu.com/doc/doc.html)列出了 `https://himg.bdimg.com/sys/portrait/item/{portrait}` 的头像地址形式；只借鉴该公开头像规则，不使用文档中的认证接口。仅接受可信 HTTPS 图片主机或严格单一公开头像标识，拒绝任意外部主机、路径穿越、认证信息或未知查询。独立作者 ID 冲突时不显示头像，不从旧字段 8、昵称、帖子 ID 或账号信息推测；无可确认数据时默认占位。`ThreadPublicAvatar` 沿用既有有界等待图片组件，失败不阻塞首屏。未新增远端账号/用户查询、采集、写接口或用户身份逻辑。
