## 1. 主题模块

- [x] 1.1 新增 `ReadingTheme`、`ReadingThemePalette` 和 `ReadingThemeStore`，实现三种主题、默认值、非法值回退和 UserDefaults 持久化
- [x] 1.2 新增 SwiftUI Environment 注入和可访问的主题 Picker，仅从“我的”页面的“阅读设置”入口切换主题
- [x] 1.3 在“我的”页面增加显式的“阅读设置”主题选择控件，方便发现和测试

## 2. 根应用与内容列表

- [x] 2.1 在 `AppRootView` 持有并注入主题 store，应用主题对应的系统外观和 tint
- [x] 2.2 统一首页热榜、推荐帖子、贴吧帖子、收藏、浏览记录和关注列表的页面背景、行表面、文字层级和选中态
- [x] 2.3 保持列表数据、刷新、分页、导航和账户行为不变，并补充主题入口无障碍标识

## 3. 帖子阅读排版

- [x] 3.1 优化 `NativeThreadDetailView` 的摘要、楼层元数据、正文行距、楼层留白和图片呈现
- [x] 3.2 保留正文 Dynamic Type、文本选择、加载/空态/失败/重试状态和现有可访问性标识

## 4. 验证

- [x] 4.1 添加主题默认值、持久化、非法值回退和 palette 语义测试
- [x] 4.2 运行 Swift 测试、构建和 UI 测试，检查三个主题下的列表与原生详情路径
- [x] 4.3 检查 diff、无障碍标识、对比度风险和未引入无关文件，并记录验证结果

## 验证记录

- `xcodebuild` Debug iOS 构建通过；`build-for-testing` 已生成 `TiebaTests.xctest` 和 `TiebaUITests.xctest` 测试包。
- Swift 前端解析、Rasen change 校验和 `git diff --check` 通过。
- 护眼浅色主题的正文/次级/辅助文字对比度约为 `11.84:1`、`6.48:1`、`4.64:1`；深色主题约为 `13.90:1`、`7.92:1`、`5.44:1`。
- 真机 `TiebaUITests` 15 项全部通过；真机 `TiebaTests` 122 项全部通过；主题单入口、推荐/热榜、原生详情、账户门控和加载失败重试路径均已覆盖。
