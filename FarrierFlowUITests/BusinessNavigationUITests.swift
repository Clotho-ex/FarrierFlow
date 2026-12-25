import XCTest

final class BusinessNavigationUITests: XCTestCase {
    @MainActor
    func testBusinessDestinationsAndSharedRecordLinks() {
        let app = launch()
        defer { app.terminate() }
        verifyDestinations(in: app)

        app.openBusinessRoot()
        app.buttons["Service Locations"].tap()
        let location = app.buttons["barn-row-Willow Creek Stables"]
        XCTAssertTrue(location.waitForExistence(timeout: 3))
        location.tap()
        let horse = app.buttons["horse-row-Atlas"]
        reveal(horse, in: app)
        horse.tap()
        XCTAssertTrue(app.navigationBars["Atlas"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["horse-detail-client"].exists)
        app.openBusinessRoot()
        XCTAssertTrue(app.navigationBars["Business"].exists)
    }

    @MainActor
    func testBusinessAtLargestTextInDarkModeWithoutSubscription() {
        let app = launch(largestText: true, readOnly: true)
        defer { app.terminate() }
        verifyDestinations(in: app)
        app.openBusinessRoot()
        app.selectFarrierFlowTab("Clients")
        XCTAssertTrue(app.navigationBars["Clients"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Add Client"].exists)
        XCTAssertFalse(app.buttons["More"].exists)
    }

    @MainActor
    func testBusinessProfileSavePersistsAndOtherTabsRemainAvailable() {
        let app = launch()
        defer { app.terminate() }
        app.openBusinessRoot()
        app.buttons["Business Profile"].tap()
        let name = app.textFields["business-profile-name-field"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        name.typeText(" Updated")
        guard let updatedName = name.value as? String else {
            XCTFail("The business name should expose its edited value")
            return
        }
        XCTAssertTrue(updatedName.contains("Updated"))
        app.buttons["business-profile-save-action"].tap()
        XCTAssertTrue(app.navigationBars["Business"].waitForExistence(timeout: 3))
        app.selectFarrierFlowTab("Today")
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 3))
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        app.openBusinessRoot()
        app.buttons["Business Profile"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        XCTAssertEqual(name.value as? String, updatedName.trimmingCharacters(in: .whitespacesAndNewlines))
        let dueDate = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Due Date Suggestion")).firstMatch
        let duration = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Appointment Duration")).firstMatch
        reveal(duration, in: app)
        XCTAssertTrue(dueDate.exists && duration.isHittable)
        XCTAssertLessThan(dueDate.frame.midY, duration.frame.midY)
        capture(app, "Business Profile appointment and invoice defaults")
    }

    @MainActor
    func testMissingAddressSuggestionCanBeDismissedAndStaysDismissed() {
        continueAfterFailure = false
        let app = launch(scenario: "today-ready")
        defer { app.terminate() }
        openAddresslessLocation(in: app)

        let add = app.buttons["barn-address-suggestion-add"]
        let dismiss = app.buttons["barn-address-suggestion-dismiss"]
        XCTAssertTrue(add.isHittable)
        XCTAssertGreaterThanOrEqual(dismiss.frame.width, 44)
        XCTAssertGreaterThanOrEqual(dismiss.frame.height, 44)
        capture(app, "Service location missing address suggestion")
        dismiss.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: 4))

        app.terminate()
        app.launch()
        openAddresslessLocation(in: app)
        XCTAssertFalse(add.exists)
        XCTAssertTrue(app.buttons["barn-edit-action"].isHittable)
    }

    @MainActor
    func testAddingSuggestedAddressShowsDirectionsAtLargestText() {
        continueAfterFailure = false
        let app = launch(largestText: true, scenario: "today-ready")
        defer { app.terminate() }
        openAddresslessLocation(in: app)

        let add = app.buttons["barn-address-suggestion-add"]
        reveal(add, in: app)
        XCTAssertTrue(add.isHittable)
        capture(app, "Service location missing address suggestion at largest text")
        add.tap()

        XCTAssertTrue(app.navigationBars["Edit Service Location"].waitForExistence(timeout: 5))
        let address = app.descendants(matching: .any)["barn-address-field"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        address.typeText("125 Field Road")
        XCTAssertEqual(address.value as? String, "125 Field Road")
        let done = app.buttons["barn-keyboard-done"]
        if done.exists {
            done.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        }
        app.navigationBars["Edit Service Location"].buttons["Save"].tap()

        XCTAssertTrue(app.navigationBars["North Field"].waitForExistence(timeout: 5))
        let directions = app.descendants(matching: .any)["service-location-directions"].firstMatch
        XCTAssertTrue(directions.waitForExistence(timeout: 5))
        XCTAssertTrue(directions.label.contains("125 Field Road"))
        XCTAssertFalse(add.exists)
    }

    @MainActor
    private func openAddresslessLocation(in app: XCUIApplication) {
        app.openBusinessRoot()
        let locations = app.buttons["Service Locations"]
        reveal(locations, in: app)
        locations.tap()
        let barn = app.buttons["barn-row-North Field"]
        XCTAssertTrue(barn.waitForExistence(timeout: 5))
        reveal(barn, in: app)
        barn.tap()
        XCTAssertTrue(app.navigationBars["North Field"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func verifyDestinations(in app: XCUIApplication) {
        app.openBusinessRoot()
        capture(app, "Business grouped native list")
        for (row, title) in [
            ("Service Locations", "Service Locations"),
            ("Services", "Services"),
            ("Invoices", "Invoices"),
            ("backup-sync-open", "Backup & Sync"),
            ("business-app-mode", "App Mode"),
            ("Business Profile", "Business Profile"),
            ("Subscription", "Subscription"),
        ] {
            app.openBusinessRoot()
            let link = app.buttons[row]
            reveal(link, in: app)
            XCTAssertFalse(link.label.isEmpty)
            link.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5), app.debugDescription)
            if app.tabBars.firstMatch.exists {
                XCTAssertTrue(app.tabBars.buttons["Business"].isSelected)
            }
        }
    }

    @MainActor
    private func launch(
        largestText: Bool = false,
        readOnly: Bool = false,
        scenario: String = "app-store-showcase"
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "BusinessNavigation-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = scenario
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = readOnly ? "read-only" : "full"
        if largestText {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            let top = app.navigationBars.allElementsBoundByIndex.map { $0.frame.maxY }.max() ?? app.frame.minY
            let bottom = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : app.frame.maxY
            if element.exists, element.isHittable,
               element.frame.midY > top + 8, element.frame.midY < bottom - 8 { return }
            if element.exists, element.frame.midY <= top + 8 { app.swipeDown() }
            else { app.swipeUp() }
        }
        XCTFail("Expected the row's tap point above the tab bar: \(element); \(app.debugDescription)")
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
