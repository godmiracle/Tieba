import Foundation

protocol TiebaReadOnlyServing: Sendable {
    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo
    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage
    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage
    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage
    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage
    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum]
    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage
}

struct TiebaForumInfoRequest: Equatable, Sendable {
    let forumName: String
}

/// Proven server-side FRS categories. Latest retains the existing reply-time default.
enum TiebaForumThreadCategory: String, CaseIterable, Equatable, Hashable, Sendable {
    case latestReply
    case latestPublished
    case featured

    var sortValue: Int32 {
        switch self {
        case .latestReply: 0
        case .latestPublished: 1
        case .featured: -1
        }
    }

    var title: String {
        switch self {
        case .latestReply: "最新回复"
        case .latestPublished: "最新发布"
        case .featured: "精华"
        }
    }
}

struct TiebaThreadListRequest: Equatable, Sendable {
    let forumName: String
    let page: Int
    let pageSize: Int
    let category: TiebaForumThreadCategory

    init(forumName: String, page: Int, pageSize: Int, category: TiebaForumThreadCategory = .latestReply) {
        self.forumName = forumName
        self.page = page
        self.pageSize = pageSize
        self.category = category
    }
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
    var authorID: Int64? = nil
    var listMedia: ThreadListMedia = .init()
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
    case imageWithOriginal(preview: URL?, original: URL)
    case link(text: String, url: URL?)
    case emoji(String)
    case emojiWithCode(text: String, code: String)
    case video(URL?)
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
    // 缺失 is_floor 的原始命中不应被标成主题或回复。
    var classificationKnown: Bool = true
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


/// An original exists only when the response explicitly identifies it.
nonisolated struct ThreadGalleryImage: Equatable, Sendable {
    let preview: URL
    let original: URL?

    static func from(_ fragment: TiebaContentFragment) -> Self? {
        switch fragment {
        case .image(let preview?): return .init(preview: preview, original: nil)
        case .imageWithOriginal(let preview, let original):
            return .init(preview: preview ?? original, original: original)
        default: return nil
        }
    }

    static func isTrustedOriginal(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host?.lowercased() else { return false }
        return ["tiebapic.baidu.com", "imgsa.baidu.com", "imgsrc.baidu.com", "hiphotos.baidu.com"].contains(host)
    }
}


/// Only a directly returned type-5 link from the verified CDN is playable.
/// HTTPS upgrade uses the exact URL/path/query; no guessed video IDs or CDN paths.
nonisolated enum ThreadVideoSource {
    static func directURL(_ value: String) -> URL? {
        guard var components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              components.host?.lowercased() == "tb-video.bdstatic.com",
              components.user == nil, components.password == nil,
              components.port == nil || components.port == 443,
              components.path.lowercased().hasSuffix(".mp4"),
              components.fragment == nil else { return nil }
        components.scheme = "https"
        return components.url
    }
}

/// Only exact, individually observed official PNG asset identifiers are
/// eligible; do not extrapolate the suffix range or map a name by resemblance.
nonisolated enum ThreadEmojiAsset {
    static let verifiedCodes: Set<String> = ["image_emoticon1", "image_emoticon2",
                                               "image_emoticon25", "image_emoticon99"]

    static func url(for code: String) -> URL? {
        guard verifiedCodes.contains(code) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "tb2.bdstatic.com"
        components.path = "/tb/editor/images/client/\(code).png"
        return components.url
    }

    static func fallback(_ value: String) -> String {
        value.isEmpty ? "[贴吧表情]" : value
    }
}

/// The actual URL is kept; scheme/authority validation must never convert a
/// malformed link into a different destination. Only exact official HTTP
/// Tieba links may be upgraded to HTTPS.
nonisolated enum ThreadRichLinkPolicy {
    static func safeURL(_ raw: String) -> URL? {
        guard !raw.isEmpty, raw.utf8.count <= 4096,
              !raw.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 || $0.value == 92 }),
              var parts = URLComponents(string: raw),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil,
              parts.port == nil || parts.port == 443 else { return nil }
        let scheme = parts.scheme?.lowercased()
        if scheme == "http" && host == "tieba.baidu.com" && parts.port == nil {
            parts.scheme = "https"
        } else if scheme != "https" {
            return nil
        }
        guard let url = parts.url, url.host?.lowercased() == host else { return nil }
        return url
    }
}

nonisolated enum ThreadInlineRun: Equatable, Sendable {
    case text(String)
    case link(text: String, url: URL)
    case emoji(code: String, fallback: String)
}

/// Preserve selectable inline order while keeping independent media occurrence
/// indices. Plain paragraphs keep their existing simple Text representation.
nonisolated enum ThreadReadingBlock: Equatable, Sendable {
    case text(String)
    case richText([ThreadInlineRun])
    case image(Int)
    case video(URL?)

    static func build(_ fragments: [TiebaContentFragment]) -> [Self] {
        var result: [Self] = []
        var runs: [ThreadInlineRun] = []
        var imageIndex = 0
        func appendText(_ value: String) {
            guard !value.isEmpty else { return }
            if case let .text(previous)? = runs.last {
                runs[runs.count - 1] = .text(previous + value)
            } else { runs.append(.text(value)) }
        }
        func appendEmoji(_ code: String, fallback: String) {
            if ThreadEmojiAsset.url(for: code) != nil {
                runs.append(.emoji(code: code, fallback: ThreadEmojiAsset.fallback(fallback)))
            } else { appendText(ThreadEmojiAsset.fallback(fallback)) }
        }
        func flush() {
            if runs.count == 1, case let .text(text) = runs[0] {
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    result.append(.text(text))
                }
            } else if !runs.isEmpty { result.append(.richText(runs)) }
            runs = []
        }
        for fragment in fragments {
            switch fragment {
            case .text(let value): appendText(value)
            case .link(let text, let url):
                if let url, let validated = ThreadRichLinkPolicy.safeURL(url.absoluteString) {
                    runs.append(.link(text: text.isEmpty ? validated.absoluteString : text, url: validated))
                } else { appendText(text) }
            case .emoji(let value): appendEmoji(value, fallback: value)
            case .emojiWithCode(let text, let code): appendEmoji(code, fallback: text.isEmpty ? code : text)
            case .image, .imageWithOriginal:
                guard ThreadGalleryImage.from(fragment) != nil else { continue }
                flush()
                result.append(.image(imageIndex))
                imageIndex += 1
            case .video(let url):
                flush()
                result.append(.video(url))
            case .unknown:
                continue
            }
        }
        flush()
        return result
    }
}
