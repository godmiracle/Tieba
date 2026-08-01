import Foundation

struct HotTopic: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let summary: String
    let imageURL: URL?
    let discussionCount: Int
    let rank: Int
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
    let avatarURL: URL?
    let replyCount: Int
    let agreeCount: Int
    let createdAt: Date

    init(
        id: Int64,
        forumName: String,
        forumID: Int64? = nil,
        title: String,
        summary: String,
        authorName: String,
        avatarURL: URL?,
        replyCount: Int,
        agreeCount: Int,
        createdAt: Date
    ) {
        self.id = id
        self.forumName = forumName
        self.forumID = forumID
        self.title = title
        self.summary = summary
        self.authorName = authorName
        self.avatarURL = avatarURL
        self.replyCount = replyCount
        self.agreeCount = agreeCount
        self.createdAt = createdAt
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
            avatarURL: avatarURL,
            replyCount: replyCount,
            agreeCount: agreeCount,
            createdAt: createdAt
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
