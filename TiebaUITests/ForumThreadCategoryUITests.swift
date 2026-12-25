import XCTest

final class ForumThreadCategoryUITests: XCTestCase {
    @MainActor
    func testForumCategoriesSwipeTapSortAndRetainPagination() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-forum-sorting"]
        app.launch()
        app.descendants(matching: .any)["home-search-entry"].firstMatch.tap()
        let query = app.textFields["search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.tap(); query.typeText("fixture")
        app.buttons["search-submit"].tap()
        let forum = app.descendants(matching: .any)["search-forum-result-1"].firstMatch
        XCTAssertTrue(forum.waitForExistence(timeout: 5)); forum.tap()

        func row(_ id: Int) -> XCUIElement {
            app.descendants(matching: .any)["forum-thread-row-\(id)"].firstMatch
        }
        XCTAssertTrue(row(20_261_101).waitForExistence(timeout: 8))
        let more = app.buttons["forum-threads-more"]
        let replyList = app.descendants(matching: .any)["forum-thread-list-latestReply"].firstMatch
        for _ in 0..<5 where !more.isHittable { replyList.swipeUp() }
        XCTAssertTrue(more.waitForExistence(timeout: 5)); more.tap()
        let loadedLastRow = row(20_261_113)
        for _ in 0..<3 where !loadedLastRow.isHittable { replyList.swipeUp() }
        XCTAssertTrue(loadedLastRow.isHittable)
        let originalY = loadedLastRow.frame.midY

        let sort = app.buttons["forum-sort-menu"]
        XCTAssertTrue(sort.waitForExistence(timeout: 5)); sort.tap()
        let publish = app.buttons["forum-sort-latestPublished"]
        XCTAssertTrue(publish.waitForExistence(timeout: 5)); publish.tap()
        let publishedRow = row(20_261_201)
        XCTAssertTrue(publishedRow.waitForExistence(timeout: 5) && publishedRow.isHittable)
        // Cached offscreen Lists intentionally stay mounted so scrolling is restored.
        // Verify the previously visible endpoint cannot be interacted with.
        XCTAssertFalse(loadedLastRow.isHittable, "Inactive sort must not expose its old visible row.")

        let list = app.descendants(matching: .any)["forum-thread-list-latestPublished"].firstMatch
        list.swipeLeft()
        let featuredRow = row(20_261_301)
        XCTAssertTrue(featuredRow.waitForExistence(timeout: 8) && featuredRow.isHittable)
        XCTAssertFalse(publishedRow.isHittable, "Inactive published page must not receive taps.")
        let featuredList = app.descendants(matching: .any)["forum-thread-list-featured"].firstMatch
        featuredList.swipeRight()
        XCTAssertTrue(row(20_261_201).waitForExistence(timeout: 8))
        XCTAssertTrue(sort.label.contains("最新发布"))

        sort.tap()
        let reply = app.buttons["forum-sort-latestReply"]
        XCTAssertTrue(reply.waitForExistence(timeout: 5)); reply.tap()
        XCTAssertTrue(loadedLastRow.waitForExistence(timeout: 5))
        XCTAssertTrue(loadedLastRow.isHittable, "Previously visible row should retain its reading position.")
        XCTAssertLessThan(abs(loadedLastRow.frame.midY - originalY), 20)
        XCTAssertFalse(more.exists, "Previously completed pagination should remain complete.")

        let picker = app.segmentedControls["forum-category-picker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.buttons["精华"].tap()
        XCTAssertTrue(row(20_261_301).waitForExistence(timeout: 5))
        picker.buttons["最新"].tap()
        XCTAssertTrue(loadedLastRow.waitForExistence(timeout: 5))
        XCTAssertTrue(loadedLastRow.isHittable)
    }
}
