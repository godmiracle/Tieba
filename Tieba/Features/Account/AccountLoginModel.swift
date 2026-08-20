import Foundation
import Observation

/// 单个可读取会话字段的精确名称与 Cookie domain 白名单。
struct AccountCookiePolicy: Hashable, Sendable {
    let name: String
    let domain: String
    init?(name: String, domain: String) {
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let normalized = domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        guard !normalizedName.isEmpty, !normalized.isEmpty else { return nil }
        self.name = normalizedName; self.domain = normalized
    }
}

/// 只有完成真机调查后才可以成为生产配置。
struct VerifiedAccountLoginConfiguration: Sendable, Equatable {
    let officialStartURL: URL
    let allowedHTTPSHosts: Set<String>
    let completionHTTPSHosts: Set<String>
    let completionPathPrefix: String
    let allowedCookies: Set<AccountCookiePolicy>

    init?(officialStartURL: URL, allowedHTTPSHosts: Set<String>, completionHTTPSHosts: Set<String>? = nil, completionPathPrefix: String = "/index/tbwise/", allowedCookies: Set<AccountCookiePolicy>) {
        guard officialStartURL.scheme?.lowercased() == "https", officialStartURL.port == nil || officialStartURL.port == 443, allowedHTTPSHosts.contains(officialStartURL.host?.lowercased() ?? ""), !allowedHTTPSHosts.isEmpty, !allowedCookies.isEmpty else { return nil }
        let completionHosts = completionHTTPSHosts ?? allowedHTTPSHosts
        guard !completionHosts.isEmpty, completionHosts.isSubset(of: allowedHTTPSHosts), completionPathPrefix.hasPrefix("/") else { return nil }
        self.officialStartURL = officialStartURL; self.allowedHTTPSHosts = allowedHTTPSHosts; self.completionHTTPSHosts = completionHosts; self.completionPathPrefix = completionPathPrefix; self.allowedCookies = allowedCookies
    }

    /// 仅用于 fake 测试；不得作为生产配置。
    init?(officialStartURL: URL, allowedHTTPSHosts: Set<String>, allowedCookieNames: Set<String>) {
        let host = officialStartURL.host?.lowercased() ?? ""
        let policies = Set(allowedCookieNames.compactMap { AccountCookiePolicy(name: $0, domain: host) })
        self.init(officialStartURL: officialStartURL, allowedHTTPSHosts: allowedHTTPSHosts, allowedCookies: policies)
    }

    func isCompletionURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.port == nil || url.port == 443,
              completionHTTPSHosts.contains(url.host?.lowercased() ?? "") else { return false }
        let normalizedPrefix = completionPathPrefix.hasSuffix("/") ? String(completionPathPrefix.dropLast()) : completionPathPrefix
        return url.path == normalizedPrefix || url.path.hasPrefix(normalizedPrefix + "/")
    }

    /// 官方认证后的落地路径会随服务端版本变化。只要仍在专用完成主机的 HTTPS
    /// 页面中，就启动一次有界 Cookie 采集；采集器本身仍要求精确字段和域名，
    /// 因而这不会扩大可持久化的会话边界。
    func isCookieCollectionURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https"
            && (url.port == nil || url.port == 443)
            && completionHTTPSHosts.contains(url.host?.lowercased() ?? "")
    }
    func allowsCookie(name: String, domain: String) -> Bool {
        guard let policy = AccountCookiePolicy(name: name, domain: domain) else { return false }
        return allowedCookies.contains(policy)
    }
}

/// 由本机 TiebaLite `LoginPage` 与已解锁真机的官方完成页共同确认的生产契约。
/// 该配置只允许官方登录页、贴吧完成页和验证所需的最小会话字段。
extension VerifiedAccountLoginConfiguration {
    static let tiebaLiteProduction = VerifiedAccountLoginConfiguration(
        officialStartURL: URL(string: "https://wappass.baidu.com/passport?login&u=https%3A%2F%2Ftieba.baidu.com%2Findex%2Ftbwise%2Fmine")!,
        allowedHTTPSHosts: ["wappass.baidu.com", "tieba.baidu.com", "tiebac.baidu.com"],
        completionHTTPSHosts: ["tieba.baidu.com", "tiebac.baidu.com"],
        // 真机诊断确认：BDUSS 使用 baidu.com；当前登录页实际可验证的
        // STOKEN 发布在 wappass.baidu.com。贴吧子域的同名票据不进入账户请求。
        allowedCookies: [AccountCookiePolicy(name: "BDUSS", domain: "baidu.com")!, AccountCookiePolicy(name: "STOKEN", domain: "wappass.baidu.com")!]
    )!
}

