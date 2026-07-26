import Foundation

protocol HotFeedServing: Sendable {
    func fetchTopics() async throws -> [HotTopic]
    func fetchThreads(topic: HotTopic, page: Int) async throws -> [ThreadSummary]
}

enum TiebaAPIError: LocalizedError, Equatable {
    case invalidResponse
    case server(String)
    case emptyTopics

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "贴吧返回了无法识别的数据。"
        case .server(let message):
            message.isEmpty ? "贴吧暂时无法响应请求。" : message
        case .emptyTopics:
            "暂时没有可浏览的热门话题。"
        }
    }
}

struct TiebaAPIClient: HotFeedServing {
    private let session: URLSession
    private let decoder: JSONDecoder

    init(session: URLSession = .shared) {
        self.session = session
        self.decoder = JSONDecoder()
    }

    func fetchTopics() async throws -> [HotTopic] {
        let url = URL(string: "https://tieba.baidu.com/mo/q/hotMessage/list?fr=newwise")!
        let response: HotTopicEnvelope = try await request(url)
        guard response.no == 0 else {
            throw TiebaAPIError.server(response.error)
        }

        let topics = response.data.list.ret.compactMap(\.domainModel)
        guard !topics.isEmpty else {
            throw TiebaAPIError.emptyTopics
        }
        return topics
    }

    func fetchThreads(topic: HotTopic, page: Int = 1) async throws -> [ThreadSummary] {
        var components = URLComponents(string: "https://tieba.baidu.com/mo/q/hotMessage/thread")!
        components.queryItems = [
            URLQueryItem(name: "topic_id", value: topic.id),
            URLQueryItem(name: "topic_name", value: topic.title),
            URLQueryItem(name: "yuren_rand", value: ""),
            URLQueryItem(name: "pmy_topic_ext", value: ""),
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "num", value: "30"),
            URLQueryItem(name: "forum_id", value: "")
        ]
        guard let url = components.url else {
            throw TiebaAPIError.invalidResponse
        }

        let response: HotThreadEnvelope = try await request(url)
        guard response.error.isEmpty else {
            throw TiebaAPIError.server(response.error)
        }
        return response.data.threadList.map(\.domainModel)
    }

    private func request<Response: Decodable>(_ url: URL) async throws -> Response {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadRevalidatingCacheData
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw TiebaAPIError.invalidResponse
        }

        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw TiebaAPIError.invalidResponse
        }
    }
}

private struct HotTopicEnvelope: Decodable {
    let no: Int
    let error: String
    let data: DataPayload

    struct DataPayload: Decodable {
        let list: TopicList
    }

    struct TopicList: Decodable {
        let ret: [TopicPayload]
    }
}

private struct TopicPayload: Decodable {
    let id: String
    let name: String
    let info: TopicInfoPayload

    enum CodingKeys: String, CodingKey {
        case id = "mul_id"
        case name = "mul_name"
        case info = "topic_info"
    }

    var domainModel: HotTopic? {
        guard !id.isEmpty, !name.isEmpty else { return nil }
        return HotTopic(
            id: id,
            title: name,
            summary: info.summary,
            imageURL: secureURL(info.headPicture),
            discussionCount: info.discussionCount,
            rank: Int(info.rank) ?? 0
        )
    }
}

private struct TopicInfoPayload: Decodable {
    let headPicture: String
    let summary: String
    let discussionCount: Int
    let rank: String

    enum CodingKeys: String, CodingKey {
        case headPicture = "head_pic"
        case summary = "topic_desc"
        case discussionCount = "real_discuss_num"
        case rank = "idx_bang"
    }
}

private struct HotThreadEnvelope: Decodable {
    let error: String
    let data: DataPayload

    struct DataPayload: Decodable {
        let threadList: [ThreadPayload]

        enum CodingKeys: String, CodingKey {
            case threadList = "thread_list"
        }
    }
}

private struct ThreadPayload: Decodable {
    let id: Int64
    let forumName: String
    let title: String
    let summary: String
    let authorName: String
    let avatar: String?
    let replyCount: Int
    let agreeCount: Int
    let createdAt: TimeInterval

    enum CodingKeys: String, CodingKey {
        case id = "thread_id"
        case forumName = "forum_name"
        case title
        case summary = "abstract"
        case authorName = "name_show"
        case avatar
        case replyCount = "post_num"
        case agreeCount = "agree_num"
        case createdAt = "create_time"
    }

    var domainModel: ThreadSummary {
        ThreadSummary(
            id: id,
            forumName: forumName,
            title: title.isEmpty ? summary : title,
            summary: title.isEmpty ? "" : summary,
            authorName: authorName,
            avatarURL: avatar.flatMap(secureURL),
            replyCount: replyCount,
            agreeCount: agreeCount,
            createdAt: Date(timeIntervalSince1970: createdAt)
        )
    }
}

private func secureURL(_ rawValue: String) -> URL? {
    let secureValue = rawValue.hasPrefix("http://")
        ? "https://" + rawValue.dropFirst("http://".count)
        : rawValue
    return URL(string: String(secureValue))
}
