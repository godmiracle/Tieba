## Context

`prioritize-recommended-post-feed` put 推荐 before 热榜 but deliberately left it in an honest unavailable state after a form-only request to `https://tiebac.baidu.com/c/f/excellent/personalized` (`load_type=1&pn=1`) returned `error_code=110001`. The iOS read-only layer already builds multipart protobuf requests for `tiebac.baidu.com`, carries no login credentials, decodes common `TBProtoThreadInfo` fields, and routes `ThreadSummary` to `NativeThreadDetailView`. It has no personalized endpoint or response envelope.

TiebaLite `4.0-dev` establishes the protocol *shape*, not an iOS success guarantee: `OfficialProtobufTiebaApi` sends `POST https://tiebac.baidu.com/c/f/excellent/personalized?cmd=309264`; `MixedTiebaApiImpl.personalizedProtoFlow` serializes `PersonalizedRequest` in a multipart part named `data` and selects the V12 protobuf client pipeline. `Personalized.proto` defines outer `data` field 1, `PersonalizedRequestData` fields `common=1`, `tag_code=2`, `need_tags=3`, `load_type=4`, `page_thread_count=5`, `pn=6`, `sug_count=7`, `scr_w=8`, `scr_h=9`, `scr_dip=10`, `q_type=11`, `need_forumlist=22`, `new_net_type=23`, `pre_ad_thread_count=26`, `new_install=27`, `request_times=28`, `invoke_source=29`, `app_pos=36`; response `error=1`, `data=2`, and response data `thread_list=2`, `thread_personalized=7`. TiebaLite refreshes with `(load_type=1,pn=1)`, appends with `(2,nextPage)`, and filters live items before rendering.

TiebaLite also supplies Android-generated device/account-adjacent headers, cookie and `CommonRequest` values. Those values must not be copied. The implementation must first determine which project-owned, locally generated anonymous fields the server accepts on iOS and preserve a true failure state if that condition is not met.

## Goals / Non-Goals

**Goals:**
- Verify an iOS request contract and use it to render a real default 推荐 post feed.
- Keep request construction, protobuf decoding, feed state and homepage composition independently testable.
- Map recoverable personalized `ThreadInfo` to the existing `ThreadSummary → NativeThreadDetailView` route.
- Provide refresh, bounded paging, de-duplication and precise failure behavior without changing 热榜.

**Non-Goals:**
- Porting TiebaLite code or using Android identity/account fields, cookies, tokens, BDUSS, STOKEN, IMEI, OAID, existing device identifiers, signatures or recommendation feedback actions.
- Promising anonymous availability before a successful real iOS probe, implementing login/personalization controls, or changing native thread detail behavior.
- Falling back to hot posts or `forumrecommend` cards under 推荐.

## Decisions

### 1. Probe the protobuf route before replacing the production unavailable path

The first implementation action creates a diagnostic-only probe using the same iOS `TiebaMobileReadOnlyRequestBuilder` code path proposed for production. It sends a protobuf multipart request to `https://tiebac.baidu.com/c/f/excellent/personalized?cmd=309264` with `x_bd_data_type: protobuf`, a `data` part, no Cookie/BDUSS/STOKEN/client token, and only locally generated anonymous installation values selected by the probe. The protobuf payload is `PersonalizedRequest(data: PersonalizedRequestData(...))`, with `load_type=1`, `pn=1`, `page_thread_count=11`, `need_tags=0`, `pre_ad_thread_count=0`, `sug_count=0`, `tag_code=0`, `q_type=1`, `need_forumlist=0`, `new_net_type=1`, `new_install=0`, `request_times=0`, `invoke_source=""`, screen dimensions/density and `app_pos` as in the source schema.

The probe records only redacted request field names, HTTP status/content type, protobuf parse result, response error code/message and counts/field-presence of recoverable threads in `work/research/`; it never stores content, IDs, headers or local identifiers. Success requires: HTTP 2xx; protobuf `PersonalizedResponse` decoding; `error.errorno == 0`; at least one `thread_list` entry with positive `id` and a title or recoverable first-post text; and a repeat fetch/second-page observation that does not require account material. A `110001`, protocol error, challenge, response parse failure or a condition requiring forbidden identity is failure. On failure retain the current unavailable state and report the actual reason; do not wire the feed as successful.

Alternative: reuse the prior signed/form request (rejected: it already proved incomplete). Alternative: copy TiebaLite’s Android request identity (rejected: it is not project-owned/iOS evidence).

### 2. Add a narrow protobuf endpoint and generated envelope alongside existing read-only messages

