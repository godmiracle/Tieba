# Planning context

## User intent
用户明确目标：登录后直接获取“我关注的吧”“我的个人信息”和贴吧账户收藏。

## Dependency
- `add-account-login-feasibility` is the prerequisite. The user explicitly authorized production in-app official login, the account-only `/c/s/login` read-only validation route, and Keychain session storage after validation.
- This change must consume only the authenticated account session abstraction. It must never add session material to anonymous home/recommendations/hot/forum/thread-read clients.

## Confirmed reference direction
- Local TiebaLite source uses a hosted Baidu login completion to obtain `BDUSS`/`STOKEN`, validates with `/c/s/login`, and stores account metadata.
- The same source contains account APIs/models for user info and followed forums. Planner must locate exact routes, required fields, response/expiry semantics, and keep results marked confirmed vs awaiting true-device validation.
- The supplied TiebaLite inventory also confirms `threadstore`/`addstore`/`rmstore` for account favorites; their request fields and response mapping must remain in the authenticated client boundary.

## Scope
- Authenticated read-only profile summary in “我的”: avatar/username/UID and documented profile counts available from verified account route.
- Authenticated read-only followed-forum list in “关注”; selecting a forum reuses the existing forum-thread list/native thread reader.
- Authenticated favorite-thread list in “我的”, with server-backed add/remove from native thread detail and no local favorite cache.
- Accurate signed-out / validating / expired / retry / empty / error states.
- Explicit logout remains available; account data is cleared from memory on logout/expiry. Do not put account payload into anonymous caches.

## Exclusions
- Follow/unfollow writes, posting, replies, messages, notifications, sign-in, account edits, uploading, contacts, profile social graphs, and all remote writes other than favorite add/remove.
- No use of raw session values in UI, logs, fixtures, tests, UserDefaults, or Git.
