import XCTest

final class TodayEmptyStateUITests: XCTestCase {
    @MainActor
    func testLoadDemoDataFromTodayAndReopenTheSameRecords() {
        let app = launch(scenario: "today-empty")
        defer { app.terminate() }
        let load = app.buttons["load-demo-data"]
        XCTAssertTrue(load.waitForExistence(timeout: 5))
        capture(app, "Load Demo Data in empty Today")
        load.tap()
        let firstStop = app.buttons["today-run-sheet-scheduled"]
        XCTAssertTrue(firstStop.waitForExistence(timeout: 5))
        XCTAssertTrue(firstStop.label.contains("Copper Lark Farm"))
        capture(app, "Today after loading demo appointments")

        app.terminate()
        app.launch()
        XCTAssertTrue(firstStop.waitForExistence(timeout: 5))
        XCTAssertFalse(load.exists)
        app.selectFarrierFlowTab("Clients")
        for client in ["Nora Ellis", "Mateo Bennett", "Avery Brooks"] {
            let row = app.buttons["client-row-\(client)"]
            XCTAssertTrue(row.waitForExistence(timeout: 3))
            XCTAssertTrue(row.label.contains("2 horses"))
        }
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "client-row-")).count, 3)
    }

    @MainActor
    func testReadyStateOpensSchedulingWithoutRequiringAnExistingService() {
        let app = launch(scenario: "today-ready")
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["No appointments scheduled"].waitForExistence(timeout: 5))
        assertNoTodayToolbarAction(in: app)
        let schedule = app.buttons["Schedule Appointment"]
        XCTAssertTrue(schedule.isHittable)
        XCTAssertLessThan(schedule.frame.width, app.frame.width * 0.8)
        XCTAssertGreaterThanOrEqual(schedule.frame.height, 44)
        XCTAssertEqual(app.buttons.matching(identifier: "Schedule Appointment").count, 1)
        capture(app, "Today ready standard light")
        schedule.tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["appointment-add-service"].exists)
        XCTAssertTrue(app.buttons["appointment-barn-picker"].exists)
        app.navigationBars["New Appointment"].buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["No appointments scheduled"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testFirstClientAndHorseLeadToSchedulingAndPersistAfterRelaunch() {
        let app = launch(scenario: "today-empty", referenceHour: 9)
        defer { app.terminate() }
        XCTAssertTrue(app.navigationBars["Good morning"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Home"].isSelected)
        XCTAssertFalse(app.tabBars.buttons["Today"].exists)
        XCTAssertTrue(app.staticTexts["Add your first client"].waitForExistence(timeout: 5))
        assertNoTodayToolbarAction(in: app)
        capture(app, "Today first client light")
        app.buttons["today-add-first-client"].tap()
        XCTAssertTrue(app.navigationBars["New Client"].waitForExistence(timeout: 3))
        app.navigationBars["New Client"].buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["today-add-first-client"].waitForExistence(timeout: 3))
        app.buttons["today-add-first-client"].tap()
        let clientName = app.textFields["client-name-field"]
        XCTAssertTrue(clientName.waitForExistence(timeout: 3))
        clientName.tap()
        clientName.typeText("First Client")
        app.navigationBars["New Client"].buttons["Save"].tap()

        let addHorse = app.buttons["today-add-first-horse"]
        XCTAssertTrue(addHorse.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Good morning"].exists)
        capture(app, "Today first horse light")
        addHorse.tap()
        XCTAssertTrue(app.navigationBars["New Horse"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["horse-client-picker"].value as? String, "First Client")
        let horseName = app.textFields["horse-name-field"]
        horseName.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
        horseName.typeText("Milo")
        if app.buttons["horse-keyboard-done"].exists { app.buttons["horse-keyboard-done"].tap() }
        app.buttons["horse-barn-picker"].tap()
        let createLocation = app.buttons["Create New Service Location"]
        XCTAssertTrue(createLocation.waitForExistence(timeout: 3))
        createLocation.tap()
        let locationName = app.textFields["barn-name-field"]
        XCTAssertTrue(locationName.waitForExistence(timeout: 3))
        locationName.tap()
        locationName.typeText("North Field")
        app.navigationBars["New Service Location"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New Horse"].waitForExistence(timeout: 3))
        app.navigationBars["New Horse"].buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["No appointments scheduled"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["No appointments scheduled"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Good morning"].exists)
        assertNoTodayToolbarAction(in: app)
        XCTAssertEqual(app.buttons.matching(identifier: "Schedule Appointment").count, 1)
        capture(app, "Today ready to schedule light")
        app.buttons["Schedule Appointment"].tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["appointment-add-service"].exists)
        XCTAssertTrue(app.buttons["appointment-barn-picker"].exists)
        app.navigationBars["New Appointment"].buttons["Cancel"].tap()
        app.tabBars.buttons["Schedule"].tap()
        XCTAssertTrue(app.staticTexts["No upcoming appointments"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["schedule-empty-create"].isHittable)
        XCTAssertTrue(app.navigationBars["Schedule"].buttons["Schedule Appointment"].isHittable)
        capture(app, "Schedule empty light")
    }

    @MainActor
    func testClearDayUsesScheduleTabAndPreservesTabHistory() {
        let app = launch(scenario: "today-future", referenceHour: 13)
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["No stops today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Good afternoon"].exists)
        XCTAssertTrue(app.tabBars.buttons["Home"].isSelected)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Your day is clear. Your next appointment is")).firstMatch.exists)
        XCTAssertFalse(app.staticTexts["No appointments scheduled"].exists)
        assertNoTodayToolbarAction(in: app)
        capture(app, "Today clear with future work light")
        XCTAssertFalse(app.buttons["View Schedule"].exists)
        app.tabBars.buttons["Schedule"].tap()
        XCTAssertTrue(app.tabBars.buttons["Schedule"].isSelected)
        let appointment = app.buttons["appointment-row-North Field"]
        XCTAssertTrue(appointment.waitForExistence(timeout: 3))
        appointment.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
        app.tabBars.buttons["Home"].tap()
        XCTAssertFalse(app.buttons["View Schedule"].exists)
        app.tabBars.buttons["Schedule"].tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testClearDayUsesOnlyTheScheduleTabAtLargestText() {
        let app = launch(scenario: "today-future", largestText: true, referenceHour: 18)
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["No stops today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Good evening"].exists)
        XCTAssertTrue(app.tabBars.buttons["Home"].isSelected)
        XCTAssertFalse(app.buttons["View Schedule"].exists)
        capture(app, "Clear Today without duplicate Schedule action AX dark")
        app.tabBars.buttons["Schedule"].tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testCompletedDayRetainsItsStopAndAppointment() {
        let app = launch(scenario: "today-complete", referenceHour: 13)
        defer { app.terminate() }
        XCTAssertTrue(app.navigationBars["Good afternoon"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Home"].isSelected)
        XCTAssertTrue(app.staticTexts["All done for today"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["No appointments scheduled"].exists)
        XCTAssertFalse(app.buttons["View Schedule"].exists)
        XCTAssertFalse(app.navigationBars["Good afternoon"].buttons["Schedule Appointment"].exists)
        capture(app, "Today completed day light")
        let stop = app.buttons["today-stop-row"]
        XCTAssertTrue(stop.exists)
        XCTAssertTrue((stop.value as? String)?.contains("Work Complete") == true)
        stop.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testEmptyActionsRemainReachableAtLargestTextInDarkMode() {
        for scenario in ["today-empty", "today-ready"] {
            let app = launch(scenario: scenario, largestText: true)
            let action = app.buttons[scenario == "today-empty" ? "today-add-first-client" : "Schedule Appointment"]
            XCTAssertTrue(app.homeNavigationBar.waitForExistence(timeout: 5))
            for _ in 0..<4 {
                if action.exists && action.isHittable && action.frame.maxY < app.tabBars.firstMatch.frame.minY { break }
                app.swipeUp()
            }
            XCTAssertTrue(action.isHittable)
            XCTAssertLessThan(action.frame.maxY, app.tabBars.firstMatch.frame.minY)
            capture(app, "\(scenario) largest text dark")
            action.tap()
            let title = scenario == "today-empty" ? "New Client" : "New Appointment"
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 3))
            app.navigationBars[title].buttons["Cancel"].tap()
            app.terminate()
        }
    }

    @MainActor
    func testFreeEmptyStateOffersAppointmentCreation() {
        let app = launch(scenario: "today-ready", readOnly: true)
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["No appointments scheduled"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Schedule Appointment"].exists)
        XCTAssertFalse(app.buttons["today-add-first-client"].exists)
        XCTAssertFalse(app.buttons["today-add-first-horse"].exists)
        capture(app, "Today empty without subscription")
        app.tabBars.buttons["Schedule"].tap()
        XCTAssertTrue(app.staticTexts["No upcoming appointments"].waitForExistence(timeout: 3))
        let schedule = app.buttons["schedule-empty-create"]
        XCTAssertTrue(schedule.isHittable)
        XCTAssertGreaterThanOrEqual(schedule.frame.height, 44)
        XCTAssertLessThan(schedule.frame.height, 56)
        XCTAssertGreaterThan(schedule.frame.width, app.frame.width * 0.80)
        capture(app, "Regular New Appointment action in empty Schedule")
        schedule.tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func launch(scenario: String, largestText: Bool = false, readOnly: Bool = false,
                        referenceHour: Int? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "TodayEmpty-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = scenario
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = readOnly ? "read-only" : "full"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = largestText ? "dark" : "light"
        if largestText { app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5" }
        if let referenceHour,
           let date = Calendar.autoupdatingCurrent.date(bySettingHour: referenceHour, minute: 0, second: 0, of: .now) {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_NOW"] = ISO8601DateFormatter().string(from: date)
        }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    @MainActor
    private func assertNoTodayToolbarAction(in app: XCUIApplication) {
        XCTAssertFalse(app.navigationBars.buttons["Schedule Appointment"].exists)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
