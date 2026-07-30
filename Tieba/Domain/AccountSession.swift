import Foundation

/// 经已验证的账户校验器确认后，才允许持久化的最小会话包。
/// 此类型没有自定义描述或日志输出；调用方只能把它交给账户验证器或安全存储。
struct AccountSession: Codable, Equatable, Sendable {
    let version: Int
    let savedAt: Date
    private let materials: [String: String]

    init(version: Int = 1, materials: [String: String], savedAt: Date = .now) {
        self.version = version
        self.materials = materials
        self.savedAt = savedAt
    }
}

/// 浏览容器中尚未被验证的最小候选材料。不得写入持久化存储。
struct AccountSessionCandidate: Sendable {
    fileprivate let materials: [String: String]

    init(materials: [String: String]) {
        self.materials = materials
    }
}

enum AccountSessionStoreError: Error, Equatable {
    case locked
    case unavailable
}

protocol AccountSessionStoring: AnyObject {
    func load() throws -> AccountSession?
    func save(_ session: AccountSession) throws
    func remove() throws
}

final class InMemoryAccountSessionStore: AccountSessionStoring {
    var session: AccountSession?
    var loadError: AccountSessionStoreError?
    var saveError: AccountSessionStoreError?
    var removeError: AccountSessionStoreError?

    func load() throws -> AccountSession? {
        if let loadError { throw loadError }
        return session
    }

    func save(_ session: AccountSession) throws {
        if let saveError { throw saveError }
        self.session = session
    }

    func remove() throws {
        if let removeError { throw removeError }
        session = nil
    }
}
