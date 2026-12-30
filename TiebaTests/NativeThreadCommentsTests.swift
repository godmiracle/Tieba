import Foundation
import Testing
@testable import Tieba

@MainActor
@Suite
struct NativeThreadCommentsTests {
    @Test func lazyLoadRetryDedupAndParentIdentity() async {
        let service = CommentsService()
        let model = NativeThreadCommentsModel(threadID: 100, postID: 200, floor: 2, service: service)
        #expect(service.requests.isEmpty)
        await model.loadNext()
        #expect(model.comments.map(\.id) == [301, 302])
        #expect(model.hasMore)
        await model.loadNext()
        #expect(model.errorMessage != nil)
        #expect(model.comments.map(\.id) == [301, 302])
        await model.loadNext()
        #expect(model.comments.map(\.id) == [301, 302, 303])
        #expect(model.errorMessage == nil)
        #expect(!model.hasMore)
        await model.loadNext()
        #expect(service.requests == [1, 2, 2].map { .init(threadID: 100, postID: 200, page: $0) })
    }

    @Test func invalidParentDoesNotBecomeEmptyOrAdvance() async {
        let service = CommentsService()
        service.invalidParent = true
        let model = NativeThreadCommentsModel(threadID: 100, postID: 200, floor: 2, service: service)
        await model.loadNext()
        #expect(!model.hasLoaded)
        #expect(model.comments.isEmpty)
        #expect(model.errorMessage != nil)
        service.invalidParent = false
        await model.loadNext()
        #expect(model.comments.count == 2)
        #expect(service.requests.map(\.page) == [1, 1])
    }

    @Test func genuineEmptyPageTerminatesWithoutMore() async {
        let service = CommentsService()
        service.empty = true
        let model = NativeThreadCommentsModel(threadID: 100, postID: 200, floor: 2, service: service)
        await model.loadNext()
        #expect(model.hasLoaded)
        #expect(model.errorMessage == nil)
        #expect(!model.hasMore)
        #expect(model.comments.isEmpty)
    }

    @Test func overlappingPageAndMissingFloorDoNotCutOffLaterReplies() async {
        let service = CommentsService()
        service.pages = [[301, 302], [302], [303]]
        let model = NativeThreadCommentsModel(threadID: 100, postID: 200, floor: 2, service: service)
        await model.loadNext()
        #expect(model.comments.map(\.id) == [301, 302])
        #expect(model.comments.allSatisfy { $0.floor == 0 })
        await model.loadNext()
        #expect(model.hasMore)
        #expect(model.comments.count == 2)
        await model.loadNext()
        #expect(model.comments.map(\.id) == [301, 302, 303])
        #expect(!model.hasMore)
    }

    @Test func firstEmptyWindowCanStillContinueAndTwoNoProgressPagesStop() async {
        let service = CommentsService()
        service.pages = [[], [301], [301], [], [302]]
        let model = NativeThreadCommentsModel(threadID: 100, postID: 200, floor: 2, service: service)
        await model.loadNext()
        #expect(model.hasLoaded && model.hasMore && model.comments.isEmpty)
        await model.loadNext()
        #expect(model.comments.map(\.id) == [301])
        await model.loadNext()
        #expect(model.hasMore)
        await model.loadNext()
        #expect(!model.hasMore && model.paginationNotice != nil)
        await model.loadNext()
        #expect(service.requests.map(\.page) == [1,2,3,4])
        #expect(model.comments.map(\.id) == [301])
    }

    @Test func missingOrWrongResponseParentRejected() throws {
        let decoder = TiebaReadOnlyResponseDecoder()
        let request = TiebaCommentPageRequest(threadID: 100, postID: 200, page: 1)
        #expect(throws: TiebaReadOnlyClientError.invalidResponse) {
            try decoder.decodeCommentPage(from: Data(), request: request)
        }
        // Envelope data.post.id=201 (not requested 200).
        #expect(throws: TiebaReadOnlyClientError.invalidResponse) {
            try decoder.decodeCommentPage(from: Data([0x12, 0x05, 0x1a, 0x03, 0x08, 0xc9, 0x01]), request: request)
        }
    }
}

@MainActor
private final class CommentsService: TiebaReadOnlyServing {
    var requests: [TiebaCommentPageRequest] = []
    var invalidParent = false
    var empty = false
    var pages: [[Int64]]?
    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage {
        requests.append(request)
        if let pages, pages.indices.contains(request.page - 1) {
            let ids = pages[request.page - 1]
            return .init(page: .init(pageSize: 2, currentPage: request.page, totalCount: 9,
                                     totalPage: pages.count, hasMore: request.page < pages.count, hasPrevious: request.page > 1),
                         comments: ids.map { .init(id: $0, postID: request.postID, floor: 0, authorID: 1,
                             authorName: "测试评论者", createdAt: nil, fragments: [.text("测试")]) })
        }
        if request.page == 2 && requests.count == 2 { throw TiebaReadOnlyClientError.httpStatus(503) }
        let ids: [Int64] = empty ? [] : request.page == 1 ? [301, 302] : [302, 303]
        return .init(page: .init(pageSize: 2, currentPage: request.page, totalCount: 3,
                                 totalPage: empty ? 1 : 2, hasMore: !empty && request.page == 1, hasPrevious: request.page > 1),
                     comments: ids.map {
            .init(id: $0, postID: invalidParent ? 999 : request.postID, floor: 1, authorID: 1,
                  authorName: "测试评论者", createdAt: nil, fragments: [.text("测试")])
        })
    }
    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { throw TiebaReadOnlyClientError.invalidResponse }
    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage { throw TiebaReadOnlyClientError.invalidResponse }
    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage { throw TiebaReadOnlyClientError.invalidResponse }
    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage { throw TiebaReadOnlyClientError.invalidResponse }
    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { [] }
    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage { throw TiebaReadOnlyClientError.invalidResponse }
}
