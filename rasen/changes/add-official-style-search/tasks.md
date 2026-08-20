## 1. Search contracts and network adapter

- [x] 1.1 Add explicit forum-search and thread-search request/result models, stable result identity, optional forum context, and page metadata.
- [x] 1.2 Add separate anonymous read-only endpoints for `/mo/q/search/forum` and `/mo/q/search/thread`, including query encoding and optional forum restriction.
- [x] 1.3 Decode the official `no/error/data` JSON shapes for exact/fuzzy forums and thread `post_list`, including mixed string/number fields and protocol errors.
- [x] 1.4 Update the read-only client, production service protocol, mock service, and UI Fixture service to expose the new search contracts without changing detail endpoints.

## 2. Search state and presentation

- [x] 2.1 Replace the two-mode SearchModel flow with comprehensive, forum-only, and post-only scopes plus independent forum/post section states.
- [x] 2.2 Preserve immutable submitted query context and request-token checks across combined requests, scope changes, retries, and post pagination.
- [x] 2.3 Rebuild SearchView with the official-style input bar, scope tabs, exact/related forum sections, post cards, keyword highlighting, clear/cancel, empty/error/retry states, and stable accessibility identifiers.
- [x] 2.4 Reuse existing ForumThreadsView and NativeThreadDetailView navigation, carrying forum/thread context and leaving anonymous follow actions out of scope.

## 3. Deterministic and UI coverage

- [x] 3.1 Add request-builder and decoder tests for official forum/thread responses, mixed field types, pagination, missing data, and server errors.
- [x] 3.2 Add SearchModel tests for comprehensive partial failure, submitted-context pagination, stale response rejection, result de-duplication, and scope entry defaults.
- [x] 3.3 Extend UI Fixture data and TiebaUITests for comprehensive search, forum/post tabs, related forums, keyword highlighting, empty/error states, and both navigation routes.

## 4. Documentation and verification

- [x] 4.1 Update README search capability wording to describe the implemented scopes and the non-goal of unimplemented user/live search.
- [x] 4.2 Run focused tests, full project build/test where available, `git diff --check`, and strict Rasen validation; record real-device/network acceptance boundaries.

> 验证记录：本 change 的 `rasen validate add-official-style-search --type change --strict` 已通过；全局 `rasen validate --changes --strict` 仍会报告其他历史 change 的既有 spec 不一致，不属于本 change。
