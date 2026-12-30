import XCTest

final class NestedCommentsUITests: XCTestCase {
    @MainActor
    func testMissingFloorAndOverlappingPageKeepPaginationAvailable() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-nested-comments", "-ui-testing-nested-sparse"]
        app.launch()
        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.buttons["热榜"].tap()
        let thread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-")).firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 8)); thread.tap()
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-comments-")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8)); entry.tap()
        XCTAssertTrue(app.staticTexts["楼中楼测试回复 301"].waitForExistence(timeout: 8))
        let more = app.buttons["thread-comments-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5)); more.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5)); more.tap()
        XCTAssertTrue(app.staticTexts["楼中楼测试回复 303"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.staticTexts.matching(identifier: "楼中楼测试回复 302").count, 1)
        XCTAssertFalse(more.exists)
    }

    @MainActor
    func testOpenFloorCommentsLoadMoreRetryAndReturn() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-nested-comments"]
        app.launch()
        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.buttons["热榜"].tap()
        let thread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-")).firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 5))
        thread.tap()
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-comments-")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertTrue(entry.label.contains("3"))
        let originalY = entry.frame.midY
        XCTAssertFalse(app.staticTexts["楼中楼测试回复 301"].exists)
        entry.tap()
        XCTAssertTrue(app.staticTexts["楼中楼测试回复 301"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["楼中楼测试回复 302"].exists)
        let more = app.buttons["thread-comments-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let retry = app.buttons["thread-comments-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["楼中楼测试回复 301"].exists)
        retry.tap()
        XCTAssertTrue(app.staticTexts["楼中楼测试回复 303"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "楼中楼测试回复 302").count, 1)
        XCTAssertFalse(more.exists)
        app.buttons["thread-comments-close"].tap()
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertEqual(entry.frame.midY, originalY, accuracy: 10)
    }
}
