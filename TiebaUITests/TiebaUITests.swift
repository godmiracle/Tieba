//
//  TiebaUITests.swift
//  TiebaUITests
//
//  Created by vivian on 2026/7/27.
//

import XCTest

final class TiebaUITests: XCTestCase {
    @MainActor
    func testHomepageDisplaysConfirmedPortraitAndFallback() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-home-avatars"])
        let first = app.descendants(matching: .any)["recommended-thread-row-20260729"].firstMatch
        let second = app.descendants(matching: .any)["recommended-thread-row-20260730"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(second.waitForExistence(timeout: 8))
        XCTAssertTrue(first.label.contains("作者头像"), first.debugDescription)
        XCTAssertTrue(second.label.contains("默认头像"), second.debugDescription)
    }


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
    func testHomeChannelSwipesAndTabReselectKeepPositions() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-recommendation-multi-page"])
        let segments = app.segmentedControls["home-content-source"]
        let recommended = segments.buttons["推荐"]
        let hot = segments.buttons["热榜"]
        let first = app.descendants(matching: .any)["recommended-thread-row-20260729"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        XCTAssertTrue(recommended.isSelected)

        // Vertical drags must scroll the recommendation feed without switching.
        let collection = app.collectionViews.firstMatch
        let list = app.tables.firstMatch.exists ? app.tables.firstMatch :
            (collection.exists ? collection : app.scrollViews.firstMatch)
        XCTAssertTrue(list.exists)
        list.swipeUp()
        list.swipeUp()
        XCTAssertTrue(recommended.isSelected)
        XCTAssertFalse(first.isHittable, "Recommendation was not actually scrolled.")
        let rowCandidates = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "recommended-thread-row-"))
        let marker = try XCTUnwrap(rowCandidates.allElementsBoundByIndex.first {
            $0.isHittable && $0.frame.midY > app.frame.height * 0.35 && $0.frame.midY < app.frame.height * 0.75
        })
        let markerID = marker.identifier
        let originalY = marker.frame.midY
        marker.swipeLeft()
        let hotSelected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in hot.isSelected }, object: hot)
        wait(for: [hotSelected], timeout: 8)
        let hotRow = app.descendants(matching: .any)["thread-row-20260728"].firstMatch
        XCTAssertTrue(hotRow.waitForExistence(timeout: 8) && hotRow.isHittable)
        XCTAssertFalse(app.descendants(matching: .any)[markerID].firstMatch.isHittable, "Inactive cached source must not receive touches.")
        hotRow.swipeLeft()
        XCTAssertTrue(hot.isSelected, "Hot is the last channel; never wrap to recommendation.")

        // The horizontal topic strip and its tap action own their own gestures.
        let topicStrip = app.descendants(matching: .any)["home-hot-topic-strip"].firstMatch
        XCTAssertTrue(topicStrip.waitForExistence(timeout: 5))
        topicStrip.swipeRight()
        XCTAssertTrue(hot.isSelected, "Dragging the topic strip must not switch sources.")
        let topic = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "热榜第")).firstMatch
        XCTAssertTrue(topic.exists); topic.tap()
        XCTAssertTrue(hot.isSelected)
        hotRow.swipeRight()
        let recommendationSelected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in recommended.isSelected }, object: recommended)
        wait(for: [recommendationSelected], timeout: 8)
        let restored = app.descendants(matching: .any)[markerID].firstMatch
        XCTAssertTrue(restored.waitForExistence(timeout: 5) && restored.isHittable)
        XCTAssertLessThan(abs(restored.frame.midY - originalY), 30)
        XCTAssertFalse(first.isHittable)

        // Returning from a different native tab keeps the active feed position.
        app.tabBars.buttons["我的"].tap()
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(restored.waitForExistence(timeout: 5) && restored.isHittable)
        XCTAssertLessThan(abs(restored.frame.midY - originalY), 30)
        XCTAssertTrue(recommended.isSelected && !first.isHittable)

        // A second tap on the already-selected native tab is the only reset.
        app.tabBars.buttons["首页"].tap()
        let top = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: first)
        wait(for: [top], timeout: 5)
        XCTAssertTrue(recommended.isSelected)
        hot.tap()
        XCTAssertTrue(hotRow.waitForExistence(timeout: 5))
        app.tabBars.buttons["首页"].tap()
        XCTAssertTrue(hot.isSelected, "Reselecting the tab must never switch sources.")
    }

    @MainActor
    func testGalleryPullDismissPreservesPageZoomAndReadingPosition() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-gallery-pull"])
        app.tabBars.buttons["我的"].tap()
        app.descendants(matching: .any)["profile-browsing-entry"].firstMatch.tap()
        let history = app.descendants(matching: .any)["profile-browsing-row-20260700"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5)); history.tap()
        let thumb = app.buttons["thread-image-202607001-0"]
        XCTAssertTrue(thumb.waitForExistence(timeout: 8))
        for _ in 0..<3 where !thumb.isHittable { app.swipeUp() }
        XCTAssertTrue(thumb.isHittable)
        let originalY = thumb.frame.midY
        thumb.tap()
        let close = app.buttons["thread-gallery-close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        let first = app.descendants(matching: .any)["thread-gallery-image-0"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        func drag(_ dy: CGFloat) {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
            let end = start.withOffset(CGVector(dx: 0, dy: dy))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        drag(50)
        XCTAssertTrue(close.exists, "Short pull rebounds")
        drag(-200)
        XCTAssertTrue(close.exists, "Upward drag stays")
        app.swipeLeft()
        let indicator = app.staticTexts["thread-gallery-index"]
        let page = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "2 / 2"), object: indicator)
        wait(for: [page], timeout: 5)
        let second = app.descendants(matching: .any)["thread-gallery-image-1"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        app.swipeRight()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1 / 2"), object: indicator)], timeout: 5)
        XCTAssertTrue(close.exists, "Gallery right swipe must stay in the gallery rather than pop detail.")
        app.swipeLeft()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "2 / 2"), object: indicator)], timeout: 5)
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        second.doubleTap()
        let zoom = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "200%"), object: second)
        wait(for: [zoom], timeout: 5)
        drag(240)
        XCTAssertTrue(close.exists, "Zoomed drag must pan rather than dismiss")
        XCTAssertEqual(indicator.label, "2 / 2")
        second.doubleTap()
        let reset = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "100%"), object: second)
        wait(for: [reset], timeout: 5)
        drag(260)
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: close)
        wait(for: [gone], timeout: 5)
        XCTAssertTrue(thumb.waitForExistence(timeout: 5))
        XCTAssertLessThan(abs(thumb.frame.midY - originalY), 10)
    }

    @MainActor
    func testReadingFoundationsForumPaginationAndHistory() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-reading-foundations"])
        app.descendants(matching: .any)["home-search-entry"].firstMatch.tap()
        let query = app.textFields["search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.tap(); query.typeText("fixture")
        app.buttons["search-submit"].tap()
        let forum = app.descendants(matching: .any)["search-forum-result-1"].firstMatch
        XCTAssertTrue(forum.waitForExistence(timeout: 5)); forum.tap()
        let more = app.buttons["forum-threads-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5)); more.tap()
        let second = app.descendants(matching: .any)["forum-thread-row-20260799"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertFalse(more.exists)
        second.tap()
        let image = app.buttons["thread-image-202607991-0"]
        XCTAssertTrue(image.waitForExistence(timeout: 5)); image.tap()
        XCTAssertTrue(app.buttons["thread-gallery-close"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["图片加载失败"].waitForExistence(timeout: 5))
        app.buttons["thread-gallery-close"].tap()
        app.tabBars.buttons["我的"].tap()
        app.descendants(matching: .any)["profile-browsing-entry"].firstMatch.tap()
        let history = app.descendants(matching: .any)["profile-browsing-row-20260799"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        history.swipeLeft()
        app.buttons["删除此浏览记录"].tap()
        XCTAssertFalse(history.exists)
        XCTAssertTrue(app.descendants(matching: .any)["profile-browsing-row-20260700"].firstMatch.exists)
    }

    @MainActor
    func testHomeSearchFindsForumAndOpensForumThreads() throws {
        let app = launchFixtureApp()

        let searchEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "home-search-entry"))
            .firstMatch
        XCTAssertTrue(searchEntry.waitForExistence(timeout: 5), "首页未显示搜索入口")
        searchEntry.tap()

        XCTAssertTrue(app.navigationBars["搜索"].waitForExistence(timeout: 5), "搜索页未打开")
        let query = app.textFields["search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5), "搜索页未显示贴吧搜索输入框")
        query.tap()
        query.typeText("fixture")
        app.buttons["search-submit"].tap()

        let forumResult = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "search-forum-result-1"))
            .firstMatch
        XCTAssertTrue(forumResult.waitForExistence(timeout: 5), "贴吧搜索没有显示 fixture 结果")
        forumResult.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@", "forum-threads-1"))
                .firstMatch.waitForExistence(timeout: 5),
            "贴吧搜索结果未进入主题列表"
        )
    }

    @MainActor
    func testSearchExplicitGlobalFallbackAndScopedResults() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-search-categories"])
        let entry = app.descendants(matching: .any)["home-search-entry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        let query = app.textFields["search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.tap()
        query.typeText("fixture")
        app.buttons["search-submit"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["search-forum-result-1"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["search-clear-query"].tap()
        app.segmentedControls["search-kind"].buttons["帖子"].tap()
        query.tap()
        query.typeText("category")
        app.buttons["search-submit"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["search-global-local-results"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["search-official-web"].firstMatch.exists)
        let scope = app.textFields["search-forum-name"]
        scope.tap()
        scope.typeText("fixture")
        app.buttons["search-submit"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["search-result-20260702"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["search-global-local-results"].firstMatch.exists)
    }

    @MainActor
    func testSearchCategoriesFilterRawPagesAndLocalHistoryRestoresDraftOnly() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-search-categories"])
        let entry = app.descendants(matching: .any)["home-search-entry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5)); entry.tap()
        let query = app.textFields["search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "Dedicated search entry should focus the field.")
        app.segmentedControls["search-kind"].buttons["帖子"].tap()
        let forum = app.textFields["search-forum-name"]
        forum.tap(); forum.typeText("fixture")
        query.tap(); query.typeText("category")
        app.buttons["search-submit"].tap()

        let category = app.segmentedControls["search-post-category"]
        let all = category.buttons["全部"]
        let topic = category.buttons["主题"]
        let reply = category.buttons["回复"]
        let themeRow = app.descendants(matching: .any)["search-result-20260702"].firstMatch
        let replyRow = app.descendants(matching: .any)["search-result-20260703"].firstMatch
        XCTAssertTrue(themeRow.waitForExistence(timeout: 8))
        XCTAssertTrue(replyRow.waitForExistence(timeout: 5) && all.isSelected)
        topic.tap()
        XCTAssertTrue(themeRow.waitForExistence(timeout: 5) && topic.isSelected)
        XCTAssertFalse(replyRow.exists)
        themeRow.swipeLeft()
        let replySelected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in reply.isSelected }, object: reply)
        wait(for: [replySelected], timeout: 8)
        XCTAssertTrue(replyRow.waitForExistence(timeout: 8))
        XCTAssertFalse(themeRow.exists)
        XCTAssertTrue(app.descendants(matching: .any)["search-local-reply-filter"].firstMatch.exists)
        let more = app.buttons["search-load-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5)); more.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 5), "A raw page without replies must not terminate pagination.")
        XCTAssertTrue(replyRow.exists)
        XCTAssertFalse(app.descendants(matching: .any)["search-result-20260704"].firstMatch.exists)
        more.tap()
        let secondReply = app.descendants(matching: .any)["search-result-20260705"].firstMatch
        XCTAssertTrue(secondReply.waitForExistence(timeout: 5))
        XCTAssertFalse(more.exists)
        replyRow.swipeRight()
        let topicSelected = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in topic.isSelected }, object: topic)
        wait(for: [topicSelected], timeout: 8)
        XCTAssertTrue(themeRow.waitForExistence(timeout: 5) && !replyRow.exists)
        all.tap()
        XCTAssertTrue(replyRow.waitForExistence(timeout: 5) && themeRow.exists)

        app.buttons["search-clear-query"].tap()
        let saved = app.buttons["search-history-entry-category"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertFalse(themeRow.exists)
        saved.tap()
        XCTAssertEqual(query.value as? String, "category")
        XCTAssertFalse(themeRow.exists, "History restores draft only; no automatic network search.")
        app.buttons["search-history-delete-category"].tap()
        XCTAssertFalse(saved.exists)
    }

    @MainActor
    func testSearchKeepsSubmittedContextWhenDraftChangesAndClearResets() throws {
        let app = launchFixtureApp()
        let entry = app.descendants(matching: .any)["home-search-entry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5)); entry.tap()
        let picker = app.segmentedControls["search-kind"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5)); picker.buttons["帖子"].tap()
        let forum = app.textFields["search-forum-name"]
        let query = app.textFields["search-query"]
        XCTAssertTrue(forum.waitForExistence(timeout: 5))
        forum.tap(); forum.typeText("fixture")
        query.tap(); query.typeText("first")
        app.buttons["search-submit"].tap()
        let result = app.descendants(matching: .any)["search-result-20260702"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        query.tap(); query.typeText(" draft")
        let context = app.descendants(matching: .any)["search-submitted-context"].firstMatch
        XCTAssertTrue(context.waitForExistence(timeout: 5))
        XCTAssertTrue(context.label.contains("fixture吧 · first"))
        XCTAssertTrue(result.exists, "Existing rows remain explicitly attributed to submitted search.")
        app.buttons["search-clear-query"].tap()
        XCTAssertFalse(result.exists)
        XCTAssertFalse(context.exists)
        XCTAssertFalse(app.buttons["search-submit"].isEnabled)
    }

    @MainActor
    func testSearchPostsOpensNativeThreadDetail() throws {
        let app = launchFixtureApp()

        let searchEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "home-search-entry"))
            .firstMatch
        XCTAssertTrue(searchEntry.waitForExistence(timeout: 5), "首页未显示搜索入口")
        searchEntry.tap()

        let kind = app.segmentedControls["search-kind"]
        XCTAssertTrue(kind.waitForExistence(timeout: 5), "搜索页未显示搜索类型切换")
        kind.buttons["帖子"].tap()

        let forumName = app.textFields["search-forum-name"]
        let query = app.textFields["search-query"]
        XCTAssertTrue(forumName.waitForExistence(timeout: 5), "帖子搜索未显示贴吧输入框")
        XCTAssertTrue(query.waitForExistence(timeout: 5), "帖子搜索未显示关键词输入框")
        forumName.tap()
        forumName.typeText("fixture")
        query.tap()
        query.typeText("search")
        app.buttons["search-submit"].tap()

        let result = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "search-result-20260702"))
            .firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5), "帖子搜索没有显示 fixture 结果")
        result.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@", "native-thread-detail"))
                .firstMatch.waitForExistence(timeout: 5),
            "帖子搜索结果未进入原生帖子详情"
        )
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

        let secondRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260740"))
            .firstMatch
        XCTAssertFalse(secondRecommendedThread.exists, "下滑前不应请求或展示推荐流第二页")

        // iOS 27 exposes SwiftUI `List` as a collection view on the physical
        // device, while older runtimes expose it as a table.  Use either
        // accessibility container so the test checks scrolling, not a private
        // UIKit representation.
        let table = app.tables.firstMatch
        let collection = app.collectionViews.firstMatch
        let list = table.exists ? table : (collection.exists ? collection : app.scrollViews.firstMatch)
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
    }

    @MainActor
    func testNativeContentPopFromRecommendationRetainsDeepReadingPosition() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-recommendation-multi-page"])
        let first = app.descendants(matching: .any)["recommended-thread-row-20260729"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let table = app.tables.firstMatch
        let collection = app.collectionViews.firstMatch
        let list = table.exists ? table : (collection.exists ? collection : app.scrollViews.firstMatch)
        XCTAssertTrue(list.exists)
        let second = app.descendants(matching: .any)["recommended-thread-row-20260740"].firstMatch
        list.swipeUp(); list.swipeUp()
        for _ in 0..<4 where !second.isHittable { list.swipeUp() }
        XCTAssertTrue(second.waitForExistence(timeout: 8) && second.isHittable)
        XCTAssertFalse(first.isHittable)
        let position = second.frame.midY
        second.tap()
        let detail = app.descendants(matching: .any)["native-thread-detail"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 8))
        // A vertical scroll, deliberately slow ~40pt trial drag and then an
        // opposite direction must not trigger a native navigation pop.
        detail.swipeUp()
        XCTAssertTrue(detail.exists)
        detail.coordinate(withNormalizedOffset: .init(dx: 0.48, dy: 0.52)).press(forDuration: 0.05,
            thenDragTo: detail.coordinate(withNormalizedOffset: .init(dx: 0.58, dy: 0.52)),
            withVelocity: .slow, thenHoldForDuration: 0.25)
        XCTAssertTrue(detail.exists, "Short slow exploratory drag should cancel.")
        detail.coordinate(withNormalizedOffset: .init(dx: 0.76, dy: 0.52)).press(forDuration: 0.05,
            thenDragTo: detail.coordinate(withNormalizedOffset: .init(dx: 0.22, dy: 0.52)))
        XCTAssertTrue(detail.exists)
        detail.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.52)).press(forDuration: 0.05,
            thenDragTo: detail.coordinate(withNormalizedOffset: .init(dx: 0.94, dy: 0.52)))
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: detail)], timeout: 8)
        XCTAssertTrue(second.waitForExistence(timeout: 8) && second.isHittable)
        XCTAssertEqual(second.frame.midY, position, accuracy: 20)
        XCTAssertFalse(first.isHittable, "Native pop should not reset the recommendation feed to top.")
        XCTAssertTrue(app.segmentedControls["home-content-source"].buttons["推荐"].isSelected)
    }

    @MainActor
    func testNativeContentPopFromForumThreadReturnsOnlyToForum() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-reading-foundations"])
        app.descendants(matching: .any)["home-search-entry"].firstMatch.tap()
        let query = app.textFields["search-query"]
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.tap(); query.typeText("fixture")
        app.buttons["search-submit"].tap()
        let forum = app.descendants(matching: .any)["search-forum-result-1"].firstMatch
        XCTAssertTrue(forum.waitForExistence(timeout: 5)); forum.tap()
        let more = app.buttons["forum-threads-more"]
        XCTAssertTrue(more.waitForExistence(timeout: 5)); more.tap()
        let row = app.descendants(matching: .any)["forum-thread-row-20260799"].firstMatch
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 5) && row.isHittable)
        let position = row.frame.midY
        row.tap()
        let detail = app.descendants(matching: .any)["native-thread-detail"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 8))
        detail.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.52)).press(forDuration: 0.05,
            thenDragTo: detail.coordinate(withNormalizedOffset: .init(dx: 0.94, dy: 0.52)))
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: detail)], timeout: 8)
        // Exactly one level popped. The forum's paginated row stays visible.
        XCTAssertTrue(row.waitForExistence(timeout: 8) && row.isHittable)
        XCTAssertEqual(row.frame.midY, position, accuracy: 20)
        XCTAssertFalse(more.exists)
        XCTAssertFalse(query.isHittable, "Returning the post must not also pop the forum.")
        // Explicit system navigation back still returns to the search results.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(forum.waitForExistence(timeout: 8))
        XCTAssertEqual(query.value as? String, "fixture")
    }

    @MainActor
    func testRecommendationScrollToTopButtonReturnsToFirstPost() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-recommendation-multi-page"])

        let firstRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260729"))
            .firstMatch
        XCTAssertTrue(firstRecommendedThread.waitForExistence(timeout: 5), "推荐默认入口未显示 fixture 帖子")

        let table = app.tables.firstMatch
        let collection = app.collectionViews.firstMatch
        let list = table.exists ? table : (collection.exists ? collection : app.scrollViews.firstMatch)
        XCTAssertTrue(list.exists, "推荐帖子列表未显示")
        list.swipeUp()
        list.swipeUp()

        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260740"))
                .firstMatch.waitForExistence(timeout: 5),
            "下滑后推荐流第二页没有出现"
        )

        let scrollToTop = app.buttons["recommended-scroll-to-top"]
        XCTAssertTrue(scrollToTop.waitForExistence(timeout: 5), "下滑后未显示回到顶部按钮")
        scrollToTop.tap()

        let topExpectation = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: firstRecommendedThread)
        XCTAssertEqual(XCTWaiter.wait(for: [topExpectation], timeout: 5), .completed, "点击回到顶部后第一页帖子不可见")
        XCTAssertTrue(firstRecommendedThread.isHittable, "点击回到顶部后首条推荐帖未回到可视区域")
    }

    @MainActor
    func testRecommendationContinuesAppendingAfterAShortPage() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-recommendation-multi-page"])

        let firstRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260729"))
            .firstMatch
        XCTAssertTrue(firstRecommendedThread.waitForExistence(timeout: 5), "推荐默认入口未显示 fixture 帖子")

        let secondRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260740"))
            .firstMatch
        let thirdRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260741"))
            .firstMatch

        let table = app.tables.firstMatch
        let collection = app.collectionViews.firstMatch
        let list = table.exists ? table : (collection.exists ? collection : app.scrollViews.firstMatch)
        XCTAssertTrue(list.exists, "推荐帖子列表未显示")
        list.swipeUp()
        list.swipeUp()
        XCTAssertTrue(secondRecommendedThread.waitForExistence(timeout: 5), "推荐流第二页没有自动追加 fixture 帖子")

        list.swipeUp()
        list.swipeUp()
        XCTAssertTrue(thirdRecommendedThread.waitForExistence(timeout: 5), "短分页追加后，继续下滑没有自动加载第三页")
    }

    @MainActor
    func testRecommendationContinuesAppendingAfterADuplicateOnlyPage() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-recommendation-duplicate-page"])

        let firstRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260729"))
            .firstMatch
        XCTAssertTrue(firstRecommendedThread.waitForExistence(timeout: 5), "推荐默认入口未显示 fixture 帖子")

        let thirdRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260741"))
            .firstMatch
        let table = app.tables.firstMatch
        let collection = app.collectionViews.firstMatch
        let list = table.exists ? table : (collection.exists ? collection : app.scrollViews.firstMatch)
        XCTAssertTrue(list.exists, "推荐帖子列表未显示")
        list.swipeUp()
        list.swipeUp()
        list.swipeUp()
        list.swipeUp()

        XCTAssertTrue(thirdRecommendedThread.waitForExistence(timeout: 5), "推荐流遇到重复分页后，继续下滑没有加载后续新帖子")
    }

    @MainActor
    func testRecommendationInitialTransientFailureRetriesWithoutManualAction() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-recommendation-transient-failure"])
        let firstRecommendedThread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "recommended-thread-row-20260729"))
            .firstMatch

        XCTAssertTrue(firstRecommendedThread.waitForExistence(timeout: 5), "推荐首次请求短暂失败后应自动恢复帖子列表")
        XCTAssertFalse(app.staticTexts["无法加载推荐帖子"].exists, "推荐首次请求短暂失败不应停留在错误态")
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
    func testNativeThreadDetailLoadsMorePostsWhenScrollingToTheBottom() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-detail-multi-page"])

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
        XCTAssertTrue(nativeReader.waitForExistence(timeout: 5), "未进入原生帖子详情")

        let secondPagePost = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "native-thread-post-floor-13"))
            .firstMatch
        XCTAssertFalse(secondPagePost.exists, "第二页帖子不应在首次加载时出现")

        let table = app.tables.firstMatch
        let collection = app.collectionViews.firstMatch
        let list = table.exists ? table : (collection.exists ? collection : app.scrollViews.firstMatch)
        XCTAssertTrue(list.exists, "帖子详情列表未显示")
        list.swipeUp()
        list.swipeUp()

        XCTAssertTrue(
            secondPagePost.waitForExistence(timeout: 5),
            "下滑到详情底部后没有追加第二页楼层"
        )
    }

    @MainActor
    func testNativeThreadDetailScrollToTopButtonReturnsToFirstPost() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-detail-multi-page"])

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
        XCTAssertTrue(nativeReader.waitForExistence(timeout: 5), "未进入原生帖子详情")

        let firstPost = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "native-thread-post-floor-1"))
            .firstMatch
        XCTAssertTrue(firstPost.waitForExistence(timeout: 5), "详情第一页楼层未显示")

        let table = app.tables.firstMatch
        let collection = app.collectionViews.firstMatch
        let list = table.exists ? table : (collection.exists ? collection : app.scrollViews.firstMatch)
        XCTAssertTrue(list.exists, "帖子详情列表未显示")
        for _ in 0..<4 {
            list.swipeUp()
        }

        let scrollToTop = app.buttons["native-thread-scroll-to-top"]
        XCTAssertTrue(scrollToTop.waitForExistence(timeout: 5), "下滑后未显示详情页回到顶部按钮")
        scrollToTop.tap()

        let topExpectation = expectation(
            for: NSPredicate(format: "isHittable == true"),
            evaluatedWith: firstPost
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [topExpectation], timeout: 5),
            .completed,
            "点击回到顶部后详情第一页楼层不可见"
        )
        XCTAssertTrue(firstPost.isHittable, "点击回到顶部后第一楼未回到可视区域")
    }

    @MainActor
    func testReadingThemeSettingsIsTheSingleDiscoverableEntry() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-reset-reading-theme"])
        XCTAssertFalse(app.buttons["reading-theme-menu"].exists, "首页不应再显示重复的阅读主题工具栏入口")

        app.tabBars.buttons["我的"].tap()
        let picker = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-reading-theme-picker"))
            .firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "我的页面未提供唯一的阅读主题设置入口")

        picker.tap()
        let darkTheme = app.buttons["深色阅读"]
        XCTAssertTrue(darkTheme.waitForExistence(timeout: 5), "阅读主题设置缺少深色阅读选项")
        XCTAssertTrue(app.buttons["护眼浅色"].exists, "阅读主题设置缺少护眼浅色选项")
        XCTAssertTrue(app.buttons["跟随系统"].exists, "阅读主题设置缺少跟随系统选项")
        darkTheme.tap()
    }

    @MainActor
    func testLocalProfileFixtureOpensDetailAndClearsBrowsing() throws {
        let app = launchFixtureApp()
        app.tabBars.buttons["我的"].tap()

        let browsingEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-browsing-entry"))
            .firstMatch
        XCTAssertTrue(browsingEntry.waitForExistence(timeout: 5), "我的页面未显示浏览记录入口")
        browsingEntry.tap()

        let history = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-browsing-row-20260700"))
            .firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5), "本机浏览记录 fixture 未出现")
        history.tap()

        let reader = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "native-thread-detail"))
            .firstMatch
        XCTAssertTrue(reader.waitForExistence(timeout: 5), "从本机资料未进入原生详情")
        let favorite = app.buttons["login-for-favorite"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 5), "未登录详情应提供登录后收藏入口")
        XCTAssertEqual(favorite.label, "登录后收藏")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let menu = app.buttons["profile-library-actions"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "本机资料缺少清除菜单")
        menu.tap()
        let clearBrowsing = app.buttons["清空浏览记录"]
        XCTAssertTrue(clearBrowsing.waitForExistence(timeout: 5), "缺少清空浏览记录操作")
        clearBrowsing.tap()
        let confirm = app.buttons["confirm-clear-browsing"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "清除浏览记录未要求确认")
        confirm.tap()
        browsingEntry.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-browsing-empty")).firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testFavoriteFromDetailImmediatelyAppearsInProfile() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-restored-account", "-ui-testing-empty-profile"])

        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), "未找到首页内容分区控件")
        source.buttons["热榜"].tap()

        let thread = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "thread-row-20260728"))
            .firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 5), "空资料库 fixture 未提供可打开的热帖")
        thread.tap()

        let favorite = app.buttons["toggle-favorite"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 5), "原生详情缺少贴吧收藏操作")
        XCTAssertEqual(favorite.label, "收藏到贴吧", "空资料库 fixture 的帖子不应预先收藏")
        favorite.tap()
        let favorited = NSPredicate(format: "label == %@", "取消贴吧收藏")
        let favoritedExpectation = expectation(for: favorited, evaluatedWith: favorite)
        XCTAssertEqual(XCTWaiter.wait(for: [favoritedExpectation], timeout: 5), .completed, "服务端收藏成功后详情状态未更新")

        app.tabBars.buttons["我的"].tap()
        let favoriteEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-favorites-entry"))
            .firstMatch
        XCTAssertTrue(favoriteEntry.waitForExistence(timeout: 5), "我的页面未显示收藏入口")
        favoriteEntry.tap()
        let favoriteRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-favorite-row-20260728"))
            .firstMatch
        XCTAssertTrue(favoriteRow.waitForExistence(timeout: 5), "收藏后切换到我的应立即显示贴吧收藏")
    }

    @MainActor
    func testLocalProfileEmptyFixtureAndAccountTabsStayGated() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-empty-profile"])
        app.tabBars.buttons["我的"].tap()

        let browsingEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-browsing-entry"))
            .firstMatch
        XCTAssertTrue(browsingEntry.waitForExistence(timeout: 5), "我的页面未显示浏览记录入口")
        browsingEntry.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-browsing-empty")).firstMatch.waitForExistence(timeout: 5))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let favoriteEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-favorites-entry"))
            .firstMatch
        XCTAssertTrue(favoriteEntry.waitForExistence(timeout: 5), "我的页面未显示收藏入口")
        favoriteEntry.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-favorites-login")).firstMatch.exists)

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
    func testRestoredAccountKeepsHomeRecommendationDefaultAndPreloadsProfile() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-restored-account"])

        XCTAssertTrue(app.navigationBars["首页"].waitForExistence(timeout: 5), "恢复会话后仍应默认进入首页")
        let source = app.segmentedControls["home-content-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), "恢复会话后未显示首页内容分区")
        XCTAssertTrue(source.buttons["推荐"].isSelected, "恢复会话后首页应默认进入推荐分区")

        app.tabBars.buttons["关注"].tap()
        let followed = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "followed-forum-42"))
            .firstMatch
        XCTAssertTrue(followed.waitForExistence(timeout: 5), "恢复会话后切换到关注应显示已关注贴吧")
        XCTAssertTrue(app.tabBars.buttons["关注"].isSelected)

        app.tabBars.buttons["我的"].tap()
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "authenticated-profile-summary"))
            .firstMatch.waitForExistence(timeout: 5), "资料应在恢复后预加载")
        XCTAssertTrue(app.staticTexts["已恢复测试用户"].exists)
    }

    @MainActor
    func testAccountGateFixtureReportsUnavailableAndAuthenticatedLogout() throws {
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
        XCTAssertTrue(authenticatedApp.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "authenticated-messages"))
            .firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(messageKindPicker(in: authenticatedApp).waitForExistence(timeout: 5))
        XCTAssertTrue(authenticatedApp.staticTexts["回复了你的帖子"].waitForExistence(timeout: 5))
        XCTAssertFalse(authenticatedApp.buttons["account-logout"].exists, "退出登录应放在我的页面")
        authenticatedApp.tabBars.buttons["我的"].tap()
        let logout = authenticatedApp.buttons["account-logout"]
        XCTAssertTrue(logout.waitForExistence(timeout: 5))
        logout.tap()
        let confirm = authenticatedApp.buttons["confirm-account-logout"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        authenticatedApp.tabBars.buttons["消息"].tap()
        XCTAssertTrue(authenticatedApp.buttons["account-login"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAuthenticatedMessagesSwitchBetweenRepliesAndMentions() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-restored-account"])
        app.tabBars.buttons["消息"].tap()

        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "authenticated-messages"))
            .firstMatch.waitForExistence(timeout: 10), "恢复账户后消息页未出现")

        let replies = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "authenticated-message-row-fixture-replies-1"))
            .firstMatch
        XCTAssertTrue(replies.waitForExistence(timeout: 5), "消息页应显示回复我的列表")

        let kinds = messageKindPicker(in: app)
        XCTAssertTrue(kinds.waitForExistence(timeout: 5))
        kinds.buttons["提到我的"].tap()

        let mentions = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "authenticated-message-row-fixture-mentions-1"))
            .firstMatch
        XCTAssertTrue(mentions.waitForExistence(timeout: 5), "消息页应显示提到我的列表")
        XCTAssertFalse(replies.exists, "切换消息类型后不应继续显示上一类消息")
    }

    @MainActor
    private func messageKindPicker(in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "messages-kind"))
            .firstMatch
    }

    @MainActor
    func testRestoredAccountLogoutClearsRemoteContentButKeepsLocalLibrary() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-restored-account"])
        app.tabBars.buttons["关注"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "followed-forum-42")).firstMatch.waitForExistence(timeout: 5))

        app.tabBars.buttons["我的"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "authenticated-profile-summary")).firstMatch.waitForExistence(timeout: 5))
        let favoriteEntry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "profile-favorites-entry"))
            .firstMatch
        XCTAssertTrue(favoriteEntry.waitForExistence(timeout: 5), "我的页面未显示收藏入口")
        favoriteEntry.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-favorite-row-20260700")).firstMatch.exists)

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let logout = app.buttons["account-logout"]
        XCTAssertTrue(logout.waitForExistence(timeout: 5))
        logout.tap()
        let confirm = app.buttons["confirm-account-logout"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        app.tabBars.buttons["关注"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "account-gate-following")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "authenticated-followed-forums")).firstMatch.exists)

        app.tabBars.buttons["我的"].tap()
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "authenticated-profile-summary")).firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-favorite-row-20260700")).firstMatch.exists)
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-favorites-entry")).firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "profile-favorites-login")).firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testAuthenticatedFollowingEmptyFixtureShowsAccurateEmptyState() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-account-empty"])
        app.tabBars.buttons["关注"].tap()
        let emptyState = app.staticTexts["暂无关注吧"]
        XCTAssertTrue(emptyState.waitForExistence(timeout: 5), "空关注响应应显示准确空态")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "followed-forum-42")).firstMatch.exists)
    }

    @MainActor
    func testAuthenticatedFollowingFailureOffersRetryAndKeepsAccount() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-account-failure"])
        app.tabBars.buttons["关注"].tap()
        let errorState = app.staticTexts["无法加载关注吧"]
        XCTAssertTrue(errorState.waitForExistence(timeout: 5), "关注请求失败应显示可重试错误态")

        let retry = app.buttons["重试"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5), "关注失败应提供重试操作")
        retry.tap()
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "followed-forum-42"))
            .firstMatch.waitForExistence(timeout: 5), "重试成功后应恢复关注列表")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "account-gate-following")).firstMatch.exists)
    }

    @MainActor
    func testAuthenticatedFollowingExpiredFixtureReturnsToLoginGate() throws {
        let app = launchFixtureApp(extraArguments: ["-ui-testing-account-expired"])
        app.tabBars.buttons["关注"].tap()
        let gate = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", "account-gate-following"))
            .firstMatch
        XCTAssertTrue(gate.waitForExistence(timeout: 5), "明确过期应清理账户内容并回到登录门控")
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "authenticated-followed-forums")).firstMatch.exists)
    }
}
