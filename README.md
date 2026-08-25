# Tieba

一个基于 SwiftUI 的 iOS 贴吧客户端。项目以原生列表和帖子详情为主，支持首页推荐/热榜、关注贴吧、账户消息、本机资料库、阅读主题以及官方页面登录后的账户内容。

> 项目当前处于持续开发阶段，贴吧内部接口、登录流程和服务端返回结构可能随官方版本变化。

## 功能概览

### 首页

- 推荐帖子和热榜切换。
- 首页顶部支持综合搜索、贴吧/相关贴吧搜索和帖子搜索；进入贴吧后默认限定吧内帖子。
- 暂不接入“吧人”和“直播”搜索，避免在官方协议未验证前伪造结果。
- 话题筛选、下拉刷新和推荐流分页。
- 原生帖子详情、图片/文本内容展示。

### 关注

- 查看已关注贴吧。
- 进入贴吧主题列表。
- 支持空数据、加载失败和重试状态。

### 消息

- `回复我的`：查看回复当前账户的消息。
- `提到我的`：查看提到当前账户的消息。
- 支持下拉刷新、加载更多和进入原生帖子详情。

### 我的

- 查看账户资料、关注数、粉丝数和贴吧数。
- 查看账户收藏。
- 查看本机浏览记录并清空记录。
- 切换跟随系统、护眼浅色和深色阅读主题。
- 查看当前应用版本号和 Build 号。
- 在“账户”区域退出登录。

### 账户登录

- 通过官方页面完成登录，不在应用内收集账号、密码或验证码。
- 仅在只读验证通过后保存最小账户会话。
- 使用 Keychain 保存会话，并处理恢复、过期、设备锁定、取消和验证失败状态。
- 账户请求使用独立的认证客户端，匿名内容与账户内容分开管理。

## 技术栈

