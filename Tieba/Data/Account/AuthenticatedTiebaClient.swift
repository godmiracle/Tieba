import Foundation

/// 账户专用、无 Cookie 持久化的账户客户端。匿名 `TiebaReadOnlyServing` 不参与此路径。
struct URLSessionAuthenticatedTiebaClient: AuthenticatedTiebaServing {
    private let session: URLSession
    private let sessionAccessor: any AccountSessionAccessing

    init(sessionAccessor: any AccountSessionAccessing, session: URLSession = Self.makeSession()) {
        self.sessionAccessor = sessionAccessor
        self.session = session
    }

    func fetchCurrentProfile() async throws -> AuthenticatedProfileSummary {
        let context = try await requestContext()
        let request = Self.makeProfileRequest(context: context)
        let data = try await send(request)
        return try Self.decodeProfile(from: data, fallback: context)
    }

    func fetchFollowedForums(page: Int, pageSize: Int = 30) async throws -> FollowedForumsPage {
        guard page > 0, pageSize > 0 else { throw AuthenticatedTiebaClientError.invalidResponse }
        let context = try await requestContext()
        let request = Self.makeFollowedForumsRequest(context: context, page: page, pageSize: pageSize)
        let data = try await send(request)
        return try Self.decodeFollowedForums(from: data, page: page)
    }

    func fetchFavoriteThreads(offset: Int, pageSize: Int = 30) async throws -> AuthenticatedFavoriteThreadsPage {
        guard offset >= 0, pageSize > 0 else { throw AuthenticatedTiebaClientError.invalidResponse }
        let context = try await requestContext()
        let request = Self.makeFavoriteThreadsRequest(context: context, offset: offset, pageSize: pageSize)
        let data = try await send(request)
        return try Self.decodeFavoriteThreads(from: data, offset: offset, pageSize: pageSize)
    }

    func fetchMessages(kind: AuthenticatedMessageKind, page: Int, pageSize: Int = 30) async throws -> AuthenticatedMessagesPage {
        guard page > 0, pageSize > 0 else { throw AuthenticatedTiebaClientError.invalidResponse }
        let context = try await requestContext()
        let request = Self.makeMessagesRequest(context: context, kind: kind, page: page)
        let data = try await send(request)
        return try Self.decodeMessages(from: data, kind: kind, page: page, pageSize: pageSize)
    }

    func addFavorite(threadID: Int64, postID: Int64) async throws {
        guard threadID > 0, postID > 0 else { throw AuthenticatedTiebaClientError.invalidResponse }
        let context = try await requestContext()
        let request = Self.makeAddFavoriteRequest(context: context, threadID: threadID, postID: postID)
        let data = try await send(request)
        let object = try Self.responseObject(from: data)
        try Self.throwIfServerFailure(object)
    }

