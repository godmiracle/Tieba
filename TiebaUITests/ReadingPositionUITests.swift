import XCTest

final class ReadingPositionUITests: XCTestCase {
    @MainActor
    func testMarkSecondPageReopenResumeAndClear() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing-fixtures", "-ui-testing-detail-multi-page"]
        app.launch()

        let home = app.segmentedControls["home-content-source"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        home.buttons["热榜"].tap()
        func openThread() {
            let row = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            row.tap()
        }
        func floor(_ number: Int) -> XCUIElement {
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@", "native-thread-post-floor-\(number)")).firstMatch
        }
        func readerList() -> XCUIElement {
            let table = app.tables.firstMatch
            let collection = app.collectionViews.firstMatch
            return table.exists ? table : (collection.exists ? collection : app.scrollViews.firstMatch)
        }
        openThread()
        XCTAssertTrue(floor(1).waitForExistence(timeout: 5))
        let mark = app.buttons["thread-mark-reading-13"]
        for _ in 0..<8 where !mark.isHittable { readerList().swipeUp() }
        XCTAssertTrue(mark.waitForExistence(timeout: 5))
        XCTAssertTrue(mark.isHittable, "第二页标记入口必须真正可点击")
        mark.tap()

        let menu = app.buttons["thread-reading-position-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue(menu.label.contains("13"))

        // Navigate back, then enter the same thread; no forced jump on entry.
        app.navigationBars.buttons.firstMatch.tap()
        openThread()
        XCTAssertTrue(floor(1).waitForExistence(timeout: 5))
        XCTAssertFalse(floor(13).exists)
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let resume = app.buttons["thread-resume-position"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap()
        XCTAssertTrue(floor(13).waitForExistence(timeout: 5))
        XCTAssertFalse(floor(1).exists)
        XCTAssertTrue(app.buttons["thread-mark-reading-13"].label.contains("已标记"))

        let firstPage = app.buttons["thread-resume-back-to-first-page"]
        if !firstPage.isHittable { readerList().swipeDown() }
        XCTAssertTrue(firstPage.waitForExistence(timeout: 5))
        firstPage.tap()
        XCTAssertTrue(floor(1).waitForExistence(timeout: 5))
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let clear = app.buttons["thread-clear-reading-position"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        if menu.exists {
            // New automatic progress is independent; manual clear must
            // remove only the hand pin, never implicitly erase auto progress.
            menu.tap()
            XCTAssertFalse(app.buttons["thread-resume-position"].exists)
            XCTAssertTrue(app.buttons["thread-resume-automatic"].exists)
        } else {
            XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        }
    }

    @MainActor
    func testUserScrollRecordsAutomaticAnchorWithoutReplacingHandPin() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing-fixtures", "-ui-testing-detail-multi-page"]
        app.launch()
        let home = app.segmentedControls["home-content-source"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        home.buttons["热榜"].tap()
        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let first = app.buttons["thread-mark-reading-1"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let menu = app.buttons["thread-reading-position-menu"]
        XCTAssertFalse(menu.exists, "Initial rendering is not a user scroll")
        first.tap()
        let reader = app.tables.firstMatch.exists ? app.tables.firstMatch :
            (app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch)
        let target = app.buttons["thread-mark-reading-13"]
        for _ in 0..<8 where !target.isHittable { reader.swipeUp() }
        XCTAssertTrue(target.isHittable)
        // Allow the single list-level idle debounce; menu now contains both
        // independent anchors. The manual pin must still be floor 1.
        let automaticMenuReady = NSPredicate(format: "exists == true")
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        // XCTest wait before opening the menu allows the observable model to settle.
        let settled = XCTNSPredicateExpectation(predicate: automaticMenuReady, object: target)
        wait(for: [settled], timeout: 5)
        // Closing and reopening the menu if needed must not create progress.
        menu.tap()
        let autoResume = app.buttons["thread-resume-automatic"]
        XCTAssertTrue(autoResume.waitForExistence(timeout: 5), "Visible user scrolling should produce an automatic anchor")
        let manualResume = app.buttons["thread-resume-position"]
        XCTAssertTrue(manualResume.exists)
        XCTAssertTrue(manualResume.label.contains("第1楼"))
        XCTAssertFalse(autoResume.label.contains("第1楼"))
        let autoLabel = autoResume.label
        guard let range = autoLabel.range(of: #"第[0-9]+楼"#, options: .regularExpression),
              let savedFloor = Int(autoLabel[range].dropFirst().dropLast()) else {
            XCTFail("自动续读必须提供真实可辨认楼层")
            return
        }
        XCTAssertGreaterThan(savedFloor, 1)

        // Dismiss the native menu, leave the reader, and re-enter the same
        // fixture thread. Actual automatic resume must find its stored floor,
        // not merely advertise a menu item.
        reader.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.55)).tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        XCTAssertTrue(autoResume.waitForExistence(timeout: 5))
        XCTAssertEqual(autoResume.label, autoLabel)
        autoResume.tap()
        let resumed = app.buttons["thread-mark-reading-\(savedFloor)"]
        XCTAssertTrue(resumed.waitForExistence(timeout: 8))
        XCTAssertTrue(resumed.isHittable, "自动续读必须恢复到实际可见目标楼层")
        XCTAssertFalse(resumed.label.contains("已标记"), "自动记录不能伪装成手动标记")
    }
}
