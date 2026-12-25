import Foundation
import Observation

enum NativeThreadDetailLoadState: Equatable {
    case idle
    case loading
    case loaded
    case empty
    case failed(String)
}

@MainActor
@Observable
final class NativeThreadDetailModel {
    private(set) var thread: TiebaReadOnlyThread?
    private(set) var posts: [TiebaPost] = []
    private(set) var state: NativeThreadDetailLoadState = .idle
    private(set) var hasMore = false
    private(set) var isLoadingMore = false
    private(set) var appendError: String?
    private(set) var readingPosition: LocalReadingPosition?
    private(set) var readingPositionError: String?
    private(set) var isRestoringReadingPosition = false
    private(set) var startsAfterFirstPage = false
    private(set) var favoritePostID: Int64?
    @ObservationIgnored private var confirmedPages: [Int64: Int] = [:]
    private let positionStore: LocalReadingPositionStore

    private let threadSummary: ThreadSummary
    private let service: any TiebaReadOnlyServing
    private let pageSize = 30
    private var hasLoaded = false
    private var hasRecordedSuccessfulVisit = false
    private var currentPage = 0
    private var requestGeneration = 0

    init(thread: ThreadSummary) {
        self.threadSummary = thread
        self.service = URLSessionTiebaReadOnlyClient()
        let store = LocalReadingPositionStore.appStore()
        self.positionStore = store
        self.readingPosition = store.position(for: thread.id)
    }

    init(thread: ThreadSummary, service: any TiebaReadOnlyServing,
         positionStore: LocalReadingPositionStore? = nil) {
        self.threadSummary = thread
        self.service = service
        let store = positionStore ?? LocalReadingPositionStore()
        self.positionStore = store
        self.readingPosition = store.position(for: thread.id)
    }

    var title: String {
        if let thread, !thread.title.isEmpty {
            return thread.title
        }
        return threadSummary.title
    }

    var summary: ThreadSummary {
        guard let forumID = thread?.forumID, forumID > 0 else { return threadSummary }
        return threadSummary.withForumID(forumID)
    }

    func canMarkReadingPosition(_ post: TiebaPost) -> Bool {
        threadSummary.id > 0 && post.id > 0 && post.floor > 0
            && (post.threadID == 0 || post.threadID == threadSummary.id)
            && confirmedPages[post.id] != nil
    }

    func markReadingPosition(_ post: TiebaPost) {
        guard canMarkReadingPosition(post), !isRestoringReadingPosition, let page = confirmedPages[post.id] else { return }
        let position = LocalReadingPosition(threadID: threadSummary.id, postID: post.id,
                                            floor: post.floor, page: page, savedAt: .now)
        if positionStore.save(position) {
            readingPosition = position
            readingPositionError = nil
        } else {
            readingPositionError = "未能保存本机阅读位置，原有记录未修改。"
        }
    }

    func clearReadingPosition() {
        guard !isRestoringReadingPosition else { return }
        if positionStore.remove(threadID: threadSummary.id) {
            readingPosition = nil
            readingPositionError = nil
        } else {
            readingPositionError = "未能清除本机阅读位置，原有记录未修改。"
        }
    }

    /// Do not call this automatically on entry. Restore only after the user
    /// requests it. Reuse the loaded window when possible; otherwise request
    /// the recorded page once, and replace content only after verifying the
    /// stable post ID belongs to the same thread.
    func restoreReadingPosition() async -> Int64? {
        guard state == .loaded, !isRestoringReadingPosition,
              let position = readingPosition, position.isValid else { return nil }
        readingPositionError = nil
        if confirmedPages[position.postID] != nil,
           posts.contains(where: { $0.id == position.postID && ($0.threadID == 0 || $0.threadID == threadSummary.id) }) {
            return position.postID
        }
        requestGeneration &+= 1
        let generation = requestGeneration
        isLoadingMore = false
        isRestoringReadingPosition = true
        defer {
            if generation == requestGeneration { isRestoringReadingPosition = false }
        }
        do {
            let page = try await service.fetchPosts(.init(threadID: threadSummary.id, page: position.page,
                                                         pageSize: pageSize, onlyThreadAuthor: false))
            try Task.checkCancellation()
            guard generation == requestGeneration else { return nil }
            guard page.thread?.id == threadSummary.id,
                  page.page.currentPage == position.page,
                  page.posts.allSatisfy({ $0.threadID == 0 || $0.threadID == threadSummary.id }),
                  page.posts.contains(where: { $0.id == position.postID }) else {
                readingPositionError = "原阅读楼层已不可定位，可能发生删帖或分页变化。仍可从当前内容继续阅读。"
                return nil
            }
            posts = Self.uniqueSortedPosts(page.posts)
            confirmedPages = [:]
            recordConfirmedPages(page, requestedPage: position.page)
            thread = page.thread
            currentPage = position.page
            startsAfterFirstPage = position.page > 1
            if position.page == 1 { favoritePostID = posts.first?.id }
            hasMore = Self.shouldLoadMore(page: page, requestedPage: position.page, receivedNewPostCount: posts.count)
            appendError = nil
            return position.postID
        } catch is CancellationError {
            return nil
        } catch {
            guard generation == requestGeneration, !Task.isCancelled else { return nil }
            readingPositionError = "上次阅读位置加载失败，可以继续当前内容或重试。"
            return nil
        }
    }

