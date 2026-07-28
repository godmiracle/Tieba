#if DEBUG
import Foundation

@MainActor
enum UITestingFixture {
    static func makeHomeView() -> HotFeedView {
        HotFeedView(
            model: HotFeedModel(service: HotFeedService()),
            recommendationModel: RecommendedForumListModel(service: ReadOnlyService())
        )
    }

    private static let forum = TiebaForumInfo(
        id: 101,
        name: "测试吧",
        category: "测试",
        subcategory: "自动化",
        avatarURL: nil,
        slogan: "UI 自动化样本",
        memberCount: 1,
        postCount: 1,
        threadCount: 1,
        hasManagers: false
    )

    private static let page = TiebaPageInfo(
        pageSize: 30,
        currentPage: 1,
        totalCount: 1,
        totalPage: 1,
        hasMore: false,
        hasPrevious: false
    )

    private static let thread = TiebaReadOnlyThread(
        id: 20_260_728,
        forumID: 101,
        forumName: "测试吧",
        title: "UI 测试帖子",
        summary: "固定样本，不依赖远程贴吧内容。",
        authorName: "测试用户",
        replyCount: 1,
        viewCount: 1,
        createdAt: nil,
        updatedAt: nil,
        isPinned: false,
        isGood: false
    )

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

    private struct ReadOnlyService: TiebaReadOnlyServing {
        func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { UITestingFixture.forum }
        func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage {
            TiebaThreadPage(forum: UITestingFixture.forum, page: UITestingFixture.page, threads: [UITestingFixture.thread])
        }
        func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage {
            TiebaPostPage(forum: UITestingFixture.forum, thread: UITestingFixture.thread, page: UITestingFixture.page, posts: [])
        }
        func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage {
            TiebaCommentPage(page: UITestingFixture.page, comments: [])
        }
        func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage {
            TiebaSearchPage(page: UITestingFixture.page, results: [])
        }
        func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] {
            [TiebaRecommendedForum(
                id: UITestingFixture.forum.id,
                name: UITestingFixture.forum.name,
                avatarURL: nil,
                slogan: UITestingFixture.forum.slogan,
                memberCount: UITestingFixture.forum.memberCount,
                postCount: UITestingFixture.forum.postCount,
                sectionTitle: "系统推荐贴吧"
            )]
        }
    }
}
#endif
