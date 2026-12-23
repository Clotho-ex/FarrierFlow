import XCTest

@MainActor
final class PullToRefreshUITests: XCTestCase {
    func testScheduleRefreshKeepsNavigationUsable() {
        let app = launch(scenario: "app-store-showcase", probe: "schedule")
        defer { app.terminate() }

        app.selectFarrierFlowTab("Schedule")
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        pullToRefresh(app.collectionViews.firstMatch)
        XCTAssertTrue(app.navigationBars["Schedule"].exists)
        XCTAssertTrue(app.tabBars.buttons["Today"].isHittable)
    }

    func testPopulatedTodayPullsToRefresh() {
        let app = launch(scenario: "today-featured-boundary", probe: "today-populated")
        defer { app.terminate() }

        let appointment = app.buttons["today-run-sheet-scheduled"]
        XCTAssertTrue(appointment.waitForExistence(timeout: 5))
        pullToRefresh(app.collectionViews.firstMatch)
        XCTAssertTrue(appointment.isHittable)
    }

    func testEmptyTodayPullsToRefresh() {
        let app = launch(scenario: "today-future", probe: "today-empty")
        defer { app.terminate() }

        let clearDay = app.staticTexts["No stops today"]
        XCTAssertTrue(clearDay.waitForExistence(timeout: 5))
        pullToRefresh(app.scrollViews.firstMatch)
        XCTAssertTrue(clearDay.exists)
    }

    func testHorseOwnerAppointmentsPullsToRefresh() {
        let app = launch(scenario: "visit-summary", probe: "owner-appointments", ownerFixture: "library")
        defer { app.terminate() }

        app.selectFarrierFlowTab("Appointments")
        let upcoming = app.staticTexts["Upcoming"]
        XCTAssertTrue(upcoming.waitForExistence(timeout: 5))
        pullToRefresh(app.collectionViews.firstMatch)
        XCTAssertTrue(upcoming.exists)
    }

    private func launch(scenario: String, probe: String, ownerFixture: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "PullToRefresh-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = scenario
        app.launchEnvironment["FARRIERFLOW_UI_TEST_REFRESH_PROBE"] = probe
        app.launchEnvironment["FARRIERFLOW_CLIENT_FIXTURE"] = ownerFixture
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func pullToRefresh(_ scrollView: XCUIElement) {
        XCTAssertTrue(scrollView.waitForExistence(timeout: 5))
        let start = scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 430)),
            withVelocity: .slow, thenHoldForDuration: 0.25)
    }
}
