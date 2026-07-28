## ADDED Requirements

### Requirement: 推荐帖子优先的首页分段
系统 SHALL 将首页内容分段按“推荐、热榜”顺序显示，并在冷启动时默认选择“推荐”；推荐分段 SHALL 只展示推荐帖子流，热榜分段 SHALL 只展示热门话题和热门帖子流。

#### Scenario: 冷启动首页
- **WHEN** 用户冷启动应用并进入首页
- **THEN** 系统默认显示“推荐”分段及其推荐帖子加载状态

#### Scenario: 切换到热榜
- **WHEN** 用户选择“热榜”分段
- **THEN** 系统显示既有热门话题和热门帖子，而不混入推荐帖子

### Requirement: 推荐帖子下钻
系统 SHALL 让用户从推荐帖子直接进入既有 `NativeThreadDetailView` 路径。

#### Scenario: 打开推荐帖子
- **WHEN** 用户点击一个推荐帖子
- **THEN** 系统进入原生帖子详情，且不得打开 `web-reading-surface`

### Requirement: 推荐贴吧迁出首页推荐语义
系统 SHALL 不再在首页“推荐”分段展示 `forumrecommend` 推荐贴吧卡片；该接口、模型和吧内下钻能力不得被伪装为推荐帖子，且本变更不删除它们。

#### Scenario: 推荐帖子可用时
- **WHEN** 匿名推荐帖子流加载成功
- **THEN** 首页推荐分段只呈现推荐帖子而不呈现推荐贴吧卡片

#### Scenario: 推荐帖子不可用时
- **WHEN** 推荐帖子接口不可用、验证未完成或解码失败
- **THEN** 首页呈现推荐帖专属的空态或失败态，不得回退到推荐贴吧卡片
