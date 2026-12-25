import XCTest

final class TiebaAppVersionUITests: XCTestCase {
    @MainActor
    func testProfileShowsInstalledDevelopmentVersion() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-ui-testing-fixtures"]
        app.launch()
        app.tabBars.buttons["我的"].tap()
        let row = app.descendants(matching: .any)["tieba-current-version"].firstMatch
        for _ in 0..<3 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        let value = try XCTUnwrap(row.value as? String)
        XCTAssertTrue(value.range(of: #"^0\.\d+\.\d+ \(\d+\)$"#, options: .regularExpression) != nil,
                      "应展示安装包的真实开发版本和构建号：\(value)")
    }
}
