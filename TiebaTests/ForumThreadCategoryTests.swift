import Foundation
import Testing
@testable import Tieba

@MainActor
struct ForumThreadCategoryTests {
    @Test func requestUsesExactVerifiedWireAndNeverAddsAccountFields() throws {
        let builder = TiebaMobileReadOnlyRequestBuilder()
        for category in TiebaForumThreadCategory.allCases {
            for page in [1, 2] {
                let request = try builder.makeRequest(for: .threads(.init(
                    forumName: "swift", page: page, pageSize: 30, category: category)))
                let common = ProtoWire.concat(ProtoWire.varint(1, 2), ProtoWire.string(2, "12.64.1.1"))
                let featured = category == .featured ? Data([0x20, 1, 0x28, 0]) : Data()
                let sort: Data
                switch category {
                case .latestReply: sort = Data([0xf8, 0x02, 0])
                case .latestPublished: sort = Data([0xf8, 0x02, 1])
                case .featured: sort = Data([0xf8, 0x02] + Array(repeating: 0xff, count: 9) + [1])
                }
                let payload = ProtoWire.message(1, ProtoWire.concat(
                    ProtoWire.string(1, "swift"), ProtoWire.varint(2, 30), ProtoWire.varint(3, 35),
                    featured, ProtoWire.varint(15, page == 1 ? 0 : page), ProtoWire.message(39, common), sort
                ))
                var expected = Data("---*_r1999\r\nContent-Disposition: form-data; name=\"data\"; filename=\"file\"\r\n\r\n".utf8)
                expected.append(payload)
                expected.append(Data("\r\n---*_r1999--\r\n".utf8))
                #expect(request.httpBody == expected)
                #expect(request.url?.absoluteString == "https://tiebac.baidu.com/c/f/frs/page?cmd=301001")
                #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
                #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
            }
        }
    }

    @Test func categoriesRetainOwnPagesAndServerOrderWithoutReloadingCachedMode() async {
        let service = ForumCategoryFixture()
        let model = ForumThreadsModel(forumName: "swift", service: service)
        await model.loadIfNeeded()
        #expect(model.category == .latestReply)
        #expect(model.threads.map(\.id) == [12, 11])
        await model.loadMore()
        #expect(model.threads.map(\.id) == [12, 11, 13])
        #expect(model.currentPage == 2)
        #expect(model.activate(.latestPublished))
        await model.loadIfNeeded()
        #expect(model.threads.map(\.id) == [22, 21])
        #expect(model.activate(.featured))
        await model.loadIfNeeded()
        #expect(model.threads.map(\.id) == [32, 31])
        #expect(model.latestCategory == .latestPublished)
        #expect(model.activate(model.latestCategory))
        await model.loadIfNeeded()
        #expect(model.threads.map(\.id) == [22, 21])
        #expect(model.activate(.latestReply))
        await model.loadIfNeeded()
        #expect(model.threads.map(\.id) == [12, 11, 13])
        #expect(model.currentPage == 2)
        #expect(service.requests.map(\.category) == [.latestReply, .latestReply, .latestPublished, .featured])
        #expect(service.requests.map(\.page) == [1, 2, 1, 1])
    }

    @Test func supersededRequestThatIgnoresCancellationCannotReplaceActiveMode() async throws {
        let service = ForumCategoryFixture()
        let model = ForumThreadsModel(forumName: "swift", service: service)
        await model.loadIfNeeded()
        service.holdPublished = true
        #expect(model.activate(.latestPublished))
        let delayed = Task { await model.loadIfNeeded() }
        for _ in 0..<100 where !service.hasHeldRequest { try await Task.sleep(for: .milliseconds(5)) }
        #expect(service.hasHeldRequest)
        #expect(model.activate(.featured))
        await model.loadIfNeeded()
        service.holdPublished = false
        service.releasePublished()
        await delayed.value
        #expect(model.category == .featured)
        #expect(model.threads.map(\.id) == [32, 31])
        #expect(!model.isRefreshing)
        #expect(model.listing(for: .latestPublished).threads.isEmpty)
        #expect(model.listing(for: .latestPublished).state == .idle)
        #expect(model.activate(.latestPublished))
        await model.loadIfNeeded()
        #expect(model.threads.map(\.id) == [22, 21])
    }

    @Test func unexpectedFeaturedResponseAndFailedRefreshKeepPriorGoodRows() async {
        let service = ForumCategoryFixture()
        let model = ForumThreadsModel(forumName: "swift", service: service)
        #expect(model.activate(.featured))
        await model.loadIfNeeded()
        service.wrongFeatured = true
        await model.reload()
        #expect(model.threads.map(\.id) == [32, 31])
        #expect(model.refreshError != nil)
        #expect(model.state == .loaded)
        service.wrongFeatured = false
        await model.reload()
        #expect(model.refreshError == nil)
        service.fail = true
        await model.reload()
        #expect(model.threads.map(\.id) == [32, 31])
        #expect(model.refreshError != nil)
    }
}

@MainActor
private final class ForumCategoryFixture: TiebaReadOnlyServing {
    enum FixtureError: Error { case offline }
    private(set) var requests: [TiebaThreadListRequest] = []
    var holdPublished = false
    var wrongFeatured = false
    var fail = false
    private var held: CheckedContinuation<Void, Never>?
    var hasHeldRequest: Bool { held != nil }
    func releasePublished() { held?.resume(); held = nil }

    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage {
        requests.append(request)
        if request.category == .latestPublished && holdPublished {
            await withCheckedContinuation { held = $0 }
        }
        if fail { throw FixtureError.offline }
        let base: Int64 = switch request.category {
        case .latestReply: 10
        case .latestPublished: 20
        case .featured: 30
        }
        let ids = request.page == 1 ? [base + 2, base + 1] : [base + 1, base + 3]
        let rows = ids.map { id in
            TiebaReadOnlyThread(id: id, forumID: 1, forumName: "swift", title: "主题", summary: "",
                authorName: "用户", replyCount: 0, viewCount: 0, createdAt: nil, updatedAt: nil,
                isPinned: false, isGood: request.category == .featured && !wrongFeatured)
        }
        return .init(forum: nil, page: .init(pageSize: 30, currentPage: request.page, totalCount: 3,
            totalPage: 2, hasMore: request.page == 1, hasPrevious: request.page > 1), threads: rows)
    }
    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { throw FixtureError.offline }
    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage { throw FixtureError.offline }
    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw FixtureError.offline }
    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage { throw FixtureError.offline }
    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { throw FixtureError.offline }
    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage { throw FixtureError.offline }
}
