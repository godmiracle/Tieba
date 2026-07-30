# Planning Context

## User intent

参考 zzc10086/TiebaLite 修复首页“推荐帖子暂不可用”，使默认推荐分段展示可读的推荐帖子。

## Existing evidence

- Current change `prioritize-recommended-post-feed` tried an anonymous form POST to `https://tiebac.baidu.com/c/f/excellent/personalized` with only `load_type` and `pn`; all probes returned business error `110001`, no `thread_list`.
- TiebaLite 4.0-dev implements `personalizedProtoFlow` through `/c/f/excellent/personalized?cmd=309264` and builds a protobuf request body with `PersonalizedRequestData`; it maps `thread_list` plus `thread_personalized` and supports refresh/page load.
- TiebaLite source is available at `/private/tmp/TiebaLite-source`; inspect exact request/proto/decoder behavior before defining iOS changes.
- Current iOS project has `TiebaMobileReadOnlyRequestBuilder`, custom protobuf decoding for forum/thread/post endpoints, and a native detail route.
- PR #2 currently carries an accurate unavailable state; this new change must replace it only with verified working data behavior and preserve true failure states.

## Scope

- Implement the personalized posts feed, its request/response handling, UI state, refresh/paging and fixture/real-device verification.
- Keep the recommendation-first home layout and existing hot feed separate.

## Planner durable findings (2026-07-28)

- TiebaLite's active personalized implementation is protobuf, not the form-only request previously probed: `OfficialProtobufTiebaApi.personalizedFlow` posts to `https://tiebac.baidu.com/c/f/excellent/personalized?cmd=309264`; `MixedTiebaApiImpl` wraps `PersonalizedRequest` in multipart `data`, uses V12 pipeline, and sends refresh `(1,1)` / append `(2,page)`.
- `Personalized.proto` fixes the wire layout needed for a minimal iOS probe: outer request `data=1`; request data includes `common=1`, `tag_code=2`, `need_tags=3`, `load_type=4`, `page_thread_count=5`, `pn=6`, display/network fields 7–11, 22–29, `app_pos=36`; response has `error=1`, `data=2`, and data has `thread_list=2`, `thread_personalized=7`. This is source-level protocol evidence only; no successful iOS anonymous result has yet been observed.
- TiebaLite V12 pipeline also supplies Android-generated CUID/device/cookie/account-adjacent material. The iOS solution must not copy this material. A project-owned local anonymous identity provider is an explicit dependency and the real probe is the external gate.
- Existing iOS `TiebaMobileReadOnlyRequestBuilder` already sends protobuf multipart requests to `tiebac.baidu.com`; `TiebaReadOnlyResponseDecoder` already decodes the shared `TBProtoThreadInfo` fields and maps most `ThreadSummary` inputs. A minimal personalized envelope plus optional `agree_num=124` support has smaller blast radius than a full generated protocol import.
