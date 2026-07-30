## Context

`AppRootView` 用 `@State` 保存资料库实例，同时把一个在初始化阶段构造好的 `HotFeedView` 存为普通属性。SwiftUI 重新构造根视图时，`@State` 保留旧资料库实例，而该普通属性会携带新构造的实例；详情写入前者以外的实例，导致“我的”本次会话不更新，重启后才由 UserDefaults 对齐。

## Goals / Non-Goals

**Goals:**
- 首页详情和“我的”始终使用根 `@State` 当前持有的同一资料库实例。
- 收藏或取消收藏后切换 Tab 立即呈现当前数据。

**Non-Goals:**
- 不修改 UserDefaults 格式、收藏排序、历史语义、网络请求或登录能力。

## Decisions

根视图仅保存首页所需的模型与服务，并在 `body` 中以根的 `library` 状态实例构造 `HotFeedView`。这样 SwiftUI 在重建视图值时不会让预构造子视图保留另一份资料库引用。fixture 改为注入模型而非预构造首页视图。

## Risks / Trade-offs

- [首页视图值在根重建时被重新创建] → `HotFeedView` 自身状态仍由 `@State` 按视图身份保留；新增 fixture UI 测试覆盖资料库共享引用的用户路径。

## Migration Plan

替换根部组装方式并验证；回滚仅恢复原 `AppRootView` 构造方式，不涉及已写入的本地数据。
