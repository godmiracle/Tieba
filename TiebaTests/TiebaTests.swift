import Foundation
import Testing
import SwiftUI
import WebKit
@testable import Tieba

@Suite
struct ReadingThemeStoreTests {
    @Test
    func defaultsToLightWhenPreferenceIsMissing() {
        let defaults = makeDefaults()
        let store = ReadingThemeStore(defaults: defaults)

        #expect(store.theme == .light)
        #expect(ReadingTheme.allCases.map(\.title) == ["跟随系统", "护眼浅色", "深色阅读"])
    }

    @Test
    func persistsAndRestoresSelectedTheme() {
        let defaults = makeDefaults()
        let store = ReadingThemeStore(defaults: defaults)

        store.setTheme(.dark)

        #expect(defaults.string(forKey: ReadingThemeStore.storageKey) == ReadingTheme.dark.rawValue)
        #expect(ReadingThemeStore(defaults: defaults).theme == .dark)
    }

    @Test
    func originalImagePreferenceIsOptInAndIndependentOfTheme() {
        let defaults = makeDefaults()
        let store = ReadingThemeStore(defaults: defaults)
        #expect(!store.autoLoadOriginalImages)
        store.setAutoLoadOriginalImages(true)
        store.setTheme(.dark)
        #expect(ReadingThemeStore(defaults: defaults).autoLoadOriginalImages)
        store.setAutoLoadOriginalImages(false)
        #expect(!ReadingThemeStore(defaults: defaults).autoLoadOriginalImages)
        #expect(ReadingThemeStore(defaults: defaults).theme == .dark)
    }

    @Test
    func invalidStoredThemeFallsBackToLight() {
        let defaults = makeDefaults()
        defaults.set("invalid-theme", forKey: ReadingThemeStore.storageKey)

        #expect(ReadingThemeStore(defaults: defaults).theme == .light)
    }

    @Test
    func themesMapToExpectedSystemAppearance() {
        #expect(ReadingTheme.system.preferredColorScheme == nil)
        #expect(ReadingTheme.light.preferredColorScheme == .light)
        #expect(ReadingTheme.dark.preferredColorScheme == .dark)
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "TiebaTests.ReadingTheme.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }
}

@MainActor
@Suite(.serialized)
struct LocalProfileLibraryTests {
    @Test func historySearchAndSelectiveRemovalPersist() {
        let store = InMemoryLocalProfileLibraryStore()
        let library = LocalProfileLibraryModel(store: store)
        library.recordVisit(makeReadOnlyTestThread(id: 1))
        library.recordVisit(makeRecommendedPost(id: 2))
        #expect(library.browsingRecords(matching: " SWIFT ").map(\.id) == [1])
        #expect(library.browsingRecords(matching: "不存在").isEmpty)
        #expect(library.browsingRecords(matching: "").count == 2)
        library.removeBrowsingRecords(ids: [1, 999])
        #expect(LocalProfileLibraryModel(store: store).browsingRecords.map(\.id) == [2])
    }

    @Test
    func visitDeduplicatesCapsHistoryWhenBrowsingIsCleared() {
        let store = InMemoryLocalProfileLibraryStore()
        let library = LocalProfileLibraryModel(store: store, historyLimit: 2)
        let first = makeReadOnlyTestThread(id: 1)
        let second = makeReadOnlyTestThread(id: 2)
        let third = makeReadOnlyTestThread(id: 3)

        library.recordVisit(first)
        library.recordVisit(second)
        library.recordVisit(first)
        library.recordVisit(third)
        #expect(library.browsingRecords.count == 2)
        #expect(Set(library.browsingRecords.map(\.id)).count == 2)
        #expect(library.browsingRecords.contains(where: { $0.id == third.id }))
        library.clearBrowsingRecords()

        #expect(library.browsingRecords.isEmpty)
    }

    @Test
    func clearingBrowsingRecordsPersistsImmediately() {
        let store = InMemoryLocalProfileLibraryStore()
        let library = LocalProfileLibraryModel(store: store)
        let thread = makeReadOnlyTestThread(id: 42)

        library.recordVisit(thread)
        #expect(library.browsingRecords.count == 1)
        library.clearBrowsingRecords()
        #expect(store.loadBrowsingRecords().isEmpty)
    }

    @Test
    func restoredRecordsAreDeduplicatedSortedTrimmedAndWrittenBack() {
        let older = makeReadOnlyTestThread(id: 1)
        let duplicateNewer = makeReadOnlyTestThread(id: 1)
        let newest = makeReadOnlyTestThread(id: 2)
        let store = InMemoryLocalProfileLibraryStore(
            browsing: [
                .init(snapshot: .init(thread: older), lastViewedAt: .init(timeIntervalSince1970: 10)),
                .init(snapshot: .init(thread: duplicateNewer), lastViewedAt: .init(timeIntervalSince1970: 30)),
                .init(snapshot: .init(thread: newest), lastViewedAt: .init(timeIntervalSince1970: 20))
            ],
        )

        let library = LocalProfileLibraryModel(store: store, historyLimit: 1)

        #expect(library.browsingRecords.map(\.id) == [duplicateNewer.id])
        #expect(store.loadBrowsingRecords() == library.browsingRecords)
    }

    @Test
    func corruptedUserDefaultsBrowsingCollectionFallsBackToEmpty() {
        let suiteName = "TiebaTests.LocalProfileLibrary.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(Data("not-json".utf8), forKey: UserDefaultsLocalProfileLibraryStore.Key.browsing)

        let library = LocalProfileLibraryModel(store: UserDefaultsLocalProfileLibraryStore(defaults: defaults))

        #expect(library.browsingRecords.isEmpty)
        #expect(library.isReadOnly)
        let bad = Data("not-json".utf8)
        library.recordVisit(makeReadOnlyTestThread(id: 100))
        library.removeBrowsingRecords(ids: [100])
        library.clearBrowsingRecords()
        #expect(defaults.data(forKey: UserDefaultsLocalProfileLibraryStore.Key.browsing) == bad)
    }

    @Test
    func wrongTypeAndExternalCorruptionAreNotOverwrittenByHistoryManagement() throws {
        let suiteName = "TiebaTests.LocalProfileProtection.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let key = UserDefaultsLocalProfileLibraryStore.Key.browsing
        defaults.set("synthetic-unsupported", forKey: key)
        let store = UserDefaultsLocalProfileLibraryStore(defaults: defaults)
        let library = LocalProfileLibraryModel(store: store)
        #expect(library.isReadOnly)
        library.clearBrowsingRecords()
        #expect(defaults.string(forKey: key) == "synthetic-unsupported")
        // An explicit, externally restored readable snapshot can be re-read.
        defaults.removeObject(forKey: key)
        library.reloadBrowsingRecords()
        #expect(!library.isReadOnly)
        library.recordVisit(makeReadOnlyTestThread(id: 100))
        #expect(library.browsingRecords.map(\.id) == [100])
        let bad = Data("future-schema".utf8)
        defaults.set(bad, forKey: key)
        library.recordVisit(makeReadOnlyTestThread(id: 101))
        #expect(library.isReadOnly)
        #expect(library.browsingRecords.map(\.id) == [100])
        library.clearBrowsingRecords()
        #expect(defaults.data(forKey: key) == bad)
    }

    @Test
    func nativeDetailOnlyConsumesLoadedOrEmptyOnceAndBrowsingDoesNotWriteNetwork() async {
        let summary = makeReadOnlyTestThread(id: 100)
        let store = InMemoryLocalProfileLibraryStore()
        let library = LocalProfileLibraryModel(store: store)
        let fixture = MockTiebaReadOnlyService.fixture()
        let readOnlyService = CountingDetailService(page: fixture.postPage)
        let loaded = NativeThreadDetailModel(thread: summary, service: readOnlyService)
        await loaded.loadIfNeeded()
        if let visited = loaded.consumeSuccessfulVisit() { library.recordVisit(visited) }
        #expect(loaded.consumeSuccessfulVisit() == nil)
        #expect(library.browsingRecords.map(\.id) == [summary.id])

        var emptyService = MockTiebaReadOnlyService.fixture()
        emptyService.postPage = TiebaPostPage(
            forum: emptyService.postPage.forum,
            thread: emptyService.postPage.thread,
            page: emptyService.postPage.page,
            posts: []
        )
        let empty = NativeThreadDetailModel(thread: summary, service: emptyService)
        await empty.loadIfNeeded()
        #expect(empty.state == .empty)
        #expect(empty.consumeSuccessfulVisit() == summary)
        #expect(empty.consumeSuccessfulVisit() == nil)

        var unavailableService = MockTiebaReadOnlyService.fixture()
        unavailableService.error = TestError.offline
        let failed = NativeThreadDetailModel(thread: summary, service: unavailableService)
        await failed.loadIfNeeded()
        #expect(failed.consumeSuccessfulVisit() == nil)

        #expect(library.browsingRecords.map(\.id) == [summary.id])
        #expect(readOnlyService.postRequestCount == 1)
    }
}

@MainActor
@Suite(.serialized)
struct RecommendedForumListModelTests {
    @Test
    func loadsAnonymousForumRecommendations() async {
        var service = MockTiebaReadOnlyService.fixture()
        let forum = TiebaRecommendedForum(
            id: 42,
            name: "Swift",
            avatarURL: URL(string: "https://example.com/swift.jpg"),
            slogan: "Swift 开发者交流",
            memberCount: 100,
            postCount: 200,
            sectionTitle: "推荐贴吧"
        )
        service.forumRecommendations = [forum]
        let model = RecommendedForumListModel(service: service)

        await model.loadIfNeeded()

        #expect(model.state == .loaded)
        #expect(model.forums == [forum])
    }

    @Test
    func recommendedForumFailureDoesNotChangeAnIndependentHotFeed() async {
        let topic = HotTopic(
            id: "topic-1",
            title: "热门话题",
            summary: "摘要",
            imageURL: nil,
            discussionCount: 100,
            rank: 1
        )
        let thread = ThreadSummary(
            id: 42,
            forumName: "测试",
            title: "帖子 42",
            summary: "摘要",
            authorName: "用户",
            avatarURL: nil,
            replyCount: 10,
            agreeCount: 5,
            createdAt: .init(timeIntervalSince1970: 1_700_000_000)
        )
        let hotFeed = HotFeedModel(
            service: MockHotFeedService(topics: [topic], threads: [topic.id: [thread]])
        )
        var recommendationService = MockTiebaReadOnlyService.fixture()
        recommendationService.error = TestError.offline
        let recommendations = RecommendedForumListModel(service: recommendationService)

        await hotFeed.loadIfNeeded()
        await recommendations.loadIfNeeded()

        #expect(hotFeed.state == .loaded)
        #expect(hotFeed.threads == [thread])
        #expect(recommendations.state == .failed("推荐内容加载失败，请稍后重试。"))
    }
}

@MainActor
@Suite(.serialized)
struct RecommendedPostFeedModelTests {
    @Test
    func initialLoadRetriesOnceAfterTransientFailure() async {
        let thread = makeRecommendedPost(id: 10)
        let service = PersonalizedPageService(
            pages: [1: .init(page: 1, threads: [thread], hasMore: false)]
        )
        service.transientFailures = 1
        let model = RecommendedPostFeedModel(service: service)

        await model.loadIfNeeded()

        #expect(model.state == .loaded)
        #expect(model.threads == [thread])
        #expect(service.requests == [
            .init(loadType: 1, page: 1),
            .init(loadType: 1, page: 1)
        ])
    }

    @Test
    func refreshReplacesAndPaginationDeduplicatesWithoutLosingExistingPostsOnAppendFailure() async {
        let first = makeRecommendedPost(id: 1)
        let duplicate = makeRecommendedPost(id: 1)
        let second = makeRecommendedPost(id: 2)
        let replacement = makeRecommendedPost(id: 3)
        let service = PersonalizedPageService(
            pages: [
                1: .init(page: 1, threads: [first], hasMore: true),
                2: .init(page: 2, threads: [duplicate, second], hasMore: true)
            ]
        )
        let model = RecommendedPostFeedModel(service: service)

        await model.loadIfNeeded()
        await model.loadMore()

        #expect(model.threads.map(\.id) == [1, 2])
        #expect(service.requests == [.init(loadType: 1, page: 1), .init(loadType: 2, page: 2)])

        service.pages[1] = .init(page: 1, threads: [replacement], hasMore: true)
        await model.refresh()
        #expect(model.threads.map(\.id) == [3])

        service.errorPages = [2]
        await model.loadMore()
        #expect(model.threads.map(\.id) == [3])
        #expect(model.appendError != nil)

        await model.loadMore()
        #expect(service.requests == [
            .init(loadType: 1, page: 1),
            .init(loadType: 2, page: 2),
            .init(loadType: 1, page: 1),
            .init(loadType: 2, page: 2)
        ])

        service.errorPages = []
        service.pages[2] = .init(page: 2, threads: [second], hasMore: false)
        await model.retry()
        #expect(service.requests.last == .init(loadType: 2, page: 2))
        #expect(model.threads.map(\.id) == [3, 2])
        #expect(!model.hasMore)

        await model.loadMore()
        #expect(service.requests.count == 5)
    }

    @Test
    func refreshSupersedesAnInFlightAppend() async {
        let first = makeRecommendedPost(id: 1)
        let second = makeRecommendedPost(id: 2)
        let refreshed = makeRecommendedPost(id: 3)
        let service = PersonalizedPageService(
            pages: [
                1: .init(page: 1, threads: [first], hasMore: true),
                2: .init(page: 2, threads: [second], hasMore: false)
            ]
        )
        let model = RecommendedPostFeedModel(service: service)

        await model.loadIfNeeded()
        service.suspend(page: 2)
        let append = Task { await model.loadMore() }
        await service.waitForRequest(page: 2)

        service.pages[1] = .init(page: 1, threads: [refreshed], hasMore: false)
        await model.refresh()
        #expect(service.requests == [
            .init(loadType: 1, page: 1),
            .init(loadType: 2, page: 2),
            .init(loadType: 1, page: 1)
        ])
        #expect(model.threads.map(\.id) == [3])

        service.resume(page: 2)
        await append.value
        #expect(model.threads.map(\.id) == [3])
    }

    @Test
    func paginationContinuesPastDuplicateOnlyPage() async {
        let first = makeRecommendedPost(id: 1)
        let second = makeRecommendedPost(id: 2)
        let service = PersonalizedPageService(
            pages: [
                1: .init(page: 1, threads: [first], hasMore: true),
                2: .init(page: 2, threads: [first], hasMore: true),
                3: .init(page: 3, threads: [second], hasMore: false)
            ]
        )
        let model = RecommendedPostFeedModel(service: service)

        await model.loadIfNeeded()
        await model.loadMore()

        #expect(service.requests == [
            .init(loadType: 1, page: 1),
            .init(loadType: 2, page: 2),
            .init(loadType: 2, page: 3)
        ])
        #expect(model.threads.map(\.id) == [1, 2])
        #expect(!model.hasMore)
    }
}

