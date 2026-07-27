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
    func testDiscoverHotFeedLoadsAndRefreshesOnDevice() throws {
        let app = XCUIApplication()
        app.launch()

        let firstThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-"))
            .firstMatch
        guard firstThread.waitForExistence(timeout: 20) else {
            let diagnostic = app.staticTexts["hot-feed-diagnostic"]
            let detail = diagnostic.exists ? "（\(diagnostic.label)）" : ""
            XCTFail("发现页首次加载没有出现热门帖子\(detail)")
            return
        }
        let firstTopic = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "热榜第"))
            .firstMatch
        XCTAssertTrue(firstTopic.exists, "发现页首次加载没有出现热门话题")
        XCTAssertFalse(app.staticTexts["无法加载热门内容"].exists, "发现页首次加载进入了失败状态")

        let refreshButton = app.buttons["refresh-hot-feed"]
        XCTAssertTrue(refreshButton.exists, "无法定位热门流刷新操作")
        firstThread.swipeUp()
        app.swipeDown()
        firstThread.swipeDown()
        refreshButton.tap()

        let refreshSucceeded = NSPredicate(format: "label CONTAINS %@", "最近刷新成功")
        let refreshExpectation = expectation(for: refreshSucceeded, evaluatedWith: refreshButton)
        let refreshResult = XCTWaiter.wait(for: [refreshExpectation], timeout: 20)
        XCTAssertEqual(
            refreshResult,
            .completed,
            "下拉刷新未报告成功；当前无障碍标签：\(refreshButton.label)"
        )
        XCTAssertTrue(firstThread.exists, "下拉刷新成功后热门帖子未保留")
        XCTAssertTrue(firstTopic.exists, "下拉刷新后热门话题未保留或重新出现")
        XCTAssertFalse(app.staticTexts["无法加载热门内容"].exists, "下拉刷新后发现页进入了失败状态")
    }

    @MainActor
    func testLiveThreadReaderPresentsControlledWebReadingSurfaceFromHotFeed() throws {
        let app = XCUIApplication()
        app.launch()

        let threadRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-"))
            .firstMatch
        XCTAssertTrue(threadRow.waitForExistence(timeout: 20), "热门流没有提供可打开的帖子")
        threadRow.tap()

        let webReader = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "web-reading-surface"))
            .firstMatch
        XCTAssertTrue(
            webReader.waitForExistence(timeout: 20),
            "点击真实热门帖子后未呈现受控 WebView 阅读面。"
        )
        XCTAssertFalse(
            app.otherElements["thread-reading-failed"].exists,
            "帖子阅读进入了应用内失败状态，不能将失败视为读帖成功。"
        )
        XCTAssertFalse(
            app.otherElements["in-app-safari-reader"].exists,
            "帖子详情不应呈现 Safari 阅读器。"
        )

        let readingSurface = XCTAttachment(screenshot: app.screenshot())
        readingSurface.name = "真实热门帖子-受控网页阅读面"
        readingSurface.lifetime = .keepAlways
        add(readingSurface)
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
