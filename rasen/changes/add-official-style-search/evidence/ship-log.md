# Ship Log: add-official-style-search

**Date:** 2026-08-20
**Mode:** push
**Branch:** `codex/tieba-version-info-and-state-fixes`
**Commit:** `6d5651f10edeed316b4fe00e90aac29e93ef41f8`
**Tree:** `f78bd6dbb7d8e317438292b3301fecddc648b15a`
**Status:** Pushed

## Pre-Flight Results

- Verification: passed — existing change verification plus fresh focused simulator and physical-device regression tests.
- Tasks: 13/13 complete.
- Diff check: passed.

## Test Gate

- Focused simulator UI regression `testSearchModeSwitchWithExistingQueryReloadsSelectedSection`: passed, 1/1.
- Focused physical-device UI regression `testSearchModeSwitchWithExistingQueryReloadsSelectedSection`: passed, 1/1 on `哥谭之王` (`iPhone Air`, iOS 27.0).
- Physical-device Debug build, install, and cold launch: passed; Tieba process started successfully and reported app version `1.1` / build `2`.

The regression covers switching from 综合 to 贴吧 and 帖子 with a non-empty search query and verifies that the selected section reloads through the existing search request path.

## Delivery

- Remote: `origin/codex/tieba-version-info-and-state-fixes`
- Push result: successful.
- Archive timing: on merge; retention and archive remain follow-up lifecycle steps.
