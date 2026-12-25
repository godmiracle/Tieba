# iOS 原生阅读类 App 设计与开发规范 v1.2

适用：ForumHub、CoolFriends、Tieba，以及后续同类信息流、社区与论坛客户端。  
版本：v1.2 · 2026-12-26 · 当前共同维护基线

## 0. 规范的定位

Apple [Human Interface Guidelines (HIG)](https://developer.apple.com/design/human-interface-guidelines/) 是第一设计依据。本文件沿用 HIG 的设计原则、平台特征、Foundations（基础）、Patterns（模式）、Components（组件）、Inputs（输入）及 Technologies（技术）体系，针对中文阅读类 App 做可执行的补充。它不是 Apple 官方文档的完整翻译，也不替代官方文档或 App Store 审核规则。

- **[HIG]**：官方设计方向的归纳与本项目实施要求。
- **[阅读]**：三个阅读类 App 的共同产品约定。
- **[工程]**：可维护性、安全、性能及交付要求。
- **优先级**：安全与系统能力 > Apple 原生交互及无障碍 > 阅读体验约定 > 产品个性。在兼容性或明确产品设计有冲突时，记录例外，不擅自改变用户已确认的体验。
- **适用方式**：每个新增页面或改动功能都按相关章节验收。不要求一次重写所有存量功能；不适用的条目记录 N/A 及原因，不添加虚假、未经验证的能力。

## 1. Design Principles · 设计原则与平台体验

参考：[Design principles](https://developer.apple.com/design/human-interface-guidelines/design-principles)、[Designing for iOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-ios)。

| 原则 | 执行标准 |
|---|---|
| 内容优先 | [阅读] 帖子正文、回复与图片是主角。减少重复标题、嵌套卡片、分隔装饰、常驻空白和无关统计。 |
| 熟悉与一致 | [HIG] 系统组件与标准语义优先。相同动作在三个 App 中尽量遵循相同手势、反馈、位置和术语。 |
| 高效可控 | [阅读] 高频动作一至两步到达，不额外确认可撤销的本机操作；危险或不可逆动作明确确认。 |
| 清晰真实 | [工程] 不把未知计数显示为 0，不展示无功能按钮，不伪造服务器成功、在线状态、远程关注或登录效果。 |
| 包容与可达 | [HIG] 支持不同屏幕、动态字号、VoiceOver、减少动态效果、增强对比度；手势只是快捷方式，不是唯一入口。 |
| 克制 | [工程] 保留各应用原有产品定位及配色。原生不是无条件换风格，避免为了统一进行无收益重构。 |

## 2. Foundations · 基础视觉规范

参考：[Layout](https://developer.apple.com/design/human-interface-guidelines/layout)、[Typography](https://developer.apple.com/design/human-interface-guidelines/typography)、[Color](https://developer.apple.com/design/human-interface-guidelines/color)、[Materials](https://developer.apple.com/design/human-interface-guidelines/materials)、[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)、[Writing](https://developer.apple.com/design/human-interface-guidelines/writing)。

### 2.1 布局、间距与阅读密度

- [HIG] 尊重安全区、Dynamic Island、Home Indicator、键盘，以及屏幕尺寸与横竖屏变化。
- [阅读] 普通字号推荐横向内容边距 12–16pt，内部间距使用 4/8/12/16/24pt 等少量设计令牌。列表行之间优先细线或小间距；同一内容组尽量不用多层背景。
- [阅读] 主楼与回帖之间只保留必要的回帖标题和短分隔。隐形滚动、分页锚点不得额外撑开空白。
- [阅读] 数码/话题等同类实体头部统一左侧图标与名称、次要真实指标，右侧紧凑关注动作；非当前页面相关的重复信息应去除。
- [HIG/阅读] 大字号时允许增加行高、换行和纵向布局，不能为了紧凑而截断正文、压缩系统辅助字号或隐藏关键按钮。

### 2.2 字体与图标

- [HIG] 优先系统 SF 字体与语义 TextStyle，如 headline/body/subheadline/caption；图标优先 SF Symbols，含义与系统一致。
- [阅读] 标准字号建议：正文 16–17pt、列表标题 16–18pt、详情标题 20–24pt、次要信息 12–14pt。它们是阅读类产品建议范围，不是 Apple 强制数值；尊重现有字体设计，例如 ForumHub 的阅读风格。
- [HIG] 支持 Dynamic Type、加粗文字及读屏；正文和重要文字随系统或应用内阅读字号适当缩放，辅助功能字号优先。
- [HIG/阅读] 常规点击区域至少 44×44pt，视觉按钮可以更小但有效区域不得互相覆盖；图标独立动作提供可访问名称。

### 2.3 色彩、材质与动画

- [HIG] 颜色具备语义，不能只靠颜色区别错误、成功和选中。确保正文、图标、背景在实际场景中有足够对比度。
- [阅读] 品牌特性独立：ForumHub 固定原暖纸配色（取消深浅切换）；CoolFriends 保留酷安经典绿色与现有外观设置；Tieba 保留自身主题。统一交互，不统一为同一种视觉皮肤。
- [HIG] 最新 iOS 优先使用系统 Liquid Glass 导航、底栏和浮动工具栏；内容层使用普通阅读背景，避免每张卡片都做玻璃，不用自定义实色背景遮蔽系统效果。
- [阅读] 浮动操作栏不遮住正文和最后一条回复；底部留出必要的内容滚动空间但不得出现空白色带。
- [HIG] 优先系统过渡、轻量触觉反馈；减少动态效果打开时提供合适降级，不依赖复杂动画才能理解状态。

## 3. Patterns · 常见任务和信息架构

### 3.1 导航及状态保持

参考：[Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)、[Designing for iOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-ios)。

- [HIG] 底栏用于一级目的地，不混放发布、点赞等当前内容操作。优先原生 TabView 与 NavigationStack；已进入的标签应有清晰稳定选中状态。
- [阅读] 每个一级标签、源平台、分类独立保存当前列表、排序、加载状态和滚动位置。切换返回不应误清空、误返回第一页或把旧请求内容刷新到新分类。
- [阅读] 重复点击已选中的主页标签可回到当前栏目顶部；第一次从其他标签切回保持位置。用户明确主动刷新才按偏好决定是否回顶部。
- [阅读] 最后一级详情（例如帖子、动态）支持原生边缘右滑，并在系统支持及无冲突时从内容区中部右滑返回；提供可点击返回按钮。详情返回恢复进入前位置，不必为了改手势重建整个导航栈。
- [阅读] 普通阅读详情可按既定设计隐藏底栏，返回一级恢复；保留帖子的回复操作及按需显示的分页。不能将所有层级都设成自定义全屏。
- [工程] iPad 在项目支持时使用系统适配：宽度、分栏、键盘、横屏、系统安全区；不把 iPhone 的固定尺寸布局拉伸为大屏。

### 3.2 搜索、筛选及排序

参考：[Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields)。

- [阅读] 以搜索为目的的专用底栏入口直接聚焦输入框并弹出键盘。进入已有搜索结果、详情返回时不抢焦点；默认保留关键词与选中的类别，清除按钮明确且可访问。
- [阅读] 搜索联想与历史独立，取消过期搜索，不把旧关键词结果显示为新关键词。不自动向外发送本机历史。
- [阅读] 有明确相邻选项的顶部分类（动态、关注、热门等）支持左右滑动以及直接点选，不环绕。没有相邻选项时不人为添加空页。
- [阅读] 尊重各应用已确定的排序默认值：CoolFriends 话题/数码默认最新发布、动态的回复默认最新；其他来源使用已有真实服务端排序契约。禁止对单页本地重排后声称为全量最新。
- [阅读] 用户显式切换同一列表的排序（如最新发布与最后回复）视为新查询：立即回到该列表顶部，从新排序的第一页加载；重复点击已选排序不重新加载、不强制回顶。排序失败保留选择及错误/重试入口，不能把旧排序数据冒充新结果或继承旧分页；允许已有同排序有效缓存但必须确认查询身份一致。与此区分，主动下拉刷新默认保留仍存在的可见行（尊重用户回顶偏好），切换栏目/源/底栏分别保持独立位置，从详情返回恢复进入前位置。
- [工程] 排序切换同时变更查询身份和请求代次，取消旧请求并防止迟到响应覆盖新排序；仅有效新查询结果更新列表。用真实交互入口测试深处双向排序切换回顶、重复选择、刷新保位、详情返回、迟到响应与空/错误重试。

### 3.3 加载、刷新、分页及反馈

参考：[Loading](https://developer.apple.com/design/human-interface-guidelines/loading)、[Progress indicators](https://developer.apple.com/design/human-interface-guidelines/progress-indicators)、[Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback)、[Alerts](https://developer.apple.com/design/human-interface-guidelines/alerts)。

- [HIG/阅读] 一个加载区域仅显示一个合适的进度提示。一般使用无重复文案的系统转圈，读屏仍有“加载中”语义；可量化长任务使用实际进度。
- [阅读] 首次加载、下拉刷新、分页、空数据、错误、失效账号均有不同状态；正文与回复可以独立到达，不使用列表摘要冒充完整正文。
- [阅读] 下拉刷新现有列表优先保留内容与还存在的可见行；刷新失败不清空成功数据，并提供重试。网络错误与服务器明确返回空列表严格区分。
- [阅读] 长帖默认按页加载，重复数据依据真实来源身份去重，保留同文本不同身份的合法回复。直接翻页只请求目标窗口；一页时不显示分页控件，多页时保留独立悬浮页码和必要操作。
- [阅读] 发帖/回复成功以真实服务器回执为准；保留原阅读位置，并提供跳转本人新回复的明确入口。常规点赞踩、关注收藏采用轻量明确反馈；失败恢复原状态或标记未确认，不无限加载、不伪造数字、不自动重复写入。
- [HIG] 非阻断消息靠近发生位置；需要决策才使用原生 alert/确认框。高风险动作提供实际取消路径，文案解释后果。

### 3.4 帖子与回复的时间展示

- [阅读] 信息流、分区列表、搜索、主楼、楼层及楼中楼使用同一套紧凑时间规则。按用户当前本地公历与时区判断自然日，先判断日期，再计算 elapsed；跨午夜后显示「昨天」，不能把昨晚刚发布的内容仍显示成今天的相对时间。
- [阅读] 同一自然日：不超过 60 秒的轻微未来时钟误差与不足 1 分钟的过去时间显示「刚刚」；满 1 分钟、不满 1 小时显示「N分钟前」；满 1 小时、不满 6 小时显示「N小时前」；满 6 小时显示「今天 HH:mm」。昨天显示「昨天 HH:mm」；今年更早显示「MM-dd HH:mm」；跨年显示「yyyy-MM-dd HH:mm」。超过 60 秒的未来时间采用实际绝对日期和时间，不显示负数或伪造「刚刚」。
- [阅读] 明确发布、最后回复、收藏、浏览时间的真实语义。列表若按最新发布排序，优先真实发布时间；若显示最后回复时间，应标明「回复」而非「发布」。排序与时间显示独立，不使用本页显示值冒充服务端排序，不把未知时间写成当前时间、Unix epoch 或其他事件的时间。只有真实字段才展示；缺失或损坏时省略时间及相邻分隔符，必要时说明「时间未知」。历史和收藏的行为时间可使用同一展示格式，但不能冒充帖子的发布时间。
- [HIG/阅读] 短时间文本采用次要语义字号，不以颜色作为唯一信息；无障碍或详情中保留完整日期时间和事件语义，24 小时制中文格式默认统一。无需为每个列表行建立每秒计时器；可见内容在合理的分钟级刷新、页面重新显示或前台恢复时重新计算，保留列表位置。
- [工程] 由项目内单一、可注入时钟与时区的纯格式化逻辑负责同样的时间规则，原始绝对时间单独保存，解析与展示分离。优先使用 Foundation 的日历和日期格式化，避免反复解析/创建昂贵对象；覆盖 59/60 秒、59/60 分钟、5/6 小时、午夜、跨年、夏令时、时区变化、未来时间、缺失字段及真实事件来源的测试。平台专属格式只有在明确产品例外时保留并记录。

### 3.5 账户、隐私及设置

参考：[Privacy](https://developer.apple.com/design/human-interface-guidelines/privacy)、[Managing accounts](https://developer.apple.com/design/human-interface-guidelines/managing-accounts)。

- [阅读] 可匿名公开阅读的功能无需先登录。本地关注/收藏/屏蔽/历史按真实能力工作，简洁显示「关注／已关注」，在必要位置明确这是本机数据，而不是远程账号同步。
- [工程] 账户凭证仅保存于安全存储并限制适用来源；来源切换、注销、登录过期时隔离账号数据、取消旧请求。不得显示匿名作者源编码、UID或真实身份，不输出 Cookie、Token、个人内容到诊断日志。
- [HIG] 仅使用相关功能时申请必要权限（例如保存图片时请求照片权限），拒绝后应可继续阅读并提供替代操作。
- [阅读] 设置页按浏览、阅读字号、过滤、缓存与支持分组。清理缓存说明范围并保留账号与本机收藏等资料。诊断内容预览后由用户主动分享；AI 功能明确处理范围、使用第三方的情况和取消方式。
- [工程] 未核实平台授权、隐私、内容治理、分发权利或合规前，不自动发布正式商店版。App Store 审核规范是独立于 HIG 的合规门槛。

## 4. Components · 原生组件规范

参考：[Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)、[Context menus](https://developer.apple.com/design/human-interface-guidelines/context-menus)、[Menus](https://developer.apple.com/design/human-interface-guidelines/menus)、[Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets)。

| 组件 | 统一约定 |
|---|---|
| Navigation / Tab bar | 使用系统导航、图标、返回及浮动材质；一级结构不随意变动；原有标签命名保持一致。 |
| Toolbar | 高频常用动作露出，低频动作置入「更多」；分页与回复操作按各项目既定规则独立，不强行合并。 |
| List / FeedCard | 信息密度清晰，内容区域点击打开详情；头像、作者、链接、图片、话题标签自有语义及触区，不被整卡点击覆盖。 |
| Button / Menu | 关注、收藏、回复等短标签，选中有明确状态；危险操作使用系统语义并确认。长按菜单需有可见等价入口。 |
| Sheet / Full screen | 回复编辑、简单工具使用合适 sheet；照片浏览用全屏。退出始终可达；有未保存草稿时需保留或提示。 |
| Progress / Empty / Error | 原生 ProgressView 单一加载提示，空态提供可执行建议，错误显示重试；不要因 UI 状态变化引发重复请求。 |
| Share / Save | 原生分享面板，准确的原帖链接、原图或用户选定文件；取消不算分享成功，下载失败不以缩略图冒充原图。 |
| Settings | 采用系统分组、Toggle、Picker、原生确认对话框；仅显示可真正兑现的能力和适用选项。 |

## 5. Inputs · 图片和手势规范（阅读类扩展）

参考：[Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures/)、[SwiftUI Gestures](https://developer.apple.com/documentation/swiftui/gestures)、[UINavigationController 内容区返回手势](https://developer.apple.com/documentation/uikit/uinavigationcontroller/interactivecontentpopgesturerecognizer/)。

### 5.1 图片阅读

- 点列表或详情的图片直接打开该张的全屏图库，禁止强制先跳帖子详情。可用时支持双指放大缩小、双击放大/复原、水平切换同一组图片（首尾不环绕）。
- 原图适配比例时，向下明显主导的拖动可随手势位移和背景渐变而关闭。短拉、取消、向上拉回原状态；不误关。
- 图片放大后，单指拖动首先用于平移图像；不能触发下拉关闭或全局返回。缩放复原后可以再次下拉退出。
- 长按菜单按能力提供分享、保存当前原图、保存全部原图；系统权限失败时给清晰提示；无原图或不可用时明确错误，不把低清缩略图当原图。
- 关闭保留原主题、原滚动位置与已加载分页；保留 X 按钮、页数和失败重试。图片单张及多张共享同一浏览入口。

### 5.2 手势冲突裁决表

| 当前场景 | 水平手势 | 垂直手势 |
|---|---|---|
| 一级分类页 | 左右切换合法相邻分类 | 滚动、下拉刷新 |
| 末级普通详情（无内嵌横向内容） | 中部向右返回上一阅读页；边缘返回仍可用 | 浏览正文、按需加载 |
| 内嵌横向图组/分组 | 切换该区域的实际内容 | 父级正常纵向滚动 |
| 图库未放大 | 切图一次，不误退出 | 向下达到阈值关闭，短拉回弹 |
| 图库已放大 | 图片平移 | 图片平移 |
| 编辑器/文字选择/系统菜单 | 让系统文字编辑及菜单处理 | 保留系统操作 |

实现要求：有公开系统手势 API 时优先使用；按实际 SDK 和最低系统版本检查 availability，旧版本退回系统边缘返回或现有安全实现。手势开始后锁定方向及当前交互对象，短距离不提交动作；禁止多个识别器同时执行翻页和返回。不得用私有 API 或强行替换系统手势。辅助功能、键盘和显式按钮保留等价入口。

## 6. Technologies & Engineering · 技术实现与长期维护

参考：[Interface fundamentals](https://developer.apple.com/documentation/technologyoverviews/interface-fundamentals)、[Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)、[Improving app responsiveness](https://developer.apple.com/documentation/xcode/improving-app-responsiveness)、[SwiftUI performance](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance)。

- [工程] SwiftUI 原生优先，必要时用公开 UIKit、AVKit、ImageIO、URLSession、PhotosUI 等能力补足。使用系统导航和组件获取系统视觉改进；不要因为 Liquid Glass 强制提高已有最低部署版本。
- [工程] 按 App、Features、Domain、Data/Repository 与平台适配划分职责。View 不解析远端响应；业务状态、网络、内容解析边界明确。新需求优先检查并复用现有实现。
- [工程] 可取消异步请求和稳定身份；依赖来源、分类、查询、账号代次校验旧结果。核心状态在正确 actor 上更新，避免 MainActor 进行大图解码、HTML解析或大量同步 I/O。
- [工程] 图片按屏幕所需大小解码、合理限制内存和磁盘缓存、取消离屏任务；长图分段、视频用户主动播放，防止巨型位图或多路视频/GIF积累。不能仅凭优化代码就声称内存或帧率提升。
- [工程] 列表惰性渲染、稳定 ID、限制重复布局及无效重绘；避免每条楼层独立大量 GeometryReader 或重复构建内容模型。必要时使用 Instruments 及真实大帖/弱网样本测量滚动、峰值内存和响应。
- [工程] 公共交互约定优先一致；三个仓库先各自复用已有实现。只有出现可靠的重复实现和明确共同边界才评估共享 Swift Package。禁止为“统一”大规模重构或引入大型依赖。
- [工程] 第三方接口与依赖须有实际依据及许可。来源特殊逻辑隔离；不伪造数据、不绕过账户验证。账号/源平台写入要有真实授权和契约；不在自动化测试中执行真实投票、发帖、签到、删除或外部分享。

## 7. Definition of Done · 验收矩阵

每个需求先定义验收条目，再实现；不能用编译成功代替验收。结果按真实通过／失败／未测试／不适用记录。

| 场景 | 最小验收 |
|---|---|
| 原生控件 | Tab bar / Toolbar 材质、safe area、返回按钮及键盘均正确；深浅色仅按产品支持范围，标准/最大字号有合理布局，触区不重叠。 |
| 导航状态 | 分类来回切换、从其他底栏返回、搜索详情返回都保持对应来源和位置；重复点击主页回顶，普通末级手势返回一次。 |
| 图片与手势 | 列表直接点图、首尾切图、双击/双指放大、放大后平移、短拉恢复、长下拉关闭、横向/向上不关闭、失败重试、返回原帖位置。实际未验证双指或线上图须明示。 |
| 加载与数据 | 首屏、慢网、脱机/失败、空态、重新请求、连续分页、取消返回、迅速切换来源时不串数据、不重复请求或把错误当空。 |
| 操作反馈 | 收藏、关注、回复、分享、保存/取消各有真实状态；Mock 验证成功与失败，不向真实服务端写入；不降低原断言。 |
| 性能 | 大帖/长评论实际快速滑动、进出多次、图片重复开关；对内存/卡顿改动比较实际测量，记录没测的场景。 |
| 隐私与无障碍 | VoiceOver 标签、最大字号、减少动画、图片权限拒绝、匿名身份信息、账号切换和诊断脱敏检查。 |
| 交付 | 完成编译、有效自动测试、功能入口上回归、diff 与代码审查；单测覆盖核心确定性逻辑，UI 测试覆盖关键手势/导航。 |

### 7.1 项目开发流程

1. 先读 AGENTS.md、项目架构及模块文档，定位当前实现和相关测试。
2. 写明影响范围、预计变更与验收。必要局部重构可做；重大架构、依赖、存储迁移须用户确认。
3. 在独立分支改动，保持同功能的小提交，更新已知问题、决策、路线和变更日志。
4. 本机默认在 **iPhone 15 Pro 真机** 测试，禁止未经确认使用模拟器。构建缓存和测试结果各项目固定复用 T7，开始前检查外置盘及内置盘空间；不可用时暂停，不回退到内置临时构建目录。
5. 真机测试使用隔离 Mock 账户/数据，恢复已验证的正常签名 Release 后覆盖安装，不清用户数据。对已授权、已安装的项目，已授权备用真机连接可用且能确认空闲时额外安装，不启动应用打断使用；不擅自首装或改签名。
6. 提交独立 PR，附精确提交、实测设备、成功/失败/未测、必要回滚方式。经用户确认才合并 main、打正式发布标签或提交 App Store。遵循各项目已批准的 main-only CI 包装规则。
7. 周期性 Code Review 优先检查可维护性、并发状态、数据隔离、性能、内存、重复逻辑及无障碍。发现问题入队按 P0/P1/P2 修复，不做无收益全面重写。

## 8. 维护方式

三个仓库采用同名 docs/ios-ux-standard.md，在各自 AGENTS.md 的开发前检查中引用。项目特有的配置、最低支持版本、配色、导航标签和已确认排序等仍由各项目文档维护；与本规范有例外时注明理由、验收与兼容性。

Apple 指南更新时核对官方文档及当前 SDK 后更新此规范的版本号。规范变更不等于默认改造全部历史代码；新增功能必须遵守，存量不一致按真实影响逐项评估、列入待办。规范本身可跨项目统一，代码共享需实际收益证据和单独决策。
