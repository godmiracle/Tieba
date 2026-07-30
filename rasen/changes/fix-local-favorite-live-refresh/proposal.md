## Why

收藏操作已经写入本机存储，但用户在同一进程切换到“我的”时看不到新条目；重启后才能从持久化数据中看到它。这破坏了本地资料库的即时反馈承诺。

## What Changes

- 让根导航在每次渲染时都把其持有的同一个本地资料库实例注入首页详情和“我的”。
- 增加从空资料库的原生详情收藏后直接切到“我的”的 UI 回归覆盖。

## Capabilities

### New Capabilities
- `local-profile-library-live-refresh`: 同一应用会话内本地收藏变更即时显示在“我的”。

### Modified Capabilities
- 无。

## Impact

影响 `AppRootView` 的依赖组装、UI fixture 和 UI 测试；不改变本地存储格式、匿名网络请求或账户能力。
