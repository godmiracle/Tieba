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

    private let threadSummary: ThreadSummary
    private let service: any TiebaReadOnlyServing
    private var hasLoaded = false
    private var hasRecordedSuccessfulVisit = false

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
        state = .loading
        do {
            let page = try await service.fetchPosts(.init(
                threadID: threadSummary.id,
                page: 1,
                pageSize: 30,
                onlyThreadAuthor: false
            ))
            thread = page.thread
            posts = page.posts.sorted {
                $0.floor == $1.floor ? $0.id < $1.id : $0.floor < $1.floor
            }
            state = page.posts.isEmpty ? .empty : .loaded
        } catch {
            if posts.isEmpty {
                state = .failed(Self.message(for: error))
            }
        }
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "帖子内容加载失败，请稍后重试。"
    }
}
