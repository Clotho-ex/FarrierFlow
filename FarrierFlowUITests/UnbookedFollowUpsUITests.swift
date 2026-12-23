import XCTest

final class UnbookedFollowUpsUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testRelativeTimingKeepsExactDatesAndServiceContext() {
        let app = launch()
        defer { app.terminate() }
        openFollowUps(in: app)
        XCTAssertTrue(app.staticTexts[
            "Suggested follow-ups for horses with completed work and no upcoming appointment."
        ].exists)
        let peanut = app.buttons["unbooked-follow-up-Peanut"]
        XCTAssertTrue(peanut.waitForExistence(timeout: 5))
        XCTAssertTrue(peanut.label.contains("Suggested 5 days ago"), peanut.label)
        XCTAssertTrue(peanut.label.contains("Oct 17"), peanut.label)
        XCTAssertFalse(peanut.label.contains("2026"), peanut.label)
        XCTAssertFalse(peanut.label.contains("Sep 5"), peanut.label)
        let thunder = app.buttons["unbooked-follow-up-Thunder"]
        XCTAssertTrue(thunder.waitForExistence(timeout: 5))
        XCTAssertTrue(thunder.label.contains("Suggested in 3 days"), thunder.label)
        capture("Compact follow-ups with relative and exact dates")
    }

    @MainActor
    func testPastSuggestionExplainedInDraftWhileFutureSuggestionStaysUnchanged() {
        let app = launch()
        defer { app.terminate() }
        openFollowUps(in: app)
        app.buttons["unbooked-follow-up-Peanut"].tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForExistence(timeout: 5))
        let original = app.staticTexts["appointment-original-follow-up-date"]
        XCTAssertTrue(original.waitForExistence(timeout: 3))
        XCTAssertTrue(original.label.contains("Oct 17, 2026"), original.label)
        XCTAssertTrue(app.staticTexts["The original suggestion has passed. Review the new appointment start above before saving."].exists)
        let serviceHistory = app.staticTexts["appointment-follow-up-service-history"]
        XCTAssertTrue(serviceHistory.exists)
        XCTAssertTrue(serviceHistory.label.contains("Sep 5, 2026"), serviceHistory.label)
        XCTAssertTrue(serviceHistory.label.contains("every 6 weeks"), serviceHistory.label)
        capture("Past suggestion and proposed new start")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForNonExistence(timeout: 5))
        app.buttons["unbooked-follow-up-Thunder"].tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForExistence(timeout: 5))
        XCTAssertFalse(original.exists)
        XCTAssertTrue(app.buttons["Oct 25, 2026"].exists)
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testCancelThenBookAndRelaunchKeepsFollowUpsAccurate() {
        let app = launch()
        defer { app.terminate() }
        let entry = app.buttons["schedule-unbooked-follow-ups"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertTrue(entry.label.contains("3"), entry.label)
        capture("Follow-ups in Schedule")
        openFollowUps(in: app)
        let peanut = app.buttons["unbooked-follow-up-Peanut"]
        XCTAssertTrue(peanut.waitForExistence(timeout: 5))
        XCTAssertTrue(peanut.label.contains("Casey Morgan"))
        XCTAssertTrue(peanut.label.contains("North Field"))
        XCTAssertFalse(app.buttons["unbooked-follow-up-Booked"].exists)
        XCTAssertFalse(app.buttons["unbooked-follow-up-Later"].exists)
        capture("Past suggested dates and upcoming follow-up suggestions")
        peanut.tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(peanut.waitForExistence(timeout: 5))
        peanut.tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForExistence(timeout: 5))
        capture("Editable follow-up appointment")
        app.buttons["Save"].tap()
        XCTAssertTrue(peanut.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["unbooked-follow-up-Thunder"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertTrue(entry.label.contains("2"), entry.label)
        openFollowUps(in: app)
        XCTAssertTrue(app.buttons["unbooked-follow-up-Thunder"].waitForExistence(timeout: 5))
        XCTAssertFalse(peanut.exists)
    }

    @MainActor
    func testDarkLargestTextFollowUpRemainsReadableAndOpensDraft() {
        let app = launch(largestText: true)
        defer { app.terminate() }
        let entry = app.buttons["schedule-unbooked-follow-ups"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        openFollowUps(in: app)
        let peanut = app.buttons["unbooked-follow-up-Peanut"]
        XCTAssertTrue(peanut.waitForExistence(timeout: 5))
        XCTAssertFalse(peanut.label.contains("Last serviced"), peanut.label)
        XCTAssertFalse(peanut.label.contains("Schedule Appointment"), peanut.label)
        capture("Dark largest text follow-ups")
        peanut.tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForExistence(timeout: 5))
        let serviceHistory = app.staticTexts["appointment-follow-up-service-history"]
        for _ in 0..<5 where !serviceHistory.isHittable { app.swipeUp() }
        XCTAssertTrue(serviceHistory.isHittable, app.debugDescription)
        XCTAssertTrue(serviceHistory.label.localizedCaseInsensitiveContains("every 6 weeks"), serviceHistory.label)
        XCTAssertTrue(app.buttons["Save"].isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(peanut.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDeletingLastBookingKeepsDiscoveryAvailableWithAnEmptySchedule() {
        let app = launch()
        defer { app.terminate() }
        app.buttons["appointment-row-North Field"].tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        app.buttons["appointment-delete-action"].tap()
        let confirmation = app.alerts.firstMatch.buttons.matching(identifier: "appointment-delete-confirmation").firstMatch
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        let entry = app.buttons["schedule-unbooked-follow-ups"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        XCTAssertTrue(entry.label.contains("4"), entry.label)
        capture("Follow-up discovery without scheduled appointments")
        openFollowUps(in: app)
        XCTAssertTrue(app.buttons["unbooked-follow-up-Peanut"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDismissSuggestionWithoutCreatingAnAppointmentAndKeepsItDismissed() {
        let app = launch()
        defer { app.terminate() }
        openFollowUps(in: app)
        let peanut = app.buttons["unbooked-follow-up-Peanut"]
        let dismiss = app.buttons["unbooked-follow-up-dismiss-Peanut"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: 5))
        dismiss.tap()
        XCTAssertTrue(peanut.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["New Appointment"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        openFollowUps(in: app)
        XCTAssertTrue(app.buttons["unbooked-follow-up-Thunder"].waitForExistence(timeout: 5))
        XCTAssertFalse(peanut.exists)
    }

    @MainActor
    private func openFollowUps(in app: XCUIApplication) {
        let destination = app.navigationBars["Unbooked Follow-ups"]
        for _ in 0..<3 {
            if destination.exists { return }
            app.buttons["schedule-unbooked-follow-ups"].press(forDuration: 0.1)
            if destination.waitForExistence(timeout: 3) { return }
        }
        XCTFail("Expected the follow-up list to open: \(app.debugDescription)")
    }

    @MainActor
    private func launch(largestText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "Unbooked-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "unbooked-follow-ups"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_NOW"] = "2026-10-22T18:00:00Z"
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        }
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