@Suite
struct AccountGatedTabTests {
    @Test(arguments: [
        (AccountGatedTab.following, "登录后可查看已关注贴吧的新帖。", "account-gate-following"),
        (AccountGatedTab.messages, "登录后可查看回复我的和提到我的消息。", "account-gate-messages"),
        (AccountGatedTab.profile, "登录后可管理关注吧、粉丝、会贴或个人内容、收藏和浏览记录。", "account-gate-profile")
    ])
    func accountTabsDescribeOnlyTheirFutureAuthenticatedCapabilities(
        _ tab: AccountGatedTab,
        message: String,
        identifier: String
    ) {
        #expect(tab.message == message)
        #expect(tab.accessibilityIdentifier == identifier)
    }
}

@MainActor
struct HomeChannelSwipePolicyTests {
    @Test func onlyHorizontalDominantOneStepNonWrappingNavigation() {
        #expect(HomeChannelSwipePolicy.startsHorizontally(CGPoint(x: -90, y: 10)))
        #expect(!HomeChannelSwipePolicy.startsHorizontally(CGPoint(x: 30, y: 70)))
        #expect(!HomeChannelSwipePolicy.startsHorizontally(CGPoint(x: 15, y: 0)))
        #expect(HomeChannelSwipePolicy.direction(translation: CGPoint(x: -80, y: 10)) == .next)
        #expect(HomeChannelSwipePolicy.direction(translation: CGPoint(x: 80, y: -10)) == .previous)
        #expect(HomeChannelSwipePolicy.direction(translation: CGPoint(x: 63, y: 0)) == nil)
        #expect(HomeChannelSwipePolicy.direction(translation: CGPoint(x: 100, y: 85)) == nil)
        #expect(HomeChannelSwipePolicy.direction(translation: CGPoint(x: 0, y: 250)) == nil)
        #expect(HomeChannelSwipePolicy.adjacent(.recommendation, direction: .next) == .hot)
        #expect(HomeChannelSwipePolicy.adjacent(.hot, direction: .previous) == .recommendation)
        #expect(HomeChannelSwipePolicy.adjacent(.recommendation, direction: .previous) == nil)
        #expect(HomeChannelSwipePolicy.adjacent(.hot, direction: .next) == nil)
    }
}

@MainActor
@Suite(.serialized)
struct HotFeedModelTests {
    @Test
    func initialLoadSelectsFirstTopicAndLoadsThreads() async {
        let topic = HotTopic(
            id: "topic-1",
            title: "热门话题",
            summary: "摘要",
            imageURL: nil,
            discussionCount: 100,
            rank: 1
        )
        let thread = makeThread(id: 42)
        let service = MockHotFeedService(topics: [topic], threads: [topic.id: [thread]])
        let model = HotFeedModel(service: service)

        await model.loadIfNeeded()

        #expect(model.state == .loaded)
        #expect(model.selectedTopicID == topic.id)
        #expect(model.threads == [thread])
    }

    @Test
    func selectingTopicReplacesCurrentThreads() async {
        let first = makeTopic(id: "first", rank: 1)
        let second = makeTopic(id: "second", rank: 2)
        let firstThread = makeThread(id: 1)
        let secondThread = makeThread(id: 2)
        let service = MockHotFeedService(
            topics: [first, second],
            threads: [first.id: [firstThread], second.id: [secondThread]]
        )
        let model = HotFeedModel(service: service)

        await model.loadIfNeeded()
        await model.selectTopic(second)

        #expect(model.selectedTopicID == second.id)
        #expect(model.threads == [secondThread])
    }

    @Test
    func refreshFailurePreservesExistingThreads() async {
        let topic = makeTopic(id: "topic", rank: 1)
        let thread = makeThread(id: 7)
        let service = MockHotFeedService(topics: [topic], threads: [topic.id: [thread]])
        let model = HotFeedModel(service: service)
        await model.loadIfNeeded()
        service.error = TestError.offline

        await model.refresh()

        #expect(model.state == .loaded)
        #expect(model.threads == [thread])
    }

    @Test
    func refreshReplacesContentWhenLatestTopicsAreAvailable() async {
        let firstTopic = makeTopic(id: "first", rank: 1)
        let secondTopic = makeTopic(id: "second", rank: 2)
        let firstThread = makeThread(id: 1)
        let secondThread = makeThread(id: 2)
        let service = MockHotFeedService(
            topics: [firstTopic],
            threads: [firstTopic.id: [firstThread]]
        )
        let model = HotFeedModel(service: service)
        await model.loadIfNeeded()

        service.topics = [secondTopic]
        service.threads = [secondTopic.id: [secondThread]]
        await model.refresh()

        #expect(model.topics == [secondTopic])
        #expect(model.selectedTopicID == secondTopic.id)
        #expect(model.threads == [secondThread])
        #expect(model.state == .loaded)
    }

    @Test
    func hotFeedDecodesRealShapesAndIsolatesBadEntries() async throws {
        let fixtureData = try hotTopicsFixtureData()
        let fixtureTopics = try await fetchFixtureTopics(fixtureData)

        #expect(fixtureTopics.map(\.id) == ["topic-101", "topic-102"])
        #expect(fixtureTopics[0].imageURL?.scheme == "https")
        #expect(fixtureTopics[1].imageURL == nil)
        #expect(fixtureTopics[1].summary == "2026")
        #expect(fixtureTopics[1].discussionCount == 42)
        #expect(fixtureTopics[1].rank == 2)

        let oneBadEntry = Data("""
        {"no":0,"error":"","data":{"list":{"ret":[
          {"mul_id":42,"mul_name":"损坏的身份字段"},
          {"mul_id":"usable","mul_name":"仍可浏览","topic_info":{"real_discuss_num":"7"}}
        ]}}}
        """.utf8)
        let recoveredTopics = try await fetchFixtureTopics(oneBadEntry)
        #expect(recoveredTopics.map(\.id) == ["usable"])
        #expect(recoveredTopics[0].discussionCount == 7)

        let allBroken = Data("""
        {"no":0,"error":"","data":{"list":{"ret":[
          {"mul_id":null,"mul_name":"缺少 ID"},
          {"mul_id":"","mul_name":"空 ID"},
          {"mul_id":"missing-name"}
        ]}}}
        """.utf8)
        do {
            _ = try await fetchFixtureTopics(allBroken)
            Issue.record("全量不可恢复的话题不应被当作成功")
        } catch let error as TiebaAPIError {
            #expect(error == .invalidResponse)
        }

        let businessFailure = Data("""
        {"no":1,"error":"服务端拒绝","data":{"list":{"ret":[]}}}
        """.utf8)
        do {
            _ = try await fetchFixtureTopics(businessFailure)
            Issue.record("顶层业务失败不应被元素级容错吞掉")
        } catch let error as TiebaAPIError {
            #expect(error == .server("服务端拒绝"))
        }

        let threadFixtureData = try hotThreadsFixtureData()
        let fixtureThreads = try await fetchFixtureThreads(threadFixtureData)
        #expect(fixtureThreads.map(\.id) == [10_898_627_953, 10_871_371_688])
        #expect(fixtureThreads[0].agreeCount == 25)
        #expect(fixtureThreads[1].agreeCount == 0)
        #expect(fixtureThreads[1].replyCount == 5)
        #expect(fixtureThreads[1].avatarURL == nil)

        let allBrokenThreads = Data("""
        {"no":1,"error":"","data":{"thread_list":[
          {"thread_id":null,"title":"缺少 ID"},
          {"thread_id":"invalid","title":"无效 ID"}
        ]}}
        """.utf8)
        do {
            _ = try await fetchFixtureThreads(allBrokenThreads)
            Issue.record("全量不可恢复的帖子不应被当作成功")
        } catch let error as TiebaAPIError {
            #expect(error == .invalidResponse)
        }
    }

    @Test
    func hotFeedClassifiesNonJSONPayloadWithoutExposingItsBody() async {
        let verificationPage = Data("<html><body>verification</body></html>".utf8)

        do {
            _ = try await fetchFixtureTopics(
                verificationPage,
                contentType: "text/html; charset=utf-8"
            )
            Issue.record("HTML 验证页不应被当作热门 JSON")
        } catch let error as TiebaAPIError {
            #expect(error == .unexpectedPayload(statusCode: 200, contentKind: .html, byteCount: verificationPage.count))
            #expect(error.diagnosticSummary == "HTTP 200 · HTML · \(verificationPage.count) B")
            #expect(!(error.errorDescription ?? "").contains("verification"))
        } catch {
            Issue.record("HTML 验证页返回了意外错误：\(error)")
        }
    }

    @Test
    func threadBuildsHTTPSWebURL() {
        let thread = makeThread(id: 123456)

        #expect(thread.webURL.absoluteString == "https://tieba.baidu.com/p/123456?see_lz=0")
    }

    @Test
    func webReaderAcceptsAThreadSummaryURL() {
        let thread = makeThread(id: 123456)

        #expect(ThreadNavigationPolicy.isAllowedThreadURL(thread.webURL))
    }

    @Test(arguments: [
        "baidutieba://open?tid=123456",
        "itms-apps://itunes.apple.com/app/id123456",
        "https://apps.apple.com/app/id123456",
        "http://tieba.baidu.com/p/123456",
        "https://tieba.baidu.com/f?kw=test",
        "https://c.tieba.baidu.com/p/123456",
        "https://tieba.baidu.com/p/not-a-number"
    ])
    func webReaderRejectsUnsafeOrNonThreadURLs(_ rawURL: String) {
        #expect(!ThreadNavigationPolicy.isAllowedThreadURL(URL(string: rawURL)!))
    }

    @Test
    func webReadingRulesOnlyTargetAdvertisingAndAnalyticsResources() {
        let rules = ThreadWebReadingConfiguration.contentRuleJSON

        #expect(rules.contains("hm\\\\.baidu"))
        #expect(rules.contains("tongji\\\\.baidu"))
        #expect(rules.contains("cpro\\\\.baidu"))
        #expect(rules.contains("pos\\\\.baidu"))
        #expect(!rules.contains("tieba.baidu.com"))
        #expect(!rules.contains("tiebapic.baidu.com"))
        #expect(!rules.contains("document\""))
    }

    @Test
    func webReadingRulesCompileInWebKit() async {
        let result: Result<WKContentRuleList, Error> = await withCheckedContinuation { continuation in
            ThreadWebReadingConfiguration.contentRuleList { list, error in
                if let list {
                    continuation.resume(returning: .success(list))
                } else {
                    continuation.resume(returning: .failure(error ?? ThreadWebRuleCompilationError.unknown))
                }
            }
        }

        switch result {
        case .success:
            break
        case .failure(let error):
            Issue.record("WKContentRuleList 编译失败：\(error.localizedDescription)")
        }
    }

