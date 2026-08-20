#if DEBUG
import Foundation

@MainActor
enum UITestingFixture {
    static func makeAppRootView() -> AppRootView {
        if ProcessInfo.processInfo.arguments.contains("-ui-testing-reset-reading-theme") {
            UserDefaults.standard.removeObject(forKey: ReadingThemeStore.storageKey)
        }
        let accountMode = fixtureAccountMode()
        let sample = ThreadSummary(
            id: 20_260_700, forumName: "本机测试吧", title: "UI 测试本机资料帖",
            summary: "固定本机资料样本。", authorName: "本机用户", avatarURL: nil,
            replyCount: 1, agreeCount: 1, createdAt: .now
        )

        let store = InMemoryLocalProfileLibraryStore()
        let library = LocalProfileLibraryModel(store: store)
        let detailService = FixtureDetailService(
            multiPage: ProcessInfo.processInfo.arguments.contains("-ui-testing-detail-multi-page"),
            emptySearch: ProcessInfo.processInfo.arguments.contains("-ui-testing-search-empty"),
            searchFailure: ProcessInfo.processInfo.arguments.contains("-ui-testing-search-failure")
        )
        if !ProcessInfo.processInfo.arguments.contains("-ui-testing-empty-profile") {
            library.recordVisit(sample)
        }
        let accountLogin = fixtureAccountLoginModel(mode: accountMode)
        let accountService = FixtureAuthenticatedAccountService(
            mode: accountMode,
            initialFavorite: ProcessInfo.processInfo.arguments.contains("-ui-testing-empty-profile") ? nil : .init(thread: sample, postID: sample.id, savedAt: .now)
        )
        return AppRootView(
            hotFeedModel: HotFeedModel(service: HotFeedService()),
            recommendedPostFeed: RecommendedPostFeedModel(
                service: RecommendedService(
                    failsFirstInitialRequest: ProcessInfo.processInfo.arguments.contains("-ui-testing-recommendation-transient-failure"),
                    multiPage: ProcessInfo.processInfo.arguments.contains("-ui-testing-recommendation-multi-page"),
                    duplicatePage: ProcessInfo.processInfo.arguments.contains("-ui-testing-recommendation-duplicate-page")
                )
            ),
            library: library,
            detailService: detailService,
            accountLogin: accountLogin,
            accountService: accountService
        )
    }

    private enum FixtureAccountMode: Sendable, Equatable {
        case signedOut
        case restored
        case empty
        case failure
        case expired

        var isAuthenticated: Bool {
            switch self {
            case .restored, .empty, .failure, .expired: true
            case .signedOut: false
            }
        }
    }

    private static func fixtureAccountMode() -> FixtureAccountMode {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-ui-testing-restored-account") { return .restored }
        if arguments.contains("-ui-testing-account-empty") { return .empty }
        if arguments.contains("-ui-testing-account-failure") { return .failure }
        if arguments.contains("-ui-testing-account-expired") { return .expired }
        return .signedOut
    }

