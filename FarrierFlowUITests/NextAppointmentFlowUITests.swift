import XCTest

final class NextAppointmentFlowUITests: XCTestCase {
    private let clientName = "Next Appointment Client"
    private let barnName = "Next Appointment Service Location"
    private let earliestHorseName = "Atlas"
    private let laterHorseName = "Beacon"
    private let notServicedHorseName = "Clover"

    @MainActor
    func testExplicitScheduleAndNotNowRemainPinnedInTheFooter() {
        let app = launch(storeName: "NextAppointmentPinnedAction-\(UUID().uuidString)")
        defer { app.terminate() }

        openTodayFollowUp(in: app)
        let schedule = app.buttons["today-next-appointment-open"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 5))
        schedule.tap()

        let continueButton = app.buttons["next-appointment-confirm"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5))
        XCTAssertTrue(continueButton.isHittable)
        XCTAssertGreaterThan(continueButton.frame.midY, app.frame.height * 0.6)
        XCTAssertEqual(continueButton.label, "Schedule Together")
        let notNow = app.buttons["next-appointment-not-now"]
        XCTAssertTrue(notNow.isHittable)
        XCTAssertFalse(app.navigationBars["Next Appointment"].buttons["Not Now"].exists)
        let pinnedFrame = notNow.frame
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Next Visit explicit footer confirmation and Not Now"
        capture.lifetime = .keepAlways
        add(capture)

        app.swipeUp()

        XCTAssertEqual(notNow.frame.minY, pinnedFrame.minY, accuracy: 1)
        XCTAssertEqual(notNow.frame.width, pinnedFrame.width, accuracy: 1)
        XCTAssertTrue(continueButton.isHittable)
        assertInitialProjection(in: app)
        let earliest = app.switches["next-appointment-horse-\(earliestHorseName)"].firstMatch
        XCTAssertTrue(earliest.exists)
        let suggestionsCapture = XCTAttachment(screenshot: app.screenshot())
        suggestionsCapture.name = "Next appointment horse details and separated suggestions"
        suggestionsCapture.lifetime = .keepAlways
        add(suggestionsCapture)
    }

    @MainActor
    func testThreeHorseSubsetSavePersistsAndReopensAsPartialDuplicate() throws {
        let app = launch(storeName: "NextAppointment-\(UUID().uuidString)")
        defer { app.terminate() }

        openTodayFollowUp(in: app)
        let schedule = app.buttons["today-next-appointment-open"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(schedule.frame.width, app.frame.width * 0.65)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Primary next appointment action light"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        schedule.tap()

        assertInitialProjection(in: app)
        let initialStart = proposedStartValue(in: app)
        XCTAssertTrue(app.staticTexts["All selected horses will be booked for this start."].exists)
        XCTAssertEqual(app.buttons["next-appointment-confirm"].label, "Schedule Together")

        setHorse(earliestHorseName, selected: false, in: app)
        let recalculatedStart = waitForProposedStartChange(from: initialStart, in: app)
        XCTAssertNotEqual(recalculatedStart, initialStart)
        XCTAssertEqual(app.buttons["next-appointment-confirm"].label, "Schedule")
        assertHorse(laterHorseName, contains: ["Suggested"], excludes: ["Books for"], in: app)

        setHorse(notServicedHorseName, selected: true, in: app)

        app.buttons["next-appointment-confirm"].tap()

        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()

        app.tabBars.buttons["Schedule"].tap()
        XCTAssertEqual(appointmentRows(in: app).count, 1)
        openTodayFollowUp(in: app)
        app.buttons["today-next-appointment-open"].tap()
        XCTAssertTrue(app.navigationBars["Next Appointment"].waitForExistence(timeout: 5))

        assertHorse(
            earliestHorseName,
            contains: ["Serviced", "Selected", "Suggested"],
            excludes: ["Already Scheduled"],
            in: app
        )
        assertHorse(
            laterHorseName,
            contains: ["Serviced", "Already Scheduled"],
            excludes: ["Selected"],
            in: app
        )
        assertHorse(
            notServicedHorseName,
            contains: ["Not Serviced", "Already Scheduled"],
            excludes: ["Selected", "Suggested"],
            in: app
        )
        let continueButton = app.buttons["next-appointment-confirm"]
        XCTAssertTrue(bringIntoView(continueButton, in: app))
        XCTAssertTrue(continueButton.isEnabled)
    }

    @MainActor
    func testPrimaryScheduleActionRemainsReadableAtLargestTextAndCancelsCleanly() {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "NextAppointmentPrimaryAX-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "next-appointment"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_NEXT_APPOINTMENT_CARD"] = "1"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        defer { app.terminate() }
        openTodayFollowUp(in: app)
        let schedule = app.buttons["today-next-appointment-open"]
        XCTAssertTrue(bringIntoView(schedule, in: app))
        if schedule.frame.maxY > app.tabBars.firstMatch.frame.minY { app.swipeUp() }
        XCTAssertTrue(schedule.isEnabled)
        XCTAssertTrue(schedule.isHittable)
        XCTAssertGreaterThan(schedule.frame.width, app.frame.width * 0.65)
        XCTAssertGreaterThanOrEqual(schedule.frame.height, 44)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Primary next appointment action AX dark"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        schedule.tap()
        XCTAssertTrue(app.navigationBars["Next Appointment"].waitForExistence(timeout: 5))
        let earliest = app.switches["next-appointment-horse-\(earliestHorseName)"].firstMatch
        XCTAssertTrue(bringIntoView(earliest, in: app))
        XCTAssertGreaterThan(earliest.frame.height, 120)
        let footerTop = app.buttons["next-appointment-confirm"].frame.minY
        let root = app.coordinate(withNormalizedOffset: .zero)
        let start = root.withOffset(CGVector(dx: app.frame.width / 2, dy: footerTop - app.frame.minY - 36))
        let end = start.withOffset(CGVector(dx: 0, dy: -145))
        for _ in 0..<4 where earliest.frame.maxY > footerTop {
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        XCTAssertLessThanOrEqual(earliest.frame.maxY, footerTop)
        assertHorse(earliestHorseName, contains: ["4 weeks", "Suggested", "Selected"],
                    excludes: ["Books for"], in: app)
        let suggestionsCapture = XCTAttachment(screenshot: app.screenshot())
        suggestionsCapture.name = "Next appointment horse suggestion at largest text"
        suggestionsCapture.lifetime = .keepAlways
        add(suggestionsCapture)
        app.buttons["next-appointment-not-now"].tap()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
        app.selectFarrierFlowTab("Schedule")
        XCTAssertEqual(appointmentRows(in: app).count, 0)
    }

    @MainActor
    private func launch(storeName: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = storeName
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "next-appointment"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_NEXT_APPOINTMENT_CARD"] = "1"
        app.launchEnvironment["TZ"] = "America/New_York"
        app.launch()
        return app
    }

    @MainActor
    private func openTodayFollowUp(in app: XCUIApplication) {
        app.selectFarrierFlowTab("Today")
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
        XCTAssertTrue(bringIntoView(app.buttons["today-next-appointment-open"], in: app))
    }

    @MainActor
    private func bringIntoView(
        _ element: XCUIElement,
        in app: XCUIApplication
    ) -> Bool {
        for _ in 0..<12 {
            if element.exists, element.isHittable {
                return true
            }
            app.swipeUp()
        }
        return element.exists && element.isHittable
    }

    @MainActor
    private func assertInitialProjection(in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Next Appointment"].waitForExistence(timeout: 5))
        assertHorse(
            earliestHorseName,
            contains: ["Serviced", "4 weeks", "Suggested", "Selected"],
            excludes: ["Already Scheduled", "Books for"],
            in: app
        )
        assertHorse(
            laterHorseName,
            contains: ["Serviced", "6 weeks", "Suggested", "Selected", "Books for"],
            excludes: ["Already Scheduled"],
            in: app
        )
        assertHorse(
            notServicedHorseName,
            contains: ["Not Serviced", "Not selected"],
            excludes: ["Suggested", "Selected"],
            in: app
        )
        XCTAssertTrue(app.buttons["next-appointment-confirm"].isEnabled)
    }

    @MainActor
    private func assertHorse(
        _ name: String,
        contains expected: [String],
        excludes unexpected: [String],
        in app: XCUIApplication
    ) {
        let row = app.descendants(matching: .any)["next-appointment-horse-\(name)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let text = accessibilityText(of: row)
        for value in expected {
            XCTAssertTrue(text.contains(value), "Expected \(name) to contain \(value): \(text)")
        }
        for value in unexpected {
            XCTAssertFalse(text.contains(value), "Expected \(name) to exclude \(value): \(text)")
        }
    }

    @MainActor
    private func setHorse(
        _ name: String,
        selected: Bool,
        in app: XCUIApplication
    ) {
        let row = app.descendants(matching: .any)["next-appointment-horse-\(name)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        for _ in 0..<12 {
            let footerTop = app.buttons["next-appointment-confirm"].frame.minY
            let top = app.navigationBars["Next Appointment"].frame.maxY
            if row.isHittable, row.frame.minY > top, row.frame.maxY < footerTop - 8 { break }
            let list = app.collectionViews.allElementsBoundByIndex.last(where: \.isHittable) ?? app
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let x = list.frame.minX + list.frame.width * 0.02
            let height = footerTop - top
            origin.withOffset(CGVector(dx: x, dy: top + height * 0.8))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: top + height * 0.2)))
        }
        let nativeSwitch = row.switches.firstMatch
        if nativeSwitch.isHittable {
            nativeSwitch.press(forDuration: 0.1)
        } else {
            let origin = app.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: row.frame.maxX - app.frame.minX - 28,
                                      dy: row.frame.midY - app.frame.minY))
                .press(forDuration: 0.1)
        }
        let selectionChanged = expectation(
            for: NSPredicate { evaluated, _ in
                guard let element = evaluated as? XCUIElement else { return false }
                let text = self.accessibilityText(of: element)
                return selected ? text.contains("Selected") : text.contains("Not selected")
            },
            evaluatedWith: row
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [selectionChanged], timeout: 5),
            .completed
        )
    }

    @MainActor
    private func proposedStartValue(in app: XCUIApplication) -> String {
        let picker = app.datePickers.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        return datePickerValue(of: picker)
    }

    @MainActor
    private func waitForProposedStartChange(
        from original: String,
        in app: XCUIApplication
    ) -> String {
        let picker = app.datePickers.firstMatch
        let changed = expectation(
            for: NSPredicate { evaluated, _ in
                guard let element = evaluated as? XCUIElement else { return false }
                return self.datePickerValue(of: element) != original
            },
            evaluatedWith: picker
        )
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 5), .completed)
        return datePickerValue(of: picker)
    }

    @MainActor
    private func datePickerValue(of picker: XCUIElement) -> String {
        let buttons = picker.descendants(matching: .button)
        return (0..<buttons.count)
            .map { accessibilityText(of: buttons.element(boundBy: $0)) }
            .joined(separator: " ")
    }

    @MainActor
    private func assertAppointmentSelection(
        _ horseName: String,
        selected: Bool,
        in app: XCUIApplication
    ) {
        let row = app.buttons["appointment-horse-\(horseName)"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(accessibilityText(of: row).contains("Selected"), selected)
    }

    @MainActor
    private func appointmentRows(in app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(identifier: "appointment-row-\(barnName)")
    }

    @MainActor
    private func accessibilityText(of element: XCUIElement) -> String {
        [element.label, element.value as? String]
            .compactMap { $0 }
            .joined(separator: " ")
    }
}
