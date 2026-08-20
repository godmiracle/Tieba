import Foundation
import SwiftProtobuf

struct TiebaReadOnlyResponseDecoder {
    private let jsonDecoder = JSONDecoder()

    func decodeForumInfo(from data: Data) throws -> TiebaForumInfo {
        let envelope = try jsonDecoder.decode(ForumInfoEnvelope.self, from: data)
        try envelope.throwIfNeeded()
        return envelope.forum.domainModel
    }

    func decodeThreadPage(from data: Data) throws -> TiebaThreadPage {
        let response = try TBProtoFrsPageResIdl(serializedData: data)
        try response.error.throwIfNeeded()
        let forum = response.data.forum.domainModel
        return TiebaThreadPage(
            forum: forum,
            page: response.data.page.domainModel,
            threads: response.data.threadList.map(\.domainModel)
        )
    }

    func decodePostPage(from data: Data) throws -> TiebaPostPage {
        let response = try TBProtoPbPageResIdl(serializedData: data)
        try response.error.throwIfNeeded()
        return TiebaPostPage(
            forum: response.data.forum.domainModel,
            thread: response.data.thread.domainModel,
            page: response.data.page.domainModel,
            posts: response.data.postList.map { post in
                post.domainPost(user: response.data.userList.first { $0.id == post.authorID })
            }
        )
    }

    func decodeCommentPage(from data: Data) throws -> TiebaCommentPage {
        let response = try TBProtoPbFloorResIdl(serializedData: data)
        try response.error.throwIfNeeded()
        return TiebaCommentPage(
            page: response.data.page.domainModel,
            comments: response.data.subpostList.map { $0.domainComment(parentPostID: response.data.post.id) }
        )
    }

    func decodeSearchPage(from data: Data) throws -> TiebaSearchPage {
        let envelope = try jsonDecoder.decode(SearchEnvelope.self, from: data)
        try envelope.throwIfNeeded()
        return TiebaSearchPage(page: envelope.page.domainModel, results: envelope.postList.map(\.domainModel))
    }

    func decodeForumSearchPage(from data: Data, requestedPage: Int) throws -> TiebaForumSearchPage {
        let envelope = try jsonDecoder.decode(OfficialSearchEnvelope<ForumSearchPayload>.self, from: data)
        try envelope.throwIfNeeded()
        guard let payload = envelope.data else { throw TiebaReadOnlyClientError.invalidResponse }

        let exactMatch = payload.exactMatch?.domainModel(isExactMatch: true)
        let relatedForums = payload.fuzzyMatch.compactMap { $0.domainModel(isExactMatch: false) }
        let currentPage = max(payload.page, requestedPage)
        return TiebaForumSearchPage(
            exactMatch: exactMatch,
            relatedForums: relatedForums,
            page: TiebaPageInfo(
                pageSize: relatedForums.count + (exactMatch == nil ? 0 : 1),
                currentPage: currentPage,
                totalCount: 0,
                totalPage: payload.hasMore ? currentPage + 1 : currentPage,
                hasMore: payload.hasMore,
                hasPrevious: currentPage > 1
            )
        )
    }

    func decodeThreadSearchPage(from data: Data, requestedPage: Int) throws -> TiebaThreadSearchPage {
        let envelope = try jsonDecoder.decode(OfficialSearchEnvelope<ThreadSearchPayload>.self, from: data)
        try envelope.throwIfNeeded()
        guard let payload = envelope.data else { throw TiebaReadOnlyClientError.invalidResponse }

        let currentPage = max(payload.currentPage, requestedPage)
        return TiebaThreadSearchPage(
            page: TiebaPageInfo(
                pageSize: payload.postList.count,
                currentPage: currentPage,
                totalCount: 0,
                totalPage: payload.hasMore ? currentPage + 1 : currentPage,
                hasMore: payload.hasMore,
                hasPrevious: currentPage > 1
            ),
            results: payload.postList.map(\.domainModel)
        )
    }

    func decodeForumRecommendations(from data: Data) throws -> [TiebaRecommendedForum] {
        try TiebaRecommendationResponseDecoder().decode(from: data)
    }
}

private extension TBProtoError {
    func throwIfNeeded() throws {
        guard errorno != 0 else { return }
        throw TiebaReadOnlyClientError.server(code: errorno, message: errmsg)
    }
}

private extension TBProtoPage {
    var domainModel: TiebaPageInfo {
        TiebaPageInfo(
            pageSize: Int(pageSize),
            currentPage: Int(currentPage),
            totalCount: Int(totalCount),
            totalPage: Int(totalPage),
            hasMore: hasMore != 0,
            hasPrevious: hasPrev != 0
        )
    }
}

private extension TBProtoForumInfo {
    var domainModel: TiebaForumInfo? {
        guard id > 0 || !name.isEmpty else { return nil }
        return TiebaForumInfo(
            id: id,
            name: name,
            category: firstClass,
            subcategory: secondClass,
            avatarURL: nil,
            slogan: "",
            memberCount: Int(memberNum),
            postCount: Int(postNum),
            threadCount: Int(threadNum),
            hasManagers: !managers.isEmpty
        )
    }
}

private extension TBProtoSimpleForum {
    var domainModel: TiebaForumInfo? {
        guard id > 0 || !name.isEmpty else { return nil }
        return TiebaForumInfo(
            id: id,
            name: name,
            category: firstClass,
            subcategory: secondClass,
            avatarURL: nil,
            slogan: "",
            memberCount: Int(memberNum),
            postCount: Int(postNum),
            threadCount: 0,
            hasManagers: false
        )
    }
}

private extension TBProtoThreadInfo {
    var domainModel: TiebaReadOnlyThread {
        TiebaReadOnlyThread(
            id: id,
            forumID: fid,
            forumName: fname,
            title: title.isEmpty ? firstPostContent.plainText : title,
            summary: title.isEmpty ? "" : firstPostContent.plainText,
            authorName: author.displayName,
            replyCount: Int(replyNum),
            viewCount: Int(viewNum),
            createdAt: createTime > 0 ? Date(timeIntervalSince1970: TimeInterval(createTime)) : nil,
            updatedAt: lastTimeInt > 0 ? Date(timeIntervalSince1970: TimeInterval(lastTimeInt)) : nil,
            isPinned: isTop != 0,
            isGood: isGood != 0
        )
    }
}

