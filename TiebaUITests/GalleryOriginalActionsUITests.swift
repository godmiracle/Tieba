import XCTest

final class GalleryOriginalActionsUITests: XCTestCase {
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
