# 热榜、搜索媒体与详情预览预算（独立候选，2026-12-26）

## 有界匿名证据

只复用已有 `/mo/q/hotMessage/list`、`/mo/q/hotMessage/thread`、`/c/s/searchpost` 的读取合同和匿名请求配置。HTTP200/业务成功，不使用账户、Cookie、验证码、额外帖子详情或图片/视频下载；只记录聚合字段/类型/域名统计，无具体主题、正文、用户或 URL。

- 热榜两首屏分别16/17主题，共24主题包含 `media` 数组，明确30张图片及1条 flash。另一次同形态热榜 metadata 复核：17条 `type=pic` 均有 `small_pic`（HTTPS tiebapic resize 路径）及 `big_pic`（HTTPS tiebapic /forum/pic/item），water_pic 为带缩放语义的另一个字段。没有核实原图字段；**不**将 big_pic/water_pic 作为原图。另有 `type=flash` src（tb1.bdstatic.com 非直链播放器）不作为图片或视频；同主题独立 `video_info.video_url` 确认为 HTTPS tb-video.bdstatic.com MP4，thumbnail_url 为 HTTPS tiebapic resize JPG。按既有可信主机/直接MP4校验，拒绝未知、凭据或非直接链接。
- 搜索四次共96条公开结果，仅 content 文本/HTML，无独立、可信的图片组、视频或缩略/大图/原图元数据；前两次共6个 img 标签（4个 static 编辑器主机、2个 HTTP imgsrc），未证实预览原图/尺寸语义，后两次未出现 img。因为无法区分帖子图片、表情与可用缩略资源，不猜测、不从 HTML 中任意提取媒体联网、不增加每条详情请求。搜索保持原文本列表和导航，真实媒体合同待进一步证据，不宣称已支持。
- 热榜 JSON 独立容错解析小图、大图及独立 video_info，复用 ThreadListMediaCard/原生图库/明确手点视频；正文仍单独进入详情。图库保留所有实际有效图片顺序，仅前三个入口，无可信原图时原图菜单明确说明。没有从其他字段推导 URL。

## 具体性能边界

现有详情正文用 ThreadBoundedImage 的 AsyncImage，虽有加载时间上限但无明确解码分辨率上限；长图及图片密集楼层可能持有原尺寸位图。同组件也承担可缩放图库，故只在可信 HTTPS 百度 CDN 的 **正文内联预览** 启用复用已有流式限字节/共享订阅/取消的独立 loader，不改变图库缩放画质、原图保存、未知 HTTPS 的既有行为：

- 实际响应体8 MiB上限（声明超限提前拒绝；未声明或实际超过时迭代终止，取消传输）。ImageIO 首帧最大1280 px，独立 NSCache 32 MiB成本配置/24张数量预算，每host最多2连接，离屏释放呈现位图及最后订阅取消。
- 已明确为 GIF/APNG/WebP 的 URL 保持既有渲染路径；其他URL如检测多帧，也回退既有渲染而非静止首帧（可能重新下载该动画，保留原行为）。原图预览超限或失败仍可点入原有独立图库；不修改用户原图保存。
- 原列表缩略图420px/2MiB及24MiB/96预算不变；可见缩略 index 改成惰性前缀，不为最多三项入口全量构建符合条件的索引数组。
- 缓存配置不是硬性内存总量证明，外部/动画及图库仍保留原有复用/加载路径。未执行 Instruments、真实长帖滚动或峰值测量，不承诺实际帧率改善。待根串行真机实测/用户真实长图验证。

独立候选保留默认 `ThreadBoundedImage` 签名行为；与富文本 slice 合并后，正文调用点明确传 `useInlinePreview: true`，图库默认 false（避免冲突）。新增真实热榜 JSON fixture（异形元素/无原图/未知URL）、实际 URLProtocol 流体/声明字节上限、合成1600px 静态下采样/多帧回退测试和热榜真实 Mock 入口（直接第二张、无原图提示、手点视频失败回列表、文字导航）。现有推荐/吧内/gallery 回归保留。仅静态检查，未自行构建、启动模拟器或安装；统一 T7 真机测试由根进行。

## Stage 1 整合真机结果

精确树 `dafab5ba48e329fdb5b17a09da15ab267decec50`：2026-12-26 iPhone 15 Pro 全量 186/186 单测及 9/9 Mock UI；热榜直达图库/视频失败返回/文字进详情 23.678s，推荐、吧内、详情媒体、图库原图和缩放退出回原位置均通过。实际缓存/匿名上限由合成单测覆盖；未额外下载真实媒体，未使用 Instruments，搜索真实媒体字段仍待确认。