private extension TBProtoPost {
    func domainPost(user: TBProtoUser?) -> TiebaPost {
        let embeddedAuthorName = author.displayName
        let authorName = embeddedAuthorName.isEmpty ? (user?.displayName ?? "") : embeddedAuthorName
        return TiebaPost(
            id: id,
            threadID: tid,
            floor: Int(floor),
            authorID: authorID,
            authorName: authorName,
            createdAt: time > 0 ? Date(timeIntervalSince1970: TimeInterval(time)) : nil,
            fragments: content.domainFragments,
            commentCount: Int(subPostNumber)
        )
    }
}

private extension TBProtoSubPostList {
    func domainComment(parentPostID: Int64?) -> TiebaComment {
        TiebaComment(
            id: id,
            postID: parentPostID,
            floor: Int(floor),
            authorID: authorID,
            authorName: author.displayName,
            createdAt: time > 0 ? Date(timeIntervalSince1970: TimeInterval(time)) : nil,
            fragments: content.domainFragments
        )
    }
}

private extension TBProtoUser {
    var displayName: String {
        nameShow.isEmpty ? name : nameShow
    }
}

private extension Array where Element == TBProtoPbContent {
    var plainText: String {
        domainFragments.compactMap { fragment in
            if case let .text(value) = fragment { return value }
            return nil
        }
        .joined()
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var domainFragments: [TiebaContentFragment] {
        map { proto in
            switch proto.type {
            case 0, 9, 18, 27, 40:
                .text(proto.text)
            case 1:
                .link(text: proto.text, url: secureURL(proto.link))
            case 2, 11:
                .emoji(proto.text.isEmpty ? proto.c : proto.text)
            case 3, 20:
                .image(secureURL(proto.cdnSrc.isEmpty ? proto.src : proto.cdnSrc))
            default:
                .unknown
            }
        }
    }
}

private func secureURL(_ value: String) -> URL? {
    guard !value.isEmpty else { return nil }
    let raw = value.hasPrefix("http://") ? "https://" + value.dropFirst("http://".count) : Substring(value)
    return URL(string: String(raw))
}

private struct ForumInfoEnvelope: Decodable {
    let errorCode: Int
    let errorMessage: String
    let forum: ForumPayload

    enum CodingKeys: String, CodingKey {
        case errorCode = "error_code"
        case errorMessage = "error_msg"
        case forum
    }

    func throwIfNeeded() throws {
        guard errorCode == 0 else {
            throw TiebaReadOnlyClientError.server(code: Int32(errorCode), message: errorMessage)
        }
    }

    struct ForumPayload: Decodable {
        let id: Int64
        let name: String
        let firstClass: String
        let secondClass: String
        let avatar: String
        let slogan: String
        let memberNum: Int
        let postNum: Int
        let threadNum: Int
        let managers: [String]?

        enum CodingKeys: String, CodingKey {
            case id
            case name
            case firstClass = "first_class"
            case secondClass = "second_class"
            case avatar
            case slogan
            case memberNum = "member_num"
            case postNum = "post_num"
            case threadNum = "thread_num"
            case managers
        }

        var domainModel: TiebaForumInfo {
            TiebaForumInfo(
                id: id,
                name: name,
                category: firstClass,
                subcategory: secondClass,
                avatarURL: secureURL(avatar),
                slogan: slogan,
                memberCount: memberNum,
                postCount: postNum,
                threadCount: threadNum,
                hasManagers: managers != nil
            )
        }
    }
}

private struct OfficialSearchEnvelope<Payload: Decodable>: Decodable {
    let statusCode: Int
    let message: String
    let data: Payload?

    enum CodingKeys: String, CodingKey {
        case statusCode = "no"
        case message = "error"
        case data
    }

    init(from decoder: Swift.Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        statusCode = container.compatibleInteger(forKey: .statusCode) ?? 0
        message = container.compatibleString(forKey: .message) ?? ""
        data = try container.decodeIfPresent(Payload.self, forKey: .data)
    }

    func throwIfNeeded() throws {
        guard statusCode == 0 else {
            throw TiebaReadOnlyClientError.server(code: Int32(statusCode), message: message)
        }
    }
}

private struct ForumSearchPayload: Decodable {
    let page: Int
    let hasMore: Bool
    let exactMatch: ForumSearchItemPayload?
    let fuzzyMatch: [ForumSearchItemPayload]

    enum CodingKeys: String, CodingKey {
        case page = "pn"
        case hasMore = "has_more"
        case exactMatch
        case fuzzyMatch
    }

    init(from decoder: Swift.Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        page = container.compatibleInteger(forKey: .page) ?? 1
        hasMore = (container.compatibleInteger(forKey: .hasMore) ?? 0) != 0
        exactMatch = try container.decodeIfPresent(ForumSearchItemPayload.self, forKey: .exactMatch)
        fuzzyMatch = try container.decodeIfPresent([ForumSearchItemPayload].self, forKey: .fuzzyMatch) ?? []
    }
}

private struct ForumSearchItemPayload: Decodable {
    let id: Int64
    let name: String
    let avatar: String
    let slogan: String
    let memberCount: Int
    let postCount: Int

    enum CodingKeys: String, CodingKey {
        case id = "forum_id"
        case name = "forum_name"
        case displayName = "forum_name_show"
        case avatar
        case slogan
        case intro
        case memberCount = "concern_num_ori"
        case postCount = "post_num_ori"
    }

    init(from decoder: Swift.Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = container.compatibleInteger64(forKey: .id) ?? 0
        name = container.compatibleString(forKey: .displayName)
            ?? container.compatibleString(forKey: .name)
            ?? ""
        avatar = container.compatibleString(forKey: .avatar) ?? ""
        slogan = container.compatibleString(forKey: .slogan)
            ?? container.compatibleString(forKey: .intro)
            ?? ""
        memberCount = container.compatibleInteger(forKey: .memberCount) ?? 0
        postCount = container.compatibleInteger(forKey: .postCount) ?? 0
    }

    func domainModel(isExactMatch: Bool) -> TiebaForumSearchResult? {
        guard id > 0, !name.isEmpty else { return nil }
        return TiebaForumSearchResult(
            id: id,
            name: name,
            avatarURL: URL(string: avatar),
            slogan: slogan,
            memberCount: memberCount,
            postCount: postCount,
            isExactMatch: isExactMatch
        )
    }
}

private struct ThreadSearchPayload: Decodable {
    let currentPage: Int
    let hasMore: Bool
    let postList: [ThreadSearchItemPayload]

