import XCTest

final class RecordEmptyStateUITests: XCTestCase {
    @MainActor
    func testEmptyDirectoriesOfferFullWidthCreationActions() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "EmptyDirectories-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "today-empty"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        app.selectFarrierFlowTab("Clients")
        XCTAssertTrue(app.staticTexts["No clients"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        checkAction("client-empty-add-action", opens: "New Client", in: app)

        app.openBusinessRoot()
        app.buttons["Service Locations"].tap()
        XCTAssertTrue(app.staticTexts["No Service Locations"].waitForExistence(timeout: 5))
        checkAction("service-location-empty-add-action", opens: "New Service Location", in: app)
        app.navigationBars["Service Locations"].buttons.firstMatch.tap()

        app.buttons["Services"].tap()
        XCTAssertTrue(app.staticTexts["No Services"].waitForExistence(timeout: 5))
        checkAction("service-empty-add-action", opens: "New Service", in: app)
    }

    @MainActor
    private func checkAction(_ identifier: String, opens title: String, in app: XCUIApplication) {
        let action = app.buttons[identifier]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        XCTAssertTrue(action.isHittable)
        XCTAssertGreaterThanOrEqual(action.frame.height, 44)
        XCTAssertLessThan(action.frame.height, 56)
        XCTAssertGreaterThan(action.frame.width, app.frame.width * 0.80)
        action.tap()
        let editor = app.navigationBars[title]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
    }
}
