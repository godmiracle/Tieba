import Foundation
import Testing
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
