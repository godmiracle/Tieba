//
//  TiebaUITests.swift
//  TiebaUITests
//
//  Created by vivian on 2026/7/27.
//

import XCTest

final class TiebaUITests: XCTestCase {

    override func setUpWithError() throws {
        // Put setup code here. This method is called before the invocation of each test method in the class.

        // In UI tests it is usually best to stop immediately when a failure occurs.
        continueAfterFailure = false

        // In UI tests it’s important to set the initial state - such as interface orientation - required for your tests before they run. The setUp method is a good place to do this.
    }

    override func tearDownWithError() throws {
        // Put teardown code here. This method is called after the invocation of each test method in the class.
    }

    @MainActor
    func testHomeHotFeedLoadsAndRefreshesWithFixture() throws {
        let app = launchFixtureApp()

        XCTAssertTrue(app.navigationBars["首页"].waitForExistence(timeout: 5), "冷启动未进入首页")

        let homeContentSource = app.segmentedControls["home-content-source"]
        XCTAssertTrue(homeContentSource.waitForExistence(timeout: 5), "未找到首页内容分区控件")
        let hotSegment = homeContentSource.buttons["热榜"]
        hotSegment.tap()

        let firstThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-"))
            .firstMatch
        guard firstThread.waitForExistence(timeout: 5) else {
            let diagnostic = app.staticTexts["hot-feed-diagnostic"]
            let detail = diagnostic.exists ? "（\(diagnostic.label)）" : ""
            XCTFail("首页热榜首次加载没有出现热门帖子\(detail)")
            return
        }
        let firstTopic = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "热榜第"))
            .firstMatch
        XCTAssertTrue(firstTopic.exists, "首页热榜首次加载没有出现热门话题")
        XCTAssertFalse(app.staticTexts["无法加载热门内容"].exists, "首页热榜首次加载进入了失败状态")

        let refreshButton = app.buttons["refresh-hot-feed"]
        XCTAssertTrue(refreshButton.exists, "无法定位热门流刷新操作")
        firstThread.swipeUp()
        app.swipeDown()
        firstThread.swipeDown()
        refreshButton.tap()

        let refreshSucceeded = NSPredicate(format: "label CONTAINS %@", "最近刷新成功")
        let refreshExpectation = expectation(for: refreshSucceeded, evaluatedWith: refreshButton)
        let refreshResult = XCTWaiter.wait(for: [refreshExpectation], timeout: 5)
        XCTAssertEqual(
            refreshResult,
            .completed,
            "下拉刷新未报告成功；当前无障碍标签：\(refreshButton.label)"
        )
        XCTAssertTrue(firstThread.exists, "下拉刷新成功后热门帖子未保留")
        XCTAssertTrue(firstTopic.exists, "下拉刷新后热门话题未保留或重新出现")
        XCTAssertFalse(app.staticTexts["无法加载热门内容"].exists, "下拉刷新后首页热榜进入了失败状态")
    }

    @MainActor
    func testDefaultRecommendationPaginatesAndOpensNativeThreadDetail() throws {
        let app = launchFixtureApp()

        let homeContentSource = app.segmentedControls["home-content-source"]
        XCTAssertTrue(homeContentSource.waitForExistence(timeout: 5), "未找到首页内容分区控件")
        let recommendationSegment = homeContentSource.buttons["推荐"]
        XCTAssertTrue(recommendationSegment.waitForExistence(timeout: 5), "首页内容分区缺少推荐入口")
        XCTAssertTrue(recommendationSegment.isSelected, "首页冷启动未默认进入推荐分区")

        let firstRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260729"))
            .firstMatch
        XCTAssertTrue(firstRecommendedThread.waitForExistence(timeout: 5), "推荐默认入口未显示 fixture 帖子")
        XCTAssertFalse(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", "recommended-forum-"))
                .firstMatch
                .exists,
            "推荐帖子流不得回退为推荐贴吧。"
        )

        let loadMore = app.buttons["recommended-load-more"]
        XCTAssertTrue(loadMore.exists, "推荐流第一页未提供分页操作")
        let secondRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260740"))
            .firstMatch
        XCTAssertFalse(secondRecommendedThread.exists, "下滑前不应请求或展示推荐流第二页")

        let list = app.tables.firstMatch
        XCTAssertTrue(list.exists, "推荐帖子列表未显示")
        list.swipeUp()
        list.swipeUp()

        XCTAssertTrue(secondRecommendedThread.waitForExistence(timeout: 5), "继续下滑后推荐流第二页没有自动追加 fixture 帖子")

        list.swipeDown()
        list.swipeDown()
        XCTAssertTrue(firstRecommendedThread.waitForExistence(timeout: 5), "自动分页后无法回到第一页推荐帖子")
        firstRecommendedThread.tap()
        let nativeReader = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "native-thread-detail"))
            .firstMatch
        XCTAssertTrue(nativeReader.waitForExistence(timeout: 5), "推荐帖子未进入原生帖子详情")
        XCTAssertFalse(app.otherElements["web-reading-surface"].exists, "推荐帖子不应回退到网页阅读器")

        app.navigationBars.buttons.element(boundBy: 0).tap()

        let cases: [(tab: String, gate: String, label: String)] = [
            ("关注", "account-gate-following", "关注，需要登录"),
            ("消息", "account-gate-messages", "消息，需要登录")
        ]
        for item in cases {
            app.tabBars.buttons[item.tab].tap()
            let gate = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@", item.gate))
                .firstMatch
            XCTAssertTrue(gate.waitForExistence(timeout: 5))
            XCTAssertEqual(gate.label, item.label)
        }

        app.tabBars.buttons["我的"].tap()
        XCTAssertTrue(app.otherElements["profile-library"].waitForExistence(timeout: 5), "我的应展示本机资料库")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-browsing-row-20260700")).firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-favorite-row-20260700")).firstMatch.exists)
    }

    @MainActor
    func testFixtureThreadOpensNativeThreadDetailFromHotFeed() throws {
        let app = launchFixtureApp()

        let homeContentSource = app.segmentedControls["home-content-source"]
        XCTAssertTrue(homeContentSource.waitForExistence(timeout: 5), "未找到首页内容分区控件")
        homeContentSource.buttons["热榜"].tap()

        let threadRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-row-"))
            .firstMatch
        XCTAssertTrue(threadRow.waitForExistence(timeout: 5), "热门流没有提供可打开的帖子")
        threadRow.tap()

        let nativeReader = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "native-thread-detail"))
            .firstMatch
        XCTAssertTrue(
            nativeReader.waitForExistence(timeout: 5),
            "点击帖子后未进入原生帖子详情。"
        )
        XCTAssertFalse(
            app.otherElements["web-reading-surface"].exists,
            "帖子详情不应回退到网页阅读器。"
        )
    }

    @MainActor
    func testLocalProfileFixtureOpensDetailTogglesFavoriteAndClearsBrowsing() throws {
        let app = launchFixtureApp()
        app.tabBars.buttons["我的"].tap()

        let history = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-browsing-row-20260700"))
            .firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5), "本机浏览记录 fixture 未出现")
        history.tap()

        let reader = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "native-thread-detail"))
            .firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 5), "从本机资料未进入原生详情")
        let favorite = app.buttons["toggle-local-favorite"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 5), "原生详情缺少本机收藏操作")
        XCTAssertEqual(favorite.label, "取消本机收藏", "fixture 初始收藏状态不正确")
        favorite.tap()
        XCTAssertEqual(favorite.label, "收藏到本机", "取消收藏后无障碍状态未更新")
        favorite.tap()
        XCTAssertEqual(favorite.label, "取消本机收藏", "重新收藏后无障碍状态未更新")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let menu = app.buttons["profile-library-actions"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "本机资料缺少清除菜单")
        menu.tap()
        let clearBrowsing = app.buttons["清空浏览记录"]
        XCTAssertTrue(clearBrowsing.waitForExistence(timeout: 5), "缺少清空浏览记录操作")
        clearBrowsing.tap()
        let confirm = app.buttons["confirm-clear-browsing"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "清除浏览记录未要求确认")
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-browsing-empty")).firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testFavoriteFromDetailImmediatelyAppearsInProfile() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-empty-profile"])

        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), "未找到首页内容分区控件")
        source.buttons["热榜"].tap()

        let thread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "thread-row-20260728"))
            .firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 5), "空资料库 fixture 未提供可打开的热帖")
        thread.tap()

        let favorite = app.buttons["toggle-local-favorite"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 5), "原生详情缺少本机收藏操作")
        XCTAssertEqual(favorite.label, "收藏到本机", "空资料库 fixture 的帖子不应预先收藏")
        favorite.tap()
        XCTAssertEqual(favorite.label, "取消本机收藏", "收藏后的详情状态未更新")

        app.tabBars.buttons["我的"].tap()
        let favoriteRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-favorite-row-20260728"))
            .firstMatch
        XCTAssertTrue(favoriteRow.waitForExistence(timeout: 5), "收藏后切换到我的应立即显示本机收藏")
    }

    @MainActor
    func testLocalProfileEmptyFixtureAndAccountTabsStayGated() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-empty-profile"])
        app.tabBars.buttons["我的"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-browsing-empty")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-favorites-empty")).firstMatch.exists)

        for (tab, identifier) in [("关注", "account-gate-following"), ("消息", "account-gate-messages")] {
            app.tabBars.buttons[tab].tap()
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", identifier)).firstMatch.waitForExistence(timeout: 5))
        }
    }

    @MainActor
    private func launchFixtureApp(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing-fixtures"] + extraArguments
        app.launch()
        return app
    }

    @MainActor
    func testLaunchPerformance() throws {
        // This measures how long it takes to launch your application.
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            XCUIApplication().launch()
        }
    }
}