    @Test
    func webReadingScriptIsDocumentEndMainFrameOnlyAndIdempotent() {
        let script = ThreadWebReadingConfiguration.makeReaderScript()

        #expect(script.injectionTime == .atDocumentEnd)
        #expect(script.isForMainFrameOnly)
        #expect(ThreadWebReadingConfiguration.readerScriptSource.contains("tieba-reader-style-v1"))
        #expect(ThreadWebReadingConfiguration.readerScriptSource.contains("getElementById"))
        #expect(!ThreadWebReadingConfiguration.readerScriptSource.localizedCaseInsensitiveContains("fetch("))
        #expect(!ThreadWebReadingConfiguration.readerScriptSource.localizedCaseInsensitiveContains("xmlhttprequest"))
        #expect(!ThreadWebReadingConfiguration.readerScriptSource.localizedCaseInsensitiveContains("cookie"))
        #expect(!ThreadWebReadingConfiguration.readerScriptSource.localizedCaseInsensitiveContains(".click("))
    }

    @Test
    func webReadingPageSignalsKeepUnknownOpenButRestrictKnownRestrictedPage() {
        #expect(ThreadWebPageSignal.fromJavaScriptResult("reader") == .reader)
        #expect(ThreadWebPageSignal.fromJavaScriptResult("restricted") == .restricted)
        #expect(ThreadWebPageSignal.fromJavaScriptResult("anything else") == .unknown)
        #expect(ThreadWebPageSignal.fromJavaScriptResult(nil) == .unknown)
    }

    @Test
    func navigationPolicyAllowsTiebaHTTPSInCurrentWindow() {
        let url = URL(string: "https://tieba.baidu.com/p/123456?see_lz=0")

        #expect(
            ThreadNavigationPolicy.decision(for: url, opensNewWindow: false)
                == .allowInCurrentWindow
        )
    }

    @Test
    func navigationPolicyMovesAllowedNewWindowIntoCurrentReader() {
        let url = URL(string: "https://c.tieba.baidu.com/p/123456")

        #expect(
            ThreadNavigationPolicy.decision(for: url, opensNewWindow: true)
                == .loadInCurrentWindow
        )
    }

    @Test(arguments: [
        "baidutieba://open?tid=123456",
        "itms-apps://itunes.apple.com/app/id123456",
        "https://apps.apple.com/app/id123456",
        "http://tieba.baidu.com/p/123456",
        "https://example.com/download"
    ])
    func navigationPolicyBlocksExternalAppAndNonTiebaURLs(_ rawURL: String) {
        #expect(
            ThreadNavigationPolicy.decision(
                for: URL(string: rawURL),
                opensNewWindow: false
            ) == .block
        )
    }

    @Test
    func navigationPolicyBlocksDownloadsEvenFromTieba() {
        let url = URL(string: "https://tieba.baidu.com/download/file")

        #expect(
            ThreadNavigationPolicy.decision(
                for: url,
                opensNewWindow: false,
                isDownload: true
            ) == .block
        )
    }

    @Test(arguments: [
        "打开百度贴吧 App 查看完整内容",
        "请在 App 内打开，立即下载百度贴吧",
        "Open Baidu Tieba to continue in app",
        "Download the app to view this thread"
    ])
    func pageContentPolicyRestrictsAppDownloadGuidance(_ visibleText: String) {
        #expect(ThreadPageContentPolicy.decision(for: visibleText) == .restricted)
    }

    @Test
    func pageContentPolicyKeepsPostsThatMentionTheAppAlongsideReadableContent() {
        let visibleText = """
        这个帖子讨论了移动端体验。有人提到可以打开百度贴吧 App 对比通知行为，
        但这里还有完整的正文、问题背景、不同机型的复现步骤和多个用户的回复。
        阅读器应继续显示这些帖子内容，而不是把普通讨论误判为下载引导页面。
        """

        #expect(ThreadPageContentPolicy.decision(for: visibleText) == .readable)
    }

    @Test
    func pageContentPolicyKeepsShortPostsThatDiscussOpeningTheAppReadable() {
        let visibleText = "我觉得打开百度贴吧 App 后，广告反而更多。"

        #expect(ThreadPageContentPolicy.decision(for: visibleText) == .readable)
    }

    @Test
    func pageContentPolicyRestrictsEmptyPagesButKeepsUnknownEvaluationFailuresOpen() {
        #expect(ThreadPageContentPolicy.decision(for: "  \n\t ") == .restricted)
        #expect(ThreadPageContentPolicy.decision(for: nil) == .unknown)
    }

    @Test
    func pageContentPolicyKeepsOrdinaryShortPostsReadable() {
        #expect(ThreadPageContentPolicy.decision(for: "今天的热门话题挺有意思。") == .readable)
    }

    @Test
    func contentExtractorBuildsNativeDetailAndDropsUnsafeImages() throws {
        let fixture = """
        {"title":"原生标题","floors":[
          {"id":"100","authorName":"楼主","timestamp":"2026-07-27","floorLabel":"1楼","body":"  第一段\\n正文  ","imageURLs":["https://tiebapic.baidu.com/a.jpg","http://tieba.baidu.com/insecure.jpg","https://example.com/unsafe.jpg"]},
          {"id":"101","authorName":"回复者","timestamp":null,"floorLabel":"2楼","body":"第二段正文","imageURLs":[]}
        ]}
        """

        let detail = try ThreadContentExtractor.detail(from: fixture, fallbackTitle: "摘要标题")

        #expect(detail.title == "原生标题")
        #expect(detail.floors.count == 2)
        #expect(detail.floors[0].body == "第一段 正文")
        #expect(detail.floors[0].imageURLs.map(\.host) == ["tiebapic.baidu.com"])
    }

    @Test(arguments: [
        "{\"title\":\"无内容\",\"floors\":[]}",
        "{\"title\":\"无内容\",\"floors\":[{\"id\":\"1\",\"body\":\" \",\"imageURLs\":[]}] }"
    ])
    func contentExtractorRejectsEmptyPublicContent(_ fixture: String) {
        #expect(throws: ThreadContentExtractionError.noReadableFloors) {
            try ThreadContentExtractor.detail(from: fixture, fallbackTitle: "摘要标题")
        }
    }

    @Test
    func contentExtractorRejectsMalformedJSON() {
        #expect(throws: ThreadContentExtractionError.invalidPayload) {
            try ThreadContentExtractor.detail(from: "not-json", fallbackTitle: "摘要标题")
        }
    }

    @Test(arguments: [
        "https://tieba.baidu.com/image.jpg",
        "https://tiebapic.baidu.com/image.jpg",
        "https://img.baidu.com/image.jpg"
    ])
    func contentExtractorAllowsHTTPSBaiduMedia(_ rawURL: String) {
        #expect(ThreadContentExtractor.isAllowedImageURL(URL(string: rawURL)!))
    }

    @Test(arguments: [
        "http://tiebapic.baidu.com/image.jpg",
        "https://example.com/image.jpg",
        "baidutieba://image"
    ])
    func contentExtractorBlocksUnsafeMedia(_ rawURL: String) {
        #expect(!ThreadContentExtractor.isAllowedImageURL(URL(string: rawURL)!))
    }

    @Test
    func contentExtractionScriptParsesAnonymousDOMFixture() async throws {
        let webView = WKWebView(frame: .zero)
        let navigation = FixtureNavigationDelegate()
        webView.navigationDelegate = navigation
        webView.loadHTMLString(try fixtureHTML(), baseURL: URL(string: "https://tieba.baidu.com/p/fixture")!)
        try await navigation.waitForFinish()

        let rawJSON = try #require(
            try await webView.evaluateJavaScript(ThreadContentExtractor.script) as? String
        )
        let detail = try ThreadContentExtractor.detail(from: rawJSON, fallbackTitle: "摘要标题")

        #expect(detail.title == "匿名化帖子标题")
        #expect(detail.floors.map(\.id) == ["10001", "10002"])
        #expect(detail.floors.map(\.authorName) == ["匿名楼主", "匿名回复者"])
        #expect(detail.floors.map(\.floorLabel) == ["1楼", "2楼"])
        #expect(detail.floors.map(\.timestamp) == ["2026-07-27", "2026-07-28"])
        #expect(detail.floors.map(\.body) == ["第一段匿名正文。", "第二段匿名正文。"])
        #expect(
            detail.floors[0].imageURLs.map(\.absoluteString) == [
                "https://tiebapic.baidu.com/fixture/first.jpg",
                "https://tb.himg.baidu.com/fixture/second.jpg"
            ]
        )
    }

#if DEBUG
    @Test
    func DOMDiagnosticKeepsOnlyStructuralStatistics() async throws {
        let webView = WKWebView(frame: .zero)
        let navigation = FixtureNavigationDelegate()
        webView.navigationDelegate = navigation
        webView.loadHTMLString(try fixtureHTML(), baseURL: URL(string: "https://tieba.baidu.com/p/fixture")!)
        try await navigation.waitForFinish()

        let rawJSON = try #require(
            try await webView.evaluateJavaScript(ThreadContentExtractor.diagnosticScript) as? String
        )
        let diagnostic = try ThreadContentExtractor.diagnostic(from: rawJSON)
        let summary = diagnostic.redactedSummary

        #expect(diagnostic.documentTemplate == "https://tieba.baidu.com/p/:thread-id")
        #expect((diagnostic.selectorCounts["legacyFloor"] ?? 0) >= 2)
        #expect((diagnostic.selectorCounts["legacyContent"] ?? 0) >= 2)
        #expect(diagnostic.titleLength > 0)
        #expect(diagnostic.bodyTextLength > 0)
        #expect(!summary.contains("第一段匿名正文"))
        #expect(!summary.contains("匿名楼主"))
        #expect(!summary.contains("fixture/first.jpg"))
        #expect(!summary.localizedCaseInsensitiveContains("cookie"))
        #expect(!summary.localizedCaseInsensitiveContains("<html"))
    }
#endif

    private func fixtureHTML() throws -> String {
        let fixtureURL = try #require(
            Bundle(for: FixtureBundleMarker.self).url(
                forResource: "ThreadContentFixture",
                withExtension: "html"
            )
        )
        return try String(contentsOf: fixtureURL, encoding: .utf8)
    }

    private func hotTopicsFixtureData() throws -> Data {
        let fixtureURL = try #require(
            Bundle(for: FixtureBundleMarker.self).url(
                forResource: "HotTopicsFixture",
                withExtension: "json"
            )
        )
        return try Data(contentsOf: fixtureURL)
    }

    private func hotThreadsFixtureData() throws -> Data {
        let fixtureURL = try #require(
            Bundle(for: FixtureBundleMarker.self).url(
                forResource: "HotThreadsFixture",
                withExtension: "json"
            )
        )
        return try Data(contentsOf: fixtureURL)
    }

    private func fetchFixtureTopics(
        _ data: Data,
        contentType: String = "application/json"
    ) async throws -> [HotTopic] {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        FixtureURLProtocol.register(
            data,
            headers: ["Content-Type": contentType],
            for: URL(string: "https://tieba.baidu.com/mo/q/hotMessage/list?fr=newwise")!
        )
        let client = TiebaAPIClient(session: URLSession(configuration: configuration))
        return try await client.fetchTopics()
    }

    private func fetchFixtureThreads(_ data: Data) async throws -> [ThreadSummary] {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        let topic = makeTopic(id: "fixture-topic", rank: 1)
        FixtureURLProtocol.register(
            data,
            headers: ["Content-Type": "application/json"],
            for: URL(string: "https://tieba.baidu.com/mo/q/hotMessage/thread?topic_id=fixture-topic&topic_name=%E8%AF%9D%E9%A2%98%201&yuren_rand=&pmy_topic_ext=&page=1&num=30&forum_id=")!
        )
        let client = TiebaAPIClient(session: URLSession(configuration: configuration))
        return try await client.fetchThreads(topic: topic, page: 1)
    }

    private func makeTopic(id: String, rank: Int) -> HotTopic {
        HotTopic(
            id: id,
            title: "话题 \(rank)",
            summary: "",
            imageURL: nil,
            discussionCount: rank * 100,
            rank: rank
        )
    }

    private func makeThread(id: Int64) -> ThreadSummary {
        ThreadSummary(
            id: id,
            forumName: "测试",
            title: "帖子 \(id)",
            summary: "摘要",
            authorName: "用户",
            avatarURL: nil,
            replyCount: 10,
            agreeCount: 5,
            createdAt: .init(timeIntervalSince1970: 1_700_000_000)
        )
    }
}

@MainActor
private final class MockHotFeedService: HotFeedServing, @unchecked Sendable {
    var topics: [HotTopic]
    var threads: [HotTopic.ID: [ThreadSummary]]
    var error: Error?

    init(topics: [HotTopic], threads: [HotTopic.ID: [ThreadSummary]]) {
        self.topics = topics
        self.threads = threads
    }

