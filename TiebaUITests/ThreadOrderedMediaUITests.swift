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
        let before = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "视频前的内容image_emoticon99")).firstMatch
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

    @MainActor
    func testRichBodyPreservesFallbackMentionAndConfirmsLinkWithoutOpening() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-rich-body"]
        app.launch()
        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.buttons["热榜"].tap()
        let thread = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-")).firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 5)); thread.tap()
        let detail = app.descendants(matching: .any)["native-thread-detail"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 8))
        let rich = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-rich-")).firstMatch
        XCTAssertTrue(rich.waitForExistence(timeout: 8))
        XCTAssertTrue(rich.label.contains("@未知用户"))
        XCTAssertTrue(rich.label.contains("image_emoticon1000"))
        XCTAssertTrue(rich.label.contains("真实回退文字"))
        let link = rich.links.matching(NSPredicate(format: "label CONTAINS %@", "安全示例链接")).firstMatch
        if link.exists && link.isHittable { link.tap() }
        else {
            // Fixture deliberately uses a separate second line for the
            // inline link when SwiftUI exposes one Text accessibility node.
            rich.coordinate(withNormalizedOffset: .init(dx: 0.20, dy: 0.50)).tap()
        }
        let confirm = app.alerts["打开网页？"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertTrue(confirm.staticTexts["https://example.invalid/fixture"].exists)
        confirm.buttons["取消"].tap()
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(rich.exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "tieba-rich-body-fixture"
        shot.lifetime = .keepAlways; add(shot)
    }

}
