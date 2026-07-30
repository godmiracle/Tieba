## Context

`TiebaAPIClient.fetchTopics()` 先将整个 JSON 解为 `HotTopicEnvelope`，其中 `data.list.ret` 是严格的 `[TopicPayload]`，且 `TopicPayload` 与 `TopicInfoPayload` 的展示字段均为必填的具体类型。Swift 的数组解码在任一元素失败时会抛错；`request` 随后统一映射为 `invalidResponse`。因此即使服务端返回 HTTP 200、`no == 0` 且大部分话题可用，一个异常话题也会让发现页显示“无法识别的数据”。

读取的真实匿名响应样本显示当前成功形态为顶层 `no/error/data`，以及 `data.list.ret` 中 30 个话题；其中 `mul_id`、`mul_name`、`topic_info.head_pic`、`topic_info.topic_desc`、`topic_info.real_discuss_num` 和 `topic_info.idx_bang` 当前类型分别为 string、string、string、string、number、string。该样本不能保证服务端始终维持这些展示字段或每一条记录的完整性。

本设计保持公开 HTTPS 热榜端点、匿名访问和现有领域模型不变；不使用 TiebaLite 的 Protobuf、Cookie、签名或私有接口。

## Goals / Non-Goals

**Goals:**

- 在顶层业务成功且至少有一条具备稳定 ID 与标题的话题时，渲染全部可恢复话题。
- 将可选/展示字段的缺失、null、字符串与数字的可兼容变化限定在单条解析边界。
- 对顶层结构缺失、业务拒绝和全量不可恢复数据保留准确且可重试的失败路径。
- 以源自真实匿名响应字段形态的匿名化 fixture、损坏单条 fixture 和真机加载验证证明修复。

**Non-Goals:**

- 不保证在服务端完全改变端点语义时继续加载。
- 不合成话题 ID、标题或伪造热门内容。
- 不添加登录、Cookie、请求签名或非公开客户端协议。

## Decisions

### 将容错边界设为单条话题，而非吞掉整份响应

保留严格的 HTTP 状态和顶层业务码检查；在 `ret` 数组内部以可失败元素包装或等价的逐元素解析隔离解码失败。单条记录只有稳定 ID、标题均可用时才转换为 `HotTopic`；失败条目被丢弃并可记录为诊断信息，但不会中止其他条目。

替代方案是完全使用 `JSONSerialization` 并在整个数据层散布字典访问。该方案会失去现有 Codable 类型边界、增加转换分支且更难测试，故不采用。

### 将非核心展示字段建模为默认值或兼容标量

图片、摘要、讨论数和排名不决定话题能否被浏览。解析层将它们视为可选展示信息：缺失/null 使用安全默认值；服务端数字/字符串漂移使用受限的无损转换。URL 仍通过既有 HTTPS 标准化和 URL 校验，非法值不产生图片 URL。

身份字段 `mul_id`、`mul_name` 不可恢复时跳过该条目，避免在 UI 中制造不可导航或无标题的话题。

### 以“至少一个可恢复话题”为成功阈值

业务码为成功但 `ret` 缺失、不是数组或全部条目无效时，维持 `TiebaAPIError.invalidResponse` 或 `emptyTopics` 的明确语义（实现时按现有错误呈现选择最准确值），并让 `HotFeedModel` 使用既有失败状态和重试操作。已有内容刷新失败时保持旧内容的行为不变。

### 用真实形态 fixture 验证，而不把临时响应带入仓库

从 `/private/tmp/tieba-hot-ios.json` 提取字段结构并创建不含账号、Cookie、请求头或不必要真实文案的匿名化测试 fixture。测试必须覆盖：真实成功形态得到可用话题；在同一批数据中插入一条损坏记录仍保留其他记录；可选字段缺失/类型变化使用安全默认；顶层无效响应仍失败。测试通过自定义 `URLProtocol` 或可注入 `URLSession` 覆盖真实 `TiebaAPIClient` 的解码路径，而非只测试私有 Payload 类型。

## Risks / Trade-offs

- [服务端将稳定 ID/标题也移除] → 没有可安全导航的领域对象；全部不可恢复时显示可重试错误，不伪造内容。
- [容错过宽掩盖协议彻底变化] → 顶层结构保持验证，测试明确全量无效仍失败，并将被丢弃的条目限定为元素级。
- [fixture 失去现实代表性] → fixture 从实测公开成功响应字段形态派生，并保留损坏记录回归案例。
- [真机网络/服务端波动] → 真机成功截图或测试日志仅作为最终完成证据；若被网络阻断，保留命令输出且不得声称端到端通过。

## Migration Plan

1. 为热门响应引入元素级容错和可选展示字段转换，保持 `HotFeedServing` 与 UI 领域模型接口不变。
2. 添加匿名 fixture、损坏单条 fixture 与 `TiebaAPIClient` 网络解码测试。
3. 在构建、测试、静态分析通过后，在已连接 iPhone 上启动应用并验证发现页显示热门话题、下拉刷新以及失败后的重试。
4. 若回归，将数据层回退到上一个提交；UI 与接口不需要迁移。

## Open Questions

- 真机失败响应的原始 body 尚未捕获；实现后如仍出现失败，应以脱敏响应诊断顶层结构或业务码，而不是猜测并扩展私有协议。
