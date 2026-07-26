import Foundation
import Testing
import WebKit
@testable import Tieba

@MainActor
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
    let topics: [HotTopic]
    let threads: [HotTopic.ID: [ThreadSummary]]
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