enum AccountLoginPresentationResult: Sendable {
    case cancelled
    case needsUserVerification
    case navigationFailed
    case unavailable
    case candidateSession(AccountSessionCandidate)
}

@MainActor
protocol AccountLoginPresenting: AnyObject {
    func present(configuration: VerifiedAccountLoginConfiguration) async -> AccountLoginPresentationResult
    /// 冷启动仅尝试从同一官方 WebKit 容器恢复最小候选；绝不展示页面或清理网页数据。
    func recoverCandidate(configuration: VerifiedAccountLoginConfiguration) async -> AccountSessionCandidate?
    func clearTemporaryData() async
}

extension AccountLoginPresenting {
    func recoverCandidate(configuration: VerifiedAccountLoginConfiguration) async -> AccountSessionCandidate? { nil }
}

enum AccountSessionValidationResult: Sendable {
    case valid(AccountSession)
    case expired
    case rejected
    case unavailable
    case networkFailure
}

protocol AccountSessionValidating: Sendable {
    func validate(candidate: AccountSessionCandidate) async -> AccountSessionValidationResult
    func validate(restored: AccountSession) async -> AccountSessionValidationResult
}

@MainActor
final class UnavailableAccountLoginPresenter: AccountLoginPresenting {
    func present(configuration: VerifiedAccountLoginConfiguration) async -> AccountLoginPresentationResult { .unavailable }
    func recoverCandidate(configuration: VerifiedAccountLoginConfiguration) async -> AccountSessionCandidate? { nil }
    func clearTemporaryData() async {}
}

struct UnavailableAccountSessionValidator: AccountSessionValidating {
    func validate(candidate: AccountSessionCandidate) async -> AccountSessionValidationResult { .unavailable }
    func validate(restored: AccountSession) async -> AccountSessionValidationResult { .unavailable }
}

enum AccountLoginState: Equatable {
    case signedOut, presenting, needsVerification, validating, authenticated, cancelled, unavailable, locked, failed, expired

    var title: String {
        switch self {
        case .signedOut: "需要登录"; case .presenting: "正在打开官方登录页"; case .needsVerification: "请在官方页面完成验证"; case .validating: "正在验证登录状态"; case .authenticated: "登录已验证"; case .cancelled: "已取消登录"; case .unavailable: "当前版本无法验证官方登录"; case .locked: "设备锁定，暂时无法读取登录状态"; case .failed: "登录验证失败"; case .expired: "登录状态已过期"
        }
    }

    var detail: String {
        switch self {
        case .signedOut: "使用官方页面登录后，可验证账户会话并读取关注吧和个人资料。"
        case .presenting: "仅显示官方页面；不会由本应用收集账号、密码或验证码。"
        case .needsVerification: "请在官方页面手动完成验证码或设备验证，也可随时取消。"
        case .validating: "只有通过只读验证的最小会话才会保存。"
        case .authenticated: "登录已验证；关注吧、个人资料和消息已启用。"
        case .cancelled: "本次未写入 Keychain 会话；官方页面的登录状态会保留，可稍后继续。"
        case .unavailable: "官方页面或最小会话暂不可验证，未写入 Keychain；官方页面状态会保留。"
        case .locked: "请解锁设备后重新检查；系统不会改用较弱的存储。"
        case .failed: "本次会话未通过只读验证，未写入 Keychain；官方页面状态会保留。"
        case .expired: "已安全清除过期会话，请再次主动登录。"
        }
    }
}