    enum CodingKeys: String, CodingKey {
        case currentPage = "current_page"
        case hasMore = "has_more"
        case postList = "post_list"
    }

    init(from decoder: Swift.Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currentPage = container.compatibleInteger(forKey: .currentPage) ?? 1
        hasMore = (container.compatibleInteger(forKey: .hasMore) ?? 0) != 0
        postList = try container.decodeIfPresent([ThreadSearchItemPayload].self, forKey: .postList) ?? []
    }
}

private struct ThreadSearchItemPayload: Decodable {
    let threadID: Int64
    let postID: Int64
    let forumID: Int64?
    let forumName: String
    let title: String
    let content: String
    let authorName: String
    let time: TimeInterval?

    enum CodingKeys: String, CodingKey {
        case threadID = "tid"
        case postID = "pid"
        case forumID = "forum_id"
        case forumName = "forum_name"
        case title
        case content
        case user
        case author
        case time
        case createTime = "create_time"
    }

    init(from decoder: Swift.Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        threadID = container.compatibleInteger64(forKey: .threadID) ?? 0
        postID = container.compatibleInteger64(forKey: .postID) ?? 0
        forumID = container.compatibleInteger64(forKey: .forumID)
        forumName = container.compatibleString(forKey: .forumName) ?? ""
        title = container.compatibleString(forKey: .title) ?? ""
        content = container.compatibleString(forKey: .content) ?? ""

        let user = try? container.decode(ThreadSearchUserPayload.self, forKey: .user)
        let author = try? container.decode(ThreadSearchUserPayload.self, forKey: .author)
        authorName = user?.name ?? author?.name ?? ""
        time = container.compatibleTimeInterval(forKey: .time)
            ?? container.compatibleTimeInterval(forKey: .createTime)
    }

    var domainModel: TiebaThreadSearchResult {
        TiebaThreadSearchResult(
            threadID: threadID,
            postID: postID,
            forumID: forumID,
            forumName: forumName,
            title: title,
            text: content,
            authorName: authorName,
            createdAt: time.map(Date.init(timeIntervalSince1970:))
        )
    }
}

private struct ThreadSearchUserPayload: Decodable {
    let name: String

    enum CodingKeys: String, CodingKey {
        case name = "name_show"
        case username = "name"
    }

    init(from decoder: Swift.Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = container.compatibleString(forKey: .name)
            ?? container.compatibleString(forKey: .username)
            ?? ""
    }
}

private struct SearchEnvelope: Decodable {
    let errorCode: Int
    let errorMessage: String
    let page: PagePayload
    let postList: [SearchPayload]

    enum CodingKeys: String, CodingKey {
        case errorCode = "error_code"
        case errorMessage = "error_msg"
        case page
        case postList = "post_list"
    }

    func throwIfNeeded() throws {
        guard errorCode == 0 else {
            throw TiebaReadOnlyClientError.server(code: Int32(errorCode), message: errorMessage)
        }
    }

    struct PagePayload: Decodable {
        let pageSize: Int
        let currentPage: Int
        let totalPage: Int
        let totalCount: Int
        let hasMore: Int
        let hasPrev: Int

        enum CodingKeys: String, CodingKey {
            case pageSize = "page_size"
            case currentPage = "current_page"
            case totalPage = "total_page"
            case totalCount = "total_count"
            case hasMore = "has_more"
            case hasPrev = "has_prev"
        }

        init(from decoder: Swift.Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            pageSize = container.compatibleInteger(forKey: .pageSize) ?? 0
            currentPage = container.compatibleInteger(forKey: .currentPage) ?? 0
            totalPage = container.compatibleInteger(forKey: .totalPage) ?? 0
            totalCount = container.compatibleInteger(forKey: .totalCount) ?? 0
            hasMore = container.compatibleInteger(forKey: .hasMore) ?? 0
            hasPrev = container.compatibleInteger(forKey: .hasPrev) ?? 0
        }

        var domainModel: TiebaPageInfo {
            TiebaPageInfo(
                pageSize: pageSize,
                currentPage: currentPage,
                totalCount: totalCount,
                totalPage: totalPage,
                hasMore: hasMore != 0,
                hasPrevious: hasPrev != 0
            )
        }
    }

    struct SearchPayload: Decodable {
        let content: String
        let title: String
        let forumName: String
        let threadID: Int64
        let postID: Int64
        let author: AuthorPayload
        let isFloor: Int
        let time: TimeInterval

        enum CodingKeys: String, CodingKey {
            case content
            case title
            case forumName = "fname"
            case threadID = "tid"
            case postID = "pid"
            case author
            case isFloor = "is_floor"
            case time
        }

        init(from decoder: Swift.Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            content = container.compatibleString(forKey: .content) ?? ""
            title = container.compatibleString(forKey: .title) ?? ""
            forumName = container.compatibleString(forKey: .forumName) ?? ""
            threadID = container.compatibleInteger64(forKey: .threadID) ?? 0
            postID = container.compatibleInteger64(forKey: .postID) ?? 0
            author = (try? container.decode(AuthorPayload.self, forKey: .author)) ?? AuthorPayload(nameShow: "")
            isFloor = container.compatibleInteger(forKey: .isFloor) ?? 0
            time = container.compatibleTimeInterval(forKey: .time) ?? 0
        }

        var domainModel: TiebaSearchResult {
            TiebaSearchResult(
                id: postID,
                threadID: threadID,
                postID: postID,
                forumName: forumName,
                title: title,
                text: content,
                authorName: author.nameShow,
                isComment: isFloor != 0,
                createdAt: time > 0 ? Date(timeIntervalSince1970: time) : nil
            )
        }
    }

    struct AuthorPayload: Decodable {
        let nameShow: String

        enum CodingKeys: String, CodingKey {
            case nameShow = "name_show"
        }

        init(nameShow: String) {
            self.nameShow = nameShow
        }

