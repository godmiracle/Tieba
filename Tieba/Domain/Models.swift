import Foundation

struct HotTopic: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let summary: String
    let imageURL: URL?
    let discussionCount: Int
    let rank: Int
}

/// 只使用公开作者字段中明确提供的头像，不从昵称、帖子 ID 或账户信息推测身份。
/// 百度开放文档说明 portrait 标识对应 himg.bdimg.com/sys/portrait/item/ 路径。
nonisolated enum TiebaPublicPortrait {
    static func url(_ raw: String?) -> URL? {
        guard let raw else { return nil }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.utf8.count <= 1024 else { return nil }
        if var parts = URLComponents(string: value), let scheme = parts.scheme?.lowercased() {
            let hosts: Set<String> = ["himg.bdimg.com", "tb.himg.baidu.com", "tiebapic.baidu.com", "imgsa.baidu.com", "imgsrc.baidu.com", "hiphotos.baidu.com"]
            guard scheme == "http" || scheme == "https", let host = parts.host?.lowercased(), hosts.contains(host),
                  parts.user == nil, parts.password == nil, parts.port == nil || parts.port == 443,
                  parts.fragment == nil, !parts.path.isEmpty else { return nil }
            parts.scheme = "https"; parts.port = nil
            return parts.url
        }
        // 标识必须是单个安全路径段，只允许公开头像中常见的 ASCII 字符；不拼接任意路径或未知查询。
        let pieces = value.split(separator: "?", omittingEmptySubsequences: false)
        guard pieces.count <= 2, let token = pieces.first, (8...256).contains(token.utf8.count),
              token.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45,46,95].contains($0) }),
              token != ".", token != "..", token.utf8.contains(where: { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }) else { return nil }
        var result = URLComponents()
        result.scheme = "https"; result.host = "himg.bdimg.com"
        result.path = "/sys/portrait/item/" + String(token)
        if pieces.count == 2 {
            let query = pieces[1]
            guard query.hasPrefix("t="), (1...20).contains(query.dropFirst(2).utf8.count),
                  query.dropFirst(2).utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            result.queryItems = [.init(name: "t", value: String(query.dropFirst(2)))]
        }
        return result.url
    }
}

struct ThreadSummary: Identifiable, Hashable, Sendable {
    let id: Int64
    let forumName: String
    /// 贴吧收藏接口取消收藏时需要的 fid；推荐流等来源没有该字段时保持 nil，
    /// 原生详情加载完成后会用服务端返回的吧 ID 补齐。
    let forumID: Int64?
    let title: String
    let summary: String
    let authorName: String
    /// Confirmed public author identity from an anonymous list response.
    /// Missing identity must never be inferred from a display name or avatar.
    let authorID: Int64?
    let avatarURL: URL?
    let replyCount: Int
    let agreeCount: Int?
    let createdAt: Date?
    let updatedAt: Date?
    let listMedia: ThreadListMedia

    init(
        id: Int64,
        forumName: String,
        forumID: Int64? = nil,
        title: String,
        summary: String,
        authorName: String,
        authorID: Int64? = nil,
        avatarURL: URL?,
        replyCount: Int,
        agreeCount: Int?,
        createdAt: Date?,
        updatedAt: Date? = nil,
        listMedia: ThreadListMedia = .init()
    ) {
        self.id = id
        self.forumName = forumName
        self.forumID = forumID
        self.title = title
        self.summary = summary
        self.authorName = authorName
        self.authorID = authorID.flatMap { $0 > 0 ? $0 : nil }
        self.avatarURL = avatarURL
        self.replyCount = replyCount
        self.agreeCount = agreeCount
        self.createdAt = TiebaReadingTime.validDate(createdAt)
        self.updatedAt = TiebaReadingTime.validDate(updatedAt)
        self.listMedia = listMedia
    }

    var webURL: URL {
        URL(string: "https://tieba.baidu.com/p/\(id)?see_lz=0")!
    }

    func withForumID(_ forumID: Int64) -> ThreadSummary {
        ThreadSummary(
            id: id,
            forumName: forumName,
            forumID: forumID,
            title: title,
            summary: summary,
            authorName: authorName,
            authorID: authorID,
            avatarURL: avatarURL,
            replyCount: replyCount,
            agreeCount: agreeCount,
            createdAt: createdAt, updatedAt: updatedAt, listMedia: listMedia
        )
    }
}

enum FeedLoadState: Equatable {
    case idle
    case loading
    case loaded
    case empty
    case failed(String)
}

struct ThreadDetail: Equatable, Sendable {
    let title: String
    let floors: [ThreadFloor]
}

struct ThreadFloor: Identifiable, Equatable, Sendable {
    let id: String
    let authorName: String?
    let timestamp: String?
    let floorLabel: String?
    let body: String
    let imageURLs: [URL]
}