- Swift 5
- SwiftUI
- Observation
- `URLSession` / `WebKit`
- Keychain
- Swift Package Manager
- [SwiftProtobuf](https://github.com/apple/swift-protobuf)

## 项目结构

```text
Tieba/
├── AppRootView.swift                 # 根 TabView、账户状态和页面路由
├── TiebaApp.swift                    # 应用入口和 Debug 测试 Fixture 入口
├── Data/                             # 网络客户端、请求构造、响应解码和账户存储
├── Domain/                           # 帖子、账户、收藏和消息领域模型
└── Features/
    ├── Account/                      # 官方登录、账户资料、关注和消息
    ├── HotFeed/                      # 首页推荐与热榜
    ├── ForumThreads/                 # 贴吧主题列表
    ├── ThreadReading/                # 原生帖子详情和阅读器
    ├── ProfileLibrary/               # 收藏、浏览记录和“我的”页面
    ├── ReadingTheme/                 # 阅读主题
    ├── Recommendations/              # 贴吧推荐
    └── Search/                        # 综合、贴吧和帖子搜索

TiebaTests/                           # Swift Testing 单元测试和模型测试
TiebaUITests/                         # XCTest UI 测试
doc/TiebaLite接口梳理.md               # TiebaLite 接口扫描和接口索引
Tieba.xcodeproj/                      # Xcode 工程
```

## 环境要求

- macOS。
- 支持 iOS 27.0 SDK 的 Xcode。
- 工程当前最低部署版本为 iOS 27.0。
- 真机运行需要有效的 Apple Development 签名、已配对设备和开启 Developer Mode 的 iPhone。
- Swift Package Manager 会自动解析 SwiftProtobuf 依赖。

## 开始使用

### Xcode

1. 打开工程：

   ```bash
   open Tieba.xcodeproj
   ```

2. 在 Xcode 中选择 `Tieba` Scheme 和可用的 iOS 27.0 模拟器或真机。
3. 在 Signing & Capabilities 中确认开发团队和 Bundle Identifier 配置。
4. 点击 Run。

### 命令行构建真机版本

将 `DEVICE_UDID` 替换为已配对真机的 UDID：

```bash
DEVICE_UDID="YOUR_DEVICE_UDID"
DERIVED_DATA="/tmp/TiebaDerivedData"

xcodebuild \
  -project Tieba.xcodeproj \
  -scheme Tieba \
  -configuration Debug \
  -destination "id=${DEVICE_UDID}" \
  -derivedDataPath "${DERIVED_DATA}" \
  -disableAutomaticPackageResolution \
  build

xcrun devicectl device install app \
  --device "${DEVICE_UDID}" \
  "${DERIVED_DATA}/Build/Products/Debug-iphoneos/Tieba.app"

xcrun devicectl device process launch \
  --device "${DEVICE_UDID}" \
  com.godmiracle.Tieba
```

### GitHub Actions 未签名 IPA

`.github/workflows/ios-unsigned.yml` 会在推送到任意分支或手动触发时，使用 macOS 上的 Xcode 27 构建 Release archive，并关闭代码签名后打包为 `tieba_版本号.ipa`，例如 `tieba_1.1.ipa`。IPA 和 `SHA256SUMS` 会作为 GitHub Actions Artifact 上传，保留 14 天。

推送 `v*` 标签时，workflow 还会自动创建或更新对应的 GitHub Release，并上传同名 IPA 和 `SHA256SUMS`。例如：

```bash
git tag v1.1
git push origin v1.1
```

该 IPA 没有 Apple 签名，不能直接安装到 iPhone、TestFlight 或 App Store。GitHub Release 只是文件发布位置，不代表 IPA 已签名。要生成可安装或可分发的 IPA，需要另外配置 Apple Developer 证书、provisioning profile 和 CI Secrets。

### 版本管理

- 新功能：递增次版本号，例如 `1.0 (1)` → `1.1 (2)`。
- 普通修复：递增修订版本号，例如 `1.1 (2)` → `1.1.1 (3)`。
- 仅重新构建：只递增 Build 号，例如 `1.1 (2)` → `1.1 (3)`。

使用脚本更新工程中的 App、单元测试和 UI 测试版本配置：

```bash
./scripts/bump_version.sh feature
./scripts/bump_version.sh fix
./scripts/bump_version.sh build
```

执行前可追加 `--dry-run` 预览结果。应用内“我的 → 关于”会自动读取并显示最新版本号和 Build 号。

## 测试

### Xcode

- `TiebaTests`：模型、请求构造、响应解码、账户状态和本机资料库测试。
- `TiebaUITests`：首页、推荐分页、原生帖子详情、收藏、浏览记录、账户状态、消息切换和退出登录测试。

在 Xcode 中选择 `Tieba` Scheme 后运行 `Test` 即可执行测试。

### 命令行真机测试

```bash
DEVICE_UDID="YOUR_DEVICE_UDID"

xcodebuild \
  -project Tieba.xcodeproj \
  -scheme Tieba \
  -destination "id=${DEVICE_UDID}" \
  test
```

### UI 测试 Fixture

Debug 构建支持本地 Fixture，不访问真实账户或生产网络数据。应用入口会在启动参数包含 `-ui-testing-fixtures` 时使用 `UITestingFixture`。

常用参数：

| 参数 | 用途 |
|---|---|
| `-ui-testing-fixtures` | 启用本地 UI 测试数据 |
| `-ui-testing-restored-account` | 启用已恢复账户样本 |
| `-ui-testing-empty-profile` | 使用空的本机资料库 |
| `-ui-testing-account-empty` | 使用空的关注/消息账户响应 |
| `-ui-testing-account-failure` | 模拟关注请求首次失败 |
| `-ui-testing-account-expired` | 模拟账户会话过期 |
| `-ui-testing-account-unavailable` | 模拟官方登录配置不可用 |
| `-ui-testing-recommendation-transient-failure` | 模拟推荐请求首次失败 |
| `-ui-testing-search-empty` | 模拟综合搜索的贴吧和帖子空结果 |
| `-ui-testing-search-failure` | 模拟综合搜索的贴吧和帖子失败结果 |
| `-ui-testing-reset-reading-theme` | 清理测试用阅读主题偏好 |

这些 Fixture 仅用于 Debug 测试，Release 构建始终使用真实的 `AppRootView`。

## 网络接口

当前实现包含匿名只读客户端和账户认证客户端，分别负责首页、推荐、热榜、贴吧主题、帖子详情、账户资料、关注贴吧、收藏和消息等请求。

接口扫描、路径、请求格式、公共参数和签名说明见：[TiebaLite 接口梳理](doc/TiebaLite接口梳理.md)。这些接口属于贴吧客户端内部接口，不是稳定的公开 API；服务端升级后可能需要同步调整请求参数、签名和解码逻辑。

## 开发约定

- 页面通过模型和协议注入网络服务，测试使用本地 Fake/Fixture 服务。
- 匿名内容和账户内容使用不同的服务协议，账户会话切换时清理旧账户状态。
- 网络失败优先展示重试状态，不把普通网络错误直接当作账户过期。
- 帖子成功打开后写入本机浏览记录，收藏属于账户内容。
- 不要将真实账户材料、Cookie、Keychain 内容或调试产物提交到仓库。

## 许可证

当前仓库未包含 `LICENSE` 文件，也未声明明确的开源许可证。使用、分发或二次开发前，请先确认项目维护者的授权范围。
