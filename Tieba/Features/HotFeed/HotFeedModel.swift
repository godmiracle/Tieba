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
    private(set) var diagnosticSummary: String?
    var selectedTopicID: HotTopic.ID?

    private let service: any HotFeedServing
    private var hasLoaded = false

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
        await loadInitialContent()
    }

    func refresh() async {
        isRefreshing = true
        lastRefreshSucceeded = nil
        defer { isRefreshing = false }

        do {
            let latestTopics = try await service.fetchTopics()
            let topic = latestTopics.first { $0.id == selectedTopicID } ?? latestTopics[0]
            let latestThreads = try await service.fetchThreads(topic: topic, page: 1)
            topics = latestTopics
            selectedTopicID = topic.id
            threads = latestThreads
            state = latestThreads.isEmpty ? .empty : .loaded
            diagnosticSummary = nil
            lastRefreshSucceeded = true
        } catch {
            lastRefreshSucceeded = false
            if threads.isEmpty {
                diagnosticSummary = (error as? TiebaAPIError)?.diagnosticSummary
                state = .failed(Self.message(for: error))
            }
        }
    }

    func selectTopic(_ topic: HotTopic) async {
        guard selectedTopicID != topic.id || threads.isEmpty else { return }
        selectedTopicID = topic.id
        threads = []
        state = .loading
        diagnosticSummary = nil

        do {
            let result = try await service.fetchThreads(topic: topic, page: 1)
            guard selectedTopicID == topic.id else { return }
            threads = result
            state = result.isEmpty ? .empty : .loaded
            diagnosticSummary = nil
        } catch {
            guard selectedTopicID == topic.id else { return }
            diagnosticSummary = (error as? TiebaAPIError)?.diagnosticSummary
            state = .failed(Self.message(for: error))
        }
    }

    func retry() async {
        if topics.isEmpty {
            await loadInitialContent()
        } else if let topic = selectedTopic {
            selectedTopicID = nil
            await selectTopic(topic)
        }
    }

    private func loadInitialContent() async {
        state = .loading
        diagnosticSummary = nil
        do {
            let loadedTopics = try await service.fetchTopics()
            let topic = loadedTopics[0]
            let loadedThreads = try await service.fetchThreads(topic: topic, page: 1)
            topics = loadedTopics
            selectedTopicID = topic.id
            threads = loadedThreads
            state = loadedThreads.isEmpty ? .empty : .loaded
            diagnosticSummary = nil
        } catch {
            diagnosticSummary = (error as? TiebaAPIError)?.diagnosticSummary
            state = .failed(Self.message(for: error))
        }
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "网络连接失败，请稍后重试。"
    }
}
