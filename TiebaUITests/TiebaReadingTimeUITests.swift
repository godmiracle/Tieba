import XCTest

final class TiebaReadingTimeUITests: XCTestCase {
    @MainActor
    func testTimeLabelsOnHomeDetailAndNestedReplies() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-reading-times"]
        app.launch()
        let segment = app.segmentedControls["home-content-source"]
        XCTAssertTrue(segment.waitForExistence(timeout: 8))
        segment.buttons["热榜"].tap()
        let row = app.descendants(matching: .any)["thread-row-20260728"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        XCTAssertTrue(row.label.contains("发布 昨天 12:34") ||
                      row.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "发布 昨天 12:34")).firstMatch.exists)
        row.tap()
        let timestamp = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "发布 昨天 12:34")).firstMatch
        XCTAssertTrue(timestamp.waitForExistence(timeout: 8))
        let entry = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-comments-")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 8))
        entry.tap()
        let reply = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "回复 昨天 12:34")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 8))
        app.buttons["thread-comments-close"].tap()
        XCTAssertTrue(timestamp.waitForExistence(timeout: 8))
    }

    @MainActor
    func testForumSortingSelectsActualReplyOrPublicationTime() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-reading-times"]
        app.launch()
        let search = app.descendants(matching: .any)["home-search-entry"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8)); search.tap()
        let query = app.textFields["search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.tap(); query.typeText("fixture")
        app.buttons["search-submit"].tap()
        let forum = app.descendants(matching: .any)["search-forum-result-1"].firstMatch
        XCTAssertTrue(forum.waitForExistence(timeout: 5)); forum.tap()

        let replyList = app.descendants(matching: .any)["forum-thread-list-latestReply"].firstMatch
        let replyDate = replyList.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "最后回复 昨天 12:34")).firstMatch
        XCTAssertTrue(replyDate.waitForExistence(timeout: 8))
        let sort = app.buttons["forum-sort-menu"]
        XCTAssertTrue(sort.waitForExistence(timeout: 5)); sort.tap()
        let published = app.buttons["forum-sort-latestPublished"]
        XCTAssertTrue(published.waitForExistence(timeout: 5)); published.tap()
        let publishedList = app.descendants(matching: .any)["forum-thread-list-latestPublished"].firstMatch
        let date = publishedList.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "发布 ")).firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 8))
        XCTAssertFalse(date.label.contains("昨天"), "不得以最后回复时间冒充发帖时间")
        XCTAssertFalse(date.label.contains("最后回复"))
    }

}
