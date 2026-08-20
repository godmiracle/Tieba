import Foundation
import Observation

@MainActor
@Observable
final class HotFeedModel {
    private(set) var topics: [HotTopic] = []
    private(set) var threads: [ThreadSummary] = []
    private(set) var state: FeedLoadState = .idle
    private(set) var isRefreshing = false
    private(set) var lastRefreshSucceeded: Bool?
    private(set) var refreshError: String?
    private(set) var diagnosticSummary: String?
    var selectedTopicID: HotTopic.ID?

    private let service: any HotFeedServing
    private var hasLoaded = false
    private var requestGeneration = 0

    init() {
        self.service = TiebaAPIClient()
    }

    init(service: any HotFeedServing) {
        self.service = service
    }

    var selectedTopic: HotTopic? {
        topics.first { $0.id == selectedTopicID }
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        requestGeneration &+= 1
        await loadInitialContent(generation: requestGeneration)
    }

    func refresh() async {
        guard !isRefreshing else { return }
        requestGeneration &+= 1
        let generation = requestGeneration
        isRefreshing = true
        lastRefreshSucceeded = nil
        defer {
            if requestGeneration == generation {
                isRefreshing = false
            }
        }

        do {
            let latestTopics = try await service.fetchTopics()
            guard requestGeneration == generation else { return }
            guard let topic = latestTopics.first(where: { $0.id == selectedTopicID }) ?? latestTopics.first else {
                throw TiebaAPIError.emptyTopics
            }
            let latestThreads = try await service.fetchThreads(topic: topic, page: 1)
            guard requestGeneration == generation else { return }
            topics = latestTopics
            selectedTopicID = topic.id
            threads = latestThreads
            state = latestThreads.isEmpty ? .empty : .loaded
            refreshError = nil
            diagnosticSummary = nil
            lastRefreshSucceeded = true
        } catch {
            guard requestGeneration == generation else { return }
            lastRefreshSucceeded = false
            refreshError = Self.message(for: error)
            diagnosticSummary = (error as? TiebaAPIError)?.diagnosticSummary
            if threads.isEmpty {
                state = .failed(Self.message(for: error))
            }
        }
    }

    func selectTopic(_ topic: HotTopic) async {
        guard selectedTopicID != topic.id || threads.isEmpty else { return }
        await requestTopic(topic)
    }

    private func requestTopic(_ topic: HotTopic) async {
        requestGeneration &+= 1
        let generation = requestGeneration
        selectedTopicID = topic.id
        threads = []
        state = .loading
        isRefreshing = false
        refreshError = nil
        lastRefreshSucceeded = nil
        diagnosticSummary = nil

        do {
            let result = try await service.fetchThreads(topic: topic, page: 1)
            guard requestGeneration == generation, selectedTopicID == topic.id else { return }
            threads = result
            state = result.isEmpty ? .empty : .loaded
            diagnosticSummary = nil
        } catch {
            guard requestGeneration == generation, selectedTopicID == topic.id else { return }
            diagnosticSummary = (error as? TiebaAPIError)?.diagnosticSummary
            state = .failed(Self.message(for: error))
        }
    }

    func retry() async {
        if refreshError != nil, !threads.isEmpty {
            await refresh()
        } else if topics.isEmpty {
            requestGeneration &+= 1
            await loadInitialContent(generation: requestGeneration)
        } else if let topic = selectedTopic {
            await requestTopic(topic)
        }
    }

    private func loadInitialContent(generation: Int) async {
        state = .loading
        refreshError = nil
        diagnosticSummary = nil
        do {
            let loadedTopics = try await service.fetchTopics()
            guard requestGeneration == generation else { return }
            guard let topic = loadedTopics.first else { throw TiebaAPIError.emptyTopics }
            let loadedThreads = try await service.fetchThreads(topic: topic, page: 1)
            guard requestGeneration == generation else { return }
            topics = loadedTopics
            selectedTopicID = topic.id
            threads = loadedThreads
            state = loadedThreads.isEmpty ? .empty : .loaded
            diagnosticSummary = nil
        } catch {
            guard requestGeneration == generation else { return }
            diagnosticSummary = (error as? TiebaAPIError)?.diagnosticSummary
            state = .failed(Self.message(for: error))
        }
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "网络连接失败，请稍后重试。"
    }
}
