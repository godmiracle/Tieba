import XCTest

final class LocalFilterUITests: XCTestCase {
    @MainActor
    func testLocalAuthorAndKeywordRulesUndoAndKeepSameNamedDifferentUser() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-local-filters"]
        app.launch()

        func row(_ id: Int) -> XCUIElement {
            app.descendants(matching: .any)["recommended-thread-row-\(id)"].firstMatch
        }
        let first = row(20_269_401), sameName = row(20_269_402), sameID = row(20_269_403)
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(sameName.exists && sameID.exists)
        first.press(forDuration: 0.8)
        let block = app.buttons["屏蔽此作者（本机）"]
        XCTAssertTrue(block.waitForExistence(timeout: 5))
        // Dismiss without committing: reversible context-menu action must not run.
        app.coordinate(withNormalizedOffset: .init(dx: 0.05, dy: 0.08)).tap()
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: block)
        wait(for: [dismissed], timeout: 5)
        XCTAssertTrue(first.isHittable && sameID.isHittable)
        first.press(forDuration: 0.8)
        XCTAssertTrue(block.waitForExistence(timeout: 5)); block.tap()
        let undo = app.buttons["local-filter-undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertFalse(first.isHittable)
        XCTAssertFalse(sameID.isHittable)
        XCTAssertTrue(sameName.isHittable)
        XCTAssertTrue(row(20_269_404).exists)
        undo.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.isHittable)

        app.tabBars.buttons["我的"].tap()
        let manage = app.descendants(matching: .any)["profile-local-filters-entry"].firstMatch
        XCTAssertTrue(manage.waitForExistence(timeout: 5)); manage.tap()
        let input = app.textFields["local-filter-keyword-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5)); input.tap(); input.typeText("  BLOCKME  ")
        let add = app.buttons["local-filter-add-keyword"]
        XCTAssertTrue(add.waitForExistence(timeout: 5)); add.tap()
        XCTAssertTrue(app.buttons["local-filter-undo"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.keyboards.firstMatch.exists, "Successful rule addition must dismiss the keyboard.")
        XCTAssertTrue(app.tabBars.buttons["首页"].isHittable)
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(sameName.waitForExistence(timeout: 5))
        XCTAssertFalse(first.isHittable)
        XCTAssertTrue(sameID.exists)
        app.tabBars.buttons["我的"].tap()
        let remove = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "解除屏蔽 BLOCKME")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5)); remove.tap()
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.isHittable)
    }

    @MainActor
    func testForumFilterKeepsServerPaginationAndUndoRestoresBothPages() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-local-filters"]
        app.launch()
        app.descendants(matching: .any)["home-search-entry"].firstMatch.tap()
        let query = app.textFields["search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5)); query.tap(); query.typeText("fixture")
        app.buttons["search-submit"].tap()
        let forum = app.descendants(matching: .any)["search-forum-result-1"].firstMatch
        XCTAssertTrue(forum.waitForExistence(timeout: 5)); forum.tap()
        let first = app.descendants(matching: .any)["forum-thread-row-20269501"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5)); first.press(forDuration: 0.8)
        let block = app.buttons["屏蔽此吧（本机）"]
        XCTAssertTrue(block.waitForExistence(timeout: 5)); block.tap()
        XCTAssertTrue(app.staticTexts["已加载帖子均被本机规则隐藏"].waitForExistence(timeout: 5))
        let more = app.buttons["forum-threads-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5)); more.tap()
        let completed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: more)
        wait(for: [completed], timeout: 5)
        XCTAssertTrue(app.staticTexts["已加载帖子均被本机规则隐藏"].exists)
        XCTAssertFalse(first.isHittable)
        app.buttons["local-filter-undo"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["forum-thread-row-20269502"].firstMatch.waitForExistence(timeout: 5))
    }
}
