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
    }

    init(thread: ThreadSummary, service: any TiebaReadOnlyServing) {
        self.threadSummary = thread
        self.service = service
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

    var favoritePostID: Int64? {
        posts.first?.id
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
        guard state == .loaded, hasMore, !isLoadingMore else { return }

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
