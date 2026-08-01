import Foundation
import Observation

@MainActor
@Observable
final class RecommendedPostFeedModel {
    private(set) var threads: [ThreadSummary] = []
    private(set) var state: FeedLoadState = .idle
    private(set) var isRefreshing = false
    private(set) var isLoadingMore = false
    private(set) var appendError: String?
    private(set) var hasMore = true

    private let service: any TiebaReadOnlyServing
    private var currentPage = 0
    private var loaded = false
    private var seen = Set<Int64>()
    private static let initialRetryDelayNanoseconds: UInt64 = 250_000_000

    init(service: any TiebaReadOnlyServing = URLSessionTiebaReadOnlyClient()) { self.service = service }

    func loadIfNeeded() async {
        guard !loaded, state != .loading else { return }
        await replaceFirstPage(refreshing: false)

        // The first request can be cancelled while SwiftUI is rebuilding the
        // TabView during cold start, or fail once while the anonymous session
        // is being established. Give the initial load one bounded retry so a
        // transient startup failure does not strand the home page in error.
        guard !Task.isCancelled else {
            loaded = false
            return
        }
        if threads.isEmpty, case .failed = state {
            try? await Task.sleep(nanoseconds: Self.initialRetryDelayNanoseconds)
            guard !Task.isCancelled else {
                loaded = false
                return
            }
            await replaceFirstPage(refreshing: false)
        }

        // Cancellation leaves the model idle so a subsequent SwiftUI task can
        // start again; completed failures/empty responses are considered an
        // attempted load and remain user-retryable.
        loaded = !(threads.isEmpty && state == .idle)
    }

    func refresh() async {
        guard !isLoadingMore, !isRefreshing, state != .loading else { return }
        await replaceFirstPage(refreshing: true)
    }

    func retry() async {
        if threads.isEmpty {
            await replaceFirstPage(refreshing: false)
        } else {
            appendError = nil
            await loadMore()
        }
    }

    func loadMore() async {
        guard appendError == nil, hasMore, !isLoadingMore, !isRefreshing, state != .loading else { return }
        isLoadingMore = true
        appendError = nil
        defer { isLoadingMore = false }
        do {
            let page = try await service.fetchPersonalizedPosts(.init(loadType: 2, page: max(2, currentPage + 1)))
            let fresh = page.threads.filter { seen.insert($0.id).inserted }
            threads.append(contentsOf: fresh)
            currentPage = page.page
            hasMore = page.hasMore && !fresh.isEmpty
        } catch {
            appendError = Self.message(for: error)
        }
    }

    private func replaceFirstPage(refreshing: Bool) async {
        guard !isLoadingMore else { return }
        if refreshing {
            guard !isRefreshing else { return }
            isRefreshing = true
        } else {
            guard state != .loading else { return }
            state = .loading
        }
        appendError = nil
        defer { isRefreshing = false }
        do {
            let page = try await service.fetchPersonalizedPosts(.init(loadType: 1, page: 1))
            var refreshedSeen = Set<Int64>()
            let unique = page.threads.filter { refreshedSeen.insert($0.id).inserted }
            threads = unique
            seen = refreshedSeen
            currentPage = 1
            hasMore = page.hasMore && !unique.isEmpty
            state = unique.isEmpty ? .empty : .loaded
        } catch {
            if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                if threads.isEmpty { state = .idle }
                return
            }
            if threads.isEmpty { state = .failed(Self.message(for: error)) }
        }
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "网络连接失败，请稍后重试。"
    }
}
