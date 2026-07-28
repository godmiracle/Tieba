import Foundation
import Testing
import WebKit
@testable import Tieba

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

@Suite
struct AccountGatedTabTests {
    @Test(arguments: [
        (AccountGatedTab.following, "登录后可查看已关注贴吧的新帖。", "account-gate-following"),
        (AccountGatedTab.messages, "登录后可查看回复、@、赞和系统通知。", "account-gate-messages"),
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