@MainActor
@Observable
final class AccountLoginModel: AccountSessionAccessing {
    private(set) var state: AccountLoginState = .signedOut
    private(set) var currentIdentity: AuthenticatedAccountIdentity?
    private(set) var sessionGeneration = 0
    private var isInvalidatingSession = false
    private var isStartingLogin = false
    private var hasAttemptedInitialRestore = false
    private let configuration: VerifiedAccountLoginConfiguration?
    private let presenter: any AccountLoginPresenting
    private let validator: any AccountSessionValidating
    private let store: any AccountSessionStoring
    var officialLoginPresenter: AccountOfficialLoginPresenter? { presenter as? AccountOfficialLoginPresenter }

    init(configuration: VerifiedAccountLoginConfiguration?, presenter: any AccountLoginPresenting, validator: any AccountSessionValidating, store: any AccountSessionStoring) {
        self.configuration = configuration; self.presenter = presenter; self.validator = validator; self.store = store
    }

    convenience init(validator: any AccountSessionValidating = UnavailableAccountSessionValidator(), store: any AccountSessionStoring = KeychainAccountSessionStore()) {
        self.init(configuration: nil, presenter: UnavailableAccountLoginPresenter(), validator: validator, store: store)
    }

    func startLogin() async {
        guard !isStartingLogin else { return }
        isStartingLogin = true
        defer { isStartingLogin = false }
        guard let configuration else { state = .unavailable; return }
        state = .presenting
        switch await presenter.present(configuration: configuration) {
        // 登录页使用持久化的官方 WebKit 会话；用户取消只结束本次流程，不删除
        // 页面已经建立的登录状态，避免下一次进入时重复登录并触发风控。
        case .cancelled: state = .cancelled
        case .needsUserVerification: state = .needsVerification
        case .navigationFailed: state = .failed
        case .unavailable: state = .unavailable
        case .candidateSession(let candidate): state = .validating; await validate(candidate: candidate)
        }
    }
    func restoreIfNeeded() async { guard !hasAttemptedInitialRestore else { return }; hasAttemptedInitialRestore = true; await restore() }
    func restore() async {
        do {
            guard let session = try store.load() else {
                await restoreCandidateFromOfficialWebSessionIfAvailable()
                return
            }
            state = .validating
            switch await validator.validate(restored: session) {
            case .valid(let refreshedSession):
                do {
                    try store.save(refreshedSession)
                    adopt(refreshedSession)
                } catch AccountSessionStoreError.locked {
                    state = .locked
                } catch {
                    state = .failed
                }
            case .expired:
                let result = await clearPersistedSession()
                state = result.expiredState
            case .rejected:
                // 服务端拒绝当前 Keychain 快照不等于明确宣布网页会话过期；
                // 只移除不可消费的快照，保留 WebKit 会话供下一次无凭据恢复。
                let result = await clearPersistedSession(clearWebData: false)
                state = result.expiredState
            case .networkFailure: state = .failed
            case .unavailable: state = .unavailable
            }
        } catch AccountSessionStoreError.locked { state = .locked
        } catch { state = .failed }
    }

    /// Keychain 没有会话时，静默复用官方 WebKit 默认容器。只有完整候选经
    /// 既有校验器确认后才写入 Keychain；失败、缺字段或网络问题均保持 signedOut。
    private func restoreCandidateFromOfficialWebSessionIfAvailable() async {
        guard let configuration,
              let candidate = await presenter.recoverCandidate(configuration: configuration) else {
            state = .signedOut
            return
        }
        state = .validating
        await validate(candidate: candidate)
        // 静默恢复的无效/不可用候选不改变冷启动的登出语义；但 Keychain 锁定或
        // 保存失败是可操作的本地状态，必须保留，不能伪装成已退出。
        switch state {
        case .authenticated, .locked, .failed:
            break
        default:
            state = .signedOut
        }
    }
    func logout() async {
        switch await clearPersistedSession() {
        case .success:
            state = .signedOut
        case .locked: state = .locked
        case .failed: state = .failed
        }
    }