    func fetchTopics() async throws -> [HotTopic] {
        if let error { throw error }
        return topics
    }

    func fetchThreads(topic: HotTopic, page: Int) async throws -> [ThreadSummary] {
        if let error { throw error }
        return threads[topic.id, default: []]
    }
}

private enum TestError: Error {
    case offline
}

private func makeReadOnlyTestThread(id: Int64) -> ThreadSummary {
    ThreadSummary(
        id: id,
        forumName: "swift",
        title: "摘要标题",
        summary: "",
        authorName: "楼主",
        avatarURL: nil,
        replyCount: 0,
        agreeCount: 0,
        createdAt: .now
    )
}

private func makeRecommendedPost(id: Int64) -> ThreadSummary {
    ThreadSummary(
        id: id,
        forumName: "推荐吧",
        title: "推荐帖子 \(id)",
        summary: "摘要 \(id)",
        authorName: "推荐用户",
        avatarURL: nil,
        replyCount: 0,
        agreeCount: 0,
        createdAt: .now
    )
}

@MainActor
private final class PersonalizedPageService: TiebaReadOnlyServing, @unchecked Sendable {
    var pages: [Int: TiebaPersonalizedPostPage]
    var errorPages = Set<Int>()
    var transientFailures = 0
    private(set) var requests: [PersonalizedPostPageRequest] = []
    private var suspendedPages = Set<Int>()
    private var requestWaiters: [Int: [CheckedContinuation<Void, Never>]] = [:]
    private var pageContinuations: [Int: CheckedContinuation<TiebaPersonalizedPostPage, Error>] = [:]

    init(pages: [Int: TiebaPersonalizedPostPage]) { self.pages = pages }

    func suspend(page: Int) { suspendedPages.insert(page) }

    func waitForRequest(page: Int) async {
        guard !requests.contains(where: { $0.page == page }) else { return }
        await withCheckedContinuation { continuation in
            requestWaiters[page, default: []].append(continuation)
        }
    }

    func resume(page: Int) {
        suspendedPages.remove(page)
        pageContinuations.removeValue(forKey: page)?.resume(
            returning: pages[page] ?? .init(page: page, threads: [], hasMore: false)
        )
    }

    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage {
        requests.append(request)
        requestWaiters.removeValue(forKey: request.page)?.forEach { $0.resume() }
        if transientFailures > 0 {
            transientFailures -= 1
            throw TestError.offline
        }
        if errorPages.contains(request.page) { throw TestError.offline }
        if suspendedPages.contains(request.page) {
            return try await withCheckedThrowingContinuation { continuation in
                pageContinuations[request.page] = continuation
            }
        }
        return pages[request.page] ?? .init(page: request.page, threads: [], hasMore: false)
    }

    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { throw TestError.offline }
    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage { throw TestError.offline }
    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage { throw TestError.offline }
    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw TestError.offline }
    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage { throw TestError.offline }
    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { throw TestError.offline }
}

@MainActor
@Suite(.serialized)
struct TiebaReadOnlyServiceTests {
    @Test
    func nativeThreadDetailLoadsAnonymousPostsWithoutWebReaderFallback() async {
        let summary = makeReadOnlyTestThread(id: 100)
        let model = NativeThreadDetailModel(
            thread: summary,
            service: MockTiebaReadOnlyService.fixture()
        )

        await model.loadIfNeeded()

        #expect(model.state == .loaded)
        #expect(model.title == "主题标题")
        #expect(model.posts.map(\.plainText) == ["楼层正文"])
    }

    @Test
    func nativeThreadDetailRetainsNoContentWhenRefreshFails() async {
        let summary = makeReadOnlyTestThread(id: 100)
        var service = MockTiebaReadOnlyService.fixture()
        service.error = TestError.offline
        let model = NativeThreadDetailModel(thread: summary, service: service)

        await model.loadIfNeeded()

        #expect(model.state == .failed("帖子内容加载失败，请稍后重试。"))
        #expect(model.posts.isEmpty)
    }

    @Test
    func nativeThreadDetailSortsFloorsAscendingWhenResponseOrderIsDescending() async {
        let summary = makeReadOnlyTestThread(id: 100)
        var service = MockTiebaReadOnlyService.fixture()
        let descendingPost = TiebaPost(
            id: 200,
            threadID: 100,
            floor: 2,
            authorID: 20,
            authorName: "作者",
            createdAt: nil,
            fragments: [.text("二楼")],
            commentCount: 1
        )
        let firstFloor = TiebaPost(
            id: 199,
            threadID: 100,
            floor: 1,
            authorID: 10,
            authorName: "楼主",
            createdAt: nil,
            fragments: [.text("首楼")],
            commentCount: 0
        )
        service.postPage = TiebaPostPage(
            forum: service.postPage.forum,
            thread: service.postPage.thread,
            page: service.postPage.page,
            posts: [descendingPost, firstFloor]
        )
        let model = NativeThreadDetailModel(thread: summary, service: service)

        await model.loadIfNeeded()

        #expect(model.posts.map(\.floor) == [1, 2])
    }

    @Test
    func nativeThreadDetailAppendsAdditionalPostPagesUntilTheServerEnds() async {
        let summary = makeReadOnlyTestThread(id: 100)
        let fixture = MockTiebaReadOnlyService.fixture()
        let firstPage = TiebaPostPage(
            forum: fixture.postPage.forum,
            thread: fixture.postPage.thread,
            page: TiebaPageInfo(
                pageSize: 30,
                currentPage: 1,
                totalCount: 2,
                totalPage: 2,
                hasMore: true,
                hasPrevious: false
            ),
            posts: fixture.postPage.posts
        )
        let secondPost = TiebaPost(
            id: 201,
            threadID: 100,
            floor: 2,
            authorID: 21,
            authorName: "第二位作者",
            createdAt: nil,
            fragments: [.text("第二页正文")],
            commentCount: 0
        )
        let secondPage = TiebaPostPage(
            forum: fixture.postPage.forum,
            thread: fixture.postPage.thread,
            page: TiebaPageInfo(
                pageSize: 30,
                currentPage: 2,
                totalCount: 2,
                totalPage: 2,
                hasMore: false,
                hasPrevious: true
            ),
            posts: [secondPost]
        )
        let service = CountingDetailService(pages: [1: firstPage, 2: secondPage])
        let model = NativeThreadDetailModel(thread: summary, service: service)

        await model.loadIfNeeded()
        #expect(model.hasMore)

        await model.loadMore()

        #expect(model.posts.map(\.id) == [fixture.postPage.posts[0].id, secondPost.id])
        #expect(!model.hasMore)
        #expect(service.requests.map(\.page) == [1, 2])
    }

    @Test
    func nativeThreadDetailRefreshFailureKeepsExistingPaginationAvailable() async {
        let summary = makeReadOnlyTestThread(id: 100)
        let fixture = MockTiebaReadOnlyService.fixture()
        let firstPage = TiebaPostPage(
            forum: fixture.postPage.forum,
            thread: fixture.postPage.thread,
            page: TiebaPageInfo(pageSize: 30, currentPage: 1, totalCount: 2, totalPage: 2, hasMore: true, hasPrevious: false),
            posts: fixture.postPage.posts
        )
        let secondPage = TiebaPostPage(
            forum: fixture.postPage.forum,
            thread: fixture.postPage.thread,
            page: TiebaPageInfo(pageSize: 30, currentPage: 2, totalCount: 2, totalPage: 2, hasMore: false, hasPrevious: true),
            posts: [TiebaPost(
                id: 201,
                threadID: 100,
                floor: 2,
                authorID: 21,
                authorName: "第二位作者",
                createdAt: nil,
                fragments: [.text("第二页正文")],
                commentCount: 0
            )]
        )
        let service = CountingDetailService(pages: [1: firstPage, 2: secondPage])
        let model = NativeThreadDetailModel(thread: summary, service: service)

        await model.loadIfNeeded()
        service.errorPages = [1]
        await model.reload()

        #expect(model.state == .loaded)
        #expect(model.hasMore)
        await model.loadMore()
        #expect(model.posts.count == 2)
        #expect(service.requests.map(\.page) == [1, 1, 2])
    }

    @Test
    func mobileRequestBuilderBuildsSignedForumAndSearchForms() throws {
        let builder = TiebaMobileReadOnlyRequestBuilder()

        let forumRequest = try builder.makeRequest(for: .forumInfo(.init(forumName: "swift ios")))
        #expect(forumRequest.url?.absoluteString == "https://tiebac.baidu.com/c/f/frs/frsBottom")
        #expect(forumRequest.httpMethod == "POST")
        #expect(forumRequest.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(String(data: forumRequest.httpBody!, encoding: .utf8) == "kw=swift+ios&sign=3648a4556d1c0ec95e9ad8974a0b877e")

        let searchRequest = try builder.makeRequest(for: .search(.init(
            forumName: "swift",
            query: "async",
            page: 1,
            pageSize: 20,
            kind: .all,
            onlyThread: false
        )))
        #expect(searchRequest.url?.absoluteString == "https://tiebac.baidu.com/c/s/searchpost")
        #expect(String(data: searchRequest.httpBody!, encoding: .utf8)?.contains("sign=1f7591df920f4f11d3f01009d969a58f") == true)
    }

    @Test(arguments: [
        TiebaReadOnlyEndpoint.threads(.init(forumName: "swift", page: 1, pageSize: 30)),
        TiebaReadOnlyEndpoint.posts(.init(threadID: 100, page: 1, pageSize: 30, onlyThreadAuthor: false)),
        TiebaReadOnlyEndpoint.comments(.init(threadID: 100, postID: 200, page: 1))
    ])
    func mobileRequestBuilderBuildsProtobufMultipartRequests(_ endpoint: TiebaReadOnlyEndpoint) throws {
        let request = try TiebaMobileReadOnlyRequestBuilder().makeRequest(for: endpoint)

        #expect(request.url?.scheme == "https")
        #expect(request.url?.host == "tiebac.baidu.com")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "x_bd_data_type") == "protobuf")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "multipart/form-data; boundary=-*_r1999")
        #expect(request.httpBody?.starts(with: Data("---*_r1999\r\n".utf8)) == true)
        #expect(request.httpBody?.contains(Data("Content-Disposition: form-data; name=\"data\"; filename=\"file\"".utf8)) == true)
        #expect(request.httpBody?.contains(Data("\r\n---*_r1999--\r\n".utf8)) == true)
    }

    @Test
    func mobileRecommendationRequestUsesAnonymousProtobufEndpoint() throws {
        let request = try TiebaMobileReadOnlyRequestBuilder().makeRequest(for: .forumRecommendations)

        #expect(request.url?.absoluteString == "https://tiebac.baidu.com/c/f/forum/forumrecommend?cmd=303011")
        #expect(request.value(forHTTPHeaderField: "x_bd_data_type") == "protobuf")
        #expect(request.httpBody?.contains(Data([0x08, 0x01])) == true)
    }

    @Test
    func personalizedProbeUsesProtobufMultipartAndOnlyInjectedLocalIdentity() throws {
        let builder = TiebaMobileReadOnlyRequestBuilder(
            anonymousInstallationIdentity: FixedAnonymousInstallationIdentity(installationID: "local-installation-id")
        )
        let request = try builder.makeRequest(for: .personalizedPostsProbe(.init(loadType: 1, page: 1)))
        let body = try #require(request.httpBody)

        #expect(request.url?.absoluteString == "https://tiebac.baidu.com/c/f/excellent/personalized?cmd=309264")
        #expect(request.value(forHTTPHeaderField: "x_bd_data_type") == "protobuf")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "multipart/form-data; boundary=-*_r1999")
        #expect(request.value(forHTTPHeaderField: "Charset") == "UTF-8")
        #expect(request.value(forHTTPHeaderField: "client_type") == "2")
        #expect(request.value(forHTTPHeaderField: "cuid") == "local-installation-id")
        #expect(request.value(forHTTPHeaderField: "cuid_galaxy2") == "local-installation-id")
        #expect(request.value(forHTTPHeaderField: "cuid_gid") == "")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Tieba-iOS/12.52.1.0")
        #expect(body.contains(Data("local-installation-id".utf8)))
        #expect(body.contains(Data("1020031h".utf8)))
        // Double-valued density fields must use protobuf fixed64 rather than a string.
        #expect(body.contains(Data([0xB9, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x08, 0x40])))
        // CommonRequest.personalized_rec_switch is field 63 (wire key F8 03).
        #expect(body.contains(Data([0xF8, 0x03, 0x01])))
        #expect(!body.contains(Data("BDUSS".utf8)))
        #expect(!body.contains(Data("STOKEN".utf8)))
        // PersonalizedRequestData.app_pos is field 36 (wire key A2 02).
        // It is a platform-neutral AppPosInfo message: coordinate-system,
        // zero timestamp and empty shown-info, without Android AP-MAC data.
        #expect(body.contains(Data([0xA2, 0x02, 0x0E, 0x10, 0x00, 0x1A, 0x06, 0x42, 0x44, 0x30, 0x39, 0x4C, 0x4C, 0x30, 0x00, 0x3A, 0x00])))
        #expect(!body.contains(Data("02:00:00:00:00:00".utf8)))
    }

