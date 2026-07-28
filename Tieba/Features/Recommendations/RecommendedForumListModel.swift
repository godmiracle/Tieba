import Foundation
import Observation

@MainActor
@Observable
final class RecommendedForumListModel {
    private(set) var forums: [TiebaRecommendedForum] = []
    private(set) var state: FeedLoadState = .idle
    private(set) var isRefreshing = false
    private var hasLoaded = false

    private let service: any TiebaReadOnlyServing

    init() {
        service = URLSessionTiebaReadOnlyClient()
    }

    init(service: any TiebaReadOnlyServing) {
        self.service = service
    }

    func loadIfNeeded() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await reload()
    }

    func makeForumThreadsModel(for forum: TiebaRecommendedForum) -> ForumThreadsModel {
        ForumThreadsModel(forumName: forum.name, service: service)
    }

    func reload() async {
        isRefreshing = true
        state = forums.isEmpty ? .loading : .loaded
        defer { isRefreshing = false }
        do {
            let result = try await service.fetchForumRecommendations()
            forums = result
            state = result.isEmpty ? .empty : .loaded
        } catch {
            if forums.isEmpty {
                state = .failed((error as? LocalizedError)?.errorDescription ?? "推荐内容加载失败，请稍后重试。")
            }
        }
    }
}
