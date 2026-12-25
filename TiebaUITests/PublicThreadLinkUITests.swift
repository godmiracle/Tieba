import XCTest

final class PublicThreadLinkUITests: XCTestCase {
    @MainActor func testExplicitPublicLinkOpensNativeVerifiedReaderAndHistory() {
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing-fixtures"]
        app.launch()
        let profile = app.tabBars.buttons["我的"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        profile.tap()
        let entry = app.buttons["profile-public-link-entry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        let input = app.textFields["public-thread-link-input"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText("https://tieba.baidu.com/p/20260701?share=test")
        app.buttons["public-thread-link-open"].tap()
        let reader = app.descendants(matching: .any)["native-thread-detail"].firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["固定原生详情内容。"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        let history = app.buttons["profile-browsing-entry"]
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.tap()
        let visited = app.descendants(matching: .any)["profile-browsing-row-20260701"].firstMatch
        XCTAssertTrue(visited.waitForExistence(timeout: 5))
    }
}
