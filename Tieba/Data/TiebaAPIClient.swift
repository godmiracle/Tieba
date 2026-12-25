import Foundation

protocol HotFeedServing: Sendable {
    func fetchTopics() async throws -> [HotTopic]
    func fetchThreads(topic: HotTopic, page: Int) async throws -> [ThreadSummary]
}

enum TiebaAPIError: LocalizedError, Equatable {
    case invalidResponse
    case unexpectedPayload(statusCode: Int, contentKind: ResponseContentKind, byteCount: Int)
    case httpStatus(Int)
    case server(String)
    case emptyTopics

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "贴吧返回了无法识别的数据。"
        case .unexpectedPayload(_, let contentKind, _):
            switch contentKind {
            case .html:
                "贴吧暂时返回了网页验证页面，请稍后重试。"
            case .empty:
                "贴吧暂时没有返回热门数据，请稍后重试。"
            case .json, .other:
                "贴吧返回的热门数据暂时无法解析，请稍后重试。"
            }
        case .httpStatus:
            "贴吧服务暂时不可用，请稍后重试。"
        case .server(let message):
            message.isEmpty ? "贴吧暂时无法响应请求。" : message
        case .emptyTopics:
            "暂时没有可浏览的热门话题。"
        }
    }

    /// 仅包含 HTTP 元数据，不包含响应正文、Cookie 或用户信息。
    var diagnosticSummary: String? {
        guard case let .unexpectedPayload(statusCode, contentKind, byteCount) = self else {
            return nil
        }
        return "HTTP \(statusCode) · \(contentKind.displayName) · \(byteCount) B"
    }
}

enum ResponseContentKind: String, Equatable {
    case json
    case html
    case empty
    case other

    fileprivate var displayName: String {
        switch self {
        case .json: "JSON"
        case .html: "HTML"
        case .empty: "空响应"
        case .other: "非 JSON"
        }
    }
}

struct TiebaAPIClient: HotFeedServing {
    private let session: URLSession
    private let decoder: JSONDecoder

    init(session: URLSession? = nil) {
        self.session = session ?? Self.makeAnonymousSession()
        self.decoder = JSONDecoder()
    }

    func fetchTopics() async throws -> [HotTopic] {
        let url = URL(string: "https://tieba.baidu.com/mo/q/hotMessage/list?fr=newwise")!
        let response: HotTopicEnvelope = try await request(url)
        guard response.no == 0 else {
            throw TiebaAPIError.server(response.error)
        }

        let rawTopics = response.data.list.ret
        let topics = rawTopics.compactMap(\.value).compactMap(\.domainModel)
        guard !topics.isEmpty else {
            throw rawTopics.isEmpty ? TiebaAPIError.emptyTopics : TiebaAPIError.invalidResponse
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
        let rawThreads = response.data.threadList
        let threads = rawThreads.compactMap(\.value).map(\.domainModel)
        guard !threads.isEmpty || rawThreads.isEmpty else {
            throw TiebaAPIError.invalidResponse
        }
        return threads
    }

    private func request<Response: Decodable>(_ url: URL) async throws -> Response {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 27_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TiebaAPIError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw TiebaAPIError.httpStatus(httpResponse.statusCode)
        }

        do {
            return try decoder.decode(Response.self, from: data)
        } catch {
            throw TiebaAPIError.unexpectedPayload(
                statusCode: httpResponse.statusCode,
                contentKind: Self.contentKind(for: data, contentType: httpResponse.value(forHTTPHeaderField: "Content-Type")),
                byteCount: data.count
            )
        }
    }

    private static func makeAnonymousSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    private static func contentKind(for data: Data, contentType: String?) -> ResponseContentKind {
        if data.isEmpty {
            return .empty
        }
        if contentType?.localizedCaseInsensitiveContains("json") == true {
            return .json
        }
        guard let firstByte = data.first(where: { !$0.isASCIIWhitespace }) else {
            return .empty
        }
        switch firstByte {
        case 0x7B, 0x5B: // { or [
            return .json
        case 0x3C: // <
            return .html
        default:
            return .other
        }
    }
}

private extension UInt8 {
    var isASCIIWhitespace: Bool {
        self == 0x09 || self == 0x0A || self == 0x0D || self == 0x20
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
        let ret: [LossyTopicPayload]
    }
}

private struct LossyTopicPayload: Decodable {
    let value: TopicPayload?

    init(from decoder: any Decoder) throws {
        value = try? TopicPayload(from: decoder)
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

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id).trimmingCharacters(in: .whitespacesAndNewlines)
        name = try container.decode(String.self, forKey: .name).trimmingCharacters(in: .whitespacesAndNewlines)
        info = try container.decodeIfPresent(TopicInfoPayload.self, forKey: .info) ?? .empty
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

    static let empty = TopicInfoPayload(
        headPicture: "",
        summary: "",
        discussionCount: 0,
        rank: ""
    )

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        headPicture = container.compatibleString(forKey: .headPicture) ?? ""
        summary = container.compatibleString(forKey: .summary) ?? ""
        discussionCount = container.compatibleInteger(forKey: .discussionCount) ?? 0
        rank = container.compatibleString(forKey: .rank) ?? ""
    }

    private init(headPicture: String, summary: String, discussionCount: Int, rank: String) {
        self.headPicture = headPicture
        self.summary = summary
        self.discussionCount = discussionCount
        self.rank = rank
    }
}

