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

    init(service: any TiebaReadOnlyServing = URLSessionTiebaReadOnlyClient()) { self.service = service }

    func loadIfNeeded() async {
        guard !loaded else { return }
        loaded = true
        await replaceFirstPage(refreshing: false)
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
            if threads.isEmpty { state = .failed(Self.message(for: error)) }
        }
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "网络连接失败，请稍后重试。"
    }
}