    func removeFavorite(threadID: Int64, forumID: Int64?) async throws {
        guard threadID > 0 else { throw AuthenticatedTiebaClientError.invalidResponse }
        let context = try await requestContext()
        let request = Self.makeRemoveFavoriteRequest(context: context, threadID: threadID, forumID: forumID)
        let data = try await send(request)
        let object = try Self.responseObject(from: data)
        try Self.throwIfServerFailure(object)
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    static func makeProfileRequest(context: AuthenticatedAccountRequestContext) -> URLRequest {
        makeSignedFormRequest(path: "/c/u/user/profile", parameters: [
            ("BDUSS", context.bduss), ("stoken", context.stoken), ("tbs", context.tbs), ("uid", context.userID),
            ("is_from_usercenter", "1"), ("need_post_count", "1"), ("page", "1"), ("pn", "1"),
            ("_client_version", "11.10.8.6")
        ], userAgent: "Tieba-iOS/11.10.8.6")
    }

    static func makeFollowedForumsRequest(context: AuthenticatedAccountRequestContext, page: Int, pageSize: Int) -> URLRequest {
        makeSignedFormRequest(path: "/c/f/forum/like", parameters: [
            ("BDUSS", context.bduss), ("page_no", String(page)), ("page_size", String(pageSize)), ("uid", context.userID),
            ("_client_version", "12.41.7.1")
        ], userAgent: "Tieba-iOS/12.41.7.1")
    }

    static func makeFavoriteThreadsRequest(context: AuthenticatedAccountRequestContext, offset: Int, pageSize: Int) -> URLRequest {
        makeSignedFormRequest(
            path: "/c/f/post/threadstore",
            parameters: [
                ("BDUSS", context.bduss),
                ("rn", String(pageSize)),
                ("offset", String(offset)),
                ("_client_version", "11.10.8.6"),
                ("stoken", context.stoken),
                ("user_id", context.userID)
            ],
            userAgent: "Tieba-iOS/11.10.8.6",
            clientUserToken: context.userID
        )
    }

    static func makeMessagesRequest(context: AuthenticatedAccountRequestContext, kind: AuthenticatedMessageKind, page: Int) -> URLRequest {
        makeSignedFormRequest(
            path: kind.endpointPath,
            parameters: [
                ("BDUSS", context.bduss),
                ("pn", String(page)),
                ("_client_version", "11.10.8.6"),
                ("stoken", context.stoken),
                ("user_id", context.userID)
            ],
            userAgent: "Tieba-iOS/11.10.8.6",
            clientUserToken: context.userID
        )
    }

    static func makeAddFavoriteRequest(context: AuthenticatedAccountRequestContext, threadID: Int64, postID: Int64) -> URLRequest {
        let payload = "[{\"tid\":\"\(threadID)\",\"pid\":\"\(postID)\",\"status\":1}]"
        return makeSignedFormRequest(
            path: "/c/c/post/addstore",
            parameters: [
                ("BDUSS", context.bduss),
                ("data", payload),
                ("_client_version", "11.10.8.6"),
                ("stoken", context.stoken)
            ],
            userAgent: "Tieba-iOS/11.10.8.6",
            clientUserToken: context.userID
        )
    }

    static func makeRemoveFavoriteRequest(context: AuthenticatedAccountRequestContext, threadID: Int64, forumID: Int64?) -> URLRequest {
        makeSignedFormRequest(
            path: "/c/c/post/rmstore",
            parameters: [
                ("BDUSS", context.bduss),
                ("tid", String(threadID)),
                ("fid", forumID.map(String.init) ?? "null"),
                ("tbs", context.tbs),
                ("_client_version", "11.10.8.6"),
                ("stoken", context.stoken),
                ("user_id", context.userID)
            ],
            userAgent: "Tieba-iOS/11.10.8.6",
            clientUserToken: context.userID
        )
    }

    static func decodeProfile(from data: Data, fallback: AuthenticatedAccountRequestContext) throws -> AuthenticatedProfileSummary {
        let object = try responseObject(from: data)
        try throwIfServerFailure(object)
        let user = dictionary(object["user"]) ?? dictionary(object["user_info"]) ?? object
        guard let userID = string(user["id"]) ?? string(user["uid"]),
              userID == fallback.userID,
              let name = string(user["name"]) ?? string(user["user_name"]), !name.isEmpty else {
            throw AuthenticatedTiebaClientError.invalidResponse
        }
        return .init(userID: userID, displayName: name, portraitURL: URL(string: string(user["portrait"]) ?? string(user["avatar"]) ?? ""), forumCount: int(user["forum_num"]) ?? int(user["forum_count"]), followCount: int(user["follow_num"]) ?? int(user["concern_num"]), fanCount: int(user["fans_num"]) ?? int(user["fan_num"]))
    }

    static func decodeFollowedForums(from data: Data, page: Int) throws -> FollowedForumsPage {
        let object = try responseObject(from: data)
        try throwIfServerFailure(object)
        let list = dictionary(object["forum_list"])
        let rawForums = array(list?["non-gconforum"]) ?? array(list?["non_gconforum"]) ?? []
        let forums = try rawForums.map { raw -> FollowedForum in
            guard let forum = dictionary(raw), let id = int64(forum["id"]), let name = string(forum["name"]), !name.isEmpty else { throw AuthenticatedTiebaClientError.invalidResponse }
            return .init(id: id, name: name, avatarURL: URL(string: string(forum["avatar"]) ?? ""), slogan: string(forum["slogan"]), levelName: string(forum["level_name"]) ?? string(forum["level_title"]))
        }
        return .init(page: page, forums: forums, hasMore: bool(object["has_more"]) ?? false)
    }

    static func decodeFavoriteThreads(from data: Data, offset: Int, pageSize: Int) throws -> AuthenticatedFavoriteThreadsPage {
        let object = try responseObject(from: data)
        try throwIfServerFailure(object)
        guard let rawThreads = array(object["store_thread"]) else {
            throw AuthenticatedTiebaClientError.invalidResponse
        }

        let threads = try rawThreads.map { raw -> AuthenticatedFavoriteThread in
            guard let info = dictionary(raw),
                  let threadID = int64(info["thread_id"]),
                  threadID > 0,
                  let title = string(info["title"]),
                  let forumName = string(info["forum_name"]),
                  !forumName.isEmpty else {
                throw AuthenticatedTiebaClientError.invalidResponse
            }
            let author = dictionary(info["author"])
            let authorName = string(author?["name_show"]) ?? string(author?["name"]) ?? ""
            let avatarURL = secureURL(string(author?["user_portrait"]))
            let savedAt = date(info["last_time"]) ?? .now
            let postID = int64(info["mark_pid"]) ?? int64(info["min_pid"])
            let summary = ThreadSummary(
                id: threadID,
                forumName: forumName,
                title: title,
                summary: "",
                authorName: authorName,
                avatarURL: avatarURL,
                replyCount: int(info["count"]) ?? 0,
                agreeCount: 0,
                createdAt: savedAt
            )
            return .init(thread: summary, postID: postID, savedAt: savedAt)
        }

        return .init(offset: offset, threads: threads, hasMore: threads.count == pageSize)
    }

    static func decodeMessages(from data: Data, kind: AuthenticatedMessageKind, page: Int, pageSize: Int) throws -> AuthenticatedMessagesPage {
        let object = try responseObject(from: data)
        try throwIfServerFailure(object)

        let payload = dictionary(object["data"]) ?? object
        let rawMessages: [Any]
        if let values = array(payload[kind.listKey]) ?? array(payload[kind == .replies ? "replyList" : "atList"]) {
            rawMessages = values
        } else if let values = array(payload["message_list"]) ?? array(payload["messageList"]) {
            rawMessages = values
        } else {
            throw AuthenticatedTiebaClientError.invalidResponse
        }

        let messages = rawMessages.compactMap { raw in
            decodeMessage(raw, kind: kind)
        }
        let pageInfo = dictionary(payload["page"])
        let hasMore = bool(payload["has_more"])
            ?? bool(payload["hasMore"])
            ?? bool(payload["has_next"])
            ?? bool(payload["has_next_page"])
            ?? bool(pageInfo?["has_more"])
            ?? bool(pageInfo?["hasMore"])
            ?? (messages.count == pageSize)

        return .init(page: page, messages: messages, hasMore: hasMore)
    }

    private static func decodeMessage(_ raw: Any, kind: AuthenticatedMessageKind) -> AuthenticatedMessage? {
        guard let info = dictionary(raw) else { return nil }

        let threadInfo = dictionary(info["thread_info"]) ?? dictionary(info["threadInfo"])
        let threadContent = dictionary(info["thread_content"]) ?? dictionary(info["threadContent"])
        let sender = dictionary(info["replyer"])
            ?? dictionary(info["at_user"])
            ?? dictionary(info["atUser"])
            ?? dictionary(info["user"])
            ?? dictionary(info["author"])
            ?? dictionary(info["user_info"])
        let senderName = string(sender?["show_nickname"])
            ?? string(sender?["name_show"])
            ?? string(sender?["name"])
            ?? string(info["user_name"])
            ?? "贴吧用户"
        let content = text(info["content"])
            ?? text(info["reply_content"])
            ?? text(info["at_content"])
            ?? ""
        let quotedContent = text(info["quote_content"])
            ?? text(info["quoted_content"])
        let threadID = int64(info["thread_id"])
            ?? int64(info["tid"])
            ?? int64(threadInfo?["id"])
            ?? int64(threadInfo?["thread_id"])
        let postID = int64(info["post_id"])
            ?? int64(info["pid"])
            ?? int64(info["quote_pid"])
        let forumID = int64(info["forum_id"])
            ?? int64(info["fid"])
            ?? int64(threadInfo?["fid"])
            ?? int64(threadInfo?["forum_id"])
        let forumName = string(info["fname"])
            ?? string(info["forum_name"])
            ?? string(threadInfo?["fname"])
            ?? string(threadInfo?["forum_name"])
            ?? string(threadInfo?["name"])
            ?? ""
        let threadTitle = string(info["title"])
            ?? string(threadContent?["title"])
            ?? string(threadInfo?["title"])
            ?? ""
        let createdAt = date(info["time"])
            ?? date(info["op_time"])
            ?? date(info["create_time"])
            ?? date(info["created_at"])
            ?? .now
        let explicitID = string(info["id"])
            ?? string(info["message_id"])
            ?? string(info["msg_id"])
        let identity = [
            kind.rawValue,
            threadID.map(String.init),
            postID.map(String.init),
            forumID.map(String.init),
            string(info["time"]),
            senderName,
            content,
            quotedContent
        ].compactMap { value -> String? in
            guard let value, !value.isEmpty else { return nil }
            return value
        }
        guard !identity.isEmpty else { return nil }

        return .init(
            id: explicitID ?? "\(kind.rawValue)-\(stableHash(identity.joined(separator: "\u{1F}")))",
            senderName: senderName,
            senderAvatarURL: secureURL(string(sender?["portrait"]) ?? string(sender?["user_portrait"]) ?? string(sender?["avatar"])),
            content: content,
            quotedContent: quotedContent,
            forumID: forumID,
            forumName: forumName,
            threadID: threadID,
            postID: postID,
            threadTitle: threadTitle,
            createdAt: createdAt,
            isComment: bool(info["is_floor"]) ?? bool(info["isFloor"]) ?? false
        )
    }

    private static func stableHash(_ value: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in value.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    private func requestContext() async throws -> AuthenticatedAccountRequestContext {
        do { return try await sessionAccessor.authenticatedRequestContext() }
        catch AccountSessionStoreError.locked { throw AuthenticatedTiebaClientError.locked }
        catch { throw AuthenticatedTiebaClientError.notAuthenticated }
    }

    private func send(_ request: URLRequest) async throws -> Data {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AuthenticatedTiebaClientError.network }
            guard (200..<300).contains(http.statusCode) else { throw http.statusCode == 401 || http.statusCode == 403 ? AuthenticatedTiebaClientError.expired : AuthenticatedTiebaClientError.network }
            return data
        } catch let error as AuthenticatedTiebaClientError { throw error }
        catch { throw AuthenticatedTiebaClientError.network }
    }

