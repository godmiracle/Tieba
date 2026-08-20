import Foundation

enum TiebaReadOnlyEndpoint: Equatable, Sendable {
    case forumInfo(TiebaForumInfoRequest)
    case threads(TiebaThreadListRequest)
    case posts(TiebaPostPageRequest)
    case comments(TiebaCommentPageRequest)
    case search(TiebaSearchRequest)
    case forumSearch(TiebaForumSearchRequest)
    case threadSearch(TiebaThreadSearchRequest)
    case forumRecommendations
    /// A diagnostic-only request used to establish whether the anonymous
    /// personalized-post protocol is usable before a feed is connected.
    case personalizedPostsProbe(AnonymousPersonalizedPostsProbeRequest)
    case personalizedPosts(PersonalizedPostPageRequest)
}

struct AnonymousPersonalizedPostsProbeRequest: Equatable, Sendable {
    let loadType: Int
    let page: Int
}

protocol TiebaReadOnlyRequestBuilding: Sendable {
    func makeRequest(for endpoint: TiebaReadOnlyEndpoint) throws -> URLRequest
}

enum TiebaReadOnlyClientError: LocalizedError, Equatable {
    case missingAuthorizedRequestBuilder
    case invalidResponse
    case httpStatus(Int)
    case server(code: Int32, message: String)
    case emptyContent

    var errorDescription: String? {
        switch self {
        case .missingAuthorizedRequestBuilder:
            "只读接口尚未配置可授权的数据源。"
        case .invalidResponse:
            "贴吧返回了无法识别的只读数据。"
        case .httpStatus:
            "贴吧服务暂时不可用，请稍后重试。"
        case .server(_, let message):
            message.isEmpty ? "贴吧暂时无法响应请求。" : message
        case .emptyContent:
            "暂时没有可浏览内容。"
        }
    }
}

struct URLSessionTiebaReadOnlyClient: TiebaReadOnlyServing {
    private let session: URLSession
    private let requestBuilder: any TiebaReadOnlyRequestBuilding
    private let decoder = TiebaReadOnlyResponseDecoder()

    init() {
        self.init(session: Self.makeAnonymousSession(), requestBuilder: TiebaMobileReadOnlyRequestBuilder())
    }

    init(session: URLSession, requestBuilder: any TiebaReadOnlyRequestBuilding = TiebaMobileReadOnlyRequestBuilder()) {
        self.session = session
        self.requestBuilder = requestBuilder
    }

    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo {
        try await send(.forumInfo(request))
    }

    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage {
        try await send(.threads(request))
    }

    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage {
        try await send(.posts(request))
    }

    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage {
        try await send(.comments(request))
    }

    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage {
        try await send(.search(request))
    }

    func searchForums(_ request: TiebaForumSearchRequest) async throws -> TiebaForumSearchPage {
        try await send(.forumSearch(request))
    }

    func searchThreads(_ request: TiebaThreadSearchRequest) async throws -> TiebaThreadSearchPage {
        try await send(.threadSearch(request))
    }

    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] {
        try await send(.forumRecommendations)
    }

    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage {
        try await send(.personalizedPosts(request))
    }

    static func makeAnonymousSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    private func send<Response>(_ endpoint: TiebaReadOnlyEndpoint) async throws -> Response {
        let request = try requestBuilder.makeRequest(for: endpoint)
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TiebaReadOnlyClientError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw TiebaReadOnlyClientError.httpStatus(httpResponse.statusCode)
        }

        let decodedData = try GzipProtobufPayload.decodeIfNeeded(data, contentEncoding: httpResponse.value(forHTTPHeaderField: "Content-Encoding"))

        switch endpoint {
        case .forumInfo:
            guard let value = try decoder.decodeForumInfo(from: decodedData) as? Response else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            return value
        case .threads:
            guard let value = try decoder.decodeThreadPage(from: decodedData) as? Response else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            return value
        case .posts:
            guard let value = try decoder.decodePostPage(from: decodedData) as? Response else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            return value
        case .comments:
            guard let value = try decoder.decodeCommentPage(from: decodedData) as? Response else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            return value
        case .search:
            guard let value = try decoder.decodeSearchPage(from: decodedData) as? Response else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            return value
        case let .forumSearch(request):
            guard let value = try decoder.decodeForumSearchPage(from: decodedData, requestedPage: request.page) as? Response else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            return value
        case let .threadSearch(request):
            guard let value = try decoder.decodeThreadSearchPage(from: decodedData, requestedPage: request.page) as? Response else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            return value
        case .forumRecommendations:
            guard let value = try decoder.decodeForumRecommendations(from: decodedData) as? Response else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            return value
        case .personalizedPostsProbe:
            throw TiebaReadOnlyClientError.invalidResponse
        case let .personalizedPosts(request):
            guard let value = try decoder.decodePersonalizedPostPage(from: decodedData, page: request.page) as? Response else {
                throw TiebaReadOnlyClientError.invalidResponse
            }
            return value
        }
    }
}

struct UnconfiguredTiebaReadOnlyRequestBuilder: TiebaReadOnlyRequestBuilding {
    func makeRequest(for endpoint: TiebaReadOnlyEndpoint) throws -> URLRequest {
        throw TiebaReadOnlyClientError.missingAuthorizedRequestBuilder
    }
}

struct MockTiebaReadOnlyService: TiebaReadOnlyServing {
    var forumInfo: TiebaForumInfo
    var threadPage: TiebaThreadPage
    var postPage: TiebaPostPage
    var commentPage: TiebaCommentPage
    var searchPage: TiebaSearchPage
    var forumSearchPage: TiebaForumSearchPage? = nil
    var threadSearchPage: TiebaThreadSearchPage? = nil
    var threadSearchPages: [Int: TiebaThreadSearchPage]? = nil
    var forumSearchError: Error? = nil
    var threadSearchError: Error? = nil
    var forumRecommendations: [TiebaRecommendedForum] = []
    var error: Error?
    var personalizedPostPage = TiebaPersonalizedPostPage(page: 1, threads: [], hasMore: false)

    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo {
        if let error { throw error }
        return forumInfo
    }

    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage {
        if let error { throw error }
        return threadPage
    }

    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage {
        if let error { throw error }
        return postPage
    }

    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage {
        if let error { throw error }
        return commentPage
    }

    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage {
        if let error { throw error }
        return searchPage
    }

    func searchForums(_ request: TiebaForumSearchRequest) async throws -> TiebaForumSearchPage {
        if let error { throw error }
        if let forumSearchError { throw forumSearchError }
        return forumSearchPage ?? .init(exactMatch: nil, relatedForums: [], page: searchPage.page)
    }

    func searchThreads(_ request: TiebaThreadSearchRequest) async throws -> TiebaThreadSearchPage {
        if let error { throw error }
        if let threadSearchError { throw threadSearchError }
        if let page = threadSearchPages?[request.page] { return page }
        return threadSearchPage ?? .init(
            page: searchPage.page,
            results: searchPage.results.map { result in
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

    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] {
        if let error { throw error }
        return forumRecommendations
    }

    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage {
        if let error { throw error }
        return personalizedPostPage
    }
}
