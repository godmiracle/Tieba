# Ship Log: fix-code-review-state-races

**Date:** 2026-08-20 09:48:30 +0800
**Mode:** push
**Branch:** codex/tieba-version-info-and-state-fixes
**Commit:** 79aa15bc5813bee7fc0da59881b9c0b76f86a343
**Tree:** 576ae56f7cdbda23cf115bdd5f347734b6edd1
**Status:** Pushed

## Pre-Flight Results

- Verification: partial; verification-report.md exists and records the real-device results.
- Tasks: 12/18 complete; 6 deterministic test or handoff tasks remain intentionally deferred.

## Test Gate

- Required scope: state-management regression tests, version-info unit/UI checks, version-script syntax and dry-run checks.
- Rationale: the delivered code includes request-state fixes, Bundle version display, and project version-management configuration; existing full UI evidence remains recorded separately in verification-report.md.
- Tests: `TiebaTests` 137/137 passed; version-info UI test 1/1 passed on the physical device; `bash -n scripts/bump_version.sh` and `feature`/`fix`/`build` dry-runs passed; `git diff --check` passed.
- Device: final `com.godmiracle.Tieba` installation reported version `1.1`, Bundle Version `2`; launch succeeded.
- Artifacts: `/tmp/TiebaVersionInfoUnitTests.xcresult`, `/tmp/TiebaVersion11UITest.xcresult`.
- Verification boundary: real production network and account login were not covered; verification verdict remains `BLOCKED — Blocker:6 Major:0 Minor:0 Trivial:0` because the deferred plan tasks are not complete.

## Delivery

- Remote: `origin` (`git@github.com:godmiracle/Tieba.git`)
- Remote branch: `codex/tieba-version-info-and-state-fixes`
- Remote SHA verified: `79aa15bc5813bee7fc0da59881b9c0b76f86a343`
- Pull request: not created; direct branch push was requested.
