import Foundation
import Testing
@testable import Tieba

@MainActor
struct LocalReadingPositionTests {
    @Test
    func storePersistsBoundedLocalRecordsAndRejectsCorruptSnapshot() throws {
        let name = "tieba.reading-position-test.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LocalReadingPositionStore(defaults: defaults, limit: 2)
        let older = position(thread: 100, post: 200, page: 2, date: 1)
        let second = position(thread: 101, post: 201, page: 3, date: 2)
        let third = position(thread: 102, post: 202, page: 4, date: 3)
        #expect(store.save(older))
        #expect(store.save(second))
        #expect(store.save(third))
        let reopened = LocalReadingPositionStore(defaults: defaults, limit: 2)
        #expect(reopened.position(for: 100) == nil)
        #expect(reopened.position(for: 101) == second)
        let updated = position(thread: 101, post: 210, page: 5, date: 4)
        #expect(reopened.save(updated))
        #expect(store.position(for: 101) == updated)
        #expect(store.position(for: 102) == third)
        #expect(reopened.remove(threadID: 101))
        #expect(store.position(for: 101) == nil)
        #expect(store.position(for: 102) == third)
        #expect(!store.save(position(thread: 0, post: 3, page: 1, date: 5)))
        let invalid = Data("future-format".utf8)
        defaults.set(invalid, forKey: LocalReadingPositionStore.storageKey)
        #expect(!store.save(older))
        #expect(!store.remove(threadID: 102))
        #expect(defaults.data(forKey: LocalReadingPositionStore.storageKey) == invalid)
    }

    @Test
    func loadedAnchorRemainsOnFirstConfirmedPageAndNoNetworkForResume() async throws {
        let page1 = makePage(1, posts: [post(10, floor: 1)])
        let page2 = makePage(2, posts: [post(10, floor: 1), post(20, floor: 31)])
        let service = ResumeDetailService(pages: [1: page1, 2: page2])
        let store = LocalReadingPositionStore()
        let model = NativeThreadDetailModel(thread: summary, service: service, positionStore: store)
        await model.loadIfNeeded()
        await model.loadMore()
        let repeated = try #require(model.posts.first)
        model.markReadingPosition(repeated)
        #expect(store.position(for: summary.id)?.page == 1)
        let target = await model.restoreReadingPosition()
        #expect(target == 10)
        #expect(service.requests.map(\.page) == [1, 2])
        #expect(model.posts.map(\.id) == [10, 20])
        #expect(!model.startsAfterFirstPage)
    }

    @Test
    func savedPageRestoresDirectlyThenCanContinueOrReturnToFirstPage() async throws {
        let service = ResumeDetailService(pages: [
            1: makePage(1, posts: [post(10, floor: 1)]),
            4: makePage(4, posts: [post(40, floor: 91)]),
            5: makePage(5, posts: [post(50, floor: 121)])
        ])
        let store = LocalReadingPositionStore()
        #expect(store.save(position(thread: 100, post: 40, page: 4, date: 1)))
        let model = NativeThreadDetailModel(thread: summary, service: service, positionStore: store)
        await model.loadIfNeeded()
        let target = await model.restoreReadingPosition()
        #expect(target == 40)
        #expect(service.requests.map(\.page) == [1, 4])
        #expect(model.posts.map(\.id) == [40])
        #expect(model.favoritePostID == 10)
        #expect(model.startsAfterFirstPage)
        await model.loadMore()
        #expect(service.requests.map(\.page) == [1, 4, 5])
        #expect(model.posts.map(\.id) == [40, 50])
        await model.reload()
        #expect(model.posts.map(\.id) == [10])
        #expect(!model.startsAfterFirstPage)
        #expect(model.readingPosition?.postID == 40)
    }

    @Test
    func mismatchedOrMissingTargetAndFailurePreserveCurrentWindowAndRecord() async {
        let saved = position(thread: 100, post: 40, page: 4, date: 1)
        let store = LocalReadingPositionStore()
        #expect(store.save(saved))
        let service = ResumeDetailService(pages: [
            1: makePage(1, posts: [post(10, floor: 1)]),
            4: makePage(2, posts: [post(40, floor: 91)]) // server returned wrong page
        ])
        let model = NativeThreadDetailModel(thread: summary, service: service, positionStore: store)
        await model.loadIfNeeded()
        let wrongPage = await model.restoreReadingPosition()
        #expect(wrongPage == nil)
        #expect(model.readingPositionError != nil)
        service.pages[4] = makePage(4, posts: [post(41, floor: 91)])
        let missingID = await model.restoreReadingPosition()
        #expect(missingID == nil)
        service.pages.removeValue(forKey: 4)
        let failed = await model.restoreReadingPosition()
        #expect(failed == nil)
        #expect(model.posts.map(\.id) == [10])
        #expect(model.readingPosition == saved)
        #expect(model.hasMore)
        #expect(!model.isRestoringReadingPosition)
    }

