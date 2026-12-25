import XCTest

final class ThreadListMediaUITests: XCTestCase {
    @MainActor
    func testRecommendationDirectGalleryAndVideoThenTextOpensDetail() throws {
        let app = launchMediaFixture()
        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.buttons["推荐"].tap()
        try verifyMedia(app, threadID: 20_269_800, rowPrefix: "recommended-thread-row")
    }

    @MainActor
    func testForumListDirectGalleryAndVideoThenTextOpensDetail() throws {
        let app = launchMediaFixture()
        let entry = app.descendants(matching: .any)["home-search-entry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5)); entry.tap()
        let query = app.textFields["search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5)); query.tap(); query.typeText("fixture")
        app.buttons["search-submit"].tap()
        let result = app.descendants(matching: .any)["search-forum-result-1"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5)); result.tap()
        try verifyMedia(app, threadID: 20_269_801, rowPrefix: "forum-thread-row")
    }

    @MainActor
    func testHotDirectGalleryAndVideoThenTextOpensDetail() throws {
        let app = launchMediaFixture()
        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.buttons["热榜"].tap()
        try verifyMedia(app, threadID: 20_269_802, rowPrefix: "thread-row", hasOriginal: false)
    }

    @MainActor
    private func launchMediaFixture() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-list-media"]
        app.launch()
        return app
    }

    @MainActor
    private func verifyMedia(_ app: XCUIApplication, threadID: Int, rowPrefix: String, hasOriginal: Bool = true) throws {
        let first = app.buttons["list-media-image-\(threadID)-0"]
        let second = app.buttons["list-media-image-\(threadID)-1"]
        let video = app.buttons["list-media-video-\(threadID)"]
        let reader = app.descendants(matching: .any)["native-thread-detail"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(second.exists)
        XCTAssertTrue(video.exists)
        XCTAssertFalse(app.buttons["list-media-image-\(threadID)-2"].exists)
        XCTAssertFalse(app.buttons["thread-video-close"].exists, "Feed must not autoplay")
        second.tap()
        let gallery = app.buttons["thread-gallery-close"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["thread-gallery-index"].label, "2 / 4")
        XCTAssertFalse(reader.exists, "Image taps must not open thread detail")
        if !hasOriginal {
            app.buttons["thread-gallery-original-menu"].tap()
            let absent = app.buttons["当前图片没有可确认的原图"]
            XCTAssertTrue(absent.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["保存当前原图"].exists)
            absent.tap()
            let confirmation = app.alerts.buttons["好"]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            confirmation.tap()
        }
        gallery.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertFalse(reader.exists)
        video.tap()
        XCTAssertTrue(app.buttons["thread-video-retry"].waitForExistence(timeout: 5), "Expected deterministic offline fixture")
        app.buttons["thread-video-close"].tap()
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        XCTAssertFalse(reader.exists, "Video taps must not open thread detail")
        let row = app.descendants(matching: .any)["\(rowPrefix)-\(threadID)"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(reader.waitForExistence(timeout: 5))
    }
}
