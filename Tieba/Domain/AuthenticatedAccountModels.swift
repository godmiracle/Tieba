import Foundation

/// 仅供账户数据层使用的请求上下文；不得传入匿名客户端或 SwiftUI 视图。
struct AuthenticatedAccountRequestContext: Sendable {
    let userID: String
    let bduss: String
    let stoken: String
    let tbs: String
}

/// 可显示、可清理的当前账户身份，不含任何会话材料。
struct AuthenticatedAccountIdentity: Equatable, Sendable {
    let userID: String
    let displayName: String
    let portraitURL: URL?

    init(context: AuthenticatedAccountContext) {
        userID = context.userID
        displayName = context.displayName
        portraitURL = URL(string: context.portrait)
    }
}

/// 资料页只使用服务器明确返回的字段；计数缺失时保持 nil。
struct AuthenticatedProfileSummary: Equatable, Sendable {
    let userID: String
    let displayName: String
    let portraitURL: URL?
    let forumCount: Int?
    let followCount: Int?
    let fanCount: Int?
}

struct FollowedForum: Identifiable, Equatable, Sendable {
    let id: Int64
    let name: String
    let avatarURL: URL?
    let slogan: String?
    let levelName: String?

    var forumNavigationValue: TiebaRecommendedForum {
        .init(id: id, name: name, avatarURL: avatarURL, slogan: slogan ?? "", memberCount: 0, postCount: 0, sectionTitle: "已关注")
    }
}

struct FollowedForumsPage: Equatable, Sendable {
    let page: Int
    let forums: [FollowedForum]
    let hasMore: Bool
}

struct AuthenticatedFavoriteThread: Identifiable, Equatable, Sendable {
    let thread: ThreadSummary
    let postID: Int64?
    let savedAt: Date

    var id: Int64 { thread.id }
}

struct AuthenticatedFavoriteThreadsPage: Equatable, Sendable {
    let offset: Int
    let threads: [AuthenticatedFavoriteThread]
    let hasMore: Bool
}

@MainActor
protocol AccountSessionAccessing: AnyObject {
    func authenticatedRequestContext() throws -> AuthenticatedAccountRequestContext
}

protocol AuthenticatedTiebaServing: Sendable {
    func fetchCurrentProfile() async throws -> AuthenticatedProfileSummary
    func fetchFollowedForums(page: Int, pageSize: Int) async throws -> FollowedForumsPage
    func fetchFavoriteThreads(offset: Int, pageSize: Int) async throws -> AuthenticatedFavoriteThreadsPage
    func addFavorite(threadID: Int64, postID: Int64) async throws
    func removeFavorite(threadID: Int64, forumID: Int64?) async throws
}

extension AuthenticatedTiebaServing {
    func fetchFavoriteThreads(offset: Int, pageSize: Int) async throws -> AuthenticatedFavoriteThreadsPage {
        throw AuthenticatedTiebaClientError.invalidResponse
    }

    func addFavorite(threadID: Int64, postID: Int64) async throws {
        throw AuthenticatedTiebaClientError.invalidResponse
    }

    func removeFavorite(threadID: Int64, forumID: Int64?) async throws {
        throw AuthenticatedTiebaClientError.invalidResponse
    }
}

enum AuthenticatedTiebaClientError: LocalizedError, Equatable {
    case notAuthenticated
    case locked
    case expired
    case network
    case invalidResponse
    case server(code: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: "请先完成登录验证。"
        case .locked: "设备锁定，暂时无法读取登录状态。"
        case .expired: "登录状态已过期。"
        case .network: "账户内容暂时无法加载，请稍后重试。"
        case .invalidResponse: "账户内容暂时无法解析，请稍后重试。"
        case .server(_, let message): message.isEmpty ? "账户内容暂时无法加载，请稍后重试。" : message
        }
    }
}
