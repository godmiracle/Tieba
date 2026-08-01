import Foundation

/// 仅账户数据层可使用的已验证身份上下文。敏感 tbs 不进入 SwiftUI、匿名请求或日志。
struct AuthenticatedAccountContext: Equatable, Sendable {
    let userID: String
    let displayName: String
    let portrait: String
    let tbs: String
}

enum AccountSessionMaterial {
    static let bduss = "BDUSS"
    static let stoken = "STOKEN"
    static let userID = "account_user_id"
    static let displayName = "account_display_name"
    static let portrait = "account_portrait"
    static let tbs = "account_tbs"
}

/// 经只读账户验证器确认后，才允许持久化的最小会话包。
struct AccountSession: Codable, Equatable, Sendable {
    let version: Int
    let savedAt: Date
    private let materials: [String: String]
    private let sourceDomains: [String: String]
    init(version: Int = 1, materials: [String: String], sourceDomains: [String: String] = [:], savedAt: Date = .now) { self.version = version; self.materials = materials; self.sourceDomains = sourceDomains; self.savedAt = savedAt }
    func materials(only names: Set<String>) -> [String: String] { materials.filter { names.contains($0.key) } }
    func authenticatedContext() -> AuthenticatedAccountContext? {
        guard let userID = materials[AccountSessionMaterial.userID], !userID.isEmpty,
              let displayName = materials[AccountSessionMaterial.displayName], !displayName.isEmpty,
              let portrait = materials[AccountSessionMaterial.portrait], !portrait.isEmpty,
              let tbs = materials[AccountSessionMaterial.tbs], !tbs.isEmpty else {
            return nil
        }
        return .init(userID: userID, displayName: displayName, portrait: portrait, tbs: tbs)
    }
}

/// 浏览容器中尚未被验证的最小候选材料。不得写入持久化存储。
struct AccountSessionCandidate: Sendable, Equatable {
    fileprivate let materials: [String: String]
    fileprivate let sourceDomains: [String: String]
    init(materials: [String: String], sourceDomains: [String: String] = [:]) { self.materials = materials; self.sourceDomains = sourceDomains }
    func materials(only names: Set<String>) -> [String: String] { materials.filter { names.contains($0.key) } }
    func sourceDomains(only names: Set<String>) -> [String: String] { sourceDomains.filter { names.contains($0.key) } }
    func allMaterials() -> [String: String] { materials }
    func allSourceDomains() -> [String: String] { sourceDomains }
}

enum AccountSessionStoreError: Error, Equatable { case locked, unavailable }
protocol AccountSessionStoring: AnyObject { func load() throws -> AccountSession?; func save(_ session: AccountSession) throws; func remove() throws }
final class InMemoryAccountSessionStore: AccountSessionStoring {
    var session: AccountSession?; var loadError: AccountSessionStoreError?; var saveError: AccountSessionStoreError?; var removeError: AccountSessionStoreError?
    func load() throws -> AccountSession? { if let loadError { throw loadError }; return session }
    func save(_ session: AccountSession) throws { if let saveError { throw saveError }; self.session = session }
    func remove() throws { if let removeError { throw removeError }; session = nil }
}

extension AccountSession {
    /// 账户数据层取得最小请求材料的唯一出口。
    func authenticatedRequestContext() -> AuthenticatedAccountRequestContext? {
        guard let context = authenticatedContext(),
              let bduss = materials[AccountSessionMaterial.bduss], !bduss.isEmpty,
              let stoken = materials[AccountSessionMaterial.stoken], !stoken.isEmpty else {
            return nil
        }
        return .init(userID: context.userID, bduss: bduss, stoken: stoken, tbs: context.tbs)
    }
}
