# Handoff: fix-code-review-state-races — implementer #1

## Original intent

This session was a bounded replacement implementation for `/Users/v/XBP/Tieba`, change `fix-code-review-state-races`. The requested scope was to implement the planned fixes for login single-flight completion safety, request-generation protection, visible refresh error/retry state while preserving old content, submitted search pagination context, stable authenticated-message identities, optional browsing-history `forumID` compatibility, and deterministic tests. The user explicitly prohibited agents, `ThreadWebView` changes, real-device behavior changes, unrelated features, and unbounded exploration.

## Position

Pipeline: `small-feature`. Completed stages: planning artifacts are present (`propose` is done in the run-state). Current stage: `apply` — required artifacts and the scoped source/test context were read; implementation was paused before any new code/test edits because the remaining work is broad and the user requested a bounded handoff if it could not be completed safely.

## Done / Remaining

Done:

- `rasen status --change "fix-code-review-state-races" --json` and `rasen instructions apply --change "fix-code-review-state-races" --json` were run; schema is `spec-driven`, with 18 pending tasks.
- Read the required planning artifacts: `planning-context.md`, `proposal.md`, `design.md`, `specs/request-state-integrity/spec.md`, and `tasks.md`.
- Read the scoped current models, presentation paths, account client/state models, local-history model, and the named test regions. The related `NativeThreadDetailView.swift` was read only to wire the explicitly required visible native-detail retry state; `ThreadWebView` was not inspected or changed.
- At session start, the worktree already contained modifications only in `Tieba/Features/HotFeed/HotFeedModel.swift` and `Tieba/Features/HotFeed/RecommendedPostFeedModel.swift`. Those edits were preserved and not rewritten in this session.
- No task checkbox in `tasks.md` was changed; the blackboard remains 0/18 complete.

Remaining:

- Tasks 1.1–1.4: finish and test generation protection/error-retry behavior for hot feed, recommended feed, forum threads, and native detail. The two existing hot-feed diffs are partial: their visible refresh banners are not wired, and the recommended-feed stale loading cleanup still needs review.
- Tasks 2.1–2.3: implement and test model-level login single-flight plus presenter completion ownership/cleanup for success, failure, cancellation, and WebKit-start failure.
- Tasks 3.1–3.6: bind search pagination to the submitted snapshot, add search tests, remove page/index from no-ID message fallback identities, add merge/identity tests, and add optional `forumID` to local snapshots with old/mixed-format compatibility tests.
- Tasks 4.1–4.5: run focused tests, project build/build-for-testing as applicable, `git diff --check`, strict Rasen validation, and record the real-device/network acceptance boundary.

## Key decisions (and why)

- Preserve the two pre-existing HotFeed diffs and inspect them in place; do not reset or overwrite user/previous-worker changes.
- Keep request protection local to each existing `@MainActor` model. Increment a generation/token when a content-changing operation starts and check it after every state-affecting `await` before writing content, cursors, loading flags, or success/error state.
- Keep refresh errors separate from content. A current refresh failure with existing content must leave the content/state usable and expose a retry action; an old failure must not overwrite a newer success.
- Make search pagination use an immutable submitted mode/forum/query snapshot and token, never the fields currently being edited.
- Keep server message IDs preferred; construct no-ID fallback identity only from stable message business fields, never page/index/sort position.
- Add `forumID` as an optional Codable field to `LocalThreadSnapshot`, preserving the existing storage key and decoding old snapshots as `nil`.
- Login should have one model-owned in-flight operation and one presenter-owned WebKit completion path. Duplicate callers must share the terminal result or receive one explicit terminal in-progress result; no checked continuation may be overwritten or left suspended.

## Dead ends & gotchas

- The first context probe used the Claude runtime and returned `no-transcript`; this is a Codex host. The required Codex probe succeeded with `contextTokens=195468`, `limit=258400`, `pct=0.756455`, `remainingTokens=62932`, and `shouldHandoff=true`.
- The user reported that the prior apply worker timed out before changing files, but the current worktree already showed the two HotFeed source diffs. Treat them as existing worktree state and verify ownership before changing them; do not assume they are complete.
- No tests, build, `git diff --check`, or `rasen validate --changes --strict` were run in this session. Do not report them as passing.
- No agents were spawned.

## Eliminated hypotheses (MANDATORY for fixer/debugger roles)

- None were newly eliminated in this session. No runtime reproduction or verification was performed; the current hypotheses and acceptance boundaries remain those recorded in the change planning artifacts.

## Working set

Existing source diffs:

- `/Users/v/XBP/Tieba/Tieba/Features/HotFeed/HotFeedModel.swift`
- `/Users/v/XBP/Tieba/Tieba/Features/HotFeed/RecommendedPostFeedModel.swift`

Scoped files read for continuation include the account login model/presenter, hot/recommended/forum/search/native-detail models and views, authenticated client/state models, local profile library, and `TiebaTests/TiebaTests.swift` plus `TiebaTests/AccountLoginTests.swift`. Planning artifacts remain under `/Users/v/XBP/Tieba/rasen/changes/fix-code-review-state-races/`. The handoff pointer is recorded in `.rasen/changes/fix-code-review-state-races/ephemera/auto-run.json`.

## Next action

Start a fresh bounded apply session by reading this handoff first, then run `rasen instructions apply --change "fix-code-review-state-races" --json`, inspect the two existing HotFeed diffs, and implement the remaining task groups with `apply_patch`; mark each task only after its focused test/check passes. Do not launch agents or expand into `ThreadWebView`/real-device behavior.