    private static func fixtureAccountLoginModel(mode: FixtureAccountMode) -> AccountLoginModel {
        let presentationMode = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("-ui-testing-account-") })
        let result: AccountLoginPresentationResult = switch presentationMode {
        case "-ui-testing-account-needs-verification": .needsUserVerification
        case "-ui-testing-account-cancelled": .cancelled
        default: .candidateSession(.init(materials: ["fixture": "value"]))
        }
        let configuration = presentationMode == "-ui-testing-account-unavailable" ? nil : VerifiedAccountLoginConfiguration(
            officialStartURL: URL(string: "https://login.fixture.invalid")!,
            allowedHTTPSHosts: ["login.fixture.invalid"],
            allowedCookieNames: ["fixture"]
        )!
        let store = InMemoryAccountSessionStore()
        if mode.isAuthenticated {
            store.session = .init(materials: [
                AccountSessionMaterial.bduss: "fixture-bduss",
                AccountSessionMaterial.stoken: "fixture-stoken",
                AccountSessionMaterial.userID: "42",
                AccountSessionMaterial.displayName: "已恢复测试用户",
                AccountSessionMaterial.portrait: "https://example.invalid/avatar.png",
                AccountSessionMaterial.tbs: "fixture-tbs"
            ])
        }
        return AccountLoginModel(
            configuration: configuration,
            presenter: FixtureAccountPresenter(result: result),
            validator: FixtureAccountValidator(),
            store: store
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

    private actor FixtureAuthenticatedAccountServiceState {
        private var followedForumsAttempts = 0
        private var favorites: [AuthenticatedFavoriteThread]

        init(initialFavorite: AuthenticatedFavoriteThread?) {
            favorites = initialFavorite.map { [$0] } ?? []
        }

        func nextFollowedForumsAttempt() -> Int {
            followedForumsAttempts += 1
            return followedForumsAttempts
        }

        func favoritePage(offset: Int, pageSize: Int) -> AuthenticatedFavoriteThreadsPage {
            let page = Array(favorites.dropFirst(offset).prefix(pageSize))
            return .init(offset: offset, threads: page, hasMore: offset + page.count < favorites.count)
        }

        func addFavorite(_ favorite: AuthenticatedFavoriteThread) {
            favorites.removeAll { $0.id == favorite.id }
            favorites.insert(favorite, at: 0)
        }

        func removeFavorite(threadID: Int64) {
            favorites.removeAll { $0.id == threadID }
        }
    }

    private struct FixtureAuthenticatedAccountService: AuthenticatedTiebaServing {
        private let mode: FixtureAccountMode
        private let state: FixtureAuthenticatedAccountServiceState

        init(mode: FixtureAccountMode, initialFavorite: AuthenticatedFavoriteThread?) {
            self.mode = mode
            self.state = FixtureAuthenticatedAccountServiceState(initialFavorite: initialFavorite)
        }

        func fetchCurrentProfile() async throws -> AuthenticatedProfileSummary {
            if mode == .expired { throw AuthenticatedTiebaClientError.expired }
            return .init(userID: "42", displayName: "已恢复测试用户", portraitURL: nil, forumCount: 3, followCount: 2, fanCount: 1)
        }

        func fetchFollowedForums(page: Int, pageSize: Int) async throws -> FollowedForumsPage {
            switch mode {
            case .empty:
                return .init(page: page, forums: [], hasMore: false)
            case .failure:
                if await state.nextFollowedForumsAttempt() == 1 {
                    throw AuthenticatedTiebaClientError.network
                }
            case .expired:
                throw AuthenticatedTiebaClientError.expired
            case .restored, .signedOut:
                break
            }
            return .init(page: page, forums: page == 1 ? [.init(id: 42, name: "已关注测试吧", avatarURL: nil, slogan: "已恢复关注吧", levelName: nil)] : [], hasMore: false)
        }

        func fetchFavoriteThreads(offset: Int, pageSize: Int) async throws -> AuthenticatedFavoriteThreadsPage {
            if mode == .expired { throw AuthenticatedTiebaClientError.expired }
            return await state.favoritePage(offset: offset, pageSize: pageSize)
        }

        func fetchMessages(kind: AuthenticatedMessageKind, page: Int, pageSize: Int) async throws -> AuthenticatedMessagesPage {
            if mode == .expired { throw AuthenticatedTiebaClientError.expired }
            if mode == .empty {
                return .init(page: page, messages: [], hasMore: false)
            }
            let isReply = kind == .replies
            let message = AuthenticatedMessage(
                id: "fixture-\(kind.rawValue)-1",
                senderName: isReply ? "回复测试用户" : "提到测试用户",
                senderAvatarURL: nil,
                content: isReply ? "这是一条回复我的测试消息。" : "这是一条提到我的测试消息。",
                quotedContent: nil,
                forumID: 1,
                forumName: "本机测试吧",
                threadID: 20_260_700,
                postID: 20_260_701,
                threadTitle: "UI 测试本机资料帖",
                createdAt: .now,
                isComment: false
            )
            return .init(page: page, messages: page == 1 ? [message] : [], hasMore: false)
        }

        func addFavorite(threadID: Int64, postID: Int64) async throws {
            if mode == .expired { throw AuthenticatedTiebaClientError.expired }
            let thread = ThreadSummary(
                id: threadID,
                forumName: "本机测试吧",
                title: "UI 测试帖子 \(threadID)",
                summary: "固定收藏样本。",
                authorName: "本机用户",
                avatarURL: nil,
                replyCount: 1,
                agreeCount: 1,
                createdAt: .now
            )
            await state.addFavorite(.init(thread: thread, postID: postID, savedAt: .now))
        }

        func removeFavorite(threadID: Int64, forumID: Int64?) async throws {
            if mode == .expired { throw AuthenticatedTiebaClientError.expired }
            await state.removeFavorite(threadID: threadID)
        }
    }

    private actor RecommendedServiceState {
        private var didFailFirstInitialRequest = false

        func consumeFirstInitialFailure() -> Bool {
            guard !didFailFirstInitialRequest else { return false }
            didFailFirstInitialRequest = true
            return true
        }
    }

    private struct RecommendedService: TiebaReadOnlyServing {
        private let failsFirstInitialRequest: Bool
        private let multiPage: Bool
        private let duplicatePage: Bool
        private let state = RecommendedServiceState()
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
        private let thirdThread = ThreadSummary(id: 20_260_741, forumName: "推荐测试吧", title: "UI 测试推荐帖第三页", summary: "分页固定推荐样本。", authorName: "推荐用户", avatarURL: nil, replyCount: 5, agreeCount: 6, createdAt: .now)
        private let emptyPage = TiebaPageInfo(pageSize: 0, currentPage: 1, totalCount: 0, totalPage: 1, hasMore: false, hasPrevious: false)

        init(failsFirstInitialRequest: Bool = false, multiPage: Bool = false, duplicatePage: Bool = false) {
            self.failsFirstInitialRequest = failsFirstInitialRequest
            self.multiPage = multiPage
            self.duplicatePage = duplicatePage
        }

        func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { throw TiebaReadOnlyClientError.emptyContent }
        func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage { throw TiebaReadOnlyClientError.emptyContent }
        func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage { throw TiebaReadOnlyClientError.emptyContent }
        func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw TiebaReadOnlyClientError.emptyContent }
        func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage { throw TiebaReadOnlyClientError.emptyContent }
        func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { [] }
        func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage {
            if request.page == 1,
               failsFirstInitialRequest,
               await state.consumeFirstInitialFailure() {
                throw TiebaReadOnlyClientError.httpStatus(503)
            }
            switch request.page {
            case 1:
                return TiebaPersonalizedPostPage(page: 1, threads: firstPageThreads, hasMore: true)
            case 2:
                return TiebaPersonalizedPostPage(
                    page: 2,
                    threads: duplicatePage ? [firstPageThreads[0]] : [firstPageThreads[0], secondThread],
                    hasMore: multiPage || duplicatePage
                )
            case 3 where multiPage || duplicatePage:
                return TiebaPersonalizedPostPage(page: 3, threads: [thirdThread], hasMore: false)
            default:
                return TiebaPersonalizedPostPage(page: request.page, threads: [], hasMore: false)
            }
        }
    }

    private struct FixtureDetailService: TiebaReadOnlyServing {
        private let multiPage: Bool
        private let emptySearch: Bool
        private let searchFailure: Bool
        private let forum = TiebaForumInfo(
            id: 1, name: "本机测试吧", category: "", subcategory: "", avatarURL: nil,
            slogan: "", memberCount: 0, postCount: 0, threadCount: 0, hasManagers: false
        )
        private let relatedForum = TiebaForumSearchResult(
            id: 2, name: "本机相关吧", avatarURL: nil, slogan: "固定相关贴吧样本。",
            memberCount: 128, postCount: 64, isExactMatch: false
        )
        private let page = TiebaPageInfo(
            pageSize: 30, currentPage: 1, totalCount: 1, totalPage: 1, hasMore: false, hasPrevious: false
        )

        private let thread = TiebaReadOnlyThread(
            id: 20_260_701, forumID: 1, forumName: "本机测试吧", title: "UI 测试搜索结果",
            summary: "固定搜索结果内容。", authorName: "搜索用户", replyCount: 2,
            viewCount: 10, createdAt: nil, updatedAt: nil, isPinned: false, isGood: false
        )

        init(multiPage: Bool = false, emptySearch: Bool = false, searchFailure: Bool = false) {
            self.multiPage = multiPage
            self.emptySearch = emptySearch
            self.searchFailure = searchFailure
        }

        private func matchesFixtureForumName(_ value: String) -> Bool {
            value == forum.name || value == "fixture"
        }

        func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage {
            let thread = TiebaReadOnlyThread(
                id: request.threadID, forumID: 1, forumName: "本机测试吧", title: "UI 测试本机资料帖",
                summary: "固定本机详情样本。", authorName: "本机用户", replyCount: 1,
                viewCount: 1, createdAt: nil, updatedAt: nil, isPinned: false, isGood: false
            )
            if multiPage {
                let responsePage = request.page == 1
                    ? TiebaPageInfo(pageSize: 12, currentPage: 1, totalCount: 13, totalPage: 2, hasMore: true, hasPrevious: false)
                    : TiebaPageInfo(pageSize: 12, currentPage: 2, totalCount: 13, totalPage: 2, hasMore: false, hasPrevious: true)
                let posts = request.page == 1
                    ? (1...12).map { floor in
                        makePost(
                            threadID: request.threadID,
                            floor: floor,
                            text: "固定原生详情第\(floor)楼，用于验证继续下滑会加载下一页。\(String(repeating: "详情内容 ", count: 4))"
                        )
                    }
                    : [makePost(threadID: request.threadID, floor: 13, text: "固定原生详情第二页内容。")]
                return TiebaPostPage(forum: forum, thread: thread, page: responsePage, posts: posts)
            }

            return TiebaPostPage(
                forum: forum,
                thread: thread,
                page: page,
                posts: [makePost(threadID: request.threadID, floor: 1, text: "固定原生详情内容。")]
            )
        }

        private func makePost(threadID: Int64, floor: Int, text: String) -> TiebaPost {
            TiebaPost(
                id: threadID * 10 + Int64(floor), threadID: threadID, floor: floor, authorID: Int64(floor),
                authorName: "本机用户", createdAt: nil, fragments: [.text(text)], commentCount: 0
            )
        }

        func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo {
            guard matchesFixtureForumName(request.forumName) else { throw TiebaReadOnlyClientError.emptyContent }
            return forum
        }

        func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage {
            guard matchesFixtureForumName(request.forumName) else { throw TiebaReadOnlyClientError.emptyContent }
            return TiebaThreadPage(forum: forum, page: page, threads: [thread])
        }

        func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw TiebaReadOnlyClientError.emptyContent }

        func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage {
            guard matchesFixtureForumName(request.forumName) else { throw TiebaReadOnlyClientError.emptyContent }
            let result = TiebaSearchResult(
                id: 20_260_702,
                threadID: thread.id,
                postID: 20_260_702,
                forumName: forum.name,
                title: thread.title,
                text: "固定搜索结果内容。",
                authorName: "搜索用户",
                isComment: false,
                createdAt: nil
            )
            return TiebaSearchPage(page: page, results: [result])
        }

        func searchForums(_ request: TiebaForumSearchRequest) async throws -> TiebaForumSearchPage {
            if searchFailure { throw TiebaReadOnlyClientError.emptyContent }
            if emptySearch {
                return TiebaForumSearchPage(
                    exactMatch: nil,
                    relatedForums: [],
                    page: TiebaPageInfo(pageSize: request.pageSize, currentPage: request.page, totalCount: 0, totalPage: 1, hasMore: false, hasPrevious: request.page > 1)
                )
            }
            let exactForum = TiebaForumSearchResult(
                id: forum.id,
                name: forum.name,
                avatarURL: forum.avatarURL,
                slogan: "固定搜索贴吧样本。",
                memberCount: 256,
                postCount: 128,
                isExactMatch: true
            )
            return TiebaForumSearchPage(
                exactMatch: exactForum,
                relatedForums: [relatedForum],
                page: TiebaPageInfo(
                    pageSize: request.pageSize,
                    currentPage: request.page,
                    totalCount: 2,
                    totalPage: 1,
                    hasMore: false,
                    hasPrevious: request.page > 1
                )
            )
        }

        func searchThreads(_ request: TiebaThreadSearchRequest) async throws -> TiebaThreadSearchPage {
            if searchFailure { throw TiebaReadOnlyClientError.emptyContent }
            if let forumName = request.forumName,
               !matchesFixtureForumName(forumName) {
                throw TiebaReadOnlyClientError.emptyContent
            }
            if emptySearch {
                return TiebaThreadSearchPage(
                    page: TiebaPageInfo(pageSize: request.pageSize, currentPage: request.page, totalCount: 0, totalPage: 1, hasMore: false, hasPrevious: request.page > 1),
                    results: []
                )
            }
            let result = TiebaThreadSearchResult(
                threadID: thread.id,
                postID: 20_260_702,
                forumID: forum.id,
                forumName: forum.name,
                title: thread.title,
                text: "固定搜索结果内容。",
                authorName: "搜索用户",
                createdAt: nil
            )
            let responsePage = TiebaPageInfo(
                pageSize: request.pageSize,
                currentPage: request.page,
                totalCount: request.page == 1 ? 1 : 0,
                totalPage: 1,
                hasMore: false,
                hasPrevious: request.page > 1
            )
            return TiebaThreadSearchPage(page: responsePage, results: request.page == 1 ? [result] : [])
        }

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
