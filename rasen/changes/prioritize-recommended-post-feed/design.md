## Context

PR #1 (`replan-tiebalite-navigation`) has already made 首页 the default tab and placed a segmented `HotFeedView` there. Its current order is 热榜 then 推荐; the 推荐 branch uses `RecommendedForumListModel` and `forumrecommend`, which yields `TiebaRecommendedForum` cards rather than posts. The hot branch has its own `HotFeedModel`, topic selection, refresh semantics and `ThreadSummary → NativeThreadDetailView` navigation.

TiebaLite 4.0-dev documents a `personalized(loadType, page)` feed: `ITiebaApi.kt` calls it “每页 15 贴”, and `OfficialTiebaApi.kt` declares `POST /c/f/excellent/personalized` with `load_type` and `pn`. Its repository removes live items before UI consumption and its ViewModel refreshes with `(1, 1)` and loads more with `(2, nextPage)`. That reference also contains Android-specific headers, an optional client token and protobuf/client request paths. None establishes a compatible anonymous iOS contract. The current iOS read-only client has no personalized endpoint, model or generated personalized protobuf type; it has a custom forum-card protobuf decoder and generated types for other endpoints.

## Goals / Non-Goals

**Goals:**
- Make 推荐 the first/default homepage section and make its content a real post feed.
- Preserve a wholly independent 热榜 model and UI in the second section.
- Introduce a testable service boundary, robust mapping to `ThreadSummary`, separate refresh/pagination state, fixture coverage and native-detail navigation.
- Require real anonymous-response evidence before enabling a production personalized request.

**Non-Goals:**
- Copying TiebaLite’s client token, User-Agent/device identity, protobuf payload, signature, account data, dislike/agree actions, filtering preferences or source implementation.
- Login, personalization controls, recommendation feedback, recommendation explanations, account data, caching/sync or changes to `NativeThreadDetailModel`.
- Deleting `forumrecommend`, `RecommendedForumListModel`, `RecommendedForumListView` or the existing forum-thread route; this change only removes them from the homepage recommendation semantic.
- Reopening PR #1’s account-gate scope, or changing `restore-native-thread-content` ownership and acceptance criteria.

## Decisions

### 1. Gate production integration on an anonymous-contract probe

The first implementation task is a bounded, no-account probe and evidence capture. It must confirm an HTTPS request constructible from project-owned anonymous fields, a non-auth/non-challenge response, the response media/encoding, top-level success semantics, pagination signal or observed next-page behavior, and at least one recoverable thread. It must store only a distilled/fully redacted result in the change work directory and fixture-safe structural data in tests.

If the probe requires identity, token, cookie, signature or client emulation, fails anonymous access, or lacks a stable mappable shape, the implementation stops before enabling the endpoint. The recommended section remains an honest unavailable state; it must not silently display `forumrecommend` cards or hot-feed content as a substitute.

Alternatives considered: copy TiebaLite request fields (rejected: Android/private identity and no iOS evidence); infer a protobuf schema from unrelated endpoints (rejected: unverified); continue showing forum cards (rejected: violates requested content semantics).

### 2. Add a distinct personalized-feed protocol and page model

Extend the project’s read-only boundary with a focused request/page API, rather than extending `HotFeedServing` or reusing `TiebaThreadPage`. The request carries page and load intent; the response carries mapped `ThreadSummary` entries plus an explicit `hasMore`/pagination result only if confirmed by the probe. `RecommendedPostFeedModel` owns its load state, refresh state, page cursor and deduplication by thread ID. It calls the dedicated read-only service; the hot model remains unchanged.

```text
首页 Picker
├─ 推荐 (default)
│  └─ RecommendedPostFeedModel
│     └─ TiebaReadOnlyServing.fetchPersonalizedPosts
│        └─ verified anonymous request + decoder
│           └─ ThreadSummary → NativeThreadDetailView
└─ 热榜
   └─ HotFeedModel → topics + hot threads → NativeThreadDetailView

Legacy forumrecommend → retained Data/Features capability, not an 首页推荐 fallback
```

Alternatives considered: one aggregate homepage model (rejected: independent failures/lifecycles become coupled); map to `TiebaReadOnlyThread` (rejected: its page/forum assumptions are not established for this endpoint); duplicate a new detail path (rejected: native detail is already the accepted route).

### 3. Decode only verified fields and tolerate individual item drift

The decoder is created only after observed response encoding/schema is established. It validates top-level success first, requires a positive thread ID and title-or-body text per item, normalizes optional display data and constructs `ThreadSummary`. The system skips malformed entries but turns a successful page with no recoverable entries into an empty page; a top-level failure remains an error. Page append deduplicates IDs and preserves content on append failure.

### 4. Move, do not destroy, recommended-forum functionality

`RecommendedForumList*` stays buildable and separately testable during this change, but is removed from `HotFeedView`’s “推荐” branch. No destination is promised now because product placement (search/discover/later section) has not been decided. Its current code does not become an implicit fallback. A future change can give it a dedicated entry after its product role is agreed.

### 5. Treat PR #1 as an upstream boundary

Implementation begins from PR #1’s delivered commit/merged base. This change may touch its homepage composition and fixture wiring only to replace the recommendation branch. It must not modify account-gated tabs, hot-feed request semantics, or native reader data/validation. Delivery uses a new feature branch and PR; any accidental overlap is reviewed explicitly.

## Risks / Trade-offs

- [Endpoint is not anonymously usable from the project contract] → fail the external gate, keep the page honest and do not ship a false forum-card substitute.
- [Response is protobuf/opaque without a confirmed schema] → capture only redacted shape evidence; add a decoder only after a legal/project-owned fixture demonstrates mapping.
- [Personalized feeds repeat or have no reliable has-more field] → de-duplicate by ID; stop pagination only on verified exhaustion semantics, otherwise surface a bounded retry/end state rather than infer indefinitely.
- [Recommendation offline coverage masks production mismatch] → require both fixture tests and a physical-device anonymous smoke test before delivery.
- [PR #1 is unmerged or its base changes] → rebase/merge the dependency first and restrict diff review to this feed’s files.

## Migration Plan

1. Complete and record the anonymous-contract probe before writing production request/decoder code.
2. Add domain/service/request/decoder/model boundaries and fixtures from the validated shape.
3. Replace the homepage recommendation branch, set the picker order/default and retain the hot branch unchanged.
4. Run unit, fixture UI and physical-device anonymous smoke tests; verify the recommendation row opens `NativeThreadDetailView`.
5. If the endpoint is later rejected or regresses, remove/disable only the new endpoint branch and preserve the explicit unavailable state; do not restore forum cards under the 推荐 label.

## Open Questions

- What exact iOS-compatible anonymous request fields, encoding and endpoint response schema does the probe establish?
- Does the validated response expose a reliable `hasMore` indicator, or must pagination use a documented page-size/exhaustion rule?
- Where should the retained 推荐贴吧 discovery capability appear after it leaves 首页? This change deliberately leaves it without a new UI destination.
