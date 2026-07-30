import Foundation
import Observation

/// 仅当真机调查确认官方起始页、允许域与只读校验路线后，才创建此配置。
struct VerifiedAccountLoginConfiguration: Sendable, Equatable {
    let officialStartURL: URL
    let allowedHTTPSHosts: Set<String>
    let allowedCookieNames: Set<String>

    init?(officialStartURL: URL, allowedHTTPSHosts: Set<String>, allowedCookieNames: Set<String>) {
        guard officialStartURL.scheme?.lowercased() == "https",
              allowedHTTPSHosts.contains(officialStartURL.host?.lowercased() ?? ""),
              !allowedHTTPSHosts.isEmpty,
              !allowedCookieNames.isEmpty else { return nil }
        self.officialStartURL = officialStartURL
        self.allowedHTTPSHosts = allowedHTTPSHosts
        self.allowedCookieNames = allowedCookieNames
    }
}

enum AccountLoginPresentationResult: Sendable {
    case cancelled
    case needsUserVerification
    case navigationFailed
    case unavailable
    case candidateSession(AccountSessionCandidate)
}

protocol AccountLoginPresenting: Sendable {
    func present(configuration: VerifiedAccountLoginConfiguration) async -> AccountLoginPresentationResult
    func clearTemporaryData() async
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

/// 当前版本没有已在真机确认的登录回调和只读校验路由，故生产登录流程安全地停在不可用状态。
struct UnavailableAccountLoginPresenter: AccountLoginPresenting {
    func present(configuration: VerifiedAccountLoginConfiguration) async -> AccountLoginPresentationResult { .unavailable }
    func clearTemporaryData() async {}
}

struct UnavailableAccountSessionValidator: AccountSessionValidating {
    func validate(candidate: AccountSessionCandidate) async -> AccountSessionValidationResult { .unavailable }
    func validate(restored: AccountSession) async -> AccountSessionValidationResult { .unavailable }
}

enum AccountLoginState: Equatable {
    case signedOut
    case presenting
    case needsVerification
    case validating
    case authenticated
    case cancelled
    case unavailable
    case locked
    case failed
    case expired

    var title: String {
        switch self {
        case .signedOut: "需要登录"
        case .presenting: "正在打开官方登录页"
        case .needsVerification: "请在官方页面完成验证"
        case .validating: "正在验证登录状态"
        case .authenticated: "登录已验证"
        case .cancelled: "已取消登录"
        case .unavailable: "当前版本无法验证官方登录"
        case .locked: "设备锁定，暂时无法读取登录状态"
        case .failed: "登录验证失败"
        case .expired: "登录状态已过期"
        }
    }

    var detail: String {
        switch self {
        case .signedOut: "使用官方页面登录后，可验证账户会话；关注和消息功能仍在开发中。"
        case .presenting: "仅显示官方页面；不会由本应用收集账号、密码或验证码。"
        case .needsVerification: "请在官方页面手动完成验证码或设备验证，也可随时取消。"
        case .validating: "只有通过只读验证的最小会话才会保存。"
        case .authenticated: "登录已验证；关注和消息功能即将开放。"
        case .cancelled: "本次登录未保存任何会话。"
        case .unavailable: "尚未确认官方回调与只读会话校验，当前不会打开或猜测登录请求。"
        case .locked: "请解锁设备后重新检查；系统不会改用较弱的存储。"
        case .failed: "本次会话未通过验证，未保存任何会话。"
        case .expired: "已安全清除过期会话，请再次主动登录。"
        }
    }
}

@MainActor
@Observable
final class AccountLoginModel {
    private(set) var state: AccountLoginState = .signedOut
    private var hasAttemptedInitialRestore = false

    private let configuration: VerifiedAccountLoginConfiguration?
    private let presenter: any AccountLoginPresenting
    private let validator: any AccountSessionValidating
    private let store: any AccountSessionStoring

    init(
        configuration: VerifiedAccountLoginConfiguration? = nil,
        presenter: any AccountLoginPresenting = UnavailableAccountLoginPresenter(),
        validator: any AccountSessionValidating = UnavailableAccountSessionValidator(),
        store: any AccountSessionStoring = KeychainAccountSessionStore()
    ) {
        self.configuration = configuration
        self.presenter = presenter
        self.validator = validator
        self.store = store
    }

    func startLogin() async {
        guard let configuration else {
            state = .unavailable
            return
        }
        state = .presenting
        switch await presenter.present(configuration: configuration) {
        case .cancelled:
            await clearTemporaryData()
            state = .cancelled
        case .needsUserVerification:
            state = .needsVerification
        case .navigationFailed:
            await clearTemporaryData()
            state = .failed
        case .unavailable:
            await clearTemporaryData()
            state = .unavailable
        case .candidateSession(let candidate):
            state = .validating
            await validate(candidate: candidate)
        }
    }

    func restoreIfNeeded() async {
        guard !hasAttemptedInitialRestore else { return }
        hasAttemptedInitialRestore = true
        await restore()
    }

    func restore() async {
        do {
            guard let session = try store.load() else {
                state = .signedOut
                return
            }
            state = .validating
            switch await validator.validate(restored: session) {
            case .valid:
                state = .authenticated
            case .expired, .rejected:
                await clearPersistedSession()
                state = .expired
            case .networkFailure:
                state = .failed
            case .unavailable:
                state = .unavailable
            }
        } catch AccountSessionStoreError.locked {
            state = .locked
        } catch {
            state = .failed
        }
    }

    func logout() async {
        await clearPersistedSession()
        state = .signedOut
    }

    private func validate(candidate: AccountSessionCandidate) async {
        switch await validator.validate(candidate: candidate) {
        case .valid(let session):
            do {
                try store.save(session)
                state = .authenticated
            } catch AccountSessionStoreError.locked {
                state = .locked
            } catch {
                state = .failed
            }
        case .expired, .rejected:
            await clearPersistedSession()
            state = .expired
        case .networkFailure:
            await clearTemporaryData()
            state = .failed
        case .unavailable:
            await clearTemporaryData()
            state = .unavailable
        }
    }

    private func clearPersistedSession() async {
        try? store.remove()
        await clearTemporaryData()
    }

    private func clearTemporaryData() async {
        await presenter.clearTemporaryData()
    }
}
