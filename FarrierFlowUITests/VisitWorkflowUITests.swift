import XCTest

final class VisitWorkflowUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testPlannedServiceShowsSaveProgressOnlyForChanges() {
        let app = launch()
        defer { app.terminate() }
        app.selectFarrierFlowTab("Schedule")
        let appointment = app.buttons["appointment-row-The Clarkson Farm"].firstMatch
        reveal(appointment, in: app)
        appointment.tap()
        let start = app.buttons["visit-start-action"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        let save = app.buttons["visit-save-progress"]
        XCTAssertFalse(save.exists)
        let planned = app.buttons["visit-record-planned-Burger"]
        reveal(planned, in: app)
        XCTAssertEqual(planned.label, "Mark Serviced")
        let alternative = app.buttons["visit-add-service-Burger"]
        XCTAssertEqual(alternative.label, "Add Service for Burger")
        let notes = app.buttons["visit-work-notes-toggle-Burger"]
        XCTAssertLessThanOrEqual(notes.frame.maxY, planned.frame.minY)
        let notServiced = app.buttons["visit-outcome-Burger"]
        XCTAssertEqual(notServiced.label, "Mark Not Serviced")
        XCTAssertLessThanOrEqual(notes.frame.maxY, notServiced.frame.minY)
        XCTAssertFalse(app.staticTexts["visit-work-items-empty-Burger"].exists)
        capture("Planned service before edits", in: app)
        planned.tap()
        let horse = app.buttons["visit-horse-toggle-Burger"]
        reveal(horse, in: app)
        XCTAssertEqual(horse.value as? String, "Collapsed")
        XCTAssertTrue(horse.label.contains("Serviced, Service: Brushing"), horse.label)
        XCTAssertEqual(app.staticTexts["visit-progress-summary"].label, "1 service recorded")
        XCTAssertFalse(app.staticTexts["visit-pending-outcomes"].exists)
        XCTAssertTrue(app.buttons["visit-complete"].isEnabled)
        XCTAssertFalse(app.buttons["visit-outcome-Burger"].exists)
        XCTAssertTrue(save.isEnabled)
        XCTAssertTrue(app.navigationBars["Visit"].buttons["visit-save-progress"].exists)
        XCTAssertEqual(save.label, "Save Progress")
        assertTotal("visit-draft-total", contains: "$100.00", in: app)
        XCTAssertFalse(app.staticTexts["visit-unsaved-state"].exists)
        capture("Performed service enables Save Progress", in: app)
        save.tap()
        XCTAssertFalse(save.exists)
        assertTotal("visit-saved-total", contains: "$100.00", in: app)
        let serviceCount = app.staticTexts["visit-progress-summary"]
        let savedTotal = app.descendants(matching: .any)["visit-saved-total"].firstMatch
        XCTAssertEqual(serviceCount.label, "1 service recorded")
        XCTAssertLessThanOrEqual(serviceCount.frame.maxY, savedTotal.frame.minY)
        capture("Saved total appears in visit details", in: app)
        XCTAssertTrue(app.buttons["visit-complete"].isEnabled)
        capture("Completion remains available after saving progress", in: app)
        app.buttons["visit-close"].tap()
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        resumeFromSchedule(in: app)
        XCTAssertFalse(save.exists)
        assertTotal("visit-saved-total", contains: "$100.00", in: app)
        XCTAssertTrue(app.buttons["visit-complete"].isEnabled)
    }

