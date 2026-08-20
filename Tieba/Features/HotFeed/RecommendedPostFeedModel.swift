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
    private(set) var refreshError: String?
    private(set) var hasMore = true

    private let service: any TiebaReadOnlyServing
    private var currentPage = 0
    private var loaded = false
    private var seen = Set<Int64>()
    private var requestGeneration = 0
    private static let initialRetryDelayNanoseconds: UInt64 = 250_000_000
    private static let maximumDuplicatePagesToSkip = 3

    init(service: any TiebaReadOnlyServing = URLSessionTiebaReadOnlyClient()) { self.service = service }

    func loadIfNeeded() async {
        guard !loaded, state != .loading else { return }
        let generation = requestGeneration
        await replaceFirstPage(refreshing: false, generation: generation)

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
            guard !Task.isCancelled, requestGeneration == generation else {
                loaded = false
                return
            }
            await replaceFirstPage(refreshing: false, generation: generation)
        }

        guard requestGeneration == generation else { return }

        // Cancellation leaves the model idle so a subsequent SwiftUI task can
        // start again; completed failures/empty responses are considered an
        // attempted load and remain user-retryable.
        loaded = !(threads.isEmpty && state == .idle)
    }

    func refresh() async {
        guard !isRefreshing else { return }
        requestGeneration &+= 1
        isLoadingMore = false
        await replaceFirstPage(refreshing: true, generation: requestGeneration)
    }

    func retry() async {
        if refreshError != nil, !threads.isEmpty {
            await refresh()
        } else if threads.isEmpty {
            await replaceFirstPage(refreshing: false, generation: requestGeneration)
        } else {
            appendError = nil
            await loadMore()
        }
    }

    func loadMore() async {
        guard appendError == nil, hasMore, !isLoadingMore, !isRefreshing, state != .loading else { return }
        let generation = requestGeneration
        isLoadingMore = true
        appendError = nil
        defer {
            if requestGeneration == generation {
                isLoadingMore = false
            }
        }
        var nextPage = max(2, currentPage + 1)
        var duplicatePagesSkipped = 0
        while true {
            do {
                let page = try await service.fetchPersonalizedPosts(.init(loadType: 2, page: nextPage))
                guard requestGeneration == generation else { return }
                let fresh = page.threads.filter { seen.insert($0.id).inserted }
                threads.append(contentsOf: fresh)
                currentPage = max(page.page, nextPage)
                hasMore = page.hasMore

                guard page.hasMore, fresh.isEmpty else { return }
                duplicatePagesSkipped += 1
                guard duplicatePagesSkipped < Self.maximumDuplicatePagesToSkip else { return }
                nextPage = max(nextPage + 1, page.page + 1)
            } catch {
                guard requestGeneration == generation else { return }
                appendError = Self.message(for: error)
                return
            }
        }
    }

    private func replaceFirstPage(refreshing: Bool, generation: Int) async {
        guard requestGeneration == generation else { return }
        if refreshing {
            guard !isRefreshing else { return }
            isRefreshing = true
        } else {
            guard state != .loading else { return }
            state = .loading
        }
        appendError = nil
        defer {
            if refreshing, requestGeneration == generation {
                isRefreshing = false
            }
        }
        do {
            let page = try await service.fetchPersonalizedPosts(.init(loadType: 1, page: 1))
            guard requestGeneration == generation else { return }
            var refreshedSeen = Set<Int64>()
            let unique = page.threads.filter { refreshedSeen.insert($0.id).inserted }
            threads = unique
            seen = refreshedSeen
            currentPage = 1
            hasMore = page.hasMore && !unique.isEmpty
            state = unique.isEmpty ? .empty : .loaded
            loaded = true
            refreshError = nil
        } catch {
            guard requestGeneration == generation else { return }
            if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                if threads.isEmpty {
                    state = .idle
                    loaded = false
                }
                return
            }
            refreshError = Self.message(for: error)
            if threads.isEmpty { state = .failed(Self.message(for: error)) }
        }
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "网络连接失败，请稍后重试。"
    }
}
