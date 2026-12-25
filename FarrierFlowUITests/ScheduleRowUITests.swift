import XCTest

final class ScheduleRowUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testNeedsReviewSeparatesPastAppointmentsAndKeepsServiceFilter() {
        let app = launch(scenario: "schedule-review")
        defer { app.terminate() }
        let entry = app.buttons["schedule-review-open"]
        let past = row("The Old Barn", in: app)
        let upcoming = row("South Barn", in: app)
        XCTAssertTrue(entry.waitForExistence(timeout: 3))
        XCTAssertTrue(entry.label.contains("Needs Review"), entry.label)
        XCTAssertTrue("\(entry.label) \(entry.value as? String ?? "")".contains("4"))
        XCTAssertFalse(past.exists)
        XCTAssertTrue(upcoming.isHittable)
        capture("Needs Review leaves upcoming work visible", in: app)

        openReviewQueue(in: app)
        XCTAssertTrue(past.waitForExistence(timeout: 3))
        XCTAssertTrue((past.value as? String)?.contains("Needs review") == true, past.label)
        XCTAssertTrue(past.label.contains("Peanut") && past.label.contains("Oct"), past.label)
        XCTAssertFalse(upcoming.exists)
        capture("Compact past appointment rows", in: app)
        app.collectionViews.firstMatch.swipeDown()
        XCTAssertTrue(past.waitForExistence(timeout: 3))
        closeReviewQueue(in: app)
        XCTAssertTrue(upcoming.waitForExistence(timeout: 3))

        app.buttons["schedule-service-filter"].tap()
        app.buttons["Full Set"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No Matching Upcoming Appointments"].waitForExistence(timeout: 3))
        XCTAssertTrue("\(entry.label) \(entry.value as? String ?? "")".contains("1"))
        XCTAssertFalse(past.exists)
        openReviewQueue(in: app)
        XCTAssertTrue(row("River Barn", in: app).waitForExistence(timeout: 3))
        XCTAssertFalse(past.exists, "The review queue uses the selected service filter")
        closeReviewQueue(in: app)

        app.buttons["schedule-service-filter"].tap()
        app.buttons["All Services"].firstMatch.tap()
        XCTAssertTrue(upcoming.waitForExistence(timeout: 3))
        XCTAssertFalse(past.exists)
    }

    @MainActor
    func testReviewSwipeRecordsResumesAndKeepsCompletionHandoff() {
        let app = launchPastAppointments()
        defer { app.terminate() }
        let past = row("The Old Barn", in: app)
        XCTAssertTrue((past.value as? String)?.contains("Needs review") == true, past.label)
        past.swipeRight()
        XCTAssertFalse(app.navigationBars["Visit"].exists, "A full swipe alone must not start work")
        let record = app.buttons["schedule-review-record-The Old Barn"]
        XCTAssertTrue(record.waitForExistence(timeout: 3))
        record.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        app.buttons["visit-close"].tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Visit"].waitForNonExistence(timeout: 3))
        app.navigationBars["Appointment"].buttons.firstMatch.tap()
        XCTAssertTrue(past.waitForExistence(timeout: 5))
        XCTAssertTrue(past.label.contains("In Progress"), past.label)
        past.swipeRight()
        XCTAssertTrue(record.waitForExistence(timeout: 3))
        XCTAssertTrue(record.label.contains("Resume Visit"), record.label)
        record.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        let performed = app.buttons["visit-record-planned-Peanut"]
        reveal(performed, in: app)
        performed.tap()
        let complete = app.buttons["visit-complete"]
        XCTAssertTrue(complete.isEnabled)
        complete.tap()
        assertCompletionOpensSchedule(in: app)
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
        XCTAssertTrue(past.waitForExistence(timeout: 5))
        XCTAssertEqual(past.value as? String, "Completed")
        XCTAssertFalse(app.navigationBars["Visit"].exists, "Returning must not replay the swipe intent")
        app.terminate()
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        XCTAssertFalse(past.exists)
        selectScope("Completed", in: app)
        XCTAssertTrue(past.waitForExistence(timeout: 3))
        XCTAssertEqual(past.value as? String, "Completed")
        capture("Swipe completion persists without duplicate work", in: app)
    }

