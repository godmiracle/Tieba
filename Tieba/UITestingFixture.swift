#if DEBUG
import Foundation

@MainActor
enum UITestingFixture {
    static func makeAppRootView() -> AppRootView {
        let sample = ThreadSummary(
            id: 20_260_700, forumName: "本机测试吧", title: "UI 测试本机资料帖",
            summary: "固定本机资料样本。", authorName: "本机用户", avatarURL: nil,
            replyCount: 1, agreeCount: 1, createdAt: .now
        )
        let store = InMemoryLocalProfileLibraryStore()
        let library = LocalProfileLibraryModel(store: store)
        let detailService = FixtureDetailService()
        if !ProcessInfo.processInfo.arguments.contains("-ui-testing-empty-profile") {
            library.recordVisit(sample)
            library.toggleFavorite(sample)
        }
        return AppRootView(
            hotFeedModel: HotFeedModel(service: HotFeedService()),
            recommendedPostFeed: RecommendedPostFeedModel(service: RecommendedService()),
            library: library,
            detailService: detailService,
            accountLogin: fixtureAccountLoginModel()
        )
    }

    private static func fixtureAccountLoginModel() -> AccountLoginModel {
        let mode = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-ui-testing-account-") })
        let result: AccountLoginPresentationResult = switch mode {
        case "-ui-testing-account-needs-verification": .needsUserVerification
        case "-ui-testing-account-cancelled": .cancelled
        default: .candidateSession(.init(materials: ["fixture": "value"]))
        }
        let configuration = mode == "-ui-testing-account-unavailable" ? nil : VerifiedAccountLoginConfiguration(
            officialStartURL: URL(string: "https://login.fixture.invalid")!,
            allowedHTTPSHosts: ["login.fixture.invalid"],
            allowedCookieNames: ["fixture"]
        )!
        return AccountLoginModel(
            configuration: configuration,
            presenter: FixtureAccountPresenter(result: result),
            validator: FixtureAccountValidator(),
            store: InMemoryAccountSessionStore()
        )
    }

    private final class FixtureAccountPresenter: AccountLoginPresenting, @unchecked Sendable {
        let result: AccountLoginPresentationResult
        init(result: AccountLoginPresentationResult) { self.result = result }
        func present(configuration: VerifiedAccountLoginConfiguration) async -> AccountLoginPresentationResult { result }
        func clearTemporaryData() async {}
    }

    private struct FixtureAccountValidator: AccountSessionValidating {
        func validate(candidate: AccountSessionCandidate) async -> AccountSessionValidationResult {
            .valid(.init(materials: ["fixture": "value"]))
        }
        func validate(restored: AccountSession) async -> AccountSessionValidationResult { .valid(restored) }
    }

    private struct RecommendedService: TiebaReadOnlyServing {
        private let firstPageThreads = (0..<11).map { offset in
            ThreadSummary(
                id: 20_260_729 + Int64(offset),
                forumName: "推荐测试吧",
                title: "UI 测试推荐帖 \(offset + 1)",
                summary: "固定推荐样本。",
                authorName: "推荐用户",
                avatarURL: nil,
                replyCount: 2,
                agreeCount: 3,
                createdAt: .now
            )
        }
        private let secondThread = ThreadSummary(id: 20_260_740, forumName: "推荐测试吧", title: "UI 测试推荐帖第二页", summary: "分页固定推荐样本。", authorName: "推荐用户", avatarURL: nil, replyCount: 4, agreeCount: 5, createdAt: .now)
        private let emptyPage = TiebaPageInfo(pageSize: 0, currentPage: 1, totalCount: 0, totalPage: 1, hasMore: false, hasPrevious: false)
        func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { throw TiebaReadOnlyClientError.emptyContent }
        func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage { throw TiebaReadOnlyClientError.emptyContent }
        func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage { throw TiebaReadOnlyClientError.emptyContent }
        func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw TiebaReadOnlyClientError.emptyContent }
        func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage { throw TiebaReadOnlyClientError.emptyContent }
        func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { [] }
        func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage {
            switch request.page {
            case 1: .init(page: 1, threads: firstPageThreads, hasMore: true)
            case 2: .init(page: 2, threads: [firstPageThreads[0], secondThread], hasMore: false)
            default: .init(page: request.page, threads: [], hasMore: false)
            }
        }
    }

    private struct FixtureDetailService: TiebaReadOnlyServing {
        private let forum = TiebaForumInfo(
            id: 1, name: "本机测试吧", category: "", subcategory: "", avatarURL: nil,
            slogan: "", memberCount: 0, postCount: 0, threadCount: 0, hasManagers: false
        )
        private let page = TiebaPageInfo(
            pageSize: 30, currentPage: 1, totalCount: 1, totalPage: 1, hasMore: false, hasPrevious: false
        )

        func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage {
            let thread = TiebaReadOnlyThread(
                id: request.threadID, forumID: 1, forumName: "本机测试吧", title: "UI 测试本机资料帖",
                summary: "固定本机详情样本。", authorName: "本机用户", replyCount: 1,
                viewCount: 1, createdAt: nil, updatedAt: nil, isPinned: false, isGood: false
            )
            let post = TiebaPost(
                id: request.threadID, threadID: request.threadID, floor: 1, authorID: 1,
                authorName: "本机用户", createdAt: nil, fragments: [.text("固定原生详情内容。")], commentCount: 0
            )
            return TiebaPostPage(forum: forum, thread: thread, page: page, posts: [post])
        }

        func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { throw TiebaReadOnlyClientError.emptyContent }
        func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage { throw TiebaReadOnlyClientError.emptyContent }
        func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw TiebaReadOnlyClientError.emptyContent }
        func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage { throw TiebaReadOnlyClientError.emptyContent }
        func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { [] }
        func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage { .init(page: request.page, threads: [], hasMore: false) }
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
