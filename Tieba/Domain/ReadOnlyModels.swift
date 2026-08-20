import Foundation

protocol TiebaReadOnlyServing: Sendable {
    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo
    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage
    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage
    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage
    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage
    func searchForums(_ request: TiebaForumSearchRequest) async throws -> TiebaForumSearchPage
    func searchThreads(_ request: TiebaThreadSearchRequest) async throws -> TiebaThreadSearchPage
    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum]
    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage
}

struct TiebaForumInfoRequest: Equatable, Sendable {
    let forumName: String
}

struct TiebaThreadListRequest: Equatable, Sendable {
    let forumName: String
    let page: Int
    let pageSize: Int
}

struct TiebaPostPageRequest: Equatable, Sendable {
    let threadID: Int64
    let page: Int
    let pageSize: Int
    let onlyThreadAuthor: Bool
}

struct TiebaCommentPageRequest: Equatable, Sendable {
    let threadID: Int64
    let postID: Int64
    let page: Int
}

struct TiebaSearchRequest: Equatable, Sendable {
    enum SearchKind: Int, Equatable, Sendable {
        case all = 0
        case thread = 1
        case post = 2
    }

    let forumName: String
    let query: String
    let page: Int
    let pageSize: Int
    let kind: SearchKind
    let onlyThread: Bool
}

struct TiebaForumSearchRequest: Equatable, Sendable {
    let query: String
    let page: Int
    let pageSize: Int
}

struct TiebaThreadSearchRequest: Equatable, Sendable {
    let query: String
    let forumName: String?
    let page: Int
    let pageSize: Int
}


struct TiebaRecommendedForum: Identifiable, Equatable, Sendable {
    let id: Int64
    let name: String
    let avatarURL: URL?
    let slogan: String
    let memberCount: Int
    let postCount: Int
    let sectionTitle: String
}

struct TiebaForumInfo: Equatable, Sendable {
    let id: Int64
    let name: String
    let category: String
    let subcategory: String
    let avatarURL: URL?
    let slogan: String
    let memberCount: Int
    let postCount: Int
    let threadCount: Int
    let hasManagers: Bool
}

struct TiebaPageInfo: Equatable, Sendable {
    let pageSize: Int
    let currentPage: Int
    let totalCount: Int
    let totalPage: Int
    let hasMore: Bool
    let hasPrevious: Bool
}

struct TiebaThreadPage: Equatable, Sendable {
    let forum: TiebaForumInfo?
    let page: TiebaPageInfo
    let threads: [TiebaReadOnlyThread]
}

struct TiebaReadOnlyThread: Identifiable, Equatable, Sendable {
    let id: Int64
    let forumID: Int64
    let forumName: String
    let title: String
    let summary: String
    let authorName: String
    let replyCount: Int
    let viewCount: Int
    let createdAt: Date?
    let updatedAt: Date?
    let isPinned: Bool
    let isGood: Bool
}

struct TiebaPostPage: Equatable, Sendable {
    let forum: TiebaForumInfo?
    let thread: TiebaReadOnlyThread?
    let page: TiebaPageInfo
    let posts: [TiebaPost]
}

struct TiebaPost: Identifiable, Equatable, Sendable {
    let id: Int64
    let threadID: Int64
    let floor: Int
    let authorID: Int64
    let authorName: String
    let createdAt: Date?
    let fragments: [TiebaContentFragment]
    let commentCount: Int

    var plainText: String {
        fragments.compactMap { fragment in
            if case let .text(value) = fragment { return value }
            return nil
        }
        .joined()
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct TiebaCommentPage: Equatable, Sendable {
    let page: TiebaPageInfo
    let comments: [TiebaComment]
}

struct TiebaComment: Identifiable, Equatable, Sendable {
    let id: Int64
    let postID: Int64?
    let floor: Int
    let authorID: Int64
    let authorName: String
    let createdAt: Date?
    let fragments: [TiebaContentFragment]
}

enum TiebaContentFragment: Equatable, Sendable {
    case text(String)
    case image(URL?)
    case link(text: String, url: URL?)
    case emoji(String)
    case unknown
}

struct TiebaSearchPage: Equatable, Sendable {
    let page: TiebaPageInfo
    let results: [TiebaSearchResult]
}

struct TiebaSearchResult: Identifiable, Equatable, Sendable {
    let id: Int64
    let threadID: Int64
    let postID: Int64
    let forumName: String
    let title: String
    let text: String
    let authorName: String
    let isComment: Bool
    let createdAt: Date?
}

struct TiebaForumSearchPage: Equatable, Sendable {
    let exactMatch: TiebaForumSearchResult?
    let relatedForums: [TiebaForumSearchResult]
    let page: TiebaPageInfo
}

struct TiebaForumSearchResult: Identifiable, Equatable, Sendable {
    let id: Int64
    let name: String
    let avatarURL: URL?
    let slogan: String
    let memberCount: Int
    let postCount: Int
    let isExactMatch: Bool
}

struct TiebaThreadSearchPage: Equatable, Sendable {
    let page: TiebaPageInfo
    let results: [TiebaThreadSearchResult]
}

struct TiebaThreadSearchResult: Identifiable, Equatable, Sendable {
    let threadID: Int64
    let postID: Int64
    let forumID: Int64?
    let forumName: String
    let title: String
    let text: String
    let authorName: String
    let createdAt: Date?

    var id: String {
        "thread:\(threadID):post:\(postID):forum:\(forumID ?? 0)"
    }
}

extension TiebaReadOnlyServing {
    func searchForums(_ request: TiebaForumSearchRequest) async throws -> TiebaForumSearchPage {
        throw TiebaReadOnlyClientError.emptyContent
    }

    func searchThreads(_ request: TiebaThreadSearchRequest) async throws -> TiebaThreadSearchPage {
        let page = try await search(.init(
            forumName: request.forumName ?? "",
            query: request.query,
            page: request.page,
            pageSize: request.pageSize,
            kind: .all,
            onlyThread: false
        ))
        return TiebaThreadSearchPage(
            page: page.page,
            results: page.results.map { result in
                TiebaThreadSearchResult(
                    threadID: result.threadID,
                    postID: result.postID,
                    forumID: nil,
                    forumName: result.forumName,
                    title: result.title,
                    text: result.text,
                    authorName: result.authorName,
                    createdAt: result.createdAt
                )
            }
        )
    }
}

struct PersonalizedPostPageRequest: Equatable, Sendable {
    let loadType: Int
    let page: Int
}

struct TiebaPersonalizedPostPage: Equatable, Sendable {
    let page: Int
    let threads: [ThreadSummary]
    let hasMore: Bool
}