    @Test
    func personalizedProbeEnvelopeHandlesErrorEmptyAndRecoverableThreads() throws {
        let error = ProtoFixture.message(1, ProtoFixture.varint(1, 110001))
        let errorEnvelope = try PersonalizedPostsProbeEnvelope(protobufData: error)
        #expect(errorEnvelope.errorCode == 110001)
        #expect(errorEnvelope.recoverableThreadCount == 0)

        let successError = ProtoFixture.message(1, Data())
        let emptyEnvelope = try PersonalizedPostsProbeEnvelope(protobufData: successError)
        #expect(emptyEnvelope.errorCode == 0)
        #expect(emptyEnvelope.recoverableThreadCount == 0)

        let dataOnlyEnvelope = try PersonalizedPostsProbeEnvelope(protobufData: ProtoFixture.message(
            2,
            ProtoFixture.message(2, ProtoFixture.concat(
                ProtoFixture.varint(1, 43),
                ProtoFixture.string(3, "仅数据包络")
            ))
        ))
        #expect(dataOnlyEnvelope.errorCode == 0)
        #expect(dataOnlyEnvelope.recoverableThreadCount == 1)

        let validThread = ProtoFixture.concat(
            ProtoFixture.varint(1, 42),
            ProtoFixture.string(3, "可恢复标题")
        )
        let malformedThread = ProtoFixture.varint(1, 43)
        let data = ProtoFixture.concat(
            ProtoFixture.message(2, validThread),
            ProtoFixture.message(2, malformedThread)
        )
        let envelope = try PersonalizedPostsProbeEnvelope(protobufData: ProtoFixture.concat(
            successError,
            ProtoFixture.message(2, data)
        ))
        #expect(envelope.errorCode == 0)
        #expect(envelope.recoverableThreadCount == 1)
    }

    @Test
    func personalizedProbeEnvelopeIgnoresUnknownFixedWireFields() throws {
        let validThread = ProtoFixture.concat(
            ProtoFixture.varint(1, 42),
            ProtoFixture.string(3, "标题"),
            Data([0x2D, 0x01, 0x02, 0x03, 0x04]), // unknown fixed32
            Data([0x31, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08]) // unknown fixed64
        )
        let data = ProtoFixture.message(2, validThread)
        let envelope = try PersonalizedPostsProbeEnvelope(protobufData: ProtoFixture.concat(
            ProtoFixture.message(1, Data()),
            ProtoFixture.message(2, data)
        ))
        #expect(envelope.errorCode == 0)
        #expect(envelope.recoverableThreadCount == 1)
    }

    @Test
    func personalizedProbeCheckerDecodesGzipFixture() async {
        let compressed = try! #require(Data(base64Encoded: "H4sIAGDOaGoC/+NiEOIR4uJglGJ7tqD95aIZAHMQh4kQAAAA"))
        let url = URL(string: "https://example.test/tieba-read-only")!
        FixtureURLProtocol.register(
            compressed,
            headers: ["Content-Type": "application/octet-stream", "Content-Encoding": "gzip"],
            for: url
        )
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        let checker = URLSessionAnonymousPersonalizedPostsChecker(
            session: URLSession(configuration: configuration),
            requestBuilder: StaticReadOnlyRequestBuilder()
        )

        let result = await checker.revalidateAnonymousContract()
        #expect(result == .responseChanged)
    }

