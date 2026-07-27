import Foundation
import Testing
import WebKit
@testable import Tieba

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
        FixtureURLProtocol.responseData = data
        FixtureURLProtocol.responseHeaders = ["Content-Type": contentType]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        let client = TiebaAPIClient(session: URLSession(configuration: configuration))
        return try await client.fetchTopics()
    }

    private func fetchFixtureThreads(_ data: Data) async throws -> [ThreadSummary] {
        FixtureURLProtocol.responseData = data
        FixtureURLProtocol.responseHeaders = ["Content-Type": "application/json"]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FixtureURLProtocol.self]
        let client = TiebaAPIClient(session: URLSession(configuration: configuration))
        return try await client.fetchThreads(topic: makeTopic(id: "fixture-topic", rank: 1), page: 1)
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

private final class FixtureBundleMarker {}

private final class FixtureURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var responseData = Data()
    nonisolated(unsafe) static var responseHeaders = ["Content-Type": "application/json"]

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url,
              let client else {
            return
        }
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: Self.responseHeaders
        )!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client.urlProtocol(self, didLoad: Self.responseData)
        client.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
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