    private static func makeSignedFormRequest(path: String, parameters: [(String, String)], userAgent: String, clientUserToken: String? = nil) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://c.tieba.baidu.com\(path)")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"; request.httpShouldHandleCookies = false
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("ka=open", forHTTPHeaderField: "Cookie")
        if let clientUserToken, !clientUserToken.isEmpty {
            request.setValue(clientUserToken, forHTTPHeaderField: "client_user_token")
        }
        request.httpBody = AccountOnlySessionValidator.signedFormData(parameters)
        return request
    }

    private static func responseObject(from data: Data) throws -> [String: Any] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AuthenticatedTiebaClientError.invalidResponse }; return object
    }
    private static func throwIfServerFailure(_ object: [String: Any]) throws {
        if let code = int(object["error_code"]) ?? int(object["errorno"]) ?? int(object["no"]) {
            try throwIfServerFailure(code: code, message: string(object["error_msg"]) ?? string(object["errmsg"]) ?? "")
        }
        if let error = dictionary(object["error"]), let code = int(error["errno"]) ?? int(error["error_code"]) {
            try throwIfServerFailure(code: code, message: string(error["errmsg"]) ?? string(error["error_msg"]) ?? "")
        }
    }

    private static func throwIfServerFailure(code: Int, message: String) throws {
        guard code == 0 else {
            throw [401, 403, 4, 5].contains(code)
                ? AuthenticatedTiebaClientError.expired
                : .server(code: code, message: message)
        }
    }

    private static func dictionary(_ value: Any?) -> [String: Any]? { value as? [String: Any] }
    private static func array(_ value: Any?) -> [Any]? { value as? [Any] }
    private static func string(_ value: Any?) -> String? { if let value = value as? String, !value.isEmpty { return value }; if let value = value as? NSNumber { return value.stringValue }; return nil }
    private static func text(_ value: Any?) -> String? {
        if let value = string(value) { return value }
        if let values = value as? [Any] {
            let result = values.compactMap { item -> String? in
                if let text = string(item) { return text }
                guard let item = dictionary(item) else { return nil }
                return string(item["text"]) ?? string(item["content"])
            }.joined()
            return result.isEmpty ? nil : result
        }
        if let value = dictionary(value) {
            return text(value["text"]) ?? text(value["content"])
        }
        return nil
    }
    private static func int(_ value: Any?) -> Int? { if let value = value as? NSNumber { return value.intValue }; if let value = value as? String { return Int(value) }; return nil }
    private static func int64(_ value: Any?) -> Int64? { if let value = value as? NSNumber { return value.int64Value }; if let value = value as? String { return Int64(value) }; return nil }
    private static func bool(_ value: Any?) -> Bool? { if let value = value as? NSNumber { return value.boolValue }; if let value = value as? String { return value == "1" || value.lowercased() == "true" }; return nil }
    private static func secureURL(_ rawValue: String?) -> URL? {
        guard let rawValue, !rawValue.isEmpty else { return nil }
        let secureValue = rawValue.hasPrefix("http://") ? "https://" + rawValue.dropFirst("http://".count) : rawValue
        return URL(string: String(secureValue))
    }

    private static func date(_ value: Any?) -> Date? {
        if let number = value as? NSNumber { return date(timeInterval: number.doubleValue) }
        if let raw = value as? String {
            if let seconds = Double(raw), let result = date(timeInterval: seconds) { return result }
            let iso = ISO8601DateFormatter()
            if let result = iso.date(from: raw) { return result }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
            return formatter.date(from: raw)
        }
        return nil
    }

    private static func date(timeInterval: TimeInterval) -> Date? {
        guard timeInterval > 0 else { return nil }
        return Date(timeIntervalSince1970: timeInterval > 10_000_000_000 ? timeInterval / 1_000 : timeInterval)
    }
}
