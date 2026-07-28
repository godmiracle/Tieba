//
//  TiebaUITests.swift
//  TiebaUITests
//
//  Created by vivian on 2026/7/27.
//

import XCTest

final class TiebaUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testHomeHotFeedLoadsAndRefreshesWithFixture() throws {
        let app = launchFixtureApp()

        XCTAssertTrue(app.navigationBars["首页"].waitForExistence(timeout: 5), "冷启动未进入首页")

        let firstThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-"))
            .firstMatch
        guard firstThread.waitForExistence(timeout: 5) else {
            let diagnostic = app.staticTexts["hot-feed-diagnostic"]
            let detail = diagnostic.exists ? "（\(diagnostic.label)）" : ""
            XCTFail("首页热榜首次加载没有出现热门帖子\(detail)")
            return
        }
        let firstTopic = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "热榜第"))
            .firstMatch
        XCTAssertTrue(firstTopic.exists, "首页热榜首次加载没有出现热门话题")
        XCTAssertFalse(app.staticTexts["无法加载热门内容"].exists, "首页热榜首次加载进入了失败状态")

        let refreshButton = app.buttons["refresh-hot-feed"]
        XCTAssertTrue(refreshButton.exists, "无法定位热门流刷新操作")
        firstThread.swipeUp()
        app.swipeDown()
        firstThread.swipeDown()
        refreshButton.tap()

        let refreshSucceeded = NSPredicate(format: "label CONTAINS %@", "最近刷新成功")
        let refreshExpectation = expectation(for: refreshSucceeded, evaluatedWith: refreshButton)
        let refreshResult = XCTWaiter.wait(for: [refreshExpectation], timeout: 5)
        XCTAssertEqual(
            refreshResult,
            .completed,
            "下拉刷新未报告成功；当前无障碍标签：\(refreshButton.label)"
        )
        XCTAssertTrue(firstThread.exists, "下拉刷新成功后热门帖子未保留")
        XCTAssertTrue(firstTopic.exists, "下拉刷新后热门话题未保留或重新出现")
        XCTAssertFalse(app.staticTexts["无法加载热门内容"].exists, "下拉刷新后首页热榜进入了失败状态")
    }

    @MainActor
    func testRecommendationFixtureNavigatesToForumThreadsAndAccountTabsRemainGated() throws {
        let app = launchFixtureApp()

        let homeContentSource = app.segmentedControls["home-content-source"]
        XCTAssertTrue(homeContentSource.waitForExistence(timeout: 5), "未找到首页内容分区控件")
        let recommendationSegment = homeContentSource.buttons["推荐"]
        XCTAssertTrue(recommendationSegment.waitForExistence(timeout: 5), "首页内容分区缺少推荐入口")
        recommendationSegment.tap()
        XCTAssertTrue(recommendationSegment.isSelected, "首页未切换到推荐分区")

        let recommendedForum = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-forum-101"))
            .firstMatch
        XCTAssertTrue(recommendedForum.waitForExistence(timeout: 5), "固定推荐样本未呈现")
        recommendedForum.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@", "forum-threads-101"))
                .firstMatch
                .waitForExistence(timeout: 5),
            "点击推荐吧后未进入吧内帖子列表"
        )

        let forumThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "forum-thread-row-20260728"))
            .firstMatch
        XCTAssertTrue(forumThread.waitForExistence(timeout: 5), "固定推荐吧样本未呈现帖子")
        forumThread.tap()
        let nativeReader = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "native-thread-detail"))
            .firstMatch
        XCTAssertTrue(nativeReader.waitForExistence(timeout: 5), "从推荐吧帖子未进入原生帖子详情")
        XCTAssertFalse(
            app.otherElements["web-reading-surface"].exists,
            "从推荐吧帖子打开详情不应回退到网页阅读器。"
        )

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let cases: [(tab: String, gate: String, label: String)] = [
            ("关注", "account-gate-following", "关注，需要登录"),
            ("消息", "account-gate-messages", "消息，需要登录"),
            ("我的", "account-gate-profile", "我的，需要登录")
        ]
        for item in cases {
            app.tabBars.buttons[item.tab].tap()
            let gate = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@", item.gate))
                .firstMatch
            XCTAssertTrue(gate.waitForExistence(timeout: 5))
            XCTAssertEqual(gate.label, item.label)
        }
    }

    @MainActor
    func testFixtureThreadOpensNativeThreadDetailFromHotFeed() throws {
        let app = launchFixtureApp()

        let threadRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-"))
            .firstMatch
        XCTAssertTrue(threadRow.waitForExistence(timeout: 5), "热门流没有提供可打开的帖子")
        threadRow.tap()

        let nativeReader = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "native-thread-detail"))
            .firstMatch
        XCTAssertTrue(
            nativeReader.waitForExistence(timeout: 5),
            "点击帖子后未进入原生帖子详情。"
        )
        XCTAssertFalse(
            app.otherElements["web-reading-surface"].exists,
            "帖子详情不应回退到网页阅读器。"
        )
    }

    @MainActor
    private func launchFixtureApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing-fixtures"]
        app.launch()
        return app
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
