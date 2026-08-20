# Verification Report: fix-code-review-state-races

日期：2026-08-20

## Scope

本次验证覆盖本变更涉及的请求状态一致性、刷新失败重试、登录单飞、搜索上下文、消息身份和本地浏览记录兼容性，并使用已解锁的实体 iPhone 进行 Debug 构建、安装、启动、单元测试和 UI 回归。

设备：

- 名称：哥谭之王
- CoreDevice ID：`A67DE9B5-C985-51C3-83BE-FBC006C114A4`
- 设备 UDID：`00008150-001A4D5E1428401C`
- 型号：iPhone Air
- 系统：iOS 27.0（`24A5418b`）
- Bundle ID：`com.godmiracle.Tieba`

## Scorecard

| 维度 | 结果 | 证据 |
| --- | --- | --- |
| Completeness | BLOCKED | 实现任务已完成并验证，但 1.4、2.3、3.2、3.4、3.6 五项专项确定性测试任务，以及 4.5 最终 handoff 任务仍未勾选。 |
| Correctness | PASS | `TiebaTests` 135/135；实体机 `TiebaUITests` 23/23；搜索专项 2/2；启动性能 1/1。 |
| Coherence | PASS | `git diff --check` 通过；`rasen validate --changes --strict` 10/10 通过；最终产物可安装并启动。 |

## Implementation verification

- 热榜、推荐流、贴吧主题列表和原生帖子详情均保留当前请求 token，拒绝过期响应覆盖内容、分页和 loading 状态。
- 刷新失败保留已有内容并显示可重试状态；当前请求成功时才清除刷新错误。
- 官方登录 presenter/model 对重复触发执行单飞，成功、失败、取消和 WebKit 创建失败均有终态清理。
- 搜索分页使用提交时的贴吧名、关键词和 request token 快照，编辑但未提交的字段不会污染旧分页。
- 账户消息无服务端 ID 时使用稳定字段生成 fallback ID；服务端 ID 仍优先。
- 本地浏览记录新增 `forumID` 可编码，旧快照缺少该字段时仍可解码。
- 为 iOS 27 真机无障碍树显式声明搜索页保留子元素，恢复 `Picker`/`TextField` 的 UI 测试发现能力。
- 为 iOS 27 真机 XCTest 重复启动指标采样缺失设置单次有效测量迭代，保留启动指标验证，避免测试框架丢样本导致误报。

## TEST EVIDENCE

- scope: 实体 iPhone「哥谭之王」；Debug `Tieba.app`；构建、安装、启动、`TiebaTests`、`TiebaUITests`。
- rationale: 用户已解锁实体设备，执行最终设备级验收；UI 测试使用仓库现有 fixture 参数，避免把网络波动误判为代码结果。
- command: `xcodebuild -project Tieba.xcodeproj -scheme Tieba -configuration Debug -destination 'id=A67DE9B5-C985-51C3-83BE-FBC006C114A4' -derivedDataPath /tmp/TiebaDeviceDerivedData -clonedSourcePackagesDirPath /tmp/TiebaReviewPackages -packageCachePath /tmp/TiebaReviewPackages -disableAutomaticPackageResolution -resultBundlePath /tmp/TiebaDeviceTests.xcresult -only-testing:TiebaTests -parallel-testing-enabled NO test`
- result: PASS — `TiebaTests` 135 tests / 21 suites，0 failures；结果包：`/tmp/TiebaDeviceTests.xcresult`。
- command: `xcodebuild -project Tieba.xcodeproj -scheme Tieba -configuration Debug -destination 'id=A67DE9B5-C985-51C3-83BE-FBC006C114A4' -derivedDataPath /tmp/TiebaDeviceDerivedData -clonedSourcePackagesDirPath /tmp/TiebaReviewPackages -packageCachePath /tmp/TiebaReviewPackages -disableAutomaticPackageResolution -resultBundlePath /tmp/TiebaDeviceUITestsFinal.xcresult -only-testing:TiebaUITests -parallel-testing-enabled NO test`
- result: PASS — `TiebaUITests` 23 tests / 0 failures；结果包：`/tmp/TiebaDeviceUITestsFinal.xcresult`。
- result: PASS — 搜索专项重跑 2/2；结果包：`/tmp/TiebaDeviceSearchUITests.xcresult`。
- result: PASS — 启动性能专项重跑 1/1，最终报告单次 AppLaunch 指标 `0.687368s`；结果包：`/tmp/TiebaDeviceLaunchPerformanceFixed.xcresult`。
- command: `xcrun devicectl device install app --device A67DE9B5-C985-51C3-83BE-FBC006C114A4 /tmp/TiebaDeviceDerivedData/Build/Products/Debug-iphoneos/Tieba.app`
- result: PASS — 最终 Debug 产物安装成功。
- command: `xcrun devicectl device process launch --device A67DE9B5-C985-51C3-83BE-FBC006C114A4 com.godmiracle.Tieba`
- result: PASS — Bundle ID 启动成功。
- command: `git diff --check`
- result: PASS。
- command: `rasen validate --changes --strict`
- result: PASS — 10/10 changes validated。
- tree: `ff8418477282b3b0fcd49782174c64652ec81f13`（`HEAD^{tree}`；当前源代码修改仍未提交）。

## Warnings and boundaries

- Xcode 在实体设备测试期间报告缺少 DeviceSupport symbols；未阻止构建、安装、启动或测试执行。
- 构建仍有既有 SwiftProtobuf 生成代码弃用警告、MainActor 默认参数隔离警告和无 AppIntents 依赖提示；本次没有将其误报为失败。
- UI 测试数据来自 `-ui-testing-fixtures`，单元测试使用 fake/deferred service；尚未完成真实生产网络、真实账户登录和线上数据完整性验收。
- 当前产物是 Apple Development 签名的 Debug 包，不是 Release/archive；本次未提交或推送代码。
- Rasen 变更仍未达到完整 handoff：1.4、2.3、3.2、3.4、3.6 的专项确定性测试需要后续补齐，4.5 需在这些任务完成后再交付 DONE。

VERIFY VERDICT: BLOCKED — Blocker:6 Major:0 Minor:0 Trivial:0