    @MainActor
    func testProgressRecordedPriceResumeAndExplicitCompletion() {
        let app = launch()
        defer { app.terminate() }
        startFromStop(in: app)
        XCTAssertTrue(app.buttons["visit-record-planned-Burger"].exists)
        XCTAssertFalse(app.buttons["visit-work-item-Burger-Brushing"].exists)
        setNote("Return through the west gate.", in: app)
        let keyboardDone = app.buttons["visit-dismiss-keyboard"]
        XCTAssertTrue(keyboardDone.isHittable)
        keyboardDone.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["visit-work-notes-Burger"].firstMatch.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["visit-save-progress"].isEnabled)
        XCTAssertTrue(app.staticTexts["visit-unsaved-state"].exists)
        capture("Unresolved notes after native keyboard dismissal", in: app)
        app.buttons["visit-save-progress"].tap()
        XCTAssertTrue(app.staticTexts["visit-unsaved-state"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.buttons["visit-close"].tap()
        app.terminate()
        app.launch()
        resumeFromSchedule(in: app)
        let notesToggle = app.buttons["visit-work-notes-toggle-Burger"]
        reveal(notesToggle, in: app)
        XCTAssertTrue(notesToggle.label.contains("west gate"), notesToggle.label)
        let record = app.buttons["visit-record-planned-Burger"]
        reveal(record, in: app)
        record.tap()
        assertTotal("visit-draft-total", contains: "$100.00", in: app)
        expandHorse(in: app)
        let work = app.buttons["visit-work-item-Burger-Brushing"]
        reveal(work, in: app)
        work.tap()
        XCTAssertTrue(app.navigationBars["Edit Visit Service"].waitForExistence(timeout: 3))
        let amount = app.descendants(matching: .any)["visit-service-recorded-amount"].firstMatch
        XCTAssertTrue(amount.exists)
        XCTAssertTrue(amount.label.contains("$100.00"))
        XCTAssertFalse(app.textFields["work-item-price-field"].exists)
        app.navigationBars["Edit Visit Service"].buttons["Done"].tap()
        assertTotal("visit-draft-total", contains: "$100.00", in: app)
        XCTAssertTrue(app.buttons["visit-complete"].exists)
        XCTAssertTrue(app.buttons["visit-save-progress"].isEnabled)
        capture("Performed work live total and independent completion actions", in: app)
        app.buttons["visit-save-progress"].tap()
        assertTotal("visit-saved-total", contains: "$100.00", in: app)
        XCTAssertFalse(app.buttons["visit-save-progress"].exists)
        app.buttons["visit-close"].tap()
        resumeFromSchedule(in: app)
        assertTotal("visit-saved-total", contains: "$100.00", in: app)
        app.buttons["visit-complete"].tap()
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
        assertCompletedSchedule(in: app)
        let completed = app.buttons["appointment-row-The Clarkson Farm"].firstMatch
        XCTAssertTrue(completed.waitForExistence(timeout: 5))
        XCTAssertEqual(completed.value as? String, "Completed")
        capture("Completed visit opens the Schedule Completed list", in: app)
        app.selectFarrierFlowTab("Home")
        let invoice = app.buttons["today-create-invoice-action"]
        reveal(invoice, in: app)
        XCTAssertGreaterThanOrEqual(invoice.frame.height, 44)
        XCTAssertLessThan(invoice.frame.height, 56)
    }

    @MainActor
    func testMarkNotServicedBecomesAvailableAfterExplicitRemovalAtLargestText() {
        let app = launch(largestText: true)
        defer { app.terminate() }
        startFromStop(in: app)
        let record = app.buttons["visit-record-planned-Burger"]
        reveal(record, in: app)
        record.tap()
        setNote("Horse could not be handled safely.", in: app)
        app.buttons["visit-dismiss-keyboard"].tap()
        let outcome = app.buttons["visit-outcome-Burger"]
        XCTAssertFalse(outcome.exists)
        XCTAssertTrue(app.buttons["visit-complete"].isEnabled)
        app.buttons["visit-save-progress"].tap()
        app.buttons["visit-close"].tap()
        app.terminate()
        app.launch()
        resumeFromSchedule(in: app)
        let work = app.buttons["visit-work-item-Burger-Brushing"]
        reveal(work, in: app)
        XCTAssertTrue(work.exists)
        work.tap()
        reveal(app.buttons["visit-remove-service"], in: app)
        app.buttons["visit-remove-service"].tap()
        XCTAssertTrue(app.alerts["Remove Service?"].waitForExistence(timeout: 3))
        app.alerts["Remove Service?"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Edit Visit Service"].exists)
        app.buttons["visit-remove-service"].tap()
        app.alerts["Remove Service?"].buttons["Remove"].tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))
        XCTAssertFalse(work.exists)
        XCTAssertFalse(app.buttons["visit-complete"].exists)
        reveal(outcome, in: app)
        XCTAssertEqual(outcome.label, "Mark Not Serviced")
        outcome.tap()
        let note = app.buttons["visit-work-notes-toggle-Burger"]
        reveal(note, in: app)
        XCTAssertTrue(note.label.contains("handled safely"), note.label)
        capture("Not Serviced retains reason after explicit service removal AX dark", in: app)
        XCTAssertTrue(app.buttons["visit-complete"].isEnabled)
        app.buttons["visit-complete"].tap()
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
        assertCompletedSchedule(in: app)
        app.selectFarrierFlowTab("Home")
        XCTAssertFalse(app.staticTexts["Ready to Invoice"].exists)
        app.openBusinessRoot()
        let history = app.buttons["business-recorded-work"]
        reveal(history, in: app)
        history.tap()
        let visit = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "business-completed-visit-")).firstMatch
        reveal(visit, in: app)
        visit.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))
        let reason = app.descendants(matching: .any)["visit-result-notes-Burger"].firstMatch
        reveal(reason, in: app)
        XCTAssertTrue(reason.label.contains("Reason"), reason.label)
        XCTAssertTrue(reason.label.contains("handled safely"), reason.label)
        XCTAssertFalse(app.descendants(matching: .any)["visit-detail-total"].exists)
        capture("Saved attendance reason in Recorded Work AX dark", in: app)
    }

    @MainActor
    func testNextAppointmentRequiresTheExplicitScheduleAction() {
        let app = launch()
        defer { app.terminate() }
        startFromStop(in: app)
        let record = app.buttons["visit-record-planned-Burger"]
        reveal(record, in: app)
        record.tap()
        app.buttons["visit-save-progress"].tap()
        app.buttons["visit-close"].tap()
        let appointment = app.navigationBars["Appointment"]
        XCTAssertTrue(appointment.waitForExistence(timeout: 5))
        appointment.buttons.firstMatch.tap()
        let active = app.buttons["today-run-sheet-active"]
        reveal(active, in: app)
        active.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        app.buttons["visit-complete"].tap()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
        let followUp = app.buttons["today-next-appointment-open"]
        reveal(followUp, in: app)
        XCTAssertTrue(followUp.isHittable)
        XCTAssertEqual(followUp.label, "Schedule Next Appointment")
        followUp.tap()
        let assistantPresented = app.navigationBars["Next Appointment"].waitForExistence(timeout: 5)
        if !assistantPresented { capture("Next appointment presentation failure", in: app) }
        XCTAssertTrue(assistantPresented, app.debugDescription)
        let schedule = app.buttons["next-appointment-confirm"]
        XCTAssertEqual(schedule.label, "Schedule")
        XCTAssertTrue(schedule.isHittable)
        XCTAssertGreaterThan(schedule.frame.width, app.frame.width * 0.8)
        XCTAssertFalse(app.staticTexts["Suggestion unavailable"].exists)
        let notNow = app.buttons["next-appointment-not-now"]
        XCTAssertLessThanOrEqual(notNow.frame.maxY, app.frame.maxY - 8)
        capture("Single horse next visit explicit full-width action", in: app)
        schedule.tap()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
        XCTAssertTrue(followUp.waitForNonExistence(timeout: 5))
        app.selectFarrierFlowTab("Schedule")
        app.segmentedControls["schedule-status-tabs"].buttons["Scheduled"].tap()
        XCTAssertEqual(app.buttons.matching(identifier: "appointment-row-The Clarkson Farm").count, 1)
        app.terminate()
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        XCTAssertEqual(app.buttons.matching(identifier: "appointment-row-The Clarkson Farm").count, 1)
    }

    @MainActor
    private func assertCompletedSchedule(in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        let completed = app.segmentedControls["schedule-status-tabs"].buttons["Completed"]
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "selected == true"), object: completed
        )
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 3), .completed)
    }

    @MainActor
    private func launch(largestText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "VisitWorkflow-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "visit-workflow"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_NOW"] = "2026-10-27T12:00:00Z"
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        }
        app.launch()
        XCTAssertTrue(app.homeNavigationBar.waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func startFromStop(in app: XCUIApplication) {
        let stop = app.buttons["today-run-sheet-scheduled"]
        XCTAssertTrue(stop.waitForExistence(timeout: 3))
        reveal(stop, in: app)
        stop.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.navigationBars["Stop Details"].exists)
        capture("Today opens Appointment directly", in: app)
        let start = app.buttons["visit-start-action"]
        start.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func resumeFromSchedule(in app: XCUIApplication) {
        app.selectFarrierFlowTab("Schedule")
        if !app.navigationBars["Appointment"].exists {
            let appointment = app.buttons["appointment-row-The Clarkson Farm"].firstMatch
            reveal(appointment, in: app)
            appointment.tap()
        }
        let resume = app.buttons["visit-resume-action"]
        XCTAssertTrue(resume.waitForExistence(timeout: 3))
        resume.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func setNote(_ text: String, in app: XCUIApplication) {
        expandHorse(in: app)
        let toggle = app.buttons["visit-work-notes-toggle-Burger"]
        reveal(toggle, in: app)
        toggle.tap()
        replaceText(text, in: app.descendants(matching: .any)["visit-work-notes-Burger"].firstMatch, app: app)
    }

    @MainActor
    private func expandHorse(in app: XCUIApplication) {
        let horse = app.buttons["visit-horse-toggle-Burger"]
        reveal(horse, in: app)
        if horse.value as? String == "Collapsed" { horse.tap() }
    }

    @MainActor
    private func assertTotal(_ id: String, contains value: String, in app: XCUIApplication) {
        let total = app.descendants(matching: .any)[id].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 3))
        XCTAssertTrue(total.label.contains(value), total.label)
    }

    @MainActor
    private func replaceText(_ value: String, in field: XCUIElement, app: XCUIApplication) {
        reveal(field, in: app)
        field.tap()
        let previous = field.value as? String ?? ""
        if !previous.isEmpty, previous != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        }
        field.typeText(value)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<24 {
            let bar = app.navigationBars.allElementsBoundByIndex.filter(\.isHittable).max { $0.frame.maxY < $1.frame.maxY }
            let top = bar?.frame.maxY ?? 100
            let isVisit = bar?.identifier == "Visit"
            let footer = app.otherElements["visit-footer"].firstMatch
            let footerTop = isVisit && footer.exists ? footer.frame.minY : app.frame.maxY
            let bottom = min(footerTop, app.keyboards.firstMatch.exists ? app.keyboards.firstMatch.frame.minY
                : app.tabBars.firstMatch.isHittable ? app.tabBars.firstMatch.frame.minY : app.frame.maxY)
            if element.exists, element.isHittable, element.frame.midY > top + 4, element.frame.midY < bottom - 4 { return }
            let surface = app.collectionViews.allElementsBoundByIndex.last(where: \.isHittable) ?? app
            let down = element.exists && element.frame.midY < top
            let visibleTop = max(top + 4, surface.frame.minY)
            let visibleBottom = min(bottom - 4, surface.frame.maxY)
            let height = max(0, visibleBottom - visibleTop)
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let x = surface.frame.minX + surface.frame.width * 0.02 - app.frame.minX
            origin.withOffset(CGVector(dx: x, dy: visibleTop + height * (down ? 0.25 : 0.75) - app.frame.minY))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: x, dy: visibleTop + height * (down ? 0.75 : 0.25) - app.frame.minY)))
        }
        capture("Unreachable workflow target", in: app)
        XCTFail("Unreachable target: \(element); \(app.debugDescription)")
    }

    @MainActor
    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
