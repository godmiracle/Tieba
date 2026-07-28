# native-thread-content-extraction Specification

## Purpose
TBD - created by archiving change native-thread-reader. Update Purpose after archive.
## Requirements
### Requirement: 受控提取公开帖子内容
系统 SHALL 仅从当前匿名访问的 HTTPS 贴吧帖子页面提取结构化内容数据，并将标题、可读楼层的作者、时间、楼层号、纯文本正文和通过校验的图片地址交给原生阅读层。

#### Scenario: 公开页面提供可读楼层
- **WHEN** 用户打开的公开 HTTPS 贴吧帖子页面包含可识别且非空的楼层正文
- **THEN** 系统提取受限的结构化数据，并且不得将页面 HTML、网页导航或网页按钮作为内容数据交给界面

#### Scenario: 页面包含无关元素
- **WHEN** 页面同时包含导航、活动、广告、下载 App 引导或其他非楼层元素
- **THEN** 系统不得把这些元素提取为标题、正文或楼层

### Requirement: 提取过程安全受限
系统 MUST 使用应用内固定的同源 DOM 读取逻辑，且该逻辑不得点击页面、提交表单、修改页面、调用页面网络接口或执行页面提供的脚本。

#### Scenario: 提取脚本运行
- **WHEN** HTTPS 贴吧页面完成加载并开始内容读取
- **THEN** 系统只读取当前 DOM 的所需字段，继续拒绝外部 Scheme、下载、外站和新窗口导航

#### Scenario: 发现不安全媒体地址
- **WHEN** DOM 候选图片地址不是 HTTPS 或不属于允许的贴吧/百度静态资源主机
- **THEN** 系统丢弃该图片地址且继续处理其他可读楼层

### Requirement: 提取失败安全降级
系统 SHALL 在页面无可读楼层、提取结果无效、内容仅为 App 引导或读取失败时，显示应用内失败/受限状态并提供重试和用户明确触发的 Safari 操作。

#### Scenario: 页面无法形成有效原生内容
- **WHEN** 提取结果没有满足最小正文校验的楼层
- **THEN** 系统不得显示完整网页作为回退，不得自动打开外部应用或 Safari，并展示重试与显式 Safari 操作
