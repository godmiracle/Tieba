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
    let title: String
    let summary: String
    let authorName: String
    let avatarURL: URL?
    let replyCount: Int
    let agreeCount: Int
    let createdAt: Date

    var webURL: URL {
        URL(string: "https://tieba.baidu.com/p/\(id)?see_lz=0")!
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