private extension KeyedDecodingContainer {
    func compatibleString(forKey key: Key) -> String? {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return nil }
        if let value = try? decode(String.self, forKey: key) { return value }
        if let value = try? decode(Int.self, forKey: key) { return String(value) }
        if let value = try? decode(Double.self, forKey: key), value.isFinite {
            return value.rounded() == value ? String(Int(value)) : String(value)
        }
        if let value = try? decode(Bool.self, forKey: key) { return value ? "true" : "false" }
        return nil
    }

    func compatibleInteger(forKey key: Key) -> Int? {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return nil }
        if let value = try? decode(Int.self, forKey: key) { return value }
        if let value = try? decode(String.self, forKey: key), let parsed = Int(value) { return parsed }
        if let value = try? decode(Double.self, forKey: key), value.isFinite,
           value >= Double(Int.min), value <= Double(Int.max) {
            return Int(value)
        }
        return nil
    }

    func compatibleInteger64(forKey key: Key) -> Int64? {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return nil }
        if let value = try? decode(Int64.self, forKey: key) { return value }
        if let value = try? decode(String.self, forKey: key), let parsed = Int64(value) { return parsed }
        if let value = try? decode(Double.self, forKey: key), value.isFinite,
           value.rounded() == value,
           value >= Double(Int64.min), value <= Double(Int64.max) {
            return Int64(value)
        }
        return nil
    }

    func compatibleTimeInterval(forKey key: Key) -> TimeInterval? {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return nil }
        if let value = try? decode(TimeInterval.self, forKey: key), value.isFinite { return value }
        if let value = try? decode(String.self, forKey: key), let parsed = TimeInterval(value), parsed.isFinite {
            return parsed
        }
        return nil
    }
}

private struct HotThreadEnvelope: Decodable {
    let error: String
    let data: DataPayload

    struct DataPayload: Decodable {
        let threadList: [LossyThreadPayload]

        enum CodingKeys: String, CodingKey {
            case threadList = "thread_list"
        }
    }
}

private struct LossyThreadPayload: Decodable {
    let value: ThreadPayload?

    init(from decoder: any Decoder) throws {
        value = try? ThreadPayload(from: decoder)
    }
}

private struct ThreadPayload: Decodable {
    let id: Int64
    let forumName: String
    let forumID: Int64?
    let title: String
    let summary: String
    let authorName: String
    let avatar: String?
    let replyCount: Int
    let agreeCount: Int
    let createdAt: TimeInterval?
    let listMedia: ThreadListMedia

    enum CodingKeys: String, CodingKey {
        case id = "thread_id"
        case forumName = "forum_name"
        case forumID = "fid"
        case title
        case summary = "abstract"
        case authorName = "name_show"
        case avatar
        case replyCount = "post_num"
        case agreeCount = "agree_num"
        case createdAt = "create_time"
        case media
        case videoInfo = "video_info"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let decodedID = container.compatibleInteger64(forKey: .id), decodedID > 0 else {
            throw DecodingError.dataCorruptedError(
                forKey: .id,
                in: container,
                debugDescription: "帖子 ID 缺失或无效"
            )
        }

        id = decodedID
        forumName = container.compatibleString(forKey: .forumName) ?? ""
        forumID = container.compatibleInteger64(forKey: .forumID)
        title = container.compatibleString(forKey: .title) ?? ""
        summary = container.compatibleString(forKey: .summary) ?? ""
        authorName = container.compatibleString(forKey: .authorName) ?? ""
        avatar = container.compatibleString(forKey: .avatar)
        replyCount = max(container.compatibleInteger(forKey: .replyCount) ?? 0, 0)
        agreeCount = max(container.compatibleInteger(forKey: .agreeCount) ?? 0, 0)
        createdAt = container.compatibleTimeInterval(forKey: .createdAt)
        let images = ((try? container.decode([HotMediaPayload].self, forKey: .media)) ?? [])
            .compactMap(\.image)
        let video = (try? container.decode(HotVideoPayload.self, forKey: .videoInfo))?.video
        listMedia = .init(images: images, video: video)
    }

    var domainModel: ThreadSummary {
        ThreadSummary(
            id: id,
            forumName: forumName,
            forumID: forumID,
            title: title.isEmpty ? summary : title,
            summary: title.isEmpty ? "" : summary,
            authorName: authorName,
            avatarURL: avatar.flatMap(secureURL),
            replyCount: replyCount,
            agreeCount: agreeCount,
            createdAt: createdAt.flatMap(TiebaReadingTime.date(fromUnixSeconds:)),
            listMedia: listMedia
        )
    }
}

/// Hot rank's JSON media differs from ThreadInfo protobuf. Only fields
/// confirmed by the anonymous topic response are accepted. Lossy per-media
/// decoding protects the thread and its other valid pictures.
private struct HotMediaPayload: Decodable {
    let image: ThreadListImage?

    enum CodingKeys: String, CodingKey {
        case type
        case thumbnail = "small_pic"
        case preview = "big_pic"
    }

    init(from decoder: any Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self),
              (try? container.decode(String.self, forKey: .type)) == "pic" else {
            image = nil
            return
        }
        image = .confirmed(
            thumbnail: (try? container.decode(String.self, forKey: .thumbnail)) ?? "",
            galleryPreview: (try? container.decode(String.self, forKey: .preview)) ?? "",
            // big_pic/water_pic are not evidence of an original file.
            original: ""
        )
    }
}

private struct HotVideoPayload: Decodable {
    let video: ThreadListVideo?
    enum CodingKeys: String, CodingKey {
        case playback = "video_url"
        case poster = "thumbnail_url"
    }

    init(from decoder: any Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            video = nil
            return
        }
        video = .confirmed(
            playback: (try? container.decode(String.self, forKey: .playback)) ?? "",
            poster: (try? container.decode(String.self, forKey: .poster)) ?? ""
        )
    }
}

private func secureURL(_ rawValue: String) -> URL? {
    let secureValue = rawValue.hasPrefix("http://")
        ? "https://" + rawValue.dropFirst("http://".count)
        : rawValue
    return URL(string: String(secureValue))
}
