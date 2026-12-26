import XCTest

final class RootNavigationUITests: XCTestCase {
    @MainActor
    func testShowcaseVisitEditorLabelsEmptyPhotoActionOnce() {
        let app = launchShowcase(storeName: "VisitEditorPhotographs")
        defer { app.terminate() }

        let activeVisit = app.buttons["today-run-sheet-active"]
        XCTAssertTrue(activeVisit.waitForExistence(timeout: 5))
        activeVisit.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))

        let photographs = app.buttons["visit-add-photos"]
        for _ in 0..<8 where !photographs.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(photographs.waitForExistence(timeout: 3))
        XCTAssertEqual(photographs.label, "Add Photos")
        XCTAssertEqual(app.buttons.matching(identifier: "visit-add-photos").count, 1)
        XCTAssertFalse(app.buttons["visit-photographs-Atlas"].exists)
    }

    @MainActor
    func testRootTabsLeaveBreathingRoomBelowToolbar() {
        let app = launchShowcase(storeName: "RootContentSpacing")
        defer { app.terminate() }

        assertContentStartsBelowToolbar(
            tab: "Home",
            content: app.staticTexts["today-date"].firstMatch,
            minimumGap: 0,
            in: app
        )
        let todayDate = app.staticTexts["today-date"].firstMatch
        let todayAction = app.buttons["today-run-sheet-active"].firstMatch
        XCTAssertTrue(todayAction.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(
            todayAction.frame.minY - todayDate.frame.maxY,
            12,
            "Today should separate its date from the next action without repeating business identity."
        )
        assertContentStartsBelowToolbar(
            tab: "Schedule",
            content: app.descendants(matching: .any)[
                "appointment-row-Willow Creek Stables"
            ].firstMatch,
            minimumGap: 47,
            in: app
        )
        assertContentStartsBelowToolbar(
            tab: "Clients",
            content: app.descendants(matching: .any)["client-row-Casey Bennett"].firstMatch,
            minimumGap: 16,
            in: app
        )
    }

    @MainActor
    func testRootTabsRemainReadableAtAccessibilityXXXL() {
        let app = launchShowcase(
            storeName: "RootAccessibilitySpacing",
            accessibilityXXXL: true
        )
        defer { app.terminate() }

        assertVisibleRootContent(
            tab: "Home",
            content: app.buttons["today-run-sheet-active"].firstMatch,
            in: app
        )
        assertVisibleRootContent(
            tab: "Schedule",
            content: app.descendants(matching: .any)[
                "appointment-row-Willow Creek Stables"
            ].firstMatch,
            in: app
        )
        assertVisibleRootContent(
            tab: "Clients",
            content: app.descendants(matching: .any)["client-row-Jordan Ellis"].firstMatch,
            in: app
        )
    }

    @MainActor
    func testAllFourNamedTabsShareOneNativeBar() {
        let app = launchShowcase(storeName: "UnifiedRootTabs")
        defer { app.terminate() }
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 5))
        XCTAssertEqual(bar.buttons.count, 4)
        for title in ["Home", "Schedule", "Clients", "Business"] {
            let tab = bar.buttons[title]
            XCTAssertTrue(tab.exists)
            XCTAssertTrue(tab.isHittable)
            XCTAssertGreaterThanOrEqual(tab.frame.height, 44)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Unified native bar with four visible titles"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.selectFarrierFlowTab("Business")
        XCTAssertTrue(app.navigationBars["Business"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRootTabTitlesShareToolbarRowAtRegularTextSize() {
        let app = launchShowcase(storeName: "RootInlineLargeTitles")
        defer { app.terminate() }

        XCTAssertTrue(app.homeNavigationBar.waitForExistence(timeout: 5))
        XCTAssertFalse(app.homeNavigationBar.buttons["Schedule Appointment"].exists)
        assertToolbarTitle("Schedule", actionLabel: "Schedule Appointment", in: app)
        assertToolbarTitle("Clients", actionLabel: "Add Client", in: app)
    }

    @MainActor
    func testRootTabsAndBusinessNavigationPersistIndependently() throws {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] =
            "RootNavigation-\(UUID().uuidString)"
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(app.homeNavigationBar.waitForExistence(timeout: 5))
        XCTAssertEqual(app.tabBars.buttons.count, 4)
        app.selectFarrierFlowTab("Clients")
        XCTAssertTrue(app.navigationBars["Clients"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["More"].exists)
        app.openBusinessRoot()
        app.buttons["Service Locations"].tap()
        XCTAssertTrue(app.navigationBars["Service Locations"].waitForExistence(timeout: 3))

        app.selectFarrierFlowTab("Home")
        XCTAssertTrue(app.homeNavigationBar.waitForExistence(timeout: 3))
        app.selectFarrierFlowTab("Schedule")
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 3))
        app.selectFarrierFlowTab("Clients")
        XCTAssertTrue(app.navigationBars["Clients"].waitForExistence(timeout: 3))
        app.selectFarrierFlowTab("Business")
        XCTAssertTrue(app.navigationBars["Service Locations"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func launchShowcase(
        storeName: String,
        accessibilityXXXL: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] =
            "\(storeName)-\(UUID().uuidString)"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "app-store-showcase"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = "full"
        if accessibilityXXXL {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchArguments = [
                "-AppleLanguages", "(en)",
                "-AppleLocale", "en_US",
                "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge",
            ]
        } else {
            app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        }
        app.launch()
        return app
    }

    @MainActor
    private func assertToolbarTitle(
        _ title: String,
        actionLabel: String,
        in app: XCUIApplication
    ) {
        let tab = app.tabBars.buttons[title]
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        tab.tap()

        let navigationBar = app.navigationBars[title]
        XCTAssertTrue(navigationBar.waitForExistence(timeout: 3))
        let titleLabel = navigationBar.staticTexts[title].firstMatch
        let action = app.buttons[actionLabel].firstMatch
        XCTAssertTrue(titleLabel.waitForExistence(timeout: 3))
        XCTAssertTrue(action.waitForExistence(timeout: 3))
        XCTAssertEqual(
            titleLabel.frame.midY,
            action.frame.midY,
            accuracy: 12,
            "\(title) should share the compact toolbar row with its primary action."
        )
    }

    @MainActor
    private func assertContentStartsBelowToolbar(
        tab: String,
        content: XCUIElement,
        minimumGap: CGFloat,
        in app: XCUIApplication
    ) {
        let tabButton = app.tabBars.buttons[tab]
        XCTAssertTrue(tabButton.waitForExistence(timeout: 5))
        tabButton.tap()

        let navigationBar = tab == "Home" ? app.homeNavigationBar : app.navigationBars[tab]
        XCTAssertTrue(navigationBar.waitForExistence(timeout: 3))
        XCTAssertTrue(content.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(
            content.frame.minY - navigationBar.frame.maxY,
            minimumGap,
            "\(tab) should keep at least \(minimumGap) points between its toolbar and first record."
        )
    }

    @MainActor
    private func assertVisibleRootContent(
        tab: String,
        content: XCUIElement,
        in app: XCUIApplication
    ) {
        let tabButton = app.tabBars.buttons[tab]
        XCTAssertTrue(tabButton.waitForExistence(timeout: 5))
        tabButton.tap()
        let navigationBar = tab == "Home" ? app.homeNavigationBar : app.navigationBars[tab]
        XCTAssertTrue(navigationBar.waitForExistence(timeout: 3))
        XCTAssertTrue(content.waitForExistence(timeout: 3))
        XCTAssertTrue(
            app.frame.intersects(content.frame),
            "\(tab) should keep its first record visible at Accessibility XXXL."
        )
    }
}
