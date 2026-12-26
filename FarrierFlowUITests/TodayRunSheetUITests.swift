import XCTest

final class TodayRunSheetUITests: XCTestCase {
    @MainActor
    func testStartVisitFromTodayOpensRecordingAndKeepsAppointmentContext() {
        let app = launch(storeName: "TodayStartVisit-\(UUID())", scenario: "today-stops")
        defer { app.terminate() }
        XCTAssertTrue(app.navigationBars["Good afternoon"].waitForExistence(timeout: 5))
        let featured = app.buttons["today-run-sheet-scheduled"]
        let start = app.buttons["today-start-visit"]
        XCTAssertTrue(featured.waitForExistence(timeout: 5))
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isHittable)
        XCTAssertEqual(start.frame.minX, featured.frame.minX, accuracy: 2)
        XCTAssertEqual(start.frame.maxX, featured.frame.maxX, accuracy: 2)
        XCTAssertGreaterThanOrEqual(start.frame.height, 44)
        XCTAssertLessThan(start.frame.height, 56)
        XCTAssertGreaterThan(start.frame.minY, featured.frame.maxY)
        capture(app, name: "Today full-width Start Visit below the featured appointment")

        featured.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        let appointmentStart = app.buttons["visit-start-action"]
        reveal(appointmentStart, in: app)
        XCTAssertEqual(appointmentStart.label, "Start Visit")
        XCTAssertGreaterThanOrEqual(appointmentStart.frame.height, 44)
        XCTAssertLessThan(appointmentStart.frame.height, 56)
        capture(app, name: "Appointment Start Visit at standard text size")
        app.backToHomeButton.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))

        start.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        app.buttons["visit-close"].tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["visit-resume-action"].exists)
        app.backToHomeButton.tap()
        XCTAssertTrue(app.buttons["today-run-sheet-active"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Good afternoon"].exists)
    }

    @MainActor
    func testFeaturedAppointmentBecomesDueWithoutOtherStops() {
        let app = launch(
            storeName: "TodayFeaturedBoundary-\(UUID().uuidString)",
            scenario: "today-featured-boundary", referenceHour: nil
        )
        defer { app.terminate() }
        let featured = app.buttons["today-run-sheet-scheduled"]
        XCTAssertTrue(featured.waitForExistence(timeout: 5))
        XCTAssertTrue(featured.label.hasPrefix("Next Appointment"))
        XCTAssertFalse(app.buttons["today-stop-row"].exists)
        let due = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@", "Due Now"), object: featured
        )
        XCTAssertEqual(XCTWaiter.wait(for: [due], timeout: 25), .completed)
        XCTAssertTrue((featured.value as? String)?.contains("Scheduled") == true)
    }

    @MainActor
    func testPastUnfinishedStopsUseRemainingToday() {
        let app = launch(
            storeName: "TodayPastStops-\(UUID().uuidString)",
            scenario: "today-stops", referenceHour: 17
        )
        defer { app.terminate() }
        XCTAssertTrue(app.navigationBars["Good evening"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Remaining Stops"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Upcoming Stops"].exists)
        XCTAssertTrue(app.buttons["today-run-sheet-scheduled"].label.hasPrefix("Due Now"))
        let row = app.buttons["today-stop-row"].firstMatch
        XCTAssertFalse((row.value as? String)?.contains("Scheduled") == true)
        capture(app, name: "Today remaining unfinished stops")
    }

    @MainActor
    func testLabelChangesWhenScheduledStartPassesWithoutChangingTheStop() {
        let app = launch(
            storeName: "TodayLiveBoundary-\(UUID().uuidString)",
            scenario: "today-stops-boundary", referenceHour: nil
        )
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["Upcoming Stops"].waitForExistence(timeout: 5))
        let row = app.buttons["today-stop-row"].firstMatch
        let value = row.value as? String
        XCTAssertTrue(app.staticTexts["Remaining Stops"].waitForExistence(timeout: 25))
        XCTAssertEqual(app.buttons.matching(identifier: "today-stop-row").count, 2)
        XCTAssertEqual(row.value as? String, value)
        XCTAssertFalse(value?.contains("Scheduled") == true)
    }

    @MainActor
    func testLongLocalizedMetadataWrapsWithoutClipping() {
        let app = launch(
            storeName: "TodayLongMetadata-\(UUID().uuidString)",
            scenario: "today-stops", colorScheme: "dark",
            doublesLocalizedStrings: true
        )
        defer { app.terminate() }
        let row = app.buttons["today-stop-row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.isHittable)
        capture(app, name: "Today metadata double length localization")
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.7)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["appointment-summary"].waitForExistence(timeout: 3))
        capture(app, name: "Appointment double length localization")
    }

    @MainActor
    func testGroupedStopsPreserveAppointmentNavigationAfterRelaunch() {
        let store = "TodayGrouped-\(UUID().uuidString)"
        var app = launch(storeName: store, scenario: "today-stops")
        XCTAssertTrue(app.buttons["today-run-sheet-scheduled"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Upcoming Stops"].exists)
        XCTAssertTrue(app.staticTexts["2 appointments"].exists)
        let rows = app.buttons.matching(identifier: "today-stop-row")
        XCTAssertEqual(rows.count, 2)
        for index in 0..<2 {
            let row = rows.element(boundBy: index)
            let horse = (row.value as? String)?.contains("Peanut") == true ? "Peanut" : "Thunder"
            XCTAssertTrue((row.value as? String)?.contains(horse) == true)
            row.tap()
            XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
            XCTAssertFalse(app.navigationBars["Stop Details"].exists)
            XCTAssertTrue(app.staticTexts[horse].firstMatch.exists)
            capture(app, name: "Direct appointment \(horse) light")
            app.backToHomeButton.tap()
        }
        app.terminate()
        app = launch(storeName: store, scenario: "today-stops", colorScheme: "dark")
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["today-stop-row"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "today-stop-row").count, 2)
        app.buttons["today-stop-row"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
        capture(app, name: "Appointment direct navigation after relaunch dark")
    }

    @MainActor
    func testGroupedStopsAtLargestTextInDarkMode() {
        let app = launch(
            storeName: "TodayGroupedXXXL-\(UUID().uuidString)",
            scenario: "today-stops",
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge",
            colorScheme: "dark"
        )
        defer { app.terminate() }
        let featured = app.buttons["today-run-sheet-scheduled"]
        XCTAssertTrue(featured.waitForExistence(timeout: 5))
        capture(app, name: "Today featured appointment dark largest text")
        let todayStart = app.buttons["today-start-visit"]
        reveal(todayStart, in: app)
        XCTAssertEqual(todayStart.label, "Start Visit")
        capture(app, name: "Today largest text Start Visit")
        let row = app.buttons["today-stop-row"].firstMatch
        for _ in 0..<6 {
            if row.exists && row.frame.maxY < app.tabBars.firstMatch.frame.minY { break }
            app.swipeUp()
        }
        XCTAssertTrue(row.isHittable)
        capture(app, name: "Today later stop dark largest text")
        row.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
        capture(app, name: "Appointment largest text dark identity")
        let start = app.buttons["visit-start-action"]
        reveal(start, in: app)
        XCTAssertTrue(start.isEnabled && start.isHittable)
        XCTAssertEqual(start.label, "Start Visit")
        capture(app, name: "Appointment largest text dark existing action")
        start.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testStopAndAppointmentHierarchyAtLargestTextInLightMode() {
        let app = launch(
            storeName: "TodayLightHierarchyXXXL-\(UUID().uuidString)",
            scenario: "today-stops",
            preferredContentSizeCategory: "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge",
            colorScheme: "light"
        )
        defer { app.terminate() }
        let row = app.buttons["today-stop-row"].firstMatch
        XCTAssertTrue(app.buttons["today-run-sheet-scheduled"].waitForExistence(timeout: 5))
        reveal(row, in: app)
        row.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
        capture(app, name: "Appointment largest text light identity")
        let start = app.buttons["visit-start-action"]
        reveal(start, in: app)
        XCTAssertTrue(start.isEnabled)
        capture(app, name: "Appointment largest text light existing action")
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<7 {
            let tabBar = app.tabBars.firstMatch
            let bottom = tabBar.exists && tabBar.isHittable ? tabBar.frame.minY : app.frame.maxY - 24
            if element.exists && element.isHittable && element.frame.maxY < bottom { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testCompletedStopsExposeWorkCompleteState() {
        let app = launch(storeName: "TodayCompletedStops-\(UUID().uuidString)")
        defer { app.terminate() }

        XCTAssertTrue(app.navigationBars["Good afternoon"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Home"].isSelected)
        XCTAssertTrue(app.staticTexts["All done for today"].exists)
        XCTAssertTrue(app.buttons["today-create-invoice-action"].exists)
        let completedStops = app.buttons.matching(
            NSPredicate(format: "value CONTAINS %@", "Work Complete")
        )

        XCTAssertEqual(completedStops.count, 2)
        XCTAssertTrue(completedStops.element(boundBy: 0).isHittable)
        XCTAssertTrue(completedStops.element(boundBy: 1).isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Today native status badges"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testInvoiceActionIsReachableAtAccessibilityXXXL() {
        let app = launch(
            storeName: "TodayAccessibilityXXXL-\(UUID().uuidString)",
            preferredContentSizeCategory:
                "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge"
        )
        defer { app.terminate() }

        XCTAssertTrue(app.navigationBars["Good afternoon"].waitForExistence(timeout: 5))
        let action = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(action.waitForExistence(timeout: 3))
        let bottom = app.tabBars.firstMatch.frame.minY - 8
        for _ in 0..<8 where !action.isHittable || action.frame.maxY > bottom { app.swipeUp() }
        XCTAssertTrue(action.isHittable)
        action.tap()
        XCTAssertTrue(app.navigationBars["Create Invoice"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testInvoiceContextUsesFullRowWidthAtAccessibilityXXXL() {
        let app = launch(
            storeName: "TodayInvoiceContextXXXL-\(UUID().uuidString)",
            preferredContentSizeCategory:
                "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge"
        )
        defer { app.terminate() }

        XCTAssertTrue(app.navigationBars["Good afternoon"].waitForExistence(timeout: 5))
        let context = app.staticTexts["today-create-invoice-context"]
        XCTAssertTrue(context.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(context.frame.width, app.frame.width * 0.65)
    }

    @MainActor
    func testContextualInvoiceActionPreselectsOnlyPromotedVisit() {
        let app = launch(storeName: "TodayContextualInvoice-\(UUID().uuidString)")
        defer { app.terminate() }

        let action = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        action.tap()

        XCTAssertTrue(app.navigationBars["Create Invoice"].waitForExistence(timeout: 3))
        let firstVisit = app.buttons["invoice-visit-choice-0"]
        let secondVisit = app.buttons["invoice-visit-choice-1"]
        XCTAssertTrue(firstVisit.waitForExistence(timeout: 3))
        XCTAssertTrue(secondVisit.exists)
        XCTAssertEqual(firstVisit.value as? String, "Selected")
        XCTAssertEqual(secondVisit.value as? String, "Not selected")
        XCTAssertTrue(
            accessibilityText(
                of: app.descendants(matching: .any)["invoice-selection-visit-count"]
            ).contains("1")
        )
        XCTAssertTrue(
            accessibilityText(
                of: app.descendants(matching: .any)["invoice-selection-total"]
            ).contains("50")
        )
        let generate = app.buttons["invoice-generate-action"]
        XCTAssertTrue(generate.isEnabled)

        firstVisit.tap()
        XCTAssertEqual(firstVisit.value as? String, "Not selected")
        XCTAssertFalse(generate.isEnabled)

        app.navigationBars["Create Invoice"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Good afternoon"].waitForExistence(timeout: 3))
        XCTAssertTrue(action.waitForExistence(timeout: 3))
        action.tap()
        XCTAssertTrue(firstVisit.waitForExistence(timeout: 3))
        XCTAssertEqual(firstVisit.value as? String, "Selected")
        XCTAssertEqual(secondVisit.value as? String, "Not selected")
    }

    @MainActor
    func testPaymentStatusIncludesInvoiceIssueDate() {
        let app = launch(
            storeName: "TodayPaymentStatus-\(UUID().uuidString)",
            scenario: "payment-pending", referenceHour: 18
        )
        defer { app.terminate() }

        XCTAssertTrue(app.navigationBars["Good evening"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["All done for today"].exists)
        XCTAssertTrue(
            app.buttons["today-review-invoice-action"].waitForExistence(timeout: 3)
        )
        let context = app.staticTexts["today-review-invoice-context"]
        XCTAssertTrue(context.waitForExistence(timeout: 3))
        let invoiceDate = Calendar.current.component(.year, from: .now) == 2026
            ? "Aug 17 Mon" : "Aug 17, 2026 Mon"
        XCTAssertTrue(context.label.contains(invoiceDate))
        XCTAssertTrue(context.label.contains("payment pending"))
    }

    @MainActor
    private func launch(
        storeName: String,
        scenario: String = "invoice-ready",
        preferredContentSizeCategory: String? = nil,
        colorScheme: String? = nil,
        referenceHour: Int? = 12,
        doublesLocalizedStrings: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = storeName
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = scenario
        if let preferredContentSizeCategory {
            XCTAssertEqual(
                preferredContentSizeCategory,
                "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge"
            )
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] =
                "accessibility5"
        }
        if let referenceHour,
           let referenceDate = Calendar.current.date(
               bySettingHour: referenceHour, minute: 0, second: 0, of: .now
           ) {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_NOW"] = ISO8601DateFormatter().string(from: referenceDate)
        }
        if doublesLocalizedStrings {
            app.launchArguments += ["-NSDoubleLocalizedStrings", "YES"]
        }
        if let colorScheme {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = colorScheme
        }
        app.launch()
        return app
    }

    @MainActor
    private func accessibilityText(of element: XCUIElement) -> String {
        [element.label, element.value as? String]
            .compactMap { $0 }
            .joined(separator: " ")
    }
}