extension TiebaUITests {
    @MainActor
    func testAccountGateFixtureReportsUnavailableAndAuthenticatedLogoutWithoutProtectedContent() throws {
        let unavailableApp = launchFixtureApp(extraArguments: ["-ui-testing-account-unavailable"])
        unavailableApp.tabBars.buttons["关注"].tap()
        let unavailableLogin = unavailableApp.buttons["account-login"]
        XCTAssertTrue(unavailableLogin.waitForExistence(timeout: 5))
        unavailableLogin.tap()
        XCTAssertTrue(unavailableApp.staticTexts["当前版本无法验证官方登录"].waitForExistence(timeout: 5))
        XCTAssertFalse(unavailableApp.staticTexts["已验证，功能即将开放"].exists)

        let authenticatedApp = launchFixtureApp()
        authenticatedApp.tabBars.buttons["消息"].tap()
        let login = authenticatedApp.buttons["account-login"]
        XCTAssertTrue(login.waitForExistence(timeout: 5))
        login.tap()
        XCTAssertTrue(authenticatedApp.staticTexts["已验证，功能即将开放"].waitForExistence(timeout: 5))
        XCTAssertFalse(authenticatedApp.tables.firstMatch.exists, "账户可行性阶段不得展示消息业务列表")
        let logout = authenticatedApp.buttons["account-logout"]
        XCTAssertTrue(logout.exists)
        logout.tap()
        let confirm = authenticatedApp.buttons["confirm-account-logout"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(authenticatedApp.buttons["account-login"].waitForExistence(timeout: 5))
    }
}
