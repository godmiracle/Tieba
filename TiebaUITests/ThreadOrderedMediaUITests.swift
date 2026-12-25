import XCTest

final class ThreadOrderedMediaUITests: XCTestCase {
    @MainActor
    func testOrderedMediaExplicitPlayFailureRetryAndReturn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-ordered-media"]
        app.launch()
        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.buttons["热榜"].tap()
        let thread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-")).firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 5))
        thread.tap()
        let before = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "视频前的内容[贴吧表情]")).firstMatch
        let after = app.staticTexts["视频后的内容"]
        let video = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-video-")).firstMatch
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        XCTAssertTrue(before.exists)
        XCTAssertTrue(after.exists)
        XCTAssertLessThan(before.frame.midY, video.frame.midY)
        XCTAssertLessThan(video.frame.midY, after.frame.midY)
        XCTAssertTrue(app.staticTexts["暂无法播放此视频"].exists)
        XCTAssertFalse(app.buttons["thread-video-close"].exists)
        video.tap()
        let retry = app.buttons["thread-video-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        app.buttons["thread-video-close"].tap()
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        XCTAssertTrue(before.exists)
    }
}