    @MainActor
    func testReviewSwipeMovesRescheduledAppointmentToUpcomingAfterRelaunch() {
        let app = launchPastAppointments()
        defer { app.terminate() }
        let past = row("The Old Barn", in: app)
        past.swipeLeft()
        let reschedule = app.buttons["schedule-review-reschedule-The Old Barn"]
        XCTAssertTrue(reschedule.waitForExistence(timeout: 3))
        XCTAssertFalse(app.navigationBars["Edit Appointment"].exists)
        reschedule.tap()
        XCTAssertTrue(app.navigationBars["Edit Appointment"].waitForExistence(timeout: 5))
        app.navigationBars["Edit Appointment"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Edit Appointment"].waitForNonExistence(timeout: 3))
        app.navigationBars["Appointment"].buttons.firstMatch.tap()
        XCTAssertTrue(past.waitForExistence(timeout: 3))
        XCTAssertTrue((past.value as? String)?.contains("Needs review") == true)
        past.swipeLeft()
        XCTAssertTrue(reschedule.waitForExistence(timeout: 3))
        reschedule.tap()
        XCTAssertTrue(app.navigationBars["Edit Appointment"].waitForExistence(timeout: 5))
        app.buttons["Oct 22, 2026"].firstMatch.tap()
        let futureDay = app.buttons["Saturday, October 24"]
        XCTAssertTrue(futureDay.waitForExistence(timeout: 3))
        futureDay.tap()
        app.navigationBars["Edit Appointment"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        app.navigationBars["Edit Appointment"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["appointment-review-reschedule"].waitForNonExistence(timeout: 3))
        app.navigationBars["Appointment"].buttons.firstMatch.tap()
        XCTAssertTrue(past.waitForNonExistence(timeout: 3))
        closeReviewQueue(in: app)
        XCTAssertTrue(past.waitForExistence(timeout: 3))
        XCTAssertFalse(past.label.contains("Scheduled"), past.label)
        XCTAssertFalse((past.value as? String)?.contains("Needs review") == true)
        let entry = app.buttons["schedule-review-open"]
        XCTAssertTrue("\(entry.label) \(entry.value as? String ?? "")".contains("8"))
        XCTAssertFalse(row("North Field", in: app).exists)
        app.terminate()
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        XCTAssertTrue(past.waitForExistence(timeout: 3))
        XCTAssertFalse(past.label.contains("Scheduled"), past.label)
        XCTAssertFalse(row("North Field", in: app).exists)
        capture("Rescheduled work returns to upcoming", in: app)
    }

    @MainActor
    func testCountedReviewAndSwipeAtLargestTextInDarkMode() {
        let app = launch(largestText: true, scenario: "schedule-review")
        defer { app.terminate() }
        let entry = app.buttons["schedule-review-open"]
        XCTAssertTrue(entry.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(entry.frame.height, 44)
        XCTAssertTrue("\(entry.label) \(entry.value as? String ?? "")".contains("4"))
        XCTAssertTrue(row("South Barn", in: app).exists)
        capture("Counted Needs Review entry AX dark", in: app)
        openReviewQueue(in: app)
        let past = row("The Old Barn", in: app)
        reveal(past, in: app)
        XCTAssertTrue((past.value as? String)?.contains("Needs review") == true, past.label)
        capture("Compact past appointment row AX dark", in: app)
        past.swipeLeft()
        let reschedule = app.buttons["schedule-review-reschedule-The Old Barn"]
        XCTAssertTrue(reschedule.waitForExistence(timeout: 3))
        capture("Native review swipe AX dark", in: app)
        reschedule.tap()
        XCTAssertTrue(app.navigationBars["Edit Appointment"].waitForExistence(timeout: 5))
        app.navigationBars["Edit Appointment"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testPastAppointmentsRemainReviewableAndCancellationPersists() {
        let app = launchPastAppointments()
        defer { app.terminate() }
        let past = row("The Old Barn", in: app)
        XCTAssertFalse(past.label.contains("2026"), past.label)
        XCTAssertFalse(app.staticTexts["No upcoming appointments"].exists)
        XCTAssertFalse(row("Oak Barn", in: app).exists)
        capture("Past appointments to review light", in: app)
        openAppointment(past, in: app)
        XCTAssertTrue(app.buttons["visit-start-action"].label.contains("Record Work"))
        let reschedule = app.buttons["appointment-review-reschedule"]
        reveal(reschedule, in: app)
        reschedule.tap()
        XCTAssertTrue(app.navigationBars["Edit Appointment"].waitForExistence(timeout: 3))
        app.navigationBars["Edit Appointment"].buttons["Cancel"].tap()
        let cancel = app.buttons["appointment-review-cancel"]
        reveal(cancel, in: app)
        cancel.tap()
        let confirmation = app.alerts["Cancel Appointment?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        XCTAssertFalse(confirmation.staticTexts["Recorded work stays."].exists)
        tapAlertAction("Cancel", in: confirmation)
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Appointment"].exists)
        cancel.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        tapAlertAction("Delete", in: confirmation)
        XCTAssertTrue(app.navigationBars["Needs Review"].waitForExistence(timeout: 5))
        XCTAssertTrue(past.waitForNonExistence(timeout: 3))
        app.terminate()
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        XCTAssertFalse(past.exists)
        openReviewQueue(in: app)
        XCTAssertFalse(past.exists)
    }

    @MainActor
    func testPastAppointmentRecordWorkResumesAfterRelaunchAndRemovalKeepsWork() {
        let app = launchPastAppointments()
        defer { app.terminate() }
        openAppointment(row("The Old Barn", in: app), in: app)
        app.buttons["visit-start-action"].tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        app.buttons["visit-close"].tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        let resume = app.buttons["appointment-review-resume"]
        reveal(resume, in: app)
        XCTAssertTrue(resume.isHittable)
        XCTAssertFalse(app.buttons["visit-start-action"].exists)
        XCTAssertFalse(app.buttons["appointment-edit-action"].exists)
        XCTAssertFalse(app.buttons["appointment-review-reschedule"].exists)
        app.terminate()
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        openReviewQueue(in: app)
        let past = row("The Old Barn", in: app)
        reveal(past, in: app)
        XCTAssertTrue(past.label.contains("In Progress"), past.label)
        past.swipeLeft()
        XCTAssertFalse(app.buttons["schedule-review-reschedule-The Old Barn"].exists)
        openAppointment(past, in: app)
        reveal(resume, in: app)
        resume.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        app.buttons["visit-close"].tap()
        let cancel = app.buttons["appointment-review-cancel"]
        reveal(cancel, in: app)
        cancel.tap()
        let confirmation = app.alerts["Cancel Appointment?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        tapAlertAction("Delete", in: confirmation)
        XCTAssertTrue(app.navigationBars["Needs Review"].waitForExistence(timeout: 5))
        XCTAssertTrue(past.waitForNonExistence(timeout: 3))
        app.openBusinessRoot()
        let recordedWork = app.buttons["business-recorded-work"]
        reveal(recordedWork, in: app)
        recordedWork.tap()
        XCTAssertTrue(app.navigationBars["Recorded Work"].waitForExistence(timeout: 5))
        let kept = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "business-completed-visit-", "The Old Barn"
        )).firstMatch
        reveal(kept, in: app)
        XCTAssertTrue(kept.label.contains("In Progress"), kept.label)
        capture("Cancelled appointment keeps recorded work", in: app)
        kept.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPastReviewAtLargestTextInDarkModeKeepsRecoveryActionsReachable() {
        let app = launchPastAppointments(largestText: true)
        defer { app.terminate() }
        let past = row("The Old Barn", in: app)
        reveal(past, in: app)
        XCTAssertFalse(past.label.contains("2026"), past.label)
        capture("Past review AX dark", in: app)
        openAppointment(past, in: app)
        let record = app.buttons["visit-start-action"]
        reveal(record, in: app)
        XCTAssertGreaterThanOrEqual(record.frame.height, 44)
        XCTAssertEqual(record.label, "Record Work")
        capture("Past appointment Record Work AX dark", in: app)
        let reschedule = app.buttons["appointment-review-reschedule"]
        reveal(reschedule, in: app)
        XCTAssertGreaterThanOrEqual(reschedule.frame.height, 44)
        let cancel = app.buttons["appointment-review-cancel"]
        reveal(cancel, in: app)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 44)
        capture("Past appointment recovery actions AX dark", in: app)
    }

    @MainActor
    private func tapAlertAction(_ title: String, in alert: XCUIElement) {
        let matches = alert.buttons.matching(NSPredicate(format: "label == %@", title))
        // The native alert can expose both a button wrapper and its interactive control.
        guard let button = matches.allElementsBoundByIndex.first(where: \.isHittable) else {
            XCTFail("Expected a hittable \(title) action in the appointment alert")
            return
        }
        button.tap()
    }

    @MainActor
    private func launchPastAppointments(largestText: Bool = false) -> XCUIApplication {
        let app = launch(largestText: largestText)
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launchEnvironment["FARRIERFLOW_UI_TEST_NOW"] = "2026-10-23T18:00:00Z"
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        openReviewQueue(in: app)
        return app
    }

    @MainActor
    private func openReviewQueue(in app: XCUIApplication) {
        let entry = app.buttons["schedule-review-open"]
        reveal(entry, in: app)
        entry.tap()
        XCTAssertTrue(app.navigationBars["Needs Review"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func closeReviewQueue(in app: XCUIApplication) {
        let header = app.navigationBars["Needs Review"]
        header.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testRetappingSelectedScheduleTabReturnsToScheduled() {
        let app = launch()
        defer { app.terminate() }
        selectScope("Completed", in: app)
        let completed = app.segmentedControls["schedule-status-tabs"].buttons["Completed"]
        XCTAssertTrue(completed.isSelected)

        app.selectFarrierFlowTab("Today")
        app.selectFarrierFlowTab("Schedule")
        XCTAssertTrue(completed.isSelected, "Switching tabs should keep the current filter.")

        app.tabBars.buttons["Schedule"].tap()
        let scheduled = app.segmentedControls["schedule-status-tabs"].buttons["Scheduled"]
        let reset = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: scheduled)
        XCTAssertEqual(XCTWaiter.wait(for: [reset], timeout: 5), .completed)
    }

    @MainActor
    func testCreatingFromCompletedShowsScheduledAndClearsOnlyItsFilter() {
        let app = launch()
        defer { app.terminate() }
        let tabs = app.segmentedControls["schedule-status-tabs"]
        XCTAssertGreaterThanOrEqual(tabs.frame.minY, app.navigationBars["Schedule"].frame.maxY - 1,
                                    "Status controls must sit below the native navigation title")
        app.buttons["schedule-service-filter"].tap()
        let filterOption = app.buttons["Full Set"].firstMatch
        filterOption.tap()
        XCTAssertTrue(filterOption.waitForNonExistence(timeout: 3))
        selectScope("Completed", in: app)
        XCTAssertTrue(row("Oak Barn", in: app).waitForExistence(timeout: 3))
        app.buttons["Schedule Appointment"].tap()
        XCTAssertTrue(app.navigationBars["New Appointment"].waitForExistence(timeout: 3))
        app.navigationBars["New Appointment"].buttons["Cancel"].tap()
        XCTAssertTrue(row("Oak Barn", in: app).waitForExistence(timeout: 3), "Cancel keeps completed appointments visible")
        capture("Cancel retains Completed", in: app)
        app.buttons["Schedule Appointment"].tap()
        let barnPicker = app.descendants(matching: .any)["appointment-barn-picker"].firstMatch
        barnPicker.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let barn = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "The Old Barn")).firstMatch
        XCTAssertTrue(barn.waitForExistence(timeout: 3), app.debugDescription)
        barn.tap()
        let horse = app.buttons["appointment-horse-Peanut"]
        XCTAssertTrue(horse.waitForExistence(timeout: 3))
        if !(horse.value as? String == "Selected") { horse.tap() }
        let save = app.navigationBars["New Appointment"].buttons["Save"]
        XCTAssertTrue(save.isEnabled, app.debugDescription)
        save.tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        XCTAssertTrue(row("The Old Barn", in: app).firstMatch.waitForExistence(timeout: 5),
                      "A newly saved appointment must not be hidden by the old service filter")
        XCTAssertFalse(row("Oak Barn", in: app).exists)
        capture("Created appointment returns to Scheduled", in: app)
    }

    @MainActor
    func testServiceAppointmentsRefreshAfterCompletingLinkedVisit() {
        let app = launch()
        defer { app.terminate() }
        app.openBusinessRoot()
        let services = app.buttons["Services"]
        reveal(services, in: app)
        services.tap()
        let trim = app.buttons["service-row-Trim"]
        XCTAssertTrue(trim.waitForExistence(timeout: 3))
        trim.tap()
        let linked = app.buttons["linked-appointment-East Barn"]
        reveal(linked, in: app)
        linked.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        app.buttons["appointment-delete-action"].tap()
        let confirmation = app.alerts["Delete Appointment?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.buttons["Cancel"].isHittable)
        confirmation.buttons["Cancel"].tap()
        app.buttons["visit-resume-action"].tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        let record = app.buttons["visit-record-planned-Horse 4-1"]
        reveal(record, in: app)
        record.tap()
        let complete = app.buttons["visit-complete"]
        XCTAssertTrue(complete.waitForExistence(timeout: 3))
        XCTAssertTrue(complete.isEnabled)
        complete.tap()
        assertCompletionOpensSchedule(in: app)
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
        app.selectFarrierFlowTab("Business")
        app.navigationBars.buttons["Trim"].tap()
        XCTAssertTrue(app.navigationBars["Trim"].waitForExistence(timeout: 5))
        XCTAssertFalse(linked.exists, "Completed work must leave the service's Appointments tab")
        let tabs = app.segmentedControls["service-history-tabs"]
        reveal(tabs, in: app)
        tabs.buttons["Recorded Work"].tap()
        let recorded = app.buttons["linked-visit-Horse 4-1"]
        reveal(recorded, in: app)
        XCTAssertTrue(recorded.label.contains("Completed"), recorded.label)
        capture("Service completed work appears only in Recorded Work", in: app)
    }

    @MainActor
    func testDeletingCompletedAppointmentKeepsRecordedWork() {
        let app = launch()
        defer { app.terminate() }
        selectScope("Completed", in: app)
        let completed = row("Oak Barn", in: app)
        reveal(completed, in: app)
        openAppointment(completed, in: app)
        app.buttons["appointment-delete-action"].tap()
        let protection = app.alerts["Delete Appointment?"]
        XCTAssertTrue(protection.waitForExistence(timeout: 3))
        XCTAssertTrue(protection.staticTexts["Recorded work stays."].exists)
        XCTAssertTrue(protection.buttons["Cancel"].isHittable)
        capture("Appointment deletion preserves visit history", in: app)
        protection.buttons["Cancel"].tap()
        XCTAssertTrue(protection.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["View Completed Visit"].exists)
        app.buttons["appointment-delete-action"].tap()
        XCTAssertTrue(protection.waitForExistence(timeout: 3))
        protection.buttons.matching(identifier: "appointment-delete-confirmation").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        XCTAssertTrue(completed.waitForNonExistence(timeout: 3))
        app.openBusinessRoot()
        let recordedWork = app.buttons["business-recorded-work"]
        reveal(recordedWork, in: app)
        recordedWork.tap()
        XCTAssertTrue(app.navigationBars["Recorded Work"].waitForExistence(timeout: 3))
        let kept = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "business-completed-visit-", "Oak Barn"
        )).firstMatch
        reveal(kept, in: app)
        kept.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPopulatedScheduleShowsRealPlansStatesAndOwnersAfterRelaunch() {
        let app = launch()
        defer { app.terminate() }
        let oldBarn = row("The Old Barn", in: app)
        reveal(oldBarn, in: app)
        XCTAssertTrue(oldBarn.label.contains("Peanut · John Doe"), oldBarn.label)
        XCTAssertFalse(oldBarn.label.contains("Scheduled"), oldBarn.label)
        XCTAssertTrue(oldBarn.label.contains("Trim"), oldBarn.label)
        capture("Schedule populated list light", in: app)
        openAppointment(oldBarn, in: app)
        let planned = app.descendants(matching: .any)["appointment-planned-service-Peanut"].firstMatch
        XCTAssertTrue(planned.waitForExistence(timeout: 5))
        XCTAssertTrue(planned.label.contains("Trim"), planned.label)
        app.navigationBars["Appointment"].buttons.firstMatch.tap()
        verifyRemainingRows(in: app, allRows: true)
        app.terminate()
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        let saved = row("The Old Barn", in: app)
        reveal(saved, in: app)
        XCTAssertTrue(saved.label.contains("Peanut · John Doe"), saved.label)
        XCTAssertTrue(saved.label.contains("Trim"), saved.label)
        capture("Schedule persisted populated list", in: app)
    }

    @MainActor
    func testScheduleAtLargestTextInDarkModeKeepsNativeNavigationAndBoundedSummaries() {
        let app = launch(largestText: true)
        defer { app.terminate() }
        let oldBarn = row("The Old Barn", in: app)
        reveal(oldBarn, in: app)
        XCTAssertTrue(oldBarn.label.contains("Peanut · John Doe"), oldBarn.label)
        XCTAssertFalse(oldBarn.label.contains("Scheduled"), oldBarn.label)
        XCTAssertTrue(oldBarn.label.contains("Trim"), oldBarn.label)
        capture("Schedule single plan AX dark", in: app)
        verifyRemainingRows(in: app, allRows: false)
        let last = row("Hill Barn", in: app)
        reveal(last, in: app)
        XCTAssertTrue(last.label.contains("A Horse With a Particularly Long Registered Name"), last.label)
        capture("Schedule long horse name AX dark", in: app)
        openAppointment(last, in: app)
    }

    @MainActor
    func testCompletedAppointmentKeepsOriginalPlanBehindDisclosure() {
        verifyCompletedOriginalPlan(largestText: false)
    }

    @MainActor
    func testCompletedOriginalPlanAtLargestTextInDarkMode() {
        verifyCompletedOriginalPlan(largestText: true)
    }

    @MainActor
    func testServiceFiltersRemainIndependentAcrossStatusTabs() {
        let app = launch()
        defer { app.terminate() }
        app.buttons["schedule-service-filter"].tap()
        app.buttons["Full Set"].firstMatch.tap()
        XCTAssertFalse(row("The Old Barn", in: app).exists)
        let planned = row("River Barn", in: app)
        reveal(planned, in: app)
        XCTAssertTrue(planned.exists)
        capture("Scheduled service filter", in: app)
        selectScope("Completed", in: app)
        let completed = row("Oak Barn", in: app)
        reveal(completed, in: app)
        XCTAssertEqual(completed.value as? String, "Completed")
        app.buttons["schedule-service-filter"].tap()
        app.buttons["Trim"].firstMatch.tap()
        XCTAssertTrue(completed.waitForExistence(timeout: 3))
        capture("Completed actual-service filter", in: app)
        selectScope("Scheduled", in: app)
        XCTAssertFalse(row("The Old Barn", in: app).exists)
        reveal(planned, in: app)
        XCTAssertTrue(planned.exists)
        app.buttons["schedule-service-filter"].tap()
        app.buttons["All Services"].firstMatch.tap()
        let original = row("The Old Barn", in: app)
        reveal(original, in: app)
        XCTAssertTrue(original.exists)
    }

    @MainActor
    func testEmptyFilteredScheduleOffersToClearTheFilter() {
        let app = launch()
        defer { app.terminate() }
        app.buttons["schedule-service-filter"].tap()
        app.buttons["Full Set"].firstMatch.tap()

        openAppointment(row("River Barn", in: app), in: app)
        app.buttons["appointment-delete-action"].tap()
        let confirm = app.alerts.firstMatch.buttons.matching(identifier: "appointment-delete-confirmation").firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        XCTAssertTrue(app.staticTexts["No Matching Appointments"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["schedule-empty-create"].exists)
        let clear = app.buttons["schedule-empty-clear-filter"]
        XCTAssertTrue(clear.isHittable)
        XCTAssertGreaterThanOrEqual(clear.frame.height, 44)
        clear.tap()
        XCTAssertTrue(row("The Old Barn", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(clear.exists)
    }

    @MainActor
    func testCompletingVisitMovesItsScheduleRowWithoutRelaunch() {
        let app = launch()
        defer { app.terminate() }
        let active = row("East Barn", in: app)
        reveal(active, in: app)
        XCTAssertTrue(active.label.contains("In Progress"))
        openAppointment(active, in: app)
        app.buttons["visit-resume-action"].tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        let record = app.buttons["visit-record-planned-Horse 4-1"]
        reveal(record, in: app)
        record.tap()
        let complete = app.buttons["visit-complete"]
        XCTAssertTrue(complete.waitForExistence(timeout: 3))
        XCTAssertTrue(complete.isHittable)
        XCTAssertTrue(complete.isEnabled)
        complete.tap()
        assertCompletionOpensSchedule(in: app)
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
        reveal(active, in: app)
        XCTAssertEqual(active.value as? String, "Completed")
        capture("Live completion moves Schedule row to Completed", in: app)
        selectScope("Scheduled", in: app)
        XCTAssertTrue(active.waitForNonExistence(timeout: 3))
    }

    @MainActor
    private func verifyCompletedOriginalPlan(largestText: Bool) {
        let app = launch(largestText: largestText)
        defer { app.terminate() }
        selectScope("Completed", in: app)
        let completed = row("Oak Barn", in: app)
        reveal(completed, in: app)
        XCTAssertEqual(completed.value as? String, "Completed")
        XCTAssertFalse(completed.label.contains("Planned Services"))
        XCTAssertFalse(completed.label.contains("Trim"))
        capture("Completed Schedule card without plan breakdown", in: app)
        openAppointment(completed, in: app)
        XCTAssertTrue(app.buttons["visit-view-action"].label.contains("View Completed Visit"))
        XCTAssertFalse(app.buttons["appointment-edit-action"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["appointment-planned-service-Horse 5-1"].exists)
        let original = app.buttons["appointment-original-plan"]
        reveal(original, in: app)
        XCTAssertFalse(app.descendants(matching: .any)["appointment-original-plan-Horse 5-1"].exists)
        original.tap()
        let plan = app.descendants(matching: .any)["appointment-original-plan-Horse 5-1"].firstMatch
        reveal(plan, in: app)
        XCTAssertTrue(plan.waitForExistence(timeout: 3))
        XCTAssertTrue(plan.label.contains("Trim"))
        capture("Completed Appointment original plan disclosure AX \(largestText)", in: app)
        if largestText { return }
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        selectScope("Completed", in: app)
        let saved = row("Oak Barn", in: app)
        reveal(saved, in: app)
        XCTAssertFalse(saved.label.contains("Planned Services"))
        openAppointment(saved, in: app)
        reveal(original, in: app)
        original.tap()
        XCTAssertTrue(plan.waitForExistence(timeout: 3))
        XCTAssertTrue(plan.label.contains("Trim"))
    }

    @MainActor
    private func assertCompletionOpensSchedule(in app: XCUIApplication) {
        let opened = app.navigationBars["Schedule"].waitForExistence(timeout: 5)
        if !opened { capture("Schedule completion route failure", in: app) }
        XCTAssertTrue(opened, app.debugDescription)
        let completed = app.segmentedControls["schedule-status-tabs"].buttons["Completed"]
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "selected == true"), object: completed
        )
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 3), .completed)
    }

    @MainActor
    private func selectScope(_ title: String, in app: XCUIApplication) {
        let segment = app.segmentedControls["schedule-status-tabs"].buttons[title]
        XCTAssertTrue(segment.waitForExistence(timeout: 3))
        for _ in 0..<2 {
            if segment.isSelected { return }
            segment.press(forDuration: 0.1)
            let selected = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "selected == true"), object: segment
            )
            if XCTWaiter.wait(for: [selected], timeout: 2) == .completed { return }
        }
        XCTAssertTrue(segment.isSelected, app.debugDescription)
    }

    @MainActor
    private func openAppointment(_ row: XCUIElement, in app: XCUIApplication) {
        let detail = app.navigationBars["Appointment"]
        for _ in 0..<3 {
            if detail.exists { return }
            guard row.waitForExistence(timeout: 3) else { break }
            if detail.exists { return }
            // Exercise the row's empty trailing area as well as its visible text.
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
            if detail.waitForExistence(timeout: 5) { return }
        }
        if detail.exists { return }
        capture("Schedule navigation failure", in: app)
        XCTFail("Schedule row did not open its native detail: \(app.debugDescription)")
    }

    @MainActor
    private func verifyRemainingRows(in app: XCUIApplication, allRows: Bool) {
        let unplanned = row("North Field", in: app)
        reveal(unplanned, in: app)
        XCTAssertTrue(unplanned.label.contains("Thunder · John Doe"), unplanned.label)
        XCTAssertTrue(unplanned.label.contains("Trim"), unplanned.label)
        if allRows {
            openAppointment(unplanned, in: app)
            let service = app.descendants(matching: .any)["appointment-planned-service-Thunder"].firstMatch
            XCTAssertTrue(service.waitForExistence(timeout: 3))
            XCTAssertTrue(service.label.contains("Trim"), service.label)
            app.navigationBars["Appointment"].buttons.firstMatch.tap()
        }
        let multiple = row("River Barn", in: app)
        reveal(multiple, in: app)
        XCTAssertTrue(multiple.label.contains("3 horses · 2 clients"), multiple.label)
        XCTAssertTrue(multiple.label.contains("2 of 3 horses"), multiple.label)
        XCTAssertTrue(multiple.label.contains("Full Set") && multiple.label.contains("Trim"), multiple.label)
        capture("Schedule partial multi horse plans", in: app)
        let active = row("East Barn", in: app)
        reveal(active, in: app)
        XCTAssertTrue(active.label.contains("In Progress"), active.label)
        selectScope("Completed", in: app)
        let completed = row("Oak Barn", in: app)
        reveal(completed, in: app)
        XCTAssertEqual(completed.value as? String, "Completed")
        XCTAssertFalse(completed.label.contains("Planned Services"), completed.label)
        capture("Schedule active and completed work", in: app)
        selectScope("Scheduled", in: app)
        if allRows {
            for name in ["South Barn", "Meadow Barn", "The Long Meadow Equestrian Service Location", "Hill Barn", "West Barn"] {
                let appointment = row(name, in: app)
                reveal(appointment, in: app)
                XCTAssertFalse(appointment.label.contains("Scheduled"), appointment.label)
            }
            capture("Schedule ten appointments bottom", in: app)
        }
    }

    @MainActor
    private func launch(largestText: Bool = false, scenario: String = "schedule-rows") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "ScheduleRows-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = scenario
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
    private func row(_ barn: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons["appointment-row-\(barn)"]
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<35 {
            let top = app.navigationBars.allElementsBoundByIndex
                .map { $0.frame.maxY }.max() ?? 100
            let bottom = app.tabBars.firstMatch.frame.minY
            if element.exists, element.isHittable,
               element.frame.midY > top + 8, element.frame.midY < bottom - 8 { return }
            let surface = app.collectionViews.firstMatch
            let above = element.exists && element.frame.midY <= top + 8
            surface.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: above ? 0.25 : 0.8))
                .press(forDuration: 0.05, thenDragTo: surface.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.02, dy: above ? 0.8 : 0.25)
                ))
        }
        capture("Schedule row reveal failure", in: app)
        XCTFail("Expected Schedule row to be visible: \(element); \(app.debugDescription)")
    }

    @MainActor
    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
