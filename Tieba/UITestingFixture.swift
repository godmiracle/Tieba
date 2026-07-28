#if DEBUG
import Foundation

@MainActor
enum UITestingFixture {
    static func makeHomeView() -> HotFeedView {
        HotFeedView(
            model: HotFeedModel(service: HotFeedService()),
            recommendedPostsAvailability: RecommendedPostsAvailabilityModel(checker: UnavailableRecommendedPostsChecker())
        )
    }

    private struct UnavailableRecommendedPostsChecker: AnonymousPersonalizedPostsChecking {
        func revalidateAnonymousContract() async -> AnonymousPersonalizedPostsProbeResult {
            .unavailable
        }
    }

    private struct HotFeedService: HotFeedServing {
        private let topic = HotTopic(
            id: "ui-fixture-topic",
            title: "UI 测试热榜",
            summary: "固定样本",
            imageURL: nil,
            discussionCount: 1,
            rank: 1
        )
        private let thread = ThreadSummary(
            id: 20_260_728,
            forumName: "测试吧",
            title: "UI 测试热帖",
            summary: "固定样本，不依赖远程贴吧内容。",
            authorName: "测试用户",
            avatarURL: nil,
            replyCount: 1,
            agreeCount: 1,
            createdAt: .now
        )

        func fetchTopics() async throws -> [HotTopic] { [topic] }
        func fetchThreads(topic: HotTopic, page: Int) async throws -> [ThreadSummary] { [thread] }
    }
}
#endif
