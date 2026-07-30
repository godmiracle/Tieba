# Planning context

## User intent
User confirmed the next roadmap item: an account-login feasibility feature, after local history/favorites passes real-device tests.

## Confirmed codebase state
- `AppRootView` has anonymous 首页、关注、消息、我的 tabs. 关注 and 消息 use `AccountGatedTabView`; 我的 is already a local-only profile library.
- `TiebaMobileReadOnlyRequestBuilder` and read-only clients explicitly prohibit Cookie/BDUSS/STOKEN/account identifiers. Existing anonymous content paths must remain untouched.
- Local prior research of TiebaLite shows its account path uses a Baidu-hosted login page and session material (BDUSS/STOKEN/Cookie) for account APIs; the present iOS project has no authenticated account/session abstraction.

## Scope
- Build a minimal account-login feasibility slice: a user-initiated hosted login presentation, explicit cancel/failure/verification-needed/session-expired/logged-in/logged-out states, secure session persistence, logout cleanup, and a read-only account/session validation request only if a stable documented/verified route is available.
- Do not make app-owned credential/password fields. Do not log, expose, or put session values in fixtures/tests/git. Do not add follow feed, messages, posting, replying, signing in forums, follows, or any other remote write action.
- Maintain hard separation: anonymous home/recommendations/thread reading keep their existing `httpCookieAcceptPolicy = .never` and do not receive account session material.
- A login state must be testable with injected fake session/client rather than live credentials.

## Risk/validation
- Test on a physical device with a manually controlled account only after the local state machine is correct. Record (without credential content) whether official page asks for captcha/verification; do not attempt to bypass it.
- Keychain is expected for session persistence; plan exact access control and logout removal. Planner must verify what auth callback/cookie handoff is feasible on iOS before implementation rather than assuming it.