        init(from decoder: Swift.Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            nameShow = container.compatibleString(forKey: .nameShow) ?? ""
        }
    }
}

private extension KeyedDecodingContainer {
    func compatibleString(forKey key: Key) -> String? {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return nil }
        if let value = try? decode(String.self, forKey: key) { return value }
        if let value = try? decode(Int.self, forKey: key) { return String(value) }
        if let value = try? decode(Int64.self, forKey: key) { return String(value) }
        if let value = try? decode(Double.self, forKey: key), value.isFinite {
            return value.rounded() == value ? String(Int64(value)) : String(value)
        }
        return nil
    }

    func compatibleInteger(forKey key: Key) -> Int? {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return nil }
        if let value = try? decode(Int.self, forKey: key) { return value }
        if let value = try? decode(String.self, forKey: key), let parsed = Int(value) { return parsed }
        if let value = try? decode(Double.self, forKey: key), value.isFinite {
            return Int(value)
        }
        return nil
    }

    func compatibleInteger64(forKey key: Key) -> Int64? {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return nil }
        if let value = try? decode(Int64.self, forKey: key) { return value }
        if let value = try? decode(String.self, forKey: key), let parsed = Int64(value) { return parsed }
        if let value = try? decode(Double.self, forKey: key), value.isFinite {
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

nonisolated struct TBProtoError: Equatable, Hashable {
    var errorno: Int32 = 0
    var errmsg: String = ""
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoPage: Equatable, Hashable {
    var pageSize: Int32 = 0
    var currentPage: Int32 = 0
    var totalCount: Int32 = 0
    var totalPage: Int32 = 0
    var hasMore: Int32 = 0
    var hasPrev: Int32 = 0
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoUser: Equatable, Hashable {
    var id: Int64 = 0
    var name: String = ""
    var nameShow: String = ""
    var portrait: String = ""
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoPbContent: Equatable, Hashable {
    var type: UInt32 = 0
    var text: String = ""
    var link: String = ""
    var src: String = ""
    var cdnSrc: String = ""
    var bigCdnSrc: String = ""
    var c: String = ""
    var originSrc: String = ""
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoSimpleForum: Equatable, Hashable {
    var id: Int64 = 0
    var name: String = ""
    var firstClass: String = ""
    var secondClass: String = ""
    var memberNum: Int32 = 0
    var postNum: Int32 = 0
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoForumInfo: Equatable, Hashable {
    nonisolated struct Manager: Equatable, Hashable {
        var unknownFields = SwiftProtobuf.UnknownStorage()
        init() {}
    }

    var id: Int64 = 0
    var name: String = ""
    var firstClass: String = ""
    var secondClass: String = ""
    var memberNum: Int32 = 0
    var threadNum: Int32 = 0
    var postNum: Int32 = 0
    var managers: [Manager] = []
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoThreadInfo: Equatable, Hashable {
    var id: Int64 = 0
    var title: String = ""
    var replyNum: Int32 = 0
    var viewNum: Int32 = 0
    var lastTimeInt: Int32 = 0
    var isTop: Int32 = 0
    var isGood: Int32 = 0
    var author = TBProtoUser()
    var fid: Int64 = 0
    var fname: String = ""
    var createTime: Int32 = 0
    var authorID: Int64 = 0
    var firstPostContent: [TBProtoPbContent] = []
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoPost: Equatable, Hashable {
    var id: Int64 = 0
    var floor: UInt32 = 0
    var time: UInt32 = 0
    var content: [TBProtoPbContent] = []
    var subPostNumber: UInt32 = 0
    var authorID: Int64 = 0
    var author = TBProtoUser()
    var tid: Int64 = 0
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoSubPostList: Equatable, Hashable {
    var id: Int64 = 0
    var content: [TBProtoPbContent] = []
    var time: UInt32 = 0
    var authorID: Int64 = 0
    var floor: UInt32 = 0
    var author = TBProtoUser()
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoFrsPageResIdl: Equatable, Hashable {
    nonisolated struct DataRes: Equatable, Hashable {
        var forum = TBProtoForumInfo()
        var page = TBProtoPage()
        var threadList: [TBProtoThreadInfo] = []
        var unknownFields = SwiftProtobuf.UnknownStorage()
        init() {}
    }

    var error = TBProtoError()
    var data = DataRes()
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoPbPageResIdl: Equatable, Hashable {
    nonisolated struct DataRes: Equatable, Hashable {
        var forum = TBProtoSimpleForum()
        var page = TBProtoPage()
        var postList: [TBProtoPost] = []
        var thread = TBProtoThreadInfo()
        var userList: [TBProtoUser] = []
        var unknownFields = SwiftProtobuf.UnknownStorage()
        init() {}
    }

    var error = TBProtoError()
    var data = DataRes()
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

nonisolated struct TBProtoPbFloorResIdl: Equatable, Hashable {
    nonisolated struct DataRes: Equatable, Hashable {
        var page = TBProtoPage()
        var post = TBProtoPost()
        var subpostList: [TBProtoSubPostList] = []
        var thread = TBProtoThreadInfo()
        var forum = TBProtoSimpleForum()
        var unknownFields = SwiftProtobuf.UnknownStorage()
        init() {}
    }

    var error = TBProtoError()
    var data = DataRes()
    var unknownFields = SwiftProtobuf.UnknownStorage()
    init() {}
}

#if swift(>=5.5) && canImport(_Concurrency)
nonisolated extension TBProtoError: @unchecked Sendable {}
nonisolated extension TBProtoPage: @unchecked Sendable {}
nonisolated extension TBProtoUser: @unchecked Sendable {}
nonisolated extension TBProtoPbContent: @unchecked Sendable {}
nonisolated extension TBProtoSimpleForum: @unchecked Sendable {}
nonisolated extension TBProtoForumInfo: @unchecked Sendable {}
nonisolated extension TBProtoForumInfo.Manager: @unchecked Sendable {}
nonisolated extension TBProtoThreadInfo: @unchecked Sendable {}
nonisolated extension TBProtoPost: @unchecked Sendable {}
nonisolated extension TBProtoSubPostList: @unchecked Sendable {}
nonisolated extension TBProtoFrsPageResIdl: @unchecked Sendable {}
nonisolated extension TBProtoFrsPageResIdl.DataRes: @unchecked Sendable {}
nonisolated extension TBProtoPbPageResIdl: @unchecked Sendable {}
nonisolated extension TBProtoPbPageResIdl.DataRes: @unchecked Sendable {}
nonisolated extension TBProtoPbFloorResIdl: @unchecked Sendable {}
nonisolated extension TBProtoPbFloorResIdl.DataRes: @unchecked Sendable {}
#endif

nonisolated extension TBProtoError: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "Error"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "errorno"),
        2: .same(proto: "errmsg")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1: try decoder.decodeSingularInt32Field(value: &errorno)
            case 2: try decoder.decodeSingularStringField(value: &errmsg)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if errorno != 0 { try visitor.visitSingularInt32Field(value: errorno, fieldNumber: 1) }
        if !errmsg.isEmpty { try visitor.visitSingularStringField(value: errmsg, fieldNumber: 2) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoPage: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "Page"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "page_size"),
        3: .same(proto: "current_page"),
        4: .same(proto: "total_count"),
        5: .same(proto: "total_page"),
        6: .same(proto: "has_more"),
        7: .same(proto: "has_prev")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1: try decoder.decodeSingularInt32Field(value: &pageSize)
            case 3: try decoder.decodeSingularInt32Field(value: &currentPage)
            case 4: try decoder.decodeSingularInt32Field(value: &totalCount)
            case 5: try decoder.decodeSingularInt32Field(value: &totalPage)
            case 6: try decoder.decodeSingularInt32Field(value: &hasMore)
            case 7: try decoder.decodeSingularInt32Field(value: &hasPrev)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if pageSize != 0 { try visitor.visitSingularInt32Field(value: pageSize, fieldNumber: 1) }
        if currentPage != 0 { try visitor.visitSingularInt32Field(value: currentPage, fieldNumber: 3) }
        if totalCount != 0 { try visitor.visitSingularInt32Field(value: totalCount, fieldNumber: 4) }
        if totalPage != 0 { try visitor.visitSingularInt32Field(value: totalPage, fieldNumber: 5) }
        if hasMore != 0 { try visitor.visitSingularInt32Field(value: hasMore, fieldNumber: 6) }
        if hasPrev != 0 { try visitor.visitSingularInt32Field(value: hasPrev, fieldNumber: 7) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoUser: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "User"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        2: .same(proto: "id"),
        3: .same(proto: "name"),
        4: .same(proto: "name_show"),
        5: .same(proto: "portrait")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 2: try decoder.decodeSingularInt64Field(value: &id)
            case 3: try decoder.decodeSingularStringField(value: &name)
            case 4: try decoder.decodeSingularStringField(value: &nameShow)
            case 5: try decoder.decodeSingularStringField(value: &portrait)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if id != 0 { try visitor.visitSingularInt64Field(value: id, fieldNumber: 2) }
        if !name.isEmpty { try visitor.visitSingularStringField(value: name, fieldNumber: 3) }
        if !nameShow.isEmpty { try visitor.visitSingularStringField(value: nameShow, fieldNumber: 4) }
        if !portrait.isEmpty { try visitor.visitSingularStringField(value: portrait, fieldNumber: 5) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoPbContent: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "PbContent"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "type"),
        2: .same(proto: "text"),
        3: .same(proto: "link"),
        4: .same(proto: "src"),
        8: .same(proto: "cdn_src"),
        9: .same(proto: "big_cdn_src"),
        11: .same(proto: "c"),
        25: .same(proto: "origin_src")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1: try decoder.decodeSingularUInt32Field(value: &type)
            case 2: try decoder.decodeSingularStringField(value: &text)
            case 3: try decoder.decodeSingularStringField(value: &link)
            case 4: try decoder.decodeSingularStringField(value: &src)
            case 8: try decoder.decodeSingularStringField(value: &cdnSrc)
            case 9: try decoder.decodeSingularStringField(value: &bigCdnSrc)
            case 11: try decoder.decodeSingularStringField(value: &c)
            case 25: try decoder.decodeSingularStringField(value: &originSrc)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if type != 0 { try visitor.visitSingularUInt32Field(value: type, fieldNumber: 1) }
        if !text.isEmpty { try visitor.visitSingularStringField(value: text, fieldNumber: 2) }
        if !link.isEmpty { try visitor.visitSingularStringField(value: link, fieldNumber: 3) }
        if !src.isEmpty { try visitor.visitSingularStringField(value: src, fieldNumber: 4) }
        if !cdnSrc.isEmpty { try visitor.visitSingularStringField(value: cdnSrc, fieldNumber: 8) }
        if !bigCdnSrc.isEmpty { try visitor.visitSingularStringField(value: bigCdnSrc, fieldNumber: 9) }
        if !c.isEmpty { try visitor.visitSingularStringField(value: c, fieldNumber: 11) }
        if !originSrc.isEmpty { try visitor.visitSingularStringField(value: originSrc, fieldNumber: 25) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoSimpleForum: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "SimpleForum"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "id"),
        2: .same(proto: "name"),
        7: .same(proto: "first_class"),
        8: .same(proto: "second_class"),
        12: .same(proto: "member_num"),
        13: .same(proto: "post_num")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1: try decoder.decodeSingularInt64Field(value: &id)
            case 2: try decoder.decodeSingularStringField(value: &name)
            case 7: try decoder.decodeSingularStringField(value: &firstClass)
            case 8: try decoder.decodeSingularStringField(value: &secondClass)
            case 12: try decoder.decodeSingularInt32Field(value: &memberNum)
            case 13: try decoder.decodeSingularInt32Field(value: &postNum)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if id != 0 { try visitor.visitSingularInt64Field(value: id, fieldNumber: 1) }
        if !name.isEmpty { try visitor.visitSingularStringField(value: name, fieldNumber: 2) }
        if !firstClass.isEmpty { try visitor.visitSingularStringField(value: firstClass, fieldNumber: 7) }
        if !secondClass.isEmpty { try visitor.visitSingularStringField(value: secondClass, fieldNumber: 8) }
        if memberNum != 0 { try visitor.visitSingularInt32Field(value: memberNum, fieldNumber: 12) }
        if postNum != 0 { try visitor.visitSingularInt32Field(value: postNum, fieldNumber: 13) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoForumInfo.Manager: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = TBProtoForumInfo.protoMessageName + ".Manager"
    static let _protobuf_nameMap = SwiftProtobuf._NameMap()

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while try decoder.nextFieldNumber() != nil {}
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoForumInfo: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "FrsPageResIdl.DataRes.ForumInfo"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "id"),
        2: .same(proto: "name"),
        3: .same(proto: "first_class"),
        4: .same(proto: "second_class"),
        9: .same(proto: "member_num"),
        10: .same(proto: "thread_num"),
        11: .same(proto: "post_num"),
        17: .same(proto: "managers")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1: try decoder.decodeSingularInt64Field(value: &id)
            case 2: try decoder.decodeSingularStringField(value: &name)
            case 3: try decoder.decodeSingularStringField(value: &firstClass)
            case 4: try decoder.decodeSingularStringField(value: &secondClass)
            case 9: try decoder.decodeSingularInt32Field(value: &memberNum)
            case 10: try decoder.decodeSingularInt32Field(value: &threadNum)
            case 11: try decoder.decodeSingularInt32Field(value: &postNum)
            case 17: try decoder.decodeRepeatedMessageField(value: &managers)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if id != 0 { try visitor.visitSingularInt64Field(value: id, fieldNumber: 1) }
        if !name.isEmpty { try visitor.visitSingularStringField(value: name, fieldNumber: 2) }
        if !firstClass.isEmpty { try visitor.visitSingularStringField(value: firstClass, fieldNumber: 3) }
        if !secondClass.isEmpty { try visitor.visitSingularStringField(value: secondClass, fieldNumber: 4) }
        if memberNum != 0 { try visitor.visitSingularInt32Field(value: memberNum, fieldNumber: 9) }
        if threadNum != 0 { try visitor.visitSingularInt32Field(value: threadNum, fieldNumber: 10) }
        if postNum != 0 { try visitor.visitSingularInt32Field(value: postNum, fieldNumber: 11) }
        if !managers.isEmpty { try visitor.visitRepeatedMessageField(value: managers, fieldNumber: 17) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoThreadInfo: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "ThreadInfo"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "id"),
        3: .same(proto: "title"),
        4: .same(proto: "reply_num"),
        5: .same(proto: "view_num"),
        7: .same(proto: "last_time_int"),
        9: .same(proto: "is_top"),
        10: .same(proto: "is_good"),
        18: .same(proto: "author"),
        27: .same(proto: "fid"),
        28: .same(proto: "fname"),
        45: .same(proto: "create_time"),
        56: .same(proto: "author_id"),
        142: .same(proto: "first_post_content")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1: try decoder.decodeSingularInt64Field(value: &id)
            case 3: try decoder.decodeSingularStringField(value: &title)
            case 4: try decoder.decodeSingularInt32Field(value: &replyNum)
            case 5: try decoder.decodeSingularInt32Field(value: &viewNum)
            case 7: try decoder.decodeSingularInt32Field(value: &lastTimeInt)
            case 9: try decoder.decodeSingularInt32Field(value: &isTop)
            case 10: try decoder.decodeSingularInt32Field(value: &isGood)
            case 18:
                var value: TBProtoUser? = author
                try decoder.decodeSingularMessageField(value: &value)
                author = value ?? TBProtoUser()
            case 27: try decoder.decodeSingularInt64Field(value: &fid)
            case 28: try decoder.decodeSingularStringField(value: &fname)
            case 45: try decoder.decodeSingularInt32Field(value: &createTime)
            case 56: try decoder.decodeSingularInt64Field(value: &authorID)
            case 142: try decoder.decodeRepeatedMessageField(value: &firstPostContent)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if id != 0 { try visitor.visitSingularInt64Field(value: id, fieldNumber: 1) }
        if !title.isEmpty { try visitor.visitSingularStringField(value: title, fieldNumber: 3) }
        if replyNum != 0 { try visitor.visitSingularInt32Field(value: replyNum, fieldNumber: 4) }
        if viewNum != 0 { try visitor.visitSingularInt32Field(value: viewNum, fieldNumber: 5) }
        if lastTimeInt != 0 { try visitor.visitSingularInt32Field(value: lastTimeInt, fieldNumber: 7) }
        if isTop != 0 { try visitor.visitSingularInt32Field(value: isTop, fieldNumber: 9) }
        if isGood != 0 { try visitor.visitSingularInt32Field(value: isGood, fieldNumber: 10) }
        if author != TBProtoUser() { try visitor.visitSingularMessageField(value: author, fieldNumber: 18) }
        if fid != 0 { try visitor.visitSingularInt64Field(value: fid, fieldNumber: 27) }
        if !fname.isEmpty { try visitor.visitSingularStringField(value: fname, fieldNumber: 28) }
        if createTime != 0 { try visitor.visitSingularInt32Field(value: createTime, fieldNumber: 45) }
        if authorID != 0 { try visitor.visitSingularInt64Field(value: authorID, fieldNumber: 56) }
        if !firstPostContent.isEmpty { try visitor.visitRepeatedMessageField(value: firstPostContent, fieldNumber: 142) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoPost: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "Post"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "id"),
        3: .same(proto: "floor"),
        4: .same(proto: "time"),
        5: .same(proto: "content"),
        13: .same(proto: "sub_post_number"),
        19: .same(proto: "author_id"),
        23: .same(proto: "author"),
        46: .same(proto: "tid")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1: try decoder.decodeSingularInt64Field(value: &id)
            case 3: try decoder.decodeSingularUInt32Field(value: &floor)
            case 4: try decoder.decodeSingularUInt32Field(value: &time)
            case 5: try decoder.decodeRepeatedMessageField(value: &content)
            case 13: try decoder.decodeSingularUInt32Field(value: &subPostNumber)
            case 19: try decoder.decodeSingularInt64Field(value: &authorID)
            case 23:
                var value: TBProtoUser? = author
                try decoder.decodeSingularMessageField(value: &value)
                author = value ?? TBProtoUser()
            case 46: try decoder.decodeSingularInt64Field(value: &tid)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if id != 0 { try visitor.visitSingularInt64Field(value: id, fieldNumber: 1) }
        if floor != 0 { try visitor.visitSingularUInt32Field(value: floor, fieldNumber: 3) }
        if time != 0 { try visitor.visitSingularUInt32Field(value: time, fieldNumber: 4) }
        if !content.isEmpty { try visitor.visitRepeatedMessageField(value: content, fieldNumber: 5) }
        if subPostNumber != 0 { try visitor.visitSingularUInt32Field(value: subPostNumber, fieldNumber: 13) }
        if authorID != 0 { try visitor.visitSingularInt64Field(value: authorID, fieldNumber: 19) }
        if author != TBProtoUser() { try visitor.visitSingularMessageField(value: author, fieldNumber: 23) }
        if tid != 0 { try visitor.visitSingularInt64Field(value: tid, fieldNumber: 46) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoSubPostList: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "SubPostList"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "id"),
        2: .same(proto: "content"),
        3: .same(proto: "time"),
        4: .same(proto: "author_id"),
        6: .same(proto: "floor"),
        7: .same(proto: "author")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1: try decoder.decodeSingularInt64Field(value: &id)
            case 2: try decoder.decodeRepeatedMessageField(value: &content)
            case 3: try decoder.decodeSingularUInt32Field(value: &time)
            case 4: try decoder.decodeSingularInt64Field(value: &authorID)
            case 6: try decoder.decodeSingularUInt32Field(value: &floor)
            case 7:
                var value: TBProtoUser? = author
                try decoder.decodeSingularMessageField(value: &value)
                author = value ?? TBProtoUser()
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if id != 0 { try visitor.visitSingularInt64Field(value: id, fieldNumber: 1) }
        if !content.isEmpty { try visitor.visitRepeatedMessageField(value: content, fieldNumber: 2) }
        if time != 0 { try visitor.visitSingularUInt32Field(value: time, fieldNumber: 3) }
        if authorID != 0 { try visitor.visitSingularInt64Field(value: authorID, fieldNumber: 4) }
        if floor != 0 { try visitor.visitSingularUInt32Field(value: floor, fieldNumber: 6) }
        if author != TBProtoUser() { try visitor.visitSingularMessageField(value: author, fieldNumber: 7) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoFrsPageResIdl.DataRes: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = TBProtoFrsPageResIdl.protoMessageName + ".DataRes"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        2: .same(proto: "forum"),
        4: .same(proto: "page"),
        7: .same(proto: "thread_list")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 2:
                var value: TBProtoForumInfo? = forum
                try decoder.decodeSingularMessageField(value: &value)
                forum = value ?? TBProtoForumInfo()
            case 4:
                var value: TBProtoPage? = page
                try decoder.decodeSingularMessageField(value: &value)
                page = value ?? TBProtoPage()
            case 7: try decoder.decodeRepeatedMessageField(value: &threadList)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if forum != TBProtoForumInfo() { try visitor.visitSingularMessageField(value: forum, fieldNumber: 2) }
        if page != TBProtoPage() { try visitor.visitSingularMessageField(value: page, fieldNumber: 4) }
        if !threadList.isEmpty { try visitor.visitRepeatedMessageField(value: threadList, fieldNumber: 7) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoFrsPageResIdl: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "FrsPageResIdl"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "error"),
        2: .same(proto: "data")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1:
                var value: TBProtoError? = error
                try decoder.decodeSingularMessageField(value: &value)
                error = value ?? TBProtoError()
            case 2:
                var value: DataRes? = data
                try decoder.decodeSingularMessageField(value: &value)
                data = value ?? DataRes()
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if error != TBProtoError() { try visitor.visitSingularMessageField(value: error, fieldNumber: 1) }
        if data != DataRes() { try visitor.visitSingularMessageField(value: data, fieldNumber: 2) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoPbPageResIdl.DataRes: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = TBProtoPbPageResIdl.protoMessageName + ".DataRes"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        2: .same(proto: "forum"),
        3: .same(proto: "page"),
        6: .same(proto: "post_list"),
        8: .same(proto: "thread"),
        13: .same(proto: "user_list")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 2:
                var value: TBProtoSimpleForum? = forum
                try decoder.decodeSingularMessageField(value: &value)
                forum = value ?? TBProtoSimpleForum()
            case 3:
                var value: TBProtoPage? = page
                try decoder.decodeSingularMessageField(value: &value)
                page = value ?? TBProtoPage()
            case 6: try decoder.decodeRepeatedMessageField(value: &postList)
            case 8:
                var value: TBProtoThreadInfo? = thread
                try decoder.decodeSingularMessageField(value: &value)
                thread = value ?? TBProtoThreadInfo()
            case 13: try decoder.decodeRepeatedMessageField(value: &userList)
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if forum != TBProtoSimpleForum() { try visitor.visitSingularMessageField(value: forum, fieldNumber: 2) }
        if page != TBProtoPage() { try visitor.visitSingularMessageField(value: page, fieldNumber: 3) }
        if !postList.isEmpty { try visitor.visitRepeatedMessageField(value: postList, fieldNumber: 6) }
        if thread != TBProtoThreadInfo() { try visitor.visitSingularMessageField(value: thread, fieldNumber: 8) }
        if !userList.isEmpty { try visitor.visitRepeatedMessageField(value: userList, fieldNumber: 13) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoPbPageResIdl: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "PbPageResIdl"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "error"),
        2: .same(proto: "data")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1:
                var value: TBProtoError? = error
                try decoder.decodeSingularMessageField(value: &value)
                error = value ?? TBProtoError()
            case 2:
                var value: DataRes? = data
                try decoder.decodeSingularMessageField(value: &value)
                data = value ?? DataRes()
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if error != TBProtoError() { try visitor.visitSingularMessageField(value: error, fieldNumber: 1) }
        if data != DataRes() { try visitor.visitSingularMessageField(value: data, fieldNumber: 2) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoPbFloorResIdl.DataRes: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = TBProtoPbFloorResIdl.protoMessageName + ".DataRes"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "page"),
        3: .same(proto: "post"),
        4: .same(proto: "subpost_list"),
        5: .same(proto: "thread"),
        6: .same(proto: "forum")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1:
                var value: TBProtoPage? = page
                try decoder.decodeSingularMessageField(value: &value)
                page = value ?? TBProtoPage()
            case 3:
                var value: TBProtoPost? = post
                try decoder.decodeSingularMessageField(value: &value)
                post = value ?? TBProtoPost()
            case 4: try decoder.decodeRepeatedMessageField(value: &subpostList)
            case 5:
                var value: TBProtoThreadInfo? = thread
                try decoder.decodeSingularMessageField(value: &value)
                thread = value ?? TBProtoThreadInfo()
            case 6:
                var value: TBProtoSimpleForum? = forum
                try decoder.decodeSingularMessageField(value: &value)
                forum = value ?? TBProtoSimpleForum()
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if page != TBProtoPage() { try visitor.visitSingularMessageField(value: page, fieldNumber: 1) }
        if post != TBProtoPost() { try visitor.visitSingularMessageField(value: post, fieldNumber: 3) }
        if !subpostList.isEmpty { try visitor.visitRepeatedMessageField(value: subpostList, fieldNumber: 4) }
        if thread != TBProtoThreadInfo() { try visitor.visitSingularMessageField(value: thread, fieldNumber: 5) }
        if forum != TBProtoSimpleForum() { try visitor.visitSingularMessageField(value: forum, fieldNumber: 6) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

nonisolated extension TBProtoPbFloorResIdl: SwiftProtobuf.Message, SwiftProtobuf._MessageImplementationBase, SwiftProtobuf._ProtoNameProviding {
    static let protoMessageName = "PbFloorResIdl"
    static let _protobuf_nameMap: SwiftProtobuf._NameMap = [
        1: .same(proto: "error"),
        2: .same(proto: "data")
    ]

    mutating func decodeMessage<D: SwiftProtobuf.Decoder>(decoder: inout D) throws {
        while let fieldNumber = try decoder.nextFieldNumber() {
            switch fieldNumber {
            case 1:
                var value: TBProtoError? = error
                try decoder.decodeSingularMessageField(value: &value)
                error = value ?? TBProtoError()
            case 2:
                var value: DataRes? = data
                try decoder.decodeSingularMessageField(value: &value)
                data = value ?? DataRes()
            default: break
            }
        }
    }

    func traverse<V: SwiftProtobuf.Visitor>(visitor: inout V) throws {
        if error != TBProtoError() { try visitor.visitSingularMessageField(value: error, fieldNumber: 1) }
        if data != DataRes() { try visitor.visitSingularMessageField(value: data, fieldNumber: 2) }
        try unknownFields.traverse(visitor: &visitor)
    }
}

extension TiebaReadOnlyResponseDecoder {
    /// Minimal decoder for the verified personalized protobuf envelope. It is
    /// intentionally independent from the forum-page envelope because the
    /// personalized route has no forum/page metadata.
    func decodePersonalizedPostPage(from data: Data, page: Int) throws -> TiebaPersonalizedPostPage {
        let envelope = try PersonalizedPostsResponseEnvelope(protobufData: data)
        guard envelope.errorCode == 0 else {
            throw TiebaReadOnlyClientError.server(code: Int32(envelope.errorCode), message: envelope.errorMessage)
        }
        let threads = envelope.rawThreads.compactMap(ThreadSummary.init(personalizedProto:))
        // The personalized response has no reliable page metadata. The
        // service can return a short non-empty page while later pages still
        // contain posts, so a page-size threshold prematurely stops scrolling.
        // Treat an empty page as the end and let the next request establish
        // whether a non-empty page was the final one.
        return TiebaPersonalizedPostPage(page: page, threads: threads, hasMore: !threads.isEmpty)
    }
}

private struct PersonalizedPostsResponseEnvelope {
    let errorCode: Int
    let errorMessage: String
    let rawThreads: [Data]

    init(protobufData: Data) throws {
        let outer = try ProtoField.readAll(from: protobufData)
        // `error` is an optional proto3 message.  A successful response may
        // omit the message entirely and only carry `data`; only an explicitly
        // present, non-length-delimited error field is malformed.
        let errorField = outer.first { $0.number == 1 }
        if let errorField {
            guard let error = errorField.bytes else { throw ProbeDecodeError.malformed }
            let errorFields = try ProtoField.readAll(from: error)
            errorCode = Int(errorFields.firstVarint(for: 1) ?? 0)
            errorMessage = errorFields.firstBytes(for: 2).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        } else {
            errorCode = 0
            errorMessage = ""
        }

        let dataField = outer.first { $0.number == 2 }
        if let dataField {
            guard dataField.bytes != nil else { throw ProbeDecodeError.malformed }
        }
        guard errorField != nil || dataField != nil else {
            throw ProbeDecodeError.malformed
        }
        let data = try dataField?.bytes.map(ProtoField.readAll(from:)) ?? []
        rawThreads = data.bytes(for: 2)
    }
}

private extension ThreadSummary {
    init?(personalizedProto raw: Data) {
        guard let fields = try? ProtoField.readAll(from: raw),
              let rawID = fields.firstVarint(for: 1), rawID > 0 else { return nil }
        let title = fields.firstBytes(for: 3).flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // `ThreadInfo.first_post_content` (field 142) is repeated `PbContent`,
        // not a UTF-8 string. Decode every nested message's `text` field (2),
        // preserving the fragment order used by the regular thread decoder.
        let content = fields.personalizedFirstPostPlainText
        guard !title.isEmpty || !content.isEmpty else { return nil }
        // ThreadInfo.author is field 18 and User.name_show/name are fields
        // 4/3.  Keep field 8 as a compatibility fallback for older fixtures.
        let author = (fields.firstBytes(for: 18) ?? fields.firstBytes(for: 8))
            .flatMap { try? ProtoField.readAll(from: $0) }
        let authorName = author?.firstBytes(for: 4).flatMap { String(data: $0, encoding: .utf8) }
            ?? author?.firstBytes(for: 3).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        self.init(id: Int64(rawID),
                  forumName: fields.firstBytes(for: 28).flatMap { String(data: $0, encoding: .utf8) } ?? "",
                  title: title.isEmpty ? content : title,
                  summary: title.isEmpty ? "" : content,
                  authorName: authorName,
                  avatarURL: nil,
                  replyCount: Int(fields.firstVarint(for: 4) ?? 0),
                  agreeCount: Int(fields.firstVarint(for: 124) ?? 0),
                  createdAt: Date(timeIntervalSince1970: TimeInterval(fields.firstVarint(for: 45) ?? 0)))
    }
}

private extension Array where Element == ProtoField {
    var personalizedFirstPostPlainText: String {
        bytes(for: 142)
            .compactMap { encodedContent -> String? in
                guard let contentFields = try? ProtoField.readAll(from: encodedContent),
                      let textData = contentFields.firstBytes(for: 2),
                      let text = String(data: textData, encoding: .utf8) else {
                    return nil
                }
                return text
            }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
