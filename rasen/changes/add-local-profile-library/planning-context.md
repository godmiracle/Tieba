# Planning context

## User intent (verbatim)
“帮我落地 是否可以进入rasen auto” — following discussion of the next feature, prioritize a local “我的” area rather than direct account login.

## Confirmed repository findings
- `AppRootView` currently has 首页、关注、消息、我的四个 tabs; 关注/消息/我的 all render `AccountGatedTabView`.
- The app is deliberately anonymous and read-only: its request builder and clients do not store Cookie, BDUSS, STOKEN, or account tokens.
- `ThreadSummary` is the established model used by home/recommended feeds and native thread detail navigation.
- No persisted browsing-history or favorites domain/store exists yet.

## Scope for this change
- Replace only the anonymous “我的” placeholder with an on-device library: browsing history and favorites.
- Record a successfully opened native thread in history; allow favorite/unfavorite from the native thread detail.
- Keep 关注、消息 and authenticated account data out of scope. Do not add a login page, web login, credential capture, cookies, or account APIs.
- Preserve the existing anonymous feed, reader, and tab architecture.

## Validation expectation
- Unit coverage for persistence/order/dedup/favorite toggling; UI fixture coverage for profile library and thread actions; iPhoneOS generic build and, if available, device test run.
