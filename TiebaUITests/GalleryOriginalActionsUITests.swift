import XCTest

final class GalleryOriginalActionsUITests: XCTestCase {
    @MainActor
    func testOptInOriginalOnlyCurrentPageAndFailureKeepsPreview() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-gallery-originals"]
        app.launch()
        app.tabBars.buttons["我的"].tap()
        let toggle = app.switches["profile-auto-original-images"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        let startedEnabled = (toggle.value as? String) == "1"
        if !startedEnabled { toggle.tap() }
        defer {
            if !startedEnabled {
                app.tabBars.buttons["我的"].tap()
                if toggle.waitForExistence(timeout: 4), (toggle.value as? String) == "1" { toggle.tap() }
            }
        }
        app.tabBars.buttons["首页"].tap()
        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 8)); source.buttons["热榜"].tap()
        let thread = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-")).firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 8)); thread.tap()
        let thumb = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-image-")).firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 8)); thumb.tap()
        let loaded = app.staticTexts["thread-gallery-original-loaded"]
        let fallback = app.staticTexts["thread-gallery-original-fallback"]
        XCTAssertTrue(loaded.waitForExistence(timeout: 8))
        app.swipeLeft()
        XCTAssertTrue(fallback.waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["thread-gallery-image-1"].firstMatch.exists)
        XCTAssertFalse(loaded.exists)
        app.buttons["thread-gallery-close"].tap()
        XCTAssertTrue(thumb.waitForExistence(timeout: 8))
        // 返回首页后恢复原测试机偏好，不触及记录或账号。
        app.navigationBars.buttons.firstMatch.tap()
    }

    @MainActor
    func testOriginalMenuPrepareSharePartialSaveAndClose() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures", "-ui-testing-gallery-originals"]
        app.launch()
        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        source.buttons["热榜"].tap()
        let thread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-")).firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 5))
        thread.tap()
        let thumb = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-image-")).firstMatch
        XCTAssertTrue(thumb.waitForExistence(timeout: 5))
        thumb.tap()
        let menu = app.buttons["thread-gallery-original-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["分享当前原图"].tap()
        XCTAssertTrue(app.staticTexts["测试原图已准备"].waitForExistence(timeout: 5))
        app.buttons["关闭测试分享"].tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["保存全部原图"].tap()
        let receipt = app.alerts["原图操作"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 5))
        XCTAssertTrue(receipt.staticTexts["已保存 1 张，1 张失败，1 张无可确认原图。"].exists)
        receipt.buttons["好"].tap()
        app.buttons["thread-gallery-close"].tap()
        XCTAssertTrue(thumb.waitForExistence(timeout: 5))
    }
}
