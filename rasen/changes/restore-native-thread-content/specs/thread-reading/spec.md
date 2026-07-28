## MODIFIED Requirements

### Requirement: 应用内原生阅读公开帖子
系统 SHALL 允许用户从热门列表或吧内帖子列表匿名打开合法公开帖子，并通过 `NativeThreadDetailView` 呈现原生帖子详情；系统不得自动跳转贴吧 App、App Store、外部 Safari 或任何网页阅读表面。

#### Scenario: 打开热门帖子
- **WHEN** 用户选择一个具有效帖子 ID 的热门帖子
- **THEN** 系统在应用内显示 `native-thread-detail`，并通过公开匿名只读服务加载楼层；不得显示 `web-reading-surface`

#### Scenario: 打开推荐吧内帖子
- **WHEN** 用户从系统推荐贴吧的帖子列表选择一个帖子
- **THEN** 系统进入同一原生详情路径，使用与热门入口一致的加载、空态、失败和重试语义

#### Scenario: 原生服务未提供可读楼层
- **WHEN** 原生只读服务失败、返回空楼层或不包含可展示内容
- **THEN** 系统显示原生失败或空内容状态及重试操作，不回退 `WKWebView`、Safari、额外接口或任何访问控制绕过，也不得将该状态作为内容成功

### Requirement: 真机正文验收
系统 MUST 将“原生详情路由已呈现”与“真实网络楼层确实可见”分开验收；只有已解锁真机在真实响应中确认楼层存在时，内容阅读才可标记完成。

#### Scenario: fixture 路由确认
- **WHEN** UI 自动化以本地 fixture 从热门或推荐吧内帖子打开详情
- **THEN** 测试确认 `native-thread-detail` 存在且 `web-reading-surface` 不存在；该结果不得作为真实网络正文成功

#### Scenario: 真机内容确认
- **WHEN** 已解锁真机从真实热门流和真实推荐吧内帖子各打开一条帖子
- **THEN** 人工或可靠自动化记录原生详情是否显示真实楼层；若未显示，保存最小脱敏证据并保持任务未完成