    @Test
    func lateRestorationDoesNotReplaceRefreshedContent() async {
        let store = LocalReadingPositionStore()
        #expect(store.save(position(thread: 100, post: 40, page: 4, date: 1)))
        let first = makePage(1, posts: [post(10, floor: 1)])
        let later = makePage(4, posts: [post(40, floor: 91)])
        let service = ResumeDetailService(pages: [1: first, 4: later])
        service.suspendPage = 4
        let model = NativeThreadDetailModel(thread: summary, service: service, positionStore: store)
        await model.loadIfNeeded()
        let restore = Task { await model.restoreReadingPosition() }
        await service.waitForSuspendedRequest()
        await model.reload()
        service.finishSuspendedRequest(with: later)
        #expect(await restore.value == nil)
        #expect(model.posts.map(\.id) == [10])
        #expect(!model.startsAfterFirstPage)
        #expect(!model.isRestoringReadingPosition)
    }

    @Test
    func missingPageMetadataDoesNotInventAnAnchor() async throws {
        let page = makePage(0, posts: [post(10, floor: 1)])
        let model = NativeThreadDetailModel(thread: summary, service: ResumeDetailService(pages: [1: page]))
        await model.loadIfNeeded()
        let loaded = try #require(model.posts.first)
        #expect(!model.canMarkReadingPosition(loaded))
        model.markReadingPosition(loaded)
        #expect(model.readingPosition == nil)
    }

    private var summary: ThreadSummary {
        .init(id: 100, forumName: "测试", title: "本机测试帖", summary: "", authorName: "",
              avatarURL: nil, replyCount: 150, agreeCount: 0, createdAt: .now)
    }

    private func position(thread: Int64, post: Int64, page: Int, date: TimeInterval) -> LocalReadingPosition {
        .init(threadID: thread, postID: post, floor: page * 30, page: page,
              savedAt: Date(timeIntervalSince1970: date))
    }

    private func post(_ id: Int64, floor: Int) -> TiebaPost {
        .init(id: id, threadID: 100, floor: floor, authorID: 1, authorName: "",
              createdAt: nil, fragments: [.text("测试楼层")], commentCount: 0)
    }

    private func makePage(_ page: Int, posts: [TiebaPost]) -> TiebaPostPage {
        let detail = TiebaReadOnlyThread(id: 100, forumID: 1, forumName: "测试",
            title: "本机测试帖", summary: "", authorName: "", replyCount: 150, viewCount: 0,
            createdAt: nil, updatedAt: nil, isPinned: false, isGood: false)
        return .init(forum: nil, thread: detail,
                     page: .init(pageSize: 30, currentPage: page, totalCount: 150,
                                 totalPage: 5, hasMore: page < 5, hasPrevious: page > 1),
                     posts: posts)
    }
}

@MainActor
private final class ResumeDetailService: TiebaReadOnlyServing {
    var pages: [Int: TiebaPostPage]
    var suspendPage: Int?
    private(set) var requests: [TiebaPostPageRequest] = []
    private var pending: CheckedContinuation<TiebaPostPage, any Error>?
    private var waiter: CheckedContinuation<Void, Never>?

    init(pages: [Int: TiebaPostPage]) { self.pages = pages }

    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage {
        requests.append(request)
        if request.page == suspendPage {
            return try await withCheckedThrowingContinuation {
                pending = $0
                waiter?.resume()
                waiter = nil
            }
        }
        guard let page = pages[request.page] else { throw TiebaReadOnlyClientError.invalidResponse }
        return page
    }

    func waitForSuspendedRequest() async {
        if pending != nil { return }
        await withCheckedContinuation { waiter = $0 }
    }

    func finishSuspendedRequest(with page: TiebaPostPage) {
        pending?.resume(returning: page)
        pending = nil
    }

    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { throw TiebaReadOnlyClientError.invalidResponse }
    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage { throw TiebaReadOnlyClientError.invalidResponse }
    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw TiebaReadOnlyClientError.invalidResponse }
    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage { throw TiebaReadOnlyClientError.invalidResponse }
    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { throw TiebaReadOnlyClientError.invalidResponse }
    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage { throw TiebaReadOnlyClientError.invalidResponse }
}