Add `.personalizedPosts(PersonalizedPostPageRequest)` to `TiebaReadOnlyEndpoint`, `fetchPersonalizedPosts` to `TiebaReadOnlyServing`, and a `TiebaPersonalizedPostPage` result with `[ThreadSummary]`, requested page and a probe-verified continuation decision. `TiebaMobileReadOnlyRequestBuilder` gets a dedicated `makePersonalizedProtobufRequest`, retaining the established multipart builder but encoding only fields validated in Decision 1. The response decoder adds minimal SwiftProtobuf messages for `PersonalizedResponse`, `PersonalizedResponseData`, and `ThreadPersonalized`; it reuses/extends `TBProtoThreadInfo` only for fields needed by `ThreadSummary` (including `agree_num=124` if present) rather than importing an unrelated full Android schema.

Map each thread as: `id ← ThreadInfo.id`; `forumName ← forum_name(28)` with a safe empty/default display fallback; `title ← title(3)` or decoded `first_post_content(142)` text; `summary ← first-post text when title exists`; `authorName ← author.name_show/name`; `replyCount ← reply_num(4)`; `agreeCount ← agree_num(124)`; `createdAt ← create_time(45)` or a deterministic safe date for display. Avatar is optional and only mapped if an observed field is decoded; missing/unknown fields are not inferred. Skip malformed rows, but top-level errors remain errors and a successful page with no recoverable threads becomes an empty page.

Alternative: decode a JSON `PersonalizedBean` (rejected: the active TiebaLite path uses protobuf and the previous JSON/form contract failed). Alternative: reuse `TiebaThreadPage` (rejected: its forum/page metadata is not present in `Personalized.proto`).

### 3. Make local anonymous installation identity explicit and disposable

Create an injected `AnonymousInstallationIdentityProviding` boundary. It produces non-account, project-owned locally generated values that the probe establishes as necessary (for example a UUID-derived client/install identifier and display/platform metadata); it is persisted only in app-local storage when stability across pagination is required and can be reset by reinstall/reset. The provider returns no cookies, tokens or account secrets. Request construction receives it explicitly so tests use deterministic fixture identities and production code never reaches account storage.

The exact accepted identity field set is deliberately an implementation-time probe result. The implementation must not add a field merely because TiebaLite has it. If server acceptance cannot be achieved under this boundary, the endpoint remains unavailable.

### 4. Replace availability checking with a dedicated feed model only after the gate passes

`RecommendedPostFeedModel` owns `threads`, first-load/refresh/load-more state, current page, `hasMore`, error and a set of seen IDs. It uses `load_type=1,pn=1` for initial/refresh, replaces data only after a successful refresh, and uses `load_type=2,pn=current+1` for a non-concurrent append. The continuation rule is selected only from probe evidence: explicit server pagination metadata if observed; otherwise a bounded page-size/exhaustion rule recorded by the probe. Append failures preserve current rows.

`HotFeedView` keeps its `HomeSource.recommendation` default but hosts the new list/state view. It removes `RecommendedPostsAvailabilityModel` and `RecommendedPostsUnavailableView` only after the working feed and a true error/empty view replace them. 热榜 retains its existing model, topic strip, request and navigation untouched.

### 5. Test structural data and then validate the external boundary on device

Unit fixtures use locally authored/minimal protobuf bytes and no captured user/service content. They validate request URL/query/content type/data part, decoder success/error/malformed item behavior, mapping and model lifecycle. Debug UI fixtures inject a deterministic personalized service for 推荐 list, refresh/append and native-detail navigation; a failure fixture verifies that a real error is never represented as forum/hot content. Physical iPhone verification uses the same anonymous builder as production, checks the default segment, live list or truthful failure, refresh, one guarded page append, and native detail.

## Risks / Trade-offs

- [The server rejects all project-owned anonymous identities] → retain the unavailable view with a diagnostic-safe retry; do not manufacture content or copy Android fields.
- [The response schema or needed ThreadInfo fields drift] → reject the top-level protocol or skip only malformed rows; fixtures pin the minimal supported schema.
- [No reliable pagination flag is present] → only enable the observed bounded continuation rule; never endlessly request pages.
- [Persistent anonymous ID could become an account surrogate] → scope it to app-local random installation data, provide reset, and prohibit account/browser storage access.
- [Fixture success masks server regression] → require a real-device anonymous smoke result for delivery and retain failure UI.

## Migration Plan

1. Run and record the redacted protobuf contract probe before production wiring.
2. If it passes, add endpoint/identity/decoder/domain/model tests, then switch the 推荐 branch to the feed.
3. Run fixture tests and iPhone smoke tests before shipping; retain 热榜 regression checks.
4. If the endpoint regresses, gate only the 推荐 feed behind its actual failure view; rollback the new endpoint/model without changing recommendation-first navigation or 热榜.

## Open Questions

- Which subset of project-owned local anonymous identity fields is accepted by the real service, if any?
- Does a successful protobuf response expose reliable pagination metadata, or must end-of-list be inferred from observed page size/empty page behavior?
- Does the observed `ThreadInfo` include an avatar field that can be safely added to the minimal decoder?