    /// Deliberately opt-in: this exercises the exact app request builder on a
    /// physical device without making the regular suite depend on the remote
    /// recommendation service. It records only protocol status and row counts.
    @Test
    func livePersonalizedProbeChecksRefreshAndNextPageWhenEnabled() async throws {
        guard ProcessInfo.processInfo.environment["TIEBA_LIVE_PERSONALIZED_PROBE"] == "1" else {
            return
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        let builder = TiebaMobileReadOnlyRequestBuilder()

        for requestParameters in [
            AnonymousPersonalizedPostsProbeRequest(loadType: 1, page: 1),
            AnonymousPersonalizedPostsProbeRequest(loadType: 2, page: 2)
        ] {
            let request = try builder.makeRequest(for: .personalizedPostsProbe(requestParameters))
            let (data, response) = try await session.data(for: request)
            let http = try #require(response as? HTTPURLResponse)
            #expect((200..<300).contains(http.statusCode))
            let payload = try GzipProtobufPayload.decodeIfNeeded(
                data,
                contentEncoding: http.value(forHTTPHeaderField: "Content-Encoding")
            )
            let envelope = try PersonalizedPostsProbeEnvelope(protobufData: payload)
            print(
                "LIVE_PERSONALIZED_PROBE load_type=\(requestParameters.loadType) " +
                "pn=\(requestParameters.page) status=\(http.statusCode) " +
                "error=\(envelope.errorCode) recoverable=\(envelope.recoverableThreadCount)"
            )
            #expect(envelope.errorCode == 0)
        }
    }

    @Test
    func mobilePostRequestUsesAscendingFloorSort() throws {
        let request = try TiebaMobileReadOnlyRequestBuilder().makeRequest(for: .posts(.init(
            threadID: 100,
            page: 1,
            pageSize: 30,
            onlyThreadAuthor: false
        )))

        #expect(request.httpBody?.contains(Data([0x30, 0x00])) == true)
    }

    @Test
    func mockServiceCoversAllAnonymousReadOnlyEndpoints() async throws {
        let service = MockTiebaReadOnlyService.fixture()

        let forum = try await service.fetchForumInfo(.init(forumName: "swift"))
        let threads = try await service.fetchThreads(.init(forumName: "swift", page: 1, pageSize: 30))
        let posts = try await service.fetchPosts(.init(threadID: 100, page: 1, pageSize: 30, onlyThreadAuthor: false))
        let comments = try await service.fetchComments(.init(threadID: 100, postID: 200, page: 1))
        let search = try await service.search(.init(
            forumName: "swift",
            query: "async",
            page: 1,
            pageSize: 20,
            kind: .all,
            onlyThread: false
        ))

        #expect(forum.name == "swift")
        #expect(threads.threads.map(\.id) == [100])
        #expect(posts.posts.map(\.plainText) == ["楼层正文"])
        #expect(comments.comments.map { $0.fragments.plainText } == ["楼中楼评论"])
        #expect(search.results.map(\.title) == ["搜索标题"])
    }

    @Test
    func urlSessionClientUsesInjectedRequestBuilderAndJSONForumDecoder() async throws {
        let responseData = Data("""
        {
          "error_code": 0,
          "error_msg": "",
          "forum": {
            "id": 10,
            "name": "swift",
            "first_class": "技术",
            "second_class": "编程",
            "avatar": "http://tb.himg.baidu.com/avatar.jpg",
            "slogan": "hello",
            "member_num": 99,
            "post_num": 1000,
            "thread_num": 50,
            "managers": []
          }
        }
        """.utf8)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        FixtureURLProtocol.register(
            responseData,
            headers: ["Content-Type": "application/json"],
            for: URL(string: "https://example.test/tieba-read-only")!
        )
        let client = URLSessionTiebaReadOnlyClient(
            session: URLSession(configuration: configuration),
            requestBuilder: StaticReadOnlyRequestBuilder()
        )

        let forum = try await client.fetchForumInfo(.init(forumName: "swift"))

        #expect(forum.id == 10)
        #expect(forum.avatarURL?.scheme == "https")
        #expect(forum.hasManagers)
    }

    @Test
    func forumInfoDecodesAiotiebaJSONShape() throws {
        let data = Data("""
        {
          "error_code": 0,
          "error_msg": "",
          "forum": {
            "id": 1,
            "name": "swift",
            "first_class": "技术",
            "second_class": "移动开发",
            "avatar": "https://tb.himg.baidu.com/avatar.jpg",
            "slogan": "SwiftUI",
            "member_num": 12,
            "post_num": 34,
            "thread_num": 5
          }
        }
        """.utf8)

        let forum = try TiebaReadOnlyResponseDecoder().decodeForumInfo(from: data)

        #expect(forum.name == "swift")
        #expect(forum.memberCount == 12)
        #expect(!forum.hasManagers)
    }

    @Test
    func threadListDecodesSwiftProtobufFixture() throws {
        let data = ProtoFixture.message(2, ProtoFixture.concat(
            ProtoFixture.message(2, ProtoFixture.concat(
                ProtoFixture.varint(1, 1),
                ProtoFixture.string(2, "swift"),
                ProtoFixture.varint(10, 7)
            )),
            ProtoFixture.message(4, ProtoFixture.concat(
                ProtoFixture.varint(3, 1),
                ProtoFixture.varint(6, 1)
            )),
            ProtoFixture.message(7, ProtoFixture.concat(
                ProtoFixture.varint(1, 100),
                ProtoFixture.string(3, "主题标题"),
                ProtoFixture.varint(4, 8),
                ProtoFixture.varint(5, 99),
                ProtoFixture.message(18, ProtoFixture.string(4, "楼主")),
                ProtoFixture.varint(27, 1),
                ProtoFixture.string(28, "swift"),
                ProtoFixture.message(142, ProtoFixture.string(2, "摘要"))
            ))
        ))

        let page = try TiebaReadOnlyResponseDecoder().decodeThreadPage(from: data)

        #expect(page.forum?.name == "swift")
        #expect(page.page.hasMore)
        #expect(page.threads[0].title == "主题标题")
        #expect(page.threads[0].summary == "摘要")
        #expect(page.threads[0].authorName == "楼主")
    }

    @Test
    func postFloorsDecodeSwiftProtobufFixture() throws {
        let data = ProtoFixture.message(2, ProtoFixture.concat(
            ProtoFixture.message(2, ProtoFixture.concat(
                ProtoFixture.varint(1, 1),
                ProtoFixture.string(2, "swift")
            )),
            ProtoFixture.message(3, ProtoFixture.varint(3, 1)),
            ProtoFixture.message(8, ProtoFixture.concat(
                ProtoFixture.varint(1, 100),
                ProtoFixture.string(3, "帖子标题")
            )),
            ProtoFixture.message(13, ProtoFixture.concat(
                ProtoFixture.varint(2, 20),
                ProtoFixture.string(4, "二楼")
            )),
            ProtoFixture.message(6, ProtoFixture.concat(
                ProtoFixture.varint(1, 200),
                ProtoFixture.varint(3, 2),
                ProtoFixture.message(5, ProtoFixture.string(2, "楼层正文")),
                ProtoFixture.message(5, ProtoFixture.concat(
                    ProtoFixture.varint(1, 3),
                    ProtoFixture.string(8, "http://tiebapic.baidu.com/a.jpg")
                )),
                ProtoFixture.varint(13, 3),
                ProtoFixture.varint(19, 20),
                ProtoFixture.varint(46, 100)
            ))
        ))

        let page = try TiebaReadOnlyResponseDecoder().decodePostPage(from: data)

        #expect(page.thread?.title == "帖子标题")
        #expect(page.posts[0].plainText == "楼层正文")
        #expect(page.posts[0].commentCount == 3)
        #expect(page.posts[0].fragments.contains(.image(URL(string: "https://tiebapic.baidu.com/a.jpg"))))
    }

    @Test
    func floorCommentsDecodeSwiftProtobufFixture() throws {
        let data = ProtoFixture.message(2, ProtoFixture.concat(
            ProtoFixture.message(1, ProtoFixture.varint(3, 1)),
            ProtoFixture.message(3, ProtoFixture.varint(1, 200)),
            ProtoFixture.message(4, ProtoFixture.concat(
                ProtoFixture.varint(1, 300),
                ProtoFixture.message(2, ProtoFixture.string(2, "楼中楼评论")),
                ProtoFixture.varint(4, 30),
                ProtoFixture.varint(6, 1),
                ProtoFixture.message(7, ProtoFixture.string(4, "评论者"))
            ))
        ))

        let page = try TiebaReadOnlyResponseDecoder().decodeCommentPage(from: data)

        #expect(page.comments[0].id == 300)
        #expect(page.comments[0].postID == 200)
        #expect(page.comments[0].fragments.plainText == "楼中楼评论")
    }

    @Test
    func searchDecodesAiotiebaJSONShape() throws {
        let data = Data("""
        {
          "error_code": 0,
          "error_msg": "",
          "page": {
            "page_size": 20,
            "current_page": 1,
            "total_page": 2,
            "total_count": 21,
            "has_more": 1,
            "has_prev": 0
          },
          "post_list": [
            {
              "content": "搜索正文",
              "title": "搜索标题",
              "fname": "swift",
              "tid": "100",
              "pid": "200",
              "author": { "name_show": "作者" },
              "is_floor": "0",
              "time": "1700000000"
            }
          ]
        }
        """.utf8)

        let page = try TiebaReadOnlyResponseDecoder().decodeSearchPage(from: data)

        #expect(page.page.totalCount == 21)
        #expect(page.results[0].id == 200)
        #expect(page.results[0].authorName == "作者")
    }

    @Test
    func searchErrorsAndSparseForumMetadataAreDecodedWithoutInventingResults() throws {
        let decoder = TiebaReadOnlyResponseDecoder()
        let error = Data(#"{"error_code":"5","error_msg":"暂不可用"}"#.utf8)
        #expect(throws: TiebaReadOnlyClientError.server(code: 5, message: "暂不可用")) {
            _ = try decoder.decodeSearchPage(from: error)
        }
        #expect(throws: TiebaReadOnlyClientError.server(code: 5, message: "暂不可用")) {
            _ = try decoder.decodeForumInfo(from: error)
        }
        let forum = try decoder.decodeForumInfo(from: Data(#"{"error_code":"0","forum":{"id":"13","name":"iphone","member_num":"32"}}"#.utf8))
        #expect(forum.id == 13 && forum.name == "iphone" && forum.memberCount == 32)
        #expect(throws: TiebaReadOnlyClientError.invalidResponse) {
            _ = try decoder.decodeSearchPage(from: Data(#"{"error_code":0}"#.utf8))
        }
        #expect(throws: TiebaReadOnlyClientError.invalidResponse) {
            _ = try decoder.decodeForumInfo(from: Data(#"{"error_code":0,"forum":{"id":0,"name":""}}"#.utf8))
        }
        let unknown = try decoder.decodeSearchPage(from: Data(#"{"error_code":"0","page":{"current_page":"1","has_more":"0"},"post_list":[{"tid":"123","pid":"456","title":"主题","time":"1700000000"}]}"#.utf8))
        #expect(unknown.results[0].classificationKnown == false)
        #expect(SearchCategory.all.includes(unknown.results[0]))
        #expect(!SearchCategory.topics.includes(unknown.results[0]))
        #expect(!SearchCategory.replies.includes(unknown.results[0]))
        let overflow = try decoder.decodeSearchPage(from: Data(#"{"error_code":0,"page":{"current_page":1,"total_count":1e30},"post_list":[{"tid":1e30,"pid":42,"title":"边界"}]}"#.utf8))
        #expect(overflow.results[0].threadID == 0)
    }

    @Test
    func protobufServerErrorIsPreserved() throws {
        let data = ProtoFixture.message(1, ProtoFixture.concat(
            ProtoFixture.varint(1, 5),
            ProtoFixture.string(2, "server refused")
        ))

        #expect(throws: TiebaReadOnlyClientError.server(code: 5, message: "server refused")) {
            _ = try TiebaReadOnlyResponseDecoder().decodePostPage(from: data)
        }
    }
}

@MainActor
@Suite(.serialized)
struct SearchModelTests {
    @Test
    func exactForumSearchLoadsForumResult() async {
        let model = SearchModel(service: MockTiebaReadOnlyService.fixture())
        model.query = " swift "

        await model.submit()

        #expect(model.state == .loaded)
        #expect(model.forum?.name == "swift")
        #expect(model.results.isEmpty)
    }

    @Test
    func postSearchRequiresForumAndLoadsResults() async {
        let model = SearchModel(service: MockTiebaReadOnlyService.fixture())
        model.mode = .posts
        model.forumName = "swift"
        model.query = "async"

        await model.submit()

        #expect(model.state == .loaded)
        #expect(model.results.map(\.title) == ["搜索标题"])
        #expect(model.threadSummary(for: model.results[0]).id == 100)
    }

    @Test
    func emptySearchInputShowsValidationState() async {
        let model = SearchModel(service: MockTiebaReadOnlyService.fixture())
        model.query = "  "

        await model.submit()

        #expect(model.state == .failed("请输入搜索内容。"))
        #expect(model.forum == nil)
        #expect(model.results.isEmpty)
    }

    @Test
    func forumDisplayNamesAndSearchHighlightsAreSafe() {
        #expect(SearchPresentation.forumName(" iPhone吧 ") == "iPhone")
        #expect(SearchPresentation.forumName("吧吧", knownNames: ["吧吧"]) == "吧吧")
        #expect(SearchPresentation.forumTitle("iPhone吧") == "iPhone吧")
        #expect(SearchPresentation.plainText("<em>Swift</em> &amp; Array<T><br>回复") == "Swift & Array<T>\n回复")
    }

    @Test
    func globalPostSearchUsesOnlyDeviceHistoryAndPersistsHistory() async {
        let service = ControlledSearchService()
        let summary = ThreadSummary(id: 987, forumName: "iPhone", title: "手机测试", summary: "屏幕",
                                    authorName: "用户", avatarURL: nil, replyCount: 2,
                                    agreeCount: nil, createdAt: nil)
        let record = LocalBrowsingRecord(snapshot: LocalThreadSnapshot(thread: summary), lastViewedAt: .now)
        let store = LocalSearchHistoryStore()
        let model = SearchModel(service: service, historyStore: store, localRecords: { [record] })
        model.query = "iphone"
        #expect(model.localForumMatches == ["iPhone"])
        model.mode = .posts
        model.query = "屏幕"
        await model.submit()
        #expect(model.state == .loaded && model.isLocalGlobalSearch)
        #expect(model.localThreads.map(\.id) == [987])
        #expect(service.postRequests.isEmpty && !model.hasMore)
        #expect(model.history.count == 1 && model.history[0].forumName.isEmpty)
        let restored = SearchModel(service: service, historyStore: store)
        #expect(restored.history.first == model.history.first)
    }

    @Test
    func changingSearchModeClearsPreviousResult() async {
        let model = SearchModel(service: MockTiebaReadOnlyService.fixture())
        model.query = "swift"
        await model.submit()
        #expect(model.forum != nil)

        model.mode = .posts
        model.reset()

        #expect(model.state == .idle)
        #expect(model.forum == nil)
        #expect(model.results.isEmpty)
    }
}


@MainActor
@Suite(.serialized)
struct SearchRequestStabilityTests {
    @Test func draftsDoNotChangeSubmittedPaginationOrNavigation() async {
        let service = ControlledSearchService()
        let model = SearchModel(service: service, initialForumName: " swift ")
        model.query = " async "
        let initial = Task { await model.submit() }
        await service.waitForPosts(1)
        model.forumName = "different"
        model.query = "new draft"
        service.finishPosts(0, .success(service.page(1, ids: [101, 101], more: true)))
        await initial.value
        #expect(model.submitted == SearchSubmission(mode: .posts, forumName: "swift", query: "async"))
        #expect(model.draftDiffersFromSubmitted)
        #expect(model.results.map(\.id) == [101])
        #expect(model.threadSummary(for: model.results[0]).forumName == "swift")
        let append = Task { await model.loadMore() }
        await service.waitForPosts(2)
        #expect(service.postRequests == [
            .init(forumName: "swift", query: "async", page: 1, pageSize: 30, kind: .all, onlyThread: false),
            .init(forumName: "swift", query: "async", page: 2, pageSize: 30, kind: .all, onlyThread: false)
        ])
        service.finishPosts(1, .success(service.page(2, ids: [101, 102, 102], more: false)))
        await append.value
        #expect(model.results.map(\.id) == [101, 102])
        #expect(!model.hasMore && model.currentPage == 2 && !model.isLoadingMore)
    }

    @Test func newSubmissionCanSupersedeInflightInitialQuery() async {
        let service = ControlledSearchService()
        let model = SearchModel(service: service, initialForumName: "swift")
        model.query = "old"
        let old = Task { await model.submit() }
        await service.waitForPosts(1)
        #expect(!model.canSubmitNow)
        model.query = "new"
        #expect(model.canSubmitNow && model.draftDiffersFromSubmitted)
        let new = Task { await model.submit() }
        await service.waitForPosts(2)
        service.finishPosts(0, .failure(TestError.offline))
        await old.value
        #expect(service.cancelledPostIndices.contains(0))
        #expect(model.state == .loading && model.submitted?.query == "new")
        service.finishPosts(1, .success(service.page(1, ids: [2], more: false)))
        await new.value
        #expect(model.state == .loaded && model.results.map(\.id) == [2])
    }

    @Test func oldAppendCannotClearNewAppendOrMixResultsAfterNewSubmission() async {
        let service = ControlledSearchService()
        let model = SearchModel(service: service, initialForumName: "swift")
        model.query = "old"
        let initial = Task { await model.submit() }
        await service.waitForPosts(1)
        service.finishPosts(0, .success(service.page(1, ids: [11], more: true)))
        await initial.value
        let oldAppend = Task { await model.loadMore() }
        await service.waitForPosts(2)

        model.query = "new"
        let newInitial = Task { await model.submit() }
        await service.waitForPosts(3)
        service.finishPosts(2, .success(service.page(1, ids: [21], more: true)))
        await newInitial.value
        let newAppend = Task { await model.loadMore() }
        await service.waitForPosts(4)
        #expect(model.isLoadingMore)
        service.finishPosts(1, .success(service.page(2, ids: [12], more: false)))
        await oldAppend.value
        #expect(service.cancelledPostIndices.contains(1))
        #expect(model.isLoadingMore && model.currentPage == 1 && model.hasMore)
        #expect(model.results.map(\.id) == [21] && model.appendError == nil)

        service.finishPosts(3, .success(service.page(2, ids: [22], more: false)))
        await newAppend.value
        #expect(model.results.map(\.id) == [21, 22] && !model.isLoadingMore && !model.hasMore)
        #expect(service.postRequests.map(\.query) == ["old", "old", "new", "new"])
    }

    @Test func modeChangeAndClearCancelLateInitialResponses() async {
        let service = ControlledSearchService()
        let model = SearchModel(service: service)
        model.query = "swift"
        let oldForum = Task { await model.submit() }
        await service.waitForForums(1)
        model.mode = .posts
        #expect(model.state == .idle && model.submitted == nil)
        model.forumName = "swift"
        model.query = "async"
        let post = Task { await model.submit() }
        await service.waitForPosts(1)
        service.finishForum(0, .success(service.forumInfo))
        await oldForum.value
        #expect(service.cancelledForumIndices.contains(0))
        #expect(model.state == .loading && model.forum == nil)
        model.query = ""
        service.finishPosts(0, .success(service.page(1, ids: [1], more: true)))
        await post.value
        #expect(service.cancelledPostIndices.contains(0))
        #expect(model.state == .idle && model.results.isEmpty && model.submitted == nil && !model.hasMore)
    }

    @Test func refreshAndRetryKeepOldResultsAndCursorOnFailure() async {
        let service = ControlledSearchService()
        let model = SearchModel(service: service, initialForumName: "swift")
        model.query = "first"
        let initial = Task { await model.submit() }
        await service.waitForPosts(1)
        service.finishPosts(0, .success(service.page(1, ids: [1], more: true)))
        await initial.value
        model.query = "other"
        let refresh = Task { await model.refresh() }
        await service.waitForPosts(2)
        #expect(model.isRefreshing && model.results.map(\.id) == [1])
        service.finishPosts(1, .failure(TestError.offline))
        await refresh.value
        #expect(model.refreshError != nil && model.results.map(\.id) == [1] && model.currentPage == 1 && model.hasMore)
        let retry = Task { await model.retry() }
        await service.waitForPosts(3)
        #expect(service.postRequests[2].query == "first")
        service.finishPosts(2, .success(service.page(1, ids: [2], more: true)))
        await retry.value
        #expect(model.refreshError == nil && model.results.map(\.id) == [2] && model.currentPage == 1)
        let bad = Task { await model.loadMore() }
        await service.waitForPosts(4)
        service.finishPosts(3, .success(service.page(1, ids: [999], more: true)))
        await bad.value
        #expect(model.appendError != nil && model.results.map(\.id) == [2] && model.currentPage == 1 && model.hasMore)
        let retryMore = Task { await model.loadMore() }
        await service.waitForPosts(5)
        #expect(service.postRequests[4].page == 2 && service.postRequests[4].query == "first")
        service.finishPosts(4, .success(service.page(2, ids: [2, 2], more: true)))
        await retryMore.value
        #expect(model.results.map(\.id) == [2] && !model.hasMore && model.paginationNotice != nil)
        #expect(model.appendError == nil && !model.isLoadingMore)
    }

    @Test func emptyPageWithMoreCanContinueAndFailureStaysDistinct() async {
        let service = ControlledSearchService()
        let model = SearchModel(service: service, initialForumName: "swift")
        model.query = "none"
        let initial = Task { await model.submit() }
        await service.waitForPosts(1)
        service.finishPosts(0, .failure(TestError.offline))
        await initial.value
        if case .failed = model.state { } else { Issue.record("Initial error must not appear as empty") }
        let retry = Task { await model.retry() }
        await service.waitForPosts(2)
        service.finishPosts(1, .success(service.page(1, ids: [], more: true)))
        await retry.value
        #expect(model.state == .empty && model.hasMore)
        let append = Task { await model.loadMore() }
        await service.waitForPosts(3)
        service.finishPosts(2, .success(service.page(2, ids: [42], more: false)))
        await append.value
        #expect(model.state == .loaded && model.results.map(\.id) == [42] && !model.hasMore)
    }
}


@MainActor
@Suite(.serialized)
struct SearchCategoryAndHistoryTests {
    @Test func onlyTopicsUsesVerifiedWireAndCategorySnapshotsStayIndependent() async {
        let service = ControlledSearchService()
        let model = SearchModel(service: service, initialForumName: "swift")
        model.query = "async"
        let all = Task { await model.submit() }
        await service.waitForPosts(1)
        service.finishPosts(0, .success(service.page(1, ids: [1, 2], more: true, replyIDs: [2])))
        await all.value
        #expect(model.results.map(\.id) == [1, 2])
        let topics = Task { await model.selectCategory(.topics) }
        await service.waitForPosts(2)
        #expect(service.postRequests[1].onlyThread && service.postRequests[1].kind == .all)
        service.finishPosts(1, .success(service.page(1, ids: [10, 11], more: false, replyIDs: [11])))
        await topics.value
        #expect(model.results.map(\.id) == [10])
        // Changed draft must not accidentally change the submitted category scope.
        model.query = "new draft"
        let replies = Task { await model.selectCategory(.replies) }
        await service.waitForPosts(3)
        #expect(!service.postRequests[2].onlyThread && service.postRequests[2].kind == .all)
        #expect(service.postRequests[2].query == "async")
        service.finishPosts(2, .success(service.page(1, ids: [20, 21], more: true, replyIDs: [21])))
        await replies.value
        #expect(model.results.map(\.id) == [21] && model.draftDiffersFromSubmitted)
        await model.selectCategory(.all)
        #expect(model.results.map(\.id) == [1, 2] && model.hasMore && model.currentPage == 1)
        await model.selectCategory(.topics)
        #expect(model.results.map(\.id) == [10] && !model.hasMore)
        await model.selectCategory(.replies)
        #expect(model.results.map(\.id) == [21] && model.hasMore)
        #expect(service.postRequests.count == 3)
    }

    @Test func repliesUseRawProgressAcrossFilteredEmptyPagesAndRejectDuplicates() async {
        let service = ControlledSearchService()
        let model = SearchModel(service: service, initialForumName: "swift")
        await model.selectCategory(.replies)
        model.query = "async"
        let initial = Task { await model.submit() }
        await service.waitForPosts(1)
        #expect(service.postRequests[0].kind == .all && !service.postRequests[0].onlyThread)
        service.finishPosts(0, .success(service.page(1, ids: [1, 2], more: true)))
        await initial.value
        #expect(model.state == .empty && model.hasMore && model.currentPage == 1)
        let next = Task { await model.loadMore() }
        await service.waitForPosts(2)
        service.finishPosts(1, .success(service.page(2, ids: [3], more: true)))
        await next.value
        #expect(model.state == .empty && model.hasMore && model.currentPage == 2)
        let third = Task { await model.loadMore() }
        await service.waitForPosts(3)
        service.finishPosts(2, .success(service.page(3, ids: [3, 4, 4], more: true, replyIDs: [4])))
        await third.value
        #expect(model.state == .loaded && model.results.map(\.id) == [4] && model.hasMore)
        let duplicate = Task { await model.loadMore() }
        await service.waitForPosts(4)
        service.finishPosts(3, .success(service.page(4, ids: [3, 4], more: true, replyIDs: [4])))
        await duplicate.value
        #expect(model.results.map(\.id) == [4] && !model.hasMore && model.paginationNotice != nil)
        #expect(service.postRequests.map(\.page) == [1, 2, 3, 4])
    }

    @Test func lateCategoryResponseDoesNotReplaceNewCategory() async {
        let service = ControlledSearchService()
        let model = SearchModel(service: service, initialForumName: "swift")
        model.query = "async"
        let all = Task { await model.submit() }
        await service.waitForPosts(1)
        service.finishPosts(0, .success(service.page(1, ids: [1], more: false)))
        await all.value
        let old = Task { await model.selectCategory(.topics) }
        await service.waitForPosts(2)
        let new = Task { await model.selectCategory(.replies) }
        await service.waitForPosts(3)
        service.finishPosts(1, .success(service.page(1, ids: [99], more: false)))
        await old.value
        #expect(service.cancelledPostIndices.contains(1) && model.submitted?.category == .replies && model.state == .loading)
        service.finishPosts(2, .success(service.page(1, ids: [22], more: false, replyIDs: [22])))
        await new.value
        #expect(model.results.map(\.id) == [22])
    }

    @Test func historyIsLocalDeduplicatedAndTappingDoesNotSendRequests() async throws {
        let name = "TiebaTests.SearchHistory.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let store = LocalSearchHistoryStore(defaults: defaults)
        let service = ControlledSearchService()
        let model = SearchModel(service: service, initialForumName: "swift", historyStore: store)
        model.query = " async "
        let first = Task { await model.submit() }
        await service.waitForPosts(1)
        service.finishPosts(0, .success(service.page(1, ids: [1], more: false)))
        await first.value
        let second = Task { await model.submit() }
        await service.waitForPosts(2)
        service.finishPosts(1, .success(service.page(1, ids: [1], more: false)))
        await second.value
        #expect(model.history.count == 1)
        let restored = SearchModel(service: service, historyStore: LocalSearchHistoryStore(defaults: defaults))
        #expect(restored.history == model.history)
        let entry = try #require(restored.history.first)
        restored.useHistory(entry)
        #expect(restored.query == "async" && restored.forumName == "swift" && restored.state == .idle)
        #expect(restored.submitted == nil && service.postRequests.count == 2)
        restored.deleteHistory(entry)
        #expect(SearchModel(service: service, historyStore: store).history.isEmpty)
    }

    @Test func categoryNeighborsDoNotWrap() {
        #expect(SearchCategory.all.adjacent(.previous) == nil)
        #expect(SearchCategory.all.adjacent(.next) == .topics)
        #expect(SearchCategory.topics.adjacent(.next) == .replies)
        #expect(SearchCategory.replies.adjacent(.previous) == .topics)
        #expect(SearchCategory.replies.adjacent(.next) == nil)
    }
}

/// Deliberately ignores cancellation until the test supplies its result, to
/// prove generation ownership even with a slow cancellation-unaware transport.
@MainActor
private final class ControlledSearchService: TiebaReadOnlyServing {
    private(set) var postRequests: [TiebaSearchRequest] = []
    private(set) var forumRequests: [TiebaForumInfoRequest] = []
    private(set) var cancelledPostIndices = Set<Int>()
    private(set) var cancelledForumIndices = Set<Int>()
    private var posts: [Int: CheckedContinuation<TiebaSearchPage, Error>] = [:]
    private var forums: [Int: CheckedContinuation<TiebaForumInfo, Error>] = [:]
    private var postWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var forumWaiters: [Int: CheckedContinuation<Void, Never>] = [:]

    var forumInfo: TiebaForumInfo { MockTiebaReadOnlyService.fixture().forumInfo }

    func page(_ number: Int, ids: [Int64], more: Bool, replyIDs: Set<Int64> = []) -> TiebaSearchPage {
        .init(page: .init(pageSize: 30, currentPage: number, totalCount: ids.count,
                          totalPage: more ? number + 1 : number, hasMore: more, hasPrevious: number > 1),
              results: ids.map { id in
                  .init(id: id, threadID: id, postID: id, forumName: "", title: "结果 \(id)",
                        text: "", authorName: "", isComment: replyIDs.contains(id), createdAt: nil)
              })
    }

    func waitForPosts(_ count: Int) async {
        guard postRequests.count < count else { return }
        await withCheckedContinuation { postWaiters[count] = $0 }
    }
    func waitForForums(_ count: Int) async {
        guard forumRequests.count < count else { return }
        await withCheckedContinuation { forumWaiters[count] = $0 }
    }

    func finishPosts(_ index: Int, _ result: Result<TiebaSearchPage, Error>) {
        posts.removeValue(forKey: index)?.resume(with: result)
    }
    func finishForum(_ index: Int, _ result: Result<TiebaForumInfo, Error>) {
        forums.removeValue(forKey: index)?.resume(with: result)
    }

    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage {
        let index = postRequests.count
        postRequests.append(request)
        defer { if Task.isCancelled { cancelledPostIndices.insert(index) } }
        return try await withCheckedThrowingContinuation { continuation in
            posts[index] = continuation
            postWaiters.removeValue(forKey: index + 1)?.resume()
        }
    }

    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo {
        let index = forumRequests.count
        forumRequests.append(request)
        defer { if Task.isCancelled { cancelledForumIndices.insert(index) } }
        return try await withCheckedThrowingContinuation { continuation in
            forums[index] = continuation
            forumWaiters.removeValue(forKey: index + 1)?.resume()
        }
    }

    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage { throw TestError.offline }
    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage { throw TestError.offline }
    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw TestError.offline }
    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { throw TestError.offline }
    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage { throw TestError.offline }
}

private extension MockTiebaReadOnlyService {
    static func fixture() -> MockTiebaReadOnlyService {
        let forum = TiebaForumInfo(
            id: 1,
            name: "swift",
            category: "技术",
            subcategory: "移动开发",
            avatarURL: nil,
            slogan: "SwiftUI",
            memberCount: 12,
            postCount: 34,
            threadCount: 5,
            hasManagers: false
        )
        let page = TiebaPageInfo(
            pageSize: 20,
            currentPage: 1,
            totalCount: 1,
            totalPage: 1,
            hasMore: false,
            hasPrevious: false
        )
        let thread = TiebaReadOnlyThread(
            id: 100,
            forumID: 1,
            forumName: "swift",
            title: "主题标题",
            summary: "摘要",
            authorName: "楼主",
            replyCount: 1,
            viewCount: 2,
            createdAt: nil,
            updatedAt: nil,
            isPinned: false,
            isGood: false
        )
        let post = TiebaPost(
            id: 200,
            threadID: 100,
            floor: 1,
            authorID: 20,
            authorName: "作者",
            createdAt: nil,
            fragments: [.text("楼层正文")],
            commentCount: 1
        )
        let comment = TiebaComment(
            id: 300,
            postID: 200,
            floor: 1,
            authorID: 30,
            authorName: "评论者",
            createdAt: nil,
            fragments: [.text("楼中楼评论")]
        )
        let search = TiebaSearchResult(
            id: 200,
            threadID: 100,
            postID: 200,
            forumName: "swift",
            title: "搜索标题",
            text: "搜索正文",
            authorName: "作者",
            isComment: false,
            createdAt: nil
        )
        return MockTiebaReadOnlyService(
            forumInfo: forum,
            threadPage: TiebaThreadPage(forum: forum, page: page, threads: [thread]),
            postPage: TiebaPostPage(forum: forum, thread: thread, page: page, posts: [post]),
            commentPage: TiebaCommentPage(page: page, comments: [comment]),
            searchPage: TiebaSearchPage(page: page, results: [search])
        )
    }
}

@MainActor
private final class CountingDetailService: TiebaReadOnlyServing {
    private let pages: [Int: TiebaPostPage]
    private let fallbackPage: TiebaPostPage
    private(set) var requests: [TiebaPostPageRequest] = []
    var errorPages: Set<Int> = []

    init(page: TiebaPostPage) {
        pages = [1: page]
        fallbackPage = page
    }

    init(pages: [Int: TiebaPostPage]) {
        precondition(!pages.isEmpty)
        self.pages = pages
        fallbackPage = pages[1] ?? pages.values.first!
    }

    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage {
        requests.append(request)
        if errorPages.contains(request.page) { throw TestError.offline }
        return pages[request.page] ?? fallbackPage
    }

    var postRequestCount: Int { requests.count }
    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { throw TestError.offline }
    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage { throw TestError.offline }
    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw TestError.offline }
    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage { throw TestError.offline }
    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { throw TestError.offline }
    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage { throw TestError.offline }
}

private extension Array where Element == TiebaContentFragment {
    var plainText: String {
        compactMap { fragment in
            if case let .text(value) = fragment { return value }
            return nil
        }
        .joined()
    }
}

private enum ProtoFixture {
    static func concat(_ parts: Data...) -> Data {
        parts.reduce(into: Data()) { result, part in
            result.append(part)
        }
    }

    static func varint(_ fieldNumber: Int, _ value: UInt64) -> Data {
        concat(rawVarint(UInt64(fieldNumber << 3)), rawVarint(value))
    }

    static func string(_ fieldNumber: Int, _ value: String) -> Data {
        lengthDelimited(fieldNumber, Data(value.utf8))
    }

    static func message(_ fieldNumber: Int, _ body: Data) -> Data {
        lengthDelimited(fieldNumber, body)
    }

    private static func lengthDelimited(_ fieldNumber: Int, _ body: Data) -> Data {
        concat(rawVarint(UInt64(fieldNumber << 3 | 2)), rawVarint(UInt64(body.count)), body)
    }

    private static func rawVarint(_ value: UInt64) -> Data {
        var value = value
        var data = Data()
        while value >= 0x80 {
            data.append(UInt8(value & 0x7f | 0x80))
            value >>= 7
        }
        data.append(UInt8(value))
        return data
    }
}

private struct StaticReadOnlyRequestBuilder: TiebaReadOnlyRequestBuilding {
    func makeRequest(for endpoint: TiebaReadOnlyEndpoint) throws -> URLRequest {
        URLRequest(url: URL(string: "https://example.test/tieba-read-only")!)
    }
}

private struct FixedAnonymousInstallationIdentity: AnonymousInstallationIdentityProviding {
    let installationID: String
}

private final class FixtureBundleMarker {}

private final class FixtureURLProtocol: URLProtocol, @unchecked Sendable {
    private struct FixtureResponse {
        var data: Data
        var headers: [String: String]
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var responses: [URL: FixtureResponse] = [:]

    static func register(_ data: Data, headers: [String: String], for url: URL) {
        lock.withLock {
            responses[url] = FixtureResponse(data: data, headers: headers)
        }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url,
              let client,
              let fixture = Self.fixture(for: url) else {
            return
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: fixture.headers
        )!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: fixture.data)
        client.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func fixture(for url: URL) -> FixtureResponse? {
        lock.withLock {
            responses[url]
        }
    }
}

@MainActor
private final class FixtureNavigationDelegate: NSObject, WKNavigationDelegate {
    private var result: Result<Void, Error>?
    private var continuation: CheckedContinuation<Void, Error>?

    func waitForFinish() async throws {
        if let result {
            return try result.get()
        }

        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        finish(.success(()))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: Error) {
        finish(.failure(error))
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: Error) {
        finish(.failure(error))
    }

    private func finish(_ result: Result<Void, Error>) {
        self.result = result
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }
}

extension TiebaReadOnlyServiceTests {
    @Test
    func publicPortraitOnlyAcceptsKnownSafeIdentifierOrCDN() {
        #expect(TiebaPublicPortrait.url("public.1.aabbccdd.fixture_01")?.absoluteString == "https://himg.bdimg.com/sys/portrait/item/public.1.aabbccdd.fixture_01")
        #expect(TiebaPublicPortrait.url("tb.1.fixture-01?t=123")?.absoluteString == "https://himg.bdimg.com/sys/portrait/item/tb.1.fixture-01?t=123")
        #expect(TiebaPublicPortrait.url("http://himg.bdimg.com/sys/portrait/item/fixture-original.png")?.scheme == "https")
        for value in ["", "../secret", "12345678/other", "public.1.aabbccdd?secret=value", "https://himg.bdimg.com.evil.invalid/avatar", "https://user@himg.bdimg.com/a", "https://himg.bdimg.com:444/a", "file:///etc/passwd", "https://example.invalid/avatar"] {
            #expect(TiebaPublicPortrait.url(value) == nil)
        }
    }
    @Test
    func personalizedPageKeepsConfirmedAuthorPortraitAndRejectsConflictAndOldFallback() throws {
        func row(id: UInt64, authorField: Int, rowAuthorID: UInt64, portrait: String?) -> Data {
            let author = ProtoFixture.concat(ProtoFixture.varint(2, 42), ProtoFixture.string(4, "合成作者"),
                                             portrait.map { ProtoFixture.string(5, $0) } ?? Data())
            return ProtoFixture.concat(ProtoFixture.varint(1, id), ProtoFixture.string(3, "合成帖子"),
                                      ProtoFixture.varint(56, rowAuthorID), ProtoFixture.message(authorField, author))
        }
        let body = ProtoFixture.message(2, ProtoFixture.concat(
            ProtoFixture.message(2, row(id: 11, authorField: 18, rowAuthorID: 42, portrait: "fixture-avatar-01")),
            ProtoFixture.message(2, row(id: 12, authorField: 18, rowAuthorID: 43, portrait: "fixture-avatar-01")),
            ProtoFixture.message(2, row(id: 13, authorField: 8, rowAuthorID: 42, portrait: "fixture-avatar-01")),
            ProtoFixture.message(2, row(id: 14, authorField: 18, rowAuthorID: 42, portrait: nil))))
        let page = try TiebaReadOnlyResponseDecoder().decodePersonalizedPostPage(from: body, page: 1)
        #expect(page.threads.map(\.id) == [11, 12, 13, 14])
        #expect(page.threads.map(\.avatarURL) == [TiebaPublicPortrait.url("fixture-avatar-01"), nil, nil, nil])
    }
    @Test
    func personalizedPageDecoderMapsThreadsAndSkipsMalformedRows() throws {
        let firstTextFragment = ProtoFixture.concat(
            ProtoFixture.varint(1, 0),
            ProtoFixture.string(2, "第一段")
        )
        let nonTextFragment = ProtoFixture.varint(1, 3)
        let secondTextFragment = ProtoFixture.concat(
            ProtoFixture.varint(1, 0),
            ProtoFixture.string(2, "第二段")
        )
        let valid = ProtoFixture.concat(
            ProtoFixture.varint(1, 42),
            ProtoFixture.string(3, "推荐标题"),
            ProtoFixture.varint(4, 7),
            ProtoFixture.string(28, "测试吧"),
            ProtoFixture.varint(45, 1_700_000_000),
            ProtoFixture.varint(124, 5),
            ProtoFixture.message(142, firstTextFragment),
            ProtoFixture.message(142, nonTextFragment),
            ProtoFixture.message(142, secondTextFragment),
            ProtoFixture.message(142, Data([0xFF]))
        )
        let titleFallback = ProtoFixture.concat(
            ProtoFixture.varint(1, 44),
            ProtoFixture.message(142, ProtoFixture.concat(ProtoFixture.varint(1, 0), ProtoFixture.string(2, "首帖标题")))
        )
        let malformed = ProtoFixture.varint(1, 43)
        let body = ProtoFixture.concat(
            ProtoFixture.message(1, Data()),
            ProtoFixture.message(2, ProtoFixture.concat(
                ProtoFixture.message(2, valid),
                ProtoFixture.message(2, malformed),
                ProtoFixture.message(2, titleFallback)
            ))
        )
        let page = try TiebaReadOnlyResponseDecoder().decodePersonalizedPostPage(from: body, page: 1)
        #expect(page.threads.count == 2)
        #expect(page.threads.first?.id == 42)
        #expect(page.threads.first?.forumName == "测试吧")
        #expect(page.threads.first?.agreeCount == 5)
        #expect(page.threads.first?.summary == "第一段第二段")
        #expect(page.threads.last?.title == "首帖标题")
        #expect(page.threads.last?.summary == "")
        #expect(page.hasMore)
    }

    @Test
    func personalizedPageDecoderAcceptsSuccessDataWithoutOptionalErrorEnvelope() throws {
        let author = ProtoFixture.string(4, "推荐作者")
        let thread = ProtoFixture.concat(
            ProtoFixture.varint(1, 99),
            ProtoFixture.string(3, "无错误包络标题"),
            ProtoFixture.message(18, author)
        )
        let body = ProtoFixture.message(
            2,
            ProtoFixture.message(2, thread)
        )

        let page = try TiebaReadOnlyResponseDecoder().decodePersonalizedPostPage(from: body, page: 1)

        #expect(page.threads.count == 1)
        #expect(page.threads.first?.id == 99)
        #expect(page.threads.first?.authorName == "推荐作者")
        #expect(page.hasMore)
    }
}


@MainActor
struct ForumThreadsPaginationTests {
    @Test func paginationDeduplicatesRetriesAndStopsRepeatedPages() async {
        let service = ForumPaginationFixture()
        let model = ForumThreadsModel(forumName: "swift", service: service)
        await model.loadIfNeeded()
        #expect(model.threads.map(\.id) == [100] && model.hasMore)
        await model.loadMore()
        #expect(model.threads.map(\.id) == [100] && model.appendError != nil)
        await model.loadMore()
        #expect(model.threads.map(\.id) == [100, 101] && model.hasMore)
        await model.loadMore()
        #expect(model.threads.map(\.id) == [100, 101] && !model.hasMore)
        let requested = service.requests
        #expect(requested == [1, 2, 2, 3])
    }
}

@MainActor
private final class ForumPaginationFixture: TiebaReadOnlyServing {
    private(set) var requests: [Int] = []
    private var failed = false
    func fetchThreads(_ request: TiebaThreadListRequest) async throws -> TiebaThreadPage {
        requests.append(request.page)
        if request.page == 2 && !failed { failed = true; throw TestError.offline }
        let ids: [Int64] = request.page == 1 ? [100, 100] : request.page == 2 ? [100, 101] : [101]
        let rows = ids.map { id in
            TiebaReadOnlyThread(id: id, forumID: 1, forumName: "swift", title: "帖子", summary: "",
                                authorName: "用户", replyCount: 0, viewCount: 0, createdAt: nil,
                                updatedAt: nil, isPinned: false, isGood: false)
        }
        return .init(forum: nil, page: .init(pageSize: 30, currentPage: request.page, totalCount: 3,
                     totalPage: 4, hasMore: true, hasPrevious: request.page > 1), threads: rows)
    }
    func fetchForumInfo(_ request: TiebaForumInfoRequest) async throws -> TiebaForumInfo { throw TestError.offline }
    func fetchPosts(_ request: TiebaPostPageRequest) async throws -> TiebaPostPage { throw TestError.offline }
    func fetchComments(_ request: TiebaCommentPageRequest) async throws -> TiebaCommentPage { throw TestError.offline }
    func search(_ request: TiebaSearchRequest) async throws -> TiebaSearchPage { throw TestError.offline }
    func fetchForumRecommendations() async throws -> [TiebaRecommendedForum] { throw TestError.offline }
    func fetchPersonalizedPosts(_ request: PersonalizedPostPageRequest) async throws -> TiebaPersonalizedPostPage { throw TestError.offline }
}


@MainActor
struct ThreadGalleryDragPolicyTests {
    @Test func onlyFitDownwardDominantLongDragDismisses() {
        let down = CGSize(width: 15, height: 60)
        #expect(ThreadGalleryDragPolicy.axis(translation: down, scale: 1) == .down)
        #expect(ThreadGalleryDragPolicy.axis(translation: CGSize(width: 100, height: 50), scale: 1) == .horizontal)
        #expect(ThreadGalleryDragPolicy.axis(translation: CGSize(width: 0, height: -150), scale: 1) == .other)
        #expect(ThreadGalleryDragPolicy.axis(translation: down, scale: 2) == .pan)
        #expect(!ThreadGalleryDragPolicy.shouldDismiss(axis: .down, translation: down, scale: 1, height: 700))
        #expect(!ThreadGalleryDragPolicy.shouldDismiss(axis: .down, translation: CGSize(width: 180, height: 200), scale: 1, height: 700))
        #expect(!ThreadGalleryDragPolicy.shouldDismiss(axis: .other, translation: CGSize(width: 0, height: 250), scale: 1, height: 700))
        #expect(!ThreadGalleryDragPolicy.shouldDismiss(axis: .pan, translation: CGSize(width: 0, height: 250), scale: 2, height: 700))
        #expect(ThreadGalleryDragPolicy.shouldDismiss(axis: .down, translation: CGSize(width: 15, height: 250), scale: 1, height: 700))
        #expect(ThreadGalleryDragPolicy.clampPan(CGSize(width: 900, height: -900), viewport: CGSize(width: 400, height: 800), scale: 2) == CGSize(width: 200, height: -400))
        #expect(ThreadGalleryDragPolicy.pageDirection(axis: .horizontal, translation: CGSize(width: -130, height: 20), scale: 1, width: 400) == 1)
        #expect(ThreadGalleryDragPolicy.pageDirection(axis: .horizontal, translation: CGSize(width: 130, height: 20), scale: 1, width: 400) == -1)
        #expect(ThreadGalleryDragPolicy.pageDirection(axis: .horizontal, translation: CGSize(width: 130, height: 20), scale: 2, width: 400) == nil)
        #expect(ThreadGalleryDragPolicy.pageDirection(axis: .down, translation: CGSize(width: 130, height: 20), scale: 1, width: 400) == nil)
        #expect(ThreadGalleryDragPolicy.threshold(height: 300) == 100)
        #expect(ThreadGalleryDragPolicy.threshold(height: 1200) == 180)
    }
}
