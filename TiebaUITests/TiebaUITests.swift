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
    func testLiveThreadReaderShowsOnlyNativeSurface() throws {
        let app = XCUIApplication()
        app.launch()

        let threadRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-"))
            .firstMatch
        XCTAssertTrue(threadRow.waitForExistence(timeout: 20), "热门流没有提供可打开的帖子")
        threadRow.tap()

        let nativeOutcome = app.descendants(matching: .any)
            .matching(NSPredicate(
                format: "identifier == %@ OR identifier == %@",
                "native-thread-detail",
                "native-thread-unavailable"
            ))
            .firstMatch
        XCTAssertTrue(nativeOutcome.waitForExistence(timeout: 40), "帖子详情未收敛为原生内容或原生失败状态")
        XCTAssertFalse(app.webViews.firstMatch.exists, "帖子详情不应展示完整网页")
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}