    private func recordConfirmedPages(_ page: TiebaPostPage, requestedPage: Int) {
        let detailThreadID = page.thread?.id ?? 0
        guard page.page.currentPage == requestedPage,
              detailThreadID == 0 || detailThreadID == threadSummary.id else { return }
        for post in page.posts where post.id > 0
            && (post.threadID == threadSummary.id || (post.threadID == 0 && detailThreadID == threadSummary.id)) {
            // A repeated post on a later page does not move its saved page.
            if confirmedPages[post.id] == nil { confirmedPages[post.id] = requestedPage }
        }
    }

    /// A sheet owns its own request state; the thread list never prefetches children.
    func canOpenComments(for post: TiebaPost) -> Bool {
        threadSummary.id > 0 && post.id > 0 && post.commentCount > 0
            && (post.threadID == 0 || post.threadID == threadSummary.id)
    }

    func commentsModel(for post: TiebaPost) -> NativeThreadCommentsModel? {
        guard canOpenComments(for: post) else { return nil }
        return NativeThreadCommentsModel(threadID: threadSummary.id, postID: post.id,
                                         floor: post.floor, service: service)
    }

    func consumeSuccessfulVisit() -> ThreadSummary? {
        guard !hasRecordedSuccessfulVisit, (state == .loaded || state == .empty) else { return nil }
        hasRecordedSuccessfulVisit = true
        return threadSummary
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func reload() async {
        let previousPage = currentPage
        let previousHasMore = hasMore
        requestGeneration &+= 1
        let generation = requestGeneration
        currentPage = 0
        hasMore = false
        isLoadingMore = false
        isRestoringReadingPosition = false
        readingPositionError = nil
        appendError = nil
        state = .loading
        do {
            let page = try await service.fetchPosts(.init(
                threadID: threadSummary.id,
                page: 1,
                pageSize: pageSize,
                onlyThreadAuthor: false
            ))
            guard generation == requestGeneration else { return }
            thread = page.thread
            posts = Self.uniqueSortedPosts(page.posts)
            confirmedPages = [:]
            recordConfirmedPages(page, requestedPage: 1)
            startsAfterFirstPage = false
            favoritePostID = posts.first?.id
            currentPage = Self.resolvedPage(in: page, requestedPage: 1)
            hasMore = Self.shouldLoadMore(
                page: page,
                requestedPage: 1,
                receivedNewPostCount: posts.count
            )
            state = page.posts.isEmpty ? .empty : .loaded
        } catch {
            guard generation == requestGeneration else { return }
            if posts.isEmpty {
                state = .failed(Self.message(for: error))
            } else {
                currentPage = previousPage
                hasMore = previousHasMore
                state = .loaded
            }
        }
    }

    func loadMore() async {
        guard state == .loaded, hasMore, !isLoadingMore, !isRestoringReadingPosition else { return }

        let generation = requestGeneration
        let nextPage = max(currentPage + 1, 2)
        isLoadingMore = true
        appendError = nil
        defer {
            if generation == requestGeneration {
                isLoadingMore = false
            }
        }

        do {
            let page = try await service.fetchPosts(.init(
                threadID: threadSummary.id,
                page: nextPage,
                pageSize: pageSize,
                onlyThreadAuthor: false
            ))
            guard generation == requestGeneration else { return }

            let oldPostCount = posts.count
            posts = Self.uniqueSortedPosts(posts + page.posts)
            recordConfirmedPages(page, requestedPage: nextPage)
            let receivedNewPostCount = posts.count - oldPostCount
            if let detailThread = page.thread, detailThread.id > 0 {
                thread = detailThread
            }
            currentPage = Self.resolvedPage(in: page, requestedPage: nextPage)
            hasMore = Self.shouldLoadMore(
                page: page,
                requestedPage: nextPage,
                receivedNewPostCount: receivedNewPostCount
            )
        } catch {
            guard generation == requestGeneration else { return }
            appendError = Self.message(for: error)
        }
    }

    private static func uniqueSortedPosts(_ posts: [TiebaPost]) -> [TiebaPost] {
        var seenIDs = Set<Int64>()
        return posts
            .filter { seenIDs.insert($0.id).inserted }
            .sorted {
                $0.floor == $1.floor ? $0.id < $1.id : $0.floor < $1.floor
            }
    }

    private static func resolvedPage(in page: TiebaPostPage, requestedPage: Int) -> Int {
        max(page.page.currentPage, requestedPage)
    }

    private static func shouldLoadMore(
        page: TiebaPostPage,
        requestedPage: Int,
        receivedNewPostCount: Int
    ) -> Bool {
        guard receivedNewPostCount > 0 else { return false }

        if page.page.totalPage > 0 {
            let currentPage = page.page.currentPage > 0 ? page.page.currentPage : requestedPage
            return currentPage < page.page.totalPage
        }

        if page.page.hasMore {
            return true
        }

        // Some responses omit all pagination metadata. A non-empty page is
        // still useful in that case; the first empty or duplicate-only page
        // will terminate the feed.
        return page.page.currentPage == 0
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "帖子内容加载失败，请稍后重试。"
    }
}