    func expire() async {
        state = (await clearPersistedSession()).expiredState
    }
    private func validate(candidate: AccountSessionCandidate) async {
        switch await validator.validate(candidate: candidate) {
        case .valid(let session):
            do {
                try store.save(session)
                adopt(session)
            } catch AccountSessionStoreError.locked {
                state = .locked
            } catch {
                state = .failed
            }
        // 新登录候选不应破坏已经验证的现有 Keychain 会话或官方 WebKit 会话；
        // 只有显式退出/清理，或恢复校验明确过期，才删除账户网页数据。
        case .expired: state = .failed
        case .rejected: state = .failed
        case .networkFailure: state = .failed
        case .unavailable: state = .unavailable
        }
    }
    func authenticatedRequestContext() throws -> AuthenticatedAccountRequestContext {
        guard !isInvalidatingSession, state == .authenticated, let session = try store.load(), let context = session.authenticatedRequestContext() else {
            throw AuthenticatedTiebaClientError.notAuthenticated
        }
        return context
    }

    private func adopt(_ session: AccountSession) {
        // validator 负责生产会话的完整性；fixture 可只断言登录状态，不暴露身份材料。
        currentIdentity = session.authenticatedContext().map(AuthenticatedAccountIdentity.init(context:))
        isInvalidatingSession = false
        sessionGeneration &+= 1
        state = .authenticated
    }

    private func clearAccountIdentity() {
        currentIdentity = nil
        sessionGeneration &+= 1
    }

    private enum CleanupResult { case success, locked, failed
        var expiredState: AccountLoginState { self == .success ? .expired : (self == .locked ? .locked : .failed) }
    }
    private func clearPersistedSession(clearWebData: Bool = true) async -> CleanupResult {
        // 先让 UI 和账户请求失效；即使 Keychain 当前不可删除，旧请求也不能写回。
        isInvalidatingSession = true
        clearAccountIdentity()
        do {
            try store.remove()
            if clearWebData { await clearTemporaryData() }
            return .success
        } catch AccountSessionStoreError.locked {
            return .locked
        } catch {
            return .failed
        }
    }
    private func clearTemporaryData() async { await presenter.clearTemporaryData() }
}

struct AccountCookieObservation: Sendable {
    let name: String
    let value: String
    let domain: String
}

enum AccountCandidateCollection: Equatable {
    case candidate(AccountSessionCandidate)
    case needsUserVerification
    case ambiguous
}

/// WKHTTPCookieStore may publish cookies shortly after the completion navigation.
/// Keep this retry budget small and cancellable; it never broadens the cookie policy.
enum AccountCookieCollectionRetryPolicy {
    /// WebKit may publish credential cookies well after the final completion navigation.
    /// The bounded window is long enough for that asynchronous handoff, while cancellation
    /// always wins when the user leaves this login attempt.
    static let maxAttempts = 21
    static let pollDelayNanoseconds: UInt64 = 400_000_000

    static func delayNanoseconds(afterAttempt attempt: Int) -> UInt64? {
        guard attempt >= 0, attempt < maxAttempts - 1 else { return nil }
        return pollDelayNanoseconds
    }

    static var maximumWaitNanoseconds: UInt64 {
        UInt64(maxAttempts - 1) * pollDelayNanoseconds
    }
}

/// Identifies one WebKit login attempt so a late cookie callback cannot update a newer attempt.
struct AccountLoginSessionToken: Equatable, Sendable {
    let id: UUID
    init(id: UUID = UUID()) { self.id = id }
}

enum AccountCandidateCollector {
    static func collect(_ cookies: [AccountCookieObservation], configuration: VerifiedAccountLoginConfiguration) -> AccountCandidateCollection {
        var materials: [String: String] = [:]
        var sourceDomains: [String: String] = [:]
        for cookie in cookies {
            let name = cookie.name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard configuration.allowsCookie(name: name, domain: domain), !cookie.value.isEmpty else { continue }
            guard materials[name] == nil else { return .ambiguous }
            materials[name] = cookie.value
            sourceDomains[name] = domain
        }
        guard configuration.allowedCookies.allSatisfy({ materials[$0.name]?.isEmpty == false && sourceDomains[$0.name] == $0.domain }) else { return .needsUserVerification }
        return .candidate(.init(materials: materials, sourceDomains: sourceDomains))
    }
}
