# Planning Context

## User intent

- 首页将“推荐”放在“热榜”前面，默认显示推荐。
- 推荐区必须是推荐帖子内容，不是推荐贴吧卡片。
- 热榜也呈现帖子内容。
- 产品布局参考 zzc10086/TiebaLite。

## Verified TiebaLite reference

- 4.0-dev contains `ITiebaApi.personalized(loadType, page)` described as 15 personalized posts per page.
- Its endpoint is `/c/f/excellent/personalized`; it uses `thread_list` plus `thread_personalized` metadata.
- It has refresh/load-more semantics via `load_type` and page.
- TiebaLite invokes an official client/protobuf API path. This project must explicitly decide and test its own request contract rather than copying credentials or assuming compatibility.

## Current project findings

- Current `RecommendedForumListModel` calls `forumrecommend` and returns forums, not posts.
- `HotFeedModel` / `TiebaAPIClient` already maps hot posts to `ThreadSummary`.
- Read-only thread detail uses `NativeThreadDetailView` and is the current accepted product route.
- Existing PR #1 holds navigation/native-reader work; this change must not alter its already-delivered files without a documented dependency and should use a separate feature branch/PR when implementing.

## Constraints

- Preserve the current hot-feed behavior and show it in the secondary tab.
- Do not model forum cards as recommended posts.
- Verify recommendation endpoint availability and payload shape using fixture/real read-only evidence before treating it as production-ready.

## Planner durable findings (2026-07-28)

- TiebaLite 4.0-dev evidence: `ITiebaApi.kt` documents personalized posts at 15 per page with refresh `loadType=1`, load-more `loadType=2`, and page parameter; `OfficialTiebaApi.kt` declares `POST /c/f/excellent/personalized` with form fields `load_type` and `pn`; its ViewModel keeps refresh/load-more state and associates `thread_list` with `thread_personalized` metadata. Its official call also carries Android-specific client headers and optional client token, so this is endpoint/behavior evidence only, not an iOS request recipe.
- Current iOS `forumrecommend` route is a separate protobuf card decoder (`TiebaRecommendationResponseDecoder`) returning `TiebaRecommendedForum`; it is not a post feed. `HotFeedModel` already provides the independent 热榜 post path and `ThreadSummary → NativeThreadDetailView` navigation.
- Current iOS read-only service has no personalized endpoint or generated personalized protobuf type. The new feed must have a dedicated service/model/decoder boundary and must be gated on verified anonymous response evidence before production wiring.
- Existing PR #1 work is at `cecb8b2` (plus follow-up commits) and owns current AppRootView/HotFeedView recommendation-forum composition. This change depends on that delivered base, moves only the homepage recommendation branch, and leaves account gates, hot request behavior and native reader validation outside its scope.
