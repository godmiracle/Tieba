## 1. Request-state integrity

- [x] 1.1 Add request generation or equivalent current-request tokens to the hot榜 and recommended-feed models, and check the captured token after every state-affecting await before replacing content, pagination state, loading state, or success state.
- [x] 1.2 Add the same current-request/context protection to贴吧主题列表刷新 and native thread detail refresh/pagination, including topic/detail changes and overlapping reloads.
- [x] 1.3 Add explicit refresh error and retry state to the affected feed/detail presentation paths while preserving existing content on refresh failure and clearing the error only on a current successful refresh.
- [ ] 1.4 Add deterministic deferred/fake-service tests for overlapping refreshes, topic/detail context changes, stale success, stale failure after current success, and current refresh failure with existing content.

## 2. Official login single-flight

- [x] 2.1 Change `AccountLoginModel` and the official-login presenter coordination so one in-flight login owns the WebKit process and its completion state across all existing entry points.
- [x] 2.2 Define and implement terminal cleanup for login success, failure, cancellation, and WebKit-start failure so no checked continuation is overwritten or left waiting.
- [ ] 2.3 Add deterministic login tests covering concurrent/repeated triggers, single WebKit-flow creation, shared or explicit in-progress completion semantics, every terminal path, and a subsequent login after cleanup.

## 3. Search and identity/data compatibility

- [x] 3.1 Bind search pagination to an immutable submitted snapshot of mode, forum name, keyword, and its request token; invalidate the prior snapshot when a new search is submitted and reject late mismatched pages.
- [ ] 3.2 Add deterministic search tests for edited-but-unsubmitted fields, a new submission while old pagination is pending, matching-context append, and rejection of old results.
- [x] 3.3 Replace account-message fallback identities that depend on page/index or ordering with a deterministic identity based on stable message fields, while retaining server IDs as the preferred identity.
- [ ] 3.4 Add message merge tests for overlapping pages, moved sort positions, server-ID messages, distinct no-ID messages, and deterministic de-duplication.
- [x] 3.5 Persist `forumID` in new local browsing-history snapshots and decode it as optional so snapshots without the field remain readable without changing the existing storage key.
- [ ] 3.6 Add compatibility tests for new snapshots, old snapshots without `forumID`, and mixed-format history data while preserving all other record fields.

## 4. Verification and handoff evidence

- [x] 4.1 Run the focused account-login, state-race, search-context, message-identity, and browsing-history tests, recording any environment block instead of treating an unrun test as passing.
- [x] 4.2 Run the project build and applicable test/build-for-testing commands using the existing project configuration; distinguish source failures from signing, simulator, dependency, or other environment failures.
- [x] 4.3 Run `git diff --check` and review the resulting diff to confirm only the proposal-scoped source, tests, and planning artifacts changed and no application source is modified during this planning phase.
- [x] 4.4 Run `rasen validate --changes --strict` and record the result together with the completed artifact paths and any remaining real-device/network acceptance boundary.
- [ ] 4.5 Return `DONE` with the three artifact paths only when all requested planning artifacts exist and final status is available; if a required command or artifact write is blocked, return `HANDOFF` with the exact command, exact error, and remaining artifact/file.
