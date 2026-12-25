# 原生正文内联链接及表情契约（独立候选）

基于 PR13 8df4c67/tree 34c0aa6a。参考指定 GPL 项目，仅核验公开字段/行为，不复制实现、资产、名称映射或改变许可证。既有 protobuf PbContent type1、type2/11 参考合约分别使用 text/link 和 text/c；type4 提及显示文本（参考字段15用户ID未在本项目建立真实在线契约，也无已验证的公开用户详情 route）。

## 实际有限只读证据

- 使用既有匿名 FRS 与 pb/page protobuf 请求格式，仅一页摄影吧列表及前三条公开详情，共4个 HTTP200/error0。protobuf 类型合计 type0=5、type3=1；未观察到 type1、2、4、11，不将合成字段称为真实在线验收。未记录帖子 ID、作者、身体正文、URL/query 或凭据。
- 指定参考公开的官方资产路径，经匿名 HEAD 实际验证 `https://tb2.bdstatic.com/tb/editor/images/client/image_emoticon{1,2,25,99}.png` 四个明确文件均 HTTP200、image/png。不外推其它编号或名称→编号关系，不复制/内置图片文件。只有服务器显式给出这四个精确 token 才尝试匿名读取临时显示；其它 token 保留原文字或原 token，空才使用通用「[贴吧表情]」。真实帖子 token 匹配、图片体及可显示性仍待确认。
- 公开论坛网页 route `https://tieba.baidu.com/f?kw=...` HEAD 403，未绕过；本轮未证实真实服务器的论坛链接 fragment 路由。因此普通实际 HTTPS 目标在正文作为可选链接，用户点击后预览确认，再自行打开；不宣称已实现专属原生贴吧/用户资料跳转，@显示文本保留、不按昵称猜身份。只对实际返回的精确官方 HTTP tieba.baidu.com 进行 HTTPS 升级；其它 HTTP、非HTTPS、凭据、非默认端口、控制字符等不作为可点击目标。不自动发任何请求到外链。

## 实现和验收边界

- 主楼、回帖和楼中楼复用既有 ThreadOrderedContentView。相邻文本、链接与真实代码语义仍同一可选 native Text 段落，图片/视频原出现位置不变。内联官方 PNG 用专用匿名 ephemeral、禁止重定向/账号 Cookie、128KiB 单图上限、512px 源尺寸及48px 缩略限制；最多四个已证 key、并发同键合并与短失败冷却。VoiceOver 使用原文回退。无大依赖或持久资源下载。
- 新增合成 wire fixtures 验证链接、明确提及文本、真实表情文字/已知代码/未知回退、恶意URL、原图片与视频排列；新增实际 Mock UI 验证原位内联、链接确认/取消，无外部打开。原媒体 UI 中通用占位变为真正原始 token，保留所有顺序、失败、重试、返回断言。
- 本轮独立提交未编译/设备测试（等待整合串行真机，按用户规范未启动模拟器）。实际 UI 可点击、真实 CDN body、原生贴吧/用户 route 等尚待验证。

## Stage 1 整合真机结果

2026-12-26，精确树 `dafab5ba48e329fdb5b17a09da15ab267decec50`：iPhone 15 Pro 186/186 单测，9/9 Mock UI；`testRichBodyPreservesFallbackMentionAndConfirmsLinkWithoutOpening` 14.136s 通过，确认链接、取消及原文字/未知提及均保留；旧媒体顺序/失败重试通过。真实服务器对应 token 与专属路由仍未证，不声称已经实现原生用户/贴吧跳转或真实线上表情显示。
