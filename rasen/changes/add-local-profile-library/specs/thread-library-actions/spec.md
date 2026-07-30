## ADDED Requirements

### Requirement: 成功原生读帖记录浏览
系统 SHALL 仅在原生帖子详情成功形成可显示内容后记录浏览历史。

#### Scenario: 成功加载有楼层的帖子
- **WHEN** `NativeThreadDetailView` 加载帖子并进入已加载状态
- **THEN** 系统将当前 `ThreadSummary` 记录到本机浏览历史，且同一次详情呈现不会产生重复条目

#### Scenario: 成功加载但没有楼层
- **WHEN** `NativeThreadDetailView` 完成请求并进入空内容状态
- **THEN** 系统将当前 `ThreadSummary` 记录到本机浏览历史，以便用户回看该次已完成的访问

#### Scenario: 读帖请求失败
- **WHEN** 原生帖子详情进入失败状态
- **THEN** 系统不新增或更新浏览记录，重试也不会在成功前记录该帖

### Requirement: 本地收藏切换
系统 SHALL 在原生帖子详情提供本地收藏和取消收藏操作，并即时反映当前状态。

#### Scenario: 收藏当前帖子
- **WHEN** 用户在原生帖子详情选择收藏且该帖尚未收藏
- **THEN** 系统将当前 `ThreadSummary` 保存为本机收藏、更新工具栏状态且不发送网络写请求

#### Scenario: 取消收藏当前帖子
- **WHEN** 用户在原生帖子详情选择取消收藏
- **THEN** 系统从本机收藏移除该帖子、更新工具栏状态且保留既有浏览记录
