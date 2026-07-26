## ADDED Requirements

### Requirement: 阅读帖子详情
系统 SHALL 允许用户从热门列表在应用内打开公开帖子网页并匿名阅读楼主正文和回复。

#### Scenario: 打开帖子
- **WHEN** 用户选择一个热门帖子
- **THEN** 系统在应用内网页阅读器展示公开帖子页面

### Requirement: 保持帖子阅读在应用内
系统 SHALL 使匿名帖子阅读保持在应用内的 HTTPS 网页上下文中，不得因页面内容、深链接、下载引导或重定向而自动打开百度贴吧 App、App Store 或其他外部应用。

#### Scenario: 页面请求打开贴吧 App 或下载应用
- **WHEN** 公开帖子页面发起 `baidutieba://`、应用商店 Scheme、下载链接或等效的非 HTTPS 导航请求
- **THEN** 系统取消该导航、继续保留当前帖子阅读界面，并且不得调用系统外部打开操作

#### Scenario: 页面发生非网页重定向或新窗口请求
- **WHEN** 帖子页面通过重定向、`target=_blank` 或脚本请求离开当前 HTTPS 网页上下文
- **THEN** 系统不创建外部浏览上下文；允许的贴吧 HTTPS 页面在当前阅读器中继续加载，其余请求被取消

#### Scenario: 用户选择在 Safari 中打开
- **WHEN** 用户点击应用提供的“在 Safari 中打开”操作
- **THEN** 系统才将该帖子的 HTTPS 地址交由 Safari 处理

#### Scenario: 帖子不可访问
- **WHEN** 帖子已删除、受限或请求失败
- **THEN** 系统展示错误原因和重试操作

### Requirement: 网页阅读恢复
系统 SHALL 在帖子网页加载失败时提供重试和在 Safari 中打开的恢复路径。

#### Scenario: 网页加载失败
- **WHEN** 帖子网页被网络或站点策略阻止
- **THEN** 系统展示失败状态、重试操作和 Safari 打开操作

#### Scenario: 站点仅提供 App 引导而未提供可读正文
- **WHEN** 阅读器已阻断 App/下载导航，且页面未能提供可读的帖子内容
- **THEN** 系统展示受限说明、重试操作和用户明确触发的 Safari 打开操作
