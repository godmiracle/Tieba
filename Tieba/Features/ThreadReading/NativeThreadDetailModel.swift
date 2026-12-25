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
    private(set) var automaticReadingPosition: LocalReadingPosition?
    @ObservationIgnored private var visiblePostIDs: Set<Int64> = []
    @ObservationIgnored private var automaticCaptureTask: Task<Void, Never>?
    @ObservationIgnored private var automaticUserScrolling = false
    @ObservationIgnored private var automaticWaitingForIdle = false
    @ObservationIgnored private var automaticWindowConfirmed = false
    private let automaticDebounce: Duration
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
    private var isVerifiedLinkEntry = false
    private var hasRecordedSuccessfulVisit = false
    private var currentPage = 0
    private var requestGeneration = 0

    init(thread: ThreadSummary) {
        self.threadSummary = thread
        self.service = URLSessionTiebaReadOnlyClient()
        let store = LocalReadingPositionStore.appStore()
        self.positionStore = store
        self.automaticDebounce = .milliseconds(400)
        self.readingPosition = store.position(for: thread.id)
        self.automaticReadingPosition = store.position(for: thread.id, kind: .automatic)
    }

    init(thread: ThreadSummary, service: any TiebaReadOnlyServing,
         positionStore: LocalReadingPositionStore? = nil, automaticDebounce: Duration = .milliseconds(400)) {
        self.threadSummary = thread
        self.service = service
        let store = positionStore ?? LocalReadingPositionStore()
        self.positionStore = store
        self.automaticDebounce = automaticDebounce
        self.readingPosition = store.position(for: thread.id)
        self.automaticReadingPosition = store.position(for: thread.id, kind: .automatic)
    }

    /// Link entry can use a single verified anonymous first-page response,
    /// never a fabricated placeholder ThreadSummary or a duplicate request.
    convenience init?(publicRoute: PublicTiebaThreadRoute, firstPage page: TiebaPostPage,
                      service: any TiebaReadOnlyServing, positionStore: LocalReadingPositionStore) {
        guard let detail = page.thread, detail.id == publicRoute.threadID,
              page.page.currentPage == 1,
              !detail.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              page.posts.allSatisfy({ $0.id > 0 && ($0.threadID == 0 || $0.threadID == publicRoute.threadID) })
        else { return nil }
        let summary = ThreadSummary(id: detail.id,
            forumName: detail.forumName.isEmpty ? (page.forum?.name ?? "") : detail.forumName,
            forumID: detail.forumID > 0 ? detail.forumID : nil,
            title: detail.title, summary: detail.summary, authorName: detail.authorName,
            authorID: detail.authorID, avatarURL: nil, replyCount: detail.replyCount,
            agreeCount: nil, createdAt: detail.createdAt, updatedAt: detail.updatedAt, listMedia: detail.listMedia)
        self.init(thread: summary, service: service, positionStore: positionStore)
        isVerifiedLinkEntry = true
        acceptFirstPage(page)
        hasLoaded = true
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

    func clearReadingPosition(kind: ReadingPositionKind = .manual) {
        guard !isRestoringReadingPosition else { return }
        if kind == .automatic { invalidateAutomaticCapture() }
        if positionStore.remove(threadID: threadSummary.id, kind: kind) {
            if kind == .manual { readingPosition = nil } else { automaticReadingPosition = nil }
            readingPositionError = nil
        } else {
            readingPositionError = "未能清除本机阅读位置，原有记录未修改。"
        }
    }

    // Visibility is only a candidate. It cannot write until an actual user
    // interaction scroll phase has settled; pre-render/onAppear never count.
    func readingVisibilityChanged(postID: Int64, visible: Bool) {
        if visible { visiblePostIDs.insert(postID) } else { visiblePostIDs.remove(postID) }
        if automaticWaitingForIdle { scheduleAutomaticCapture() }
    }

    func automaticUserScrollBegan() {
        guard state == .loaded, automaticWindowConfirmed, !isRestoringReadingPosition else { return }
        invalidateAutomaticCapture()
        automaticUserScrolling = true
    }

    func automaticUserScrollEnded() {
        guard automaticUserScrolling else { return }
        automaticUserScrolling = false
        automaticWaitingForIdle = true
        scheduleAutomaticCapture()
    }

    func invalidateAutomaticCapture(clearVisible: Bool = false) {
        automaticCaptureTask?.cancel()
        automaticCaptureTask = nil
        automaticUserScrolling = false
        automaticWaitingForIdle = false
        if clearVisible { visiblePostIDs.removeAll() }
    }

    private func scheduleAutomaticCapture() {
        automaticCaptureTask?.cancel()
        let generation = requestGeneration
        let delay = automaticDebounce
        automaticCaptureTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self, !Task.isCancelled, generation == self.requestGeneration else { return }
            self.commitAutomaticCapture()
        }
    }

    private func commitAutomaticCapture() {
        defer { automaticWaitingForIdle = false; automaticCaptureTask = nil }
        guard automaticWaitingForIdle, state == .loaded, automaticWindowConfirmed,
              !isRestoringReadingPosition,
              let post = posts.last(where: { visiblePostIDs.contains($0.id) && canMarkReadingPosition($0) }),
              let page = confirmedPages[post.id] else { return }
        guard automaticReadingPosition?.postID != post.id || automaticReadingPosition?.page != page else { return }
        let position = LocalReadingPosition(threadID: threadSummary.id, postID: post.id,
                                            floor: post.floor, page: page, savedAt: .now)
        if positionStore.save(position, kind: .automatic) {
            automaticReadingPosition = position
        } else {
            readingPositionError = "无法保存自动阅读位置，原有记录未修改。"
        }
    }

    #if DEBUG
    func awaitAutomaticCaptureForTesting() async { await automaticCaptureTask?.value }
    #endif

    /// Do not call this automatically on entry. Restore only after the user
    /// requests it. Reuse the loaded window when possible; otherwise request
    /// the recorded page once, and replace content only after verifying the
    /// stable post ID belongs to the same thread.
    func restoreReadingPosition(kind: ReadingPositionKind = .manual) async -> Int64? {
        guard state == .loaded, !isRestoringReadingPosition,
              let position = kind == .manual ? readingPosition : automaticReadingPosition,
              position.isValid else { return nil }
        invalidateAutomaticCapture(clearVisible: true)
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
            automaticWindowConfirmed = !confirmedPages.isEmpty
            thread = page.thread
            currentPage = position.page
            startsAfterFirstPage = position.page > 1
            if position.page == 1 { favoritePostID = confirmedOriginalPostID }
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
        invalidateAutomaticCapture(clearVisible: true)
        automaticWindowConfirmed = false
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
            acceptFirstPage(page)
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

    private var confirmedOriginalPostID: Int64? {
        // The newly introduced link route must never invent an original
        // favorite target. Preserve the already-established normal reader
        // behavior for list-originated threads, whose API contract is unchanged.
        if isVerifiedLinkEntry {
            return posts.first(where: { $0.floor == 1 && confirmedPages[$0.id] == 1 })?.id
        }
        return posts.first?.id
    }

    private func acceptFirstPage(_ page: TiebaPostPage) {
        thread = page.thread
        posts = Self.uniqueSortedPosts(page.posts)
        confirmedPages = [:]
        recordConfirmedPages(page, requestedPage: 1)
        automaticWindowConfirmed = !Task.isCancelled && !confirmedPages.isEmpty
        startsAfterFirstPage = false
        favoritePostID = confirmedOriginalPostID
        currentPage = Self.resolvedPage(in: page, requestedPage: 1)
        hasMore = Self.shouldLoadMore(page: page, requestedPage: 1, receivedNewPostCount: posts.count)
        state = page.posts.isEmpty ? .empty : .loaded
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
