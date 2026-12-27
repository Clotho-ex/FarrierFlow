import XCTest

final class VisitCompletionUITests: XCTestCase {
    @MainActor
    func testVisitLifecyclePersistsAcrossRelaunches() throws {
        let graph = makeGraph(prefix: "Complete")
        let app = launch(storeName: "VisitCompletion-\(UUID().uuidString)")
        let defaultServiceName = "Complete Trim"
        createService(defaultServiceName, price: "50.00", in: app)
        createConnectedGraph(graph, in: app)

        openAppointment(at: graph.primaryBarnName, in: app)
        app.buttons["visit-start-action"].tap()
        assertOutcome(.pending, for: graph.servicedHorseName, in: app)
        assertOutcome(.pending, for: graph.notServicedHorseName, in: app)
        XCTAssertFalse(app.buttons["visit-complete"].exists)

        app.buttons["visit-close"].tap()
        attemptRelocation(
            of: graph.servicedHorseName,
            for: graph.clientName,
            to: graph.secondaryBarnName,
            in: app
        )
        XCTAssertTrue(
            app.alerts["Can’t Change Service Location"].waitForExistence(timeout: 3)
        )
        app.alerts.buttons["OK"].tap()
        app.buttons["Cancel"].tap()

        openAppointment(at: graph.primaryBarnName, in: app)
        let resumeVisit = app.buttons["visit-resume-action"]
        if resumeVisit.waitForExistence(timeout: 2) {
            resumeVisit.tap()
        }
        performOutcomeAction("Mark Not Serviced", setting: .notServiced, for: graph.notServicedHorseName, in: app)
        addExistingService(
            defaultServiceName,
            for: graph.servicedHorseName,
            in: app
        )
        assertOutcome(.serviced, for: graph.servicedHorseName, in: app)
        let workNotes = openWorkNotes(for: graph.servicedHorseName, in: app)
        XCTAssertTrue(bringIntoView(workNotes, in: app))
        focusAndType("Front shoes", in: workNotes)
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        app.buttons["visit-dismiss-keyboard"].tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))
        showSaveProgress(in: app)
        XCTAssertTrue(app.buttons["visit-save-progress"].isEnabled)
        saveProgress(in: app)

        app.terminate()
        app.launch()

        openAppointment(at: graph.primaryBarnName, in: app)
        if resumeVisit.waitForExistence(timeout: 2) {
            resumeVisit.tap()
        }
        assertOutcome(.serviced, for: graph.servicedHorseName, in: app)
        assertOutcome(.notServiced, for: graph.notServicedHorseName, in: app)
        assertWorkNotes("Front shoes", for: graph.servicedHorseName, in: app)

        if keyboard.exists { app.buttons["visit-dismiss-keyboard"].tap() }
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3))
        app.buttons["visit-complete"].tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
        openAppointment(at: graph.primaryBarnName, in: app)
        XCTAssertTrue(app.buttons["visit-view-action"].waitForExistence(timeout: 3))
        app.buttons["visit-view-action"].tap()
        assertCompletedVisitDetail(graph, in: app)
        app.buttons["visit-detail-done"].tap()

        attemptRelocation(
            of: graph.servicedHorseName,
            for: graph.clientName,
            to: graph.secondaryBarnName,
            in: app
        )
        let confirmation = app.alerts["Move to Another Location?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        confirmation.buttons["Move Horse"].tap()
        XCTAssertTrue(app.navigationBars["Edit Horse"].waitForNonExistence(timeout: 3))
        let location = app.descendants(matching: .any)["horse-detail-service-location"]
        XCTAssertTrue(location.waitForExistence(timeout: 3))
        XCTAssertTrue(accessibilityText(of: location).contains(graph.secondaryBarnName))

        openHorseDetail(graph.servicedHorseName, for: graph.clientName, in: app)
        openHistoryVisit(for: graph.servicedHorseName, in: app)
        assertCompletedVisitDetail(graph, in: app)

        app.terminate()
        app.launch()

        openHorseDetail(graph.servicedHorseName, for: graph.clientName, in: app)
        openHistoryVisit(for: graph.servicedHorseName, in: app)
        assertCompletedVisitDetail(graph, in: app)
    }

    @MainActor
    func testCompletionFromTodayOffersDismissibleFollowUpWithoutBooking() throws {
        let graph = makeGraph(prefix: "Today Handoff")
        let serviceName = "Today Handoff Trim"
        let app = launch(storeName: "VisitTodayHandoff-\(UUID().uuidString)")
        createConnectedGraph(
            graph,
            in: app,
            includesSecondaryBarn: false
        )

        openAppointment(at: graph.primaryBarnName, in: app)
        app.buttons["visit-start-action"].tap()
        performOutcomeAction("Mark Not Serviced", setting: .notServiced, for: graph.notServicedHorseName, in: app)
        expandHorse(graph.servicedHorseName, in: app)
        tapAfterBringingIntoView(
            app.buttons["visit-add-service-\(graph.servicedHorseName)"],
            in: app
        )
        app.buttons["visit-create-service-action"].tap()
        focusAndType(serviceName, in: app.textFields["service-name-field"])
        focusAndType("50.00", in: app.textFields["service-price-field"])
        app.buttons["Save"].tap()
        XCTAssertTrue(
            app.buttons["visit-work-item-\(graph.servicedHorseName)-\(serviceName)"]
                .waitForExistence(timeout: 3)
        )
        assertOutcome(.serviced, for: graph.servicedHorseName, in: app)
        saveProgress(in: app)
        app.buttons["visit-close"].tap()
        if app.navigationBars.buttons["Stop Details"].exists {
            app.navigationBars.buttons["Stop Details"].tap()
            app.buttons["stop-details-close"].tap()
        } else {
            app.navigationBars["Appointment"].buttons.firstMatch.tap()
        }
        app.selectFarrierFlowTab("Home")

        let activeVisit = app.buttons["today-run-sheet-active"]
        XCTAssertTrue(activeVisit.waitForExistence(timeout: 3))
        activeVisit.tap()
        app.buttons["visit-complete"].tap()

        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
        let reminder = app.buttons["today-next-appointment-open"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["today-create-invoice-action"].waitForExistence(timeout: 3))
        app.terminate()
        app.launch()
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        let dismissReminder = app.buttons["today-next-appointment-dismiss"]
        XCTAssertTrue(bringIntoView(dismissReminder, in: app))
        XCTAssertGreaterThanOrEqual(dismissReminder.frame.height, 44)
        dismissReminder.tap()
        XCTAssertTrue(reminder.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
        XCTAssertFalse(reminder.exists)
        app.selectFarrierFlowTab("Schedule")
        let status = app.segmentedControls["schedule-status-tabs"]
        status.buttons["Scheduled"].tap()
        XCTAssertFalse(app.buttons["appointment-row-\(graph.primaryBarnName)"].exists)
        status.buttons["Completed"].tap()
        XCTAssertEqual(
            app.buttons
                .matching(identifier: "appointment-row-\(graph.primaryBarnName)")
                .count,
            1
        )
    }

    @MainActor
    func testVisitCompletionRequirementTracksCurrentBlocker() throws {
        let graph = makeGraph(prefix: "Requirements")
        let serviceName = "Requirements Trim"
        let app = launch(storeName: "VisitRequirements-\(UUID().uuidString)")
        createConnectedGraph(
            graph,
            in: app,
            includesSecondaryBarn: false
        )

        openAppointment(at: graph.primaryBarnName, in: app)
        app.buttons["visit-start-action"].tap()

        XCTAssertFalse(app.buttons["visit-complete"].exists)
        XCTAssertFalse(app.staticTexts["visit-completion-requirement"].exists)

        performOutcomeAction("Mark Not Serviced", setting: .notServiced, for: graph.servicedHorseName, in: app)
        performOutcomeAction("Mark Not Serviced", setting: .notServiced, for: graph.notServicedHorseName, in: app)
        XCTAssertTrue(app.buttons["visit-complete"].isEnabled)
        XCTAssertFalse(app.staticTexts["visit-completion-requirement"].exists)

        performOutcomeAction("Undo Not Serviced", setting: .pending, for: graph.servicedHorseName, in: app)
        XCTAssertFalse(app.buttons["visit-complete"].exists)
        XCTAssertFalse(app.staticTexts["visit-completion-requirement"].exists)

        tapAfterBringingIntoView(
            app.buttons["visit-add-service-\(graph.servicedHorseName)"],
            in: app
        )
        XCTAssertTrue(app.navigationBars["Add Service"].waitForExistence(timeout: 3))
        app.buttons["visit-create-service-action"].tap()
        XCTAssertTrue(app.navigationBars["New Service"].waitForExistence(timeout: 3))
        focusAndType(serviceName, in: app.textFields["service-name-field"])
        focusAndType("50.00", in: app.textFields["service-price-field"])
        app.buttons["Save"].tap()
        XCTAssertTrue(
            app.buttons["visit-work-item-\(graph.servicedHorseName)-\(serviceName)"]
                .waitForExistence(timeout: 3)
        )
        assertOutcome(.serviced, for: graph.servicedHorseName, in: app)
        XCTAssertFalse(app.staticTexts["visit-completion-requirement"].exists)
        XCTAssertTrue(app.buttons["visit-complete"].isEnabled)
    }

    @MainActor
    func testVisitEditorManagesWorkItemsAndRequiresRemovalBeforeNotServiced() throws {
        continueAfterFailure = false
        let graph = makeGraph(prefix: "Work Items")
        let trimServiceName = "Work Items Trim"
        let shoeServiceName = "Work Items Shoes"
        let padServiceName = "Work Items Pads"
        let app = launch(storeName: "VisitWorkItems-\(UUID().uuidString)")
        createService(trimServiceName, price: "50.00", in: app)
        createService(shoeServiceName, price: "125.00", in: app)
        createService(padServiceName, price: "75.00", in: app)
        createConnectedGraph(graph, in: app)

        openAppointment(at: graph.primaryBarnName, in: app)
        app.buttons["visit-start-action"].tap()
        addExistingService(trimServiceName, for: graph.servicedHorseName, in: app)
        assertOutcome(.serviced, for: graph.servicedHorseName, in: app)

        let trimRow = app.buttons[
            "visit-work-item-\(graph.servicedHorseName)-\(trimServiceName)"
        ]
        XCTAssertTrue(trimRow.waitForExistence(timeout: 3))
        XCTAssertEqual(accessibilityText(of: trimRow).filter(\.isNumber), "5000")

        trimRow.tap()
        let serviceEditor = app.navigationBars["Edit Visit Service"]
        XCTAssertTrue(serviceEditor.waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["visit-service-recorded-amount"].firstMatch.exists)
        XCTAssertFalse(app.textFields["work-item-price-field"].exists)
        serviceEditor.buttons["Done"].tap()
        XCTAssertEqual(accessibilityText(of: trimRow).filter(\.isNumber), "5000")

        tapAfterBringingIntoView(
            app.buttons["visit-add-service-\(graph.servicedHorseName)"],
            in: app
        )
        XCTAssertTrue(app.navigationBars["Add Service"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["visit-service-option-\(trimServiceName)"].exists)
        let shoeOption = app.buttons["visit-service-option-\(shoeServiceName)"]
        XCTAssertTrue(shoeOption.waitForExistence(timeout: 3))
        shoeOption.tap()

        XCTAssertTrue(
            app.buttons["visit-work-item-\(graph.servicedHorseName)-\(shoeServiceName)"]
                .waitForExistence(timeout: 3)
        )

        trimRow.tap()
        app.buttons["visit-replace-service"].tap()
        XCTAssertTrue(app.navigationBars["Replace Service"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["visit-service-option-\(trimServiceName)"].exists)
        XCTAssertFalse(app.buttons["visit-service-option-\(shoeServiceName)"].exists)
        app.buttons["visit-service-option-\(padServiceName)"].tap()
        let padRow = app.buttons[
            "visit-work-item-\(graph.servicedHorseName)-\(padServiceName)"
        ]
        XCTAssertTrue(padRow.waitForExistence(timeout: 3))

        let shoeRow = app.buttons[
            "visit-work-item-\(graph.servicedHorseName)-\(shoeServiceName)"
        ]
        shoeRow.tap()
        app.buttons["visit-remove-service"].tap()
        let shoeRemoval = app.alerts["Remove Service?"]
        XCTAssertTrue(shoeRemoval.waitForExistence(timeout: 3))
        shoeRemoval.buttons["Remove"].tap()
        XCTAssertTrue(shoeRemoval.waitForNonExistence(timeout: 3))
        XCTAssertTrue(shoeRow.waitForNonExistence(timeout: 3))

        assertOutcome(.serviced, for: graph.servicedHorseName, in: app)
        XCTAssertFalse(app.buttons["visit-outcome-\(graph.servicedHorseName)"].exists)
        XCTAssertTrue(padRow.exists)
        XCTAssertFalse(app.buttons["visit-complete"].exists)
        padRow.tap()
        app.buttons["visit-remove-service"].tap()
        let removal = app.alerts["Remove Service?"]
        XCTAssertTrue(removal.waitForExistence(timeout: 3))
        removal.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Edit Visit Service"].exists)
        app.buttons["visit-remove-service"].tap()
        removal.buttons["Remove"].tap()
        XCTAssertTrue(padRow.waitForNonExistence(timeout: 3))
        assertOutcome(.pending, for: graph.servicedHorseName, in: app)
        performOutcomeAction("Mark Not Serviced", setting: .notServiced, for: graph.servicedHorseName, in: app)
        let add = app.buttons["visit-add-service-\(graph.servicedHorseName)"]
        XCTAssertFalse(add.exists)
        XCTAssertTrue(app.buttons["visit-work-notes-toggle-\(graph.servicedHorseName)"].label.contains("Reason"))
        XCTAssertFalse(app.buttons["visit-photographs-\(graph.servicedHorseName)"].exists)
        XCTAssertTrue(bringIntoView(app.buttons["visit-add-photos"], in: app))
        performOutcomeAction("Undo Not Serviced", setting: .pending, for: graph.servicedHorseName, in: app)
        XCTAssertTrue(add.exists)
    }

    @MainActor
    func testVisitEditorCreatesFirstServiceAndSelectsItForAnotherHorse() throws {
        let graph = makeGraph(prefix: "Candidate Aware")
        let serviceName = "Candidate Aware Trim"
        let app = launch(storeName: "VisitCandidateAware-\(UUID().uuidString)")
        createConnectedGraph(
            graph,
            in: app,
            includesSecondaryBarn: false
        )

        openAppointment(at: graph.primaryBarnName, in: app)
        app.buttons["visit-start-action"].tap()

        expandHorse(graph.servicedHorseName, in: app)
        tapAfterBringingIntoView(
            app.buttons["visit-add-service-\(graph.servicedHorseName)"],
            in: app
        )
        XCTAssertTrue(app.navigationBars["Add Service"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["No Services Available"].exists)
        let createService = app.buttons["visit-create-service-action"]
        XCTAssertTrue(createService.waitForExistence(timeout: 3))

        createService.tap()
        XCTAssertTrue(app.navigationBars["New Service"].waitForExistence(timeout: 3))
        app.navigationBars["New Service"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Add Service"].waitForExistence(timeout: 3))
        XCTAssertFalse(
            app.buttons["visit-work-item-\(graph.servicedHorseName)-\(serviceName)"].exists
        )

        createService.tap()
        focusAndType(serviceName, in: app.textFields["service-name-field"])
        focusAndType("64.50", in: app.textFields["service-price-field"])
        app.buttons["Save"].tap()

        XCTAssertTrue(app.navigationBars["Add Service"].waitForNonExistence(timeout: 5))
        let serviced = app.buttons["visit-horse-toggle-\(graph.servicedHorseName)"]
        XCTAssertTrue(serviced.waitForExistence(timeout: 3))
        XCTAssertEqual(serviced.value as? String, "Expanded")
        XCTAssertTrue(serviced.label.contains("Serviced"), serviced.label)
        let firstWorkItem = app.buttons[
            "visit-work-item-\(graph.servicedHorseName)-\(serviceName)"
        ]
        XCTAssertTrue(firstWorkItem.waitForExistence(timeout: 3))
        XCTAssertEqual(accessibilityText(of: firstWorkItem).filter(\.isNumber), "6450")

        expandHorse(graph.notServicedHorseName, in: app)
        tapAfterBringingIntoView(
            app.buttons["visit-add-service-\(graph.notServicedHorseName)"],
            in: app
        )
        XCTAssertTrue(app.navigationBars["Add Service"].waitForExistence(timeout: 3))
        let existingService = app.buttons["visit-service-option-\(serviceName)"]
        XCTAssertTrue(existingService.waitForExistence(timeout: 3))
        existingService.tap()
        let secondWorkItem = app.buttons[
            "visit-work-item-\(graph.notServicedHorseName)-\(serviceName)"
        ]
        XCTAssertTrue(secondWorkItem.waitForExistence(timeout: 3))
        XCTAssertEqual(accessibilityText(of: secondWorkItem).filter(\.isNumber), "6450")
        XCTAssertFalse(app.navigationBars["Add Service"].exists)

        saveProgress(in: app)
        app.terminate()
        app.launch()

        app.tabBars.buttons["Home"].tap()
        let activeVisit = app.buttons["today-run-sheet-active"]
        if activeVisit.waitForExistence(timeout: 2) {
            activeVisit.tap()
        } else {
            openAppointment(at: graph.primaryBarnName, in: app)
            app.buttons["visit-resume-action"].tap()
        }
        expandHorse(graph.servicedHorseName, in: app)
        XCTAssertTrue(firstWorkItem.waitForExistence(timeout: 3))
        expandHorse(graph.notServicedHorseName, in: app)
        XCTAssertTrue(secondWorkItem.waitForExistence(timeout: 3))
    }

    @MainActor
    func testApplyWorkToHorsesCopiesOneSourceToTwoUntouchedTargetsAndPersists() throws {
        continueAfterFailure = false
        let graph = makeGraph(prefix: "Batch Work")
        let thirdHorseName = "Batch Work Third"
        let serviceName = "Batch Work Trim"
        let app = launch(storeName: "VisitBatchWork-\(UUID().uuidString)")
        createService(serviceName, price: "78.50", in: app)
        createConnectedGraph(
            graph,
            in: app,
            includesSecondaryBarn: false,
            additionalHorseNames: [thirdHorseName]
        )

        openAppointment(at: graph.primaryBarnName, in: app)
        app.buttons["visit-start-action"].tap()
        addExistingService(serviceName, for: graph.servicedHorseName, in: app)
        assertOutcome(.serviced, for: graph.servicedHorseName, in: app)

        let applyWork = app.buttons["visit-apply-work-action"]
        for _ in 0..<4 {
            scrollForm(in: app, upward: false)
        }
        app.buttons["visit-actions-menu"].tap()
        XCTAssertTrue(applyWork.waitForExistence(timeout: 3))
        XCTAssertTrue(applyWork.isHittable)
        applyWork.tap()
        let applyWorkNavigationBar = app.navigationBars["Apply Work to Horses"]
        XCTAssertTrue(applyWorkNavigationBar.waitForExistence(timeout: 3))
        XCTAssertTrue(
            app.descendants(matching: .any)["visit-batch-summary-\(serviceName)"]
                .waitForExistence(timeout: 3)
        )
        applyWorkNavigationBar.buttons["Cancel"].tap()
        XCTAssertTrue(applyWorkNavigationBar.waitForNonExistence(timeout: 5))
        for horseName in [graph.notServicedHorseName, thirdHorseName] {
            assertOutcome(.pending, for: horseName, in: app)
        }

        for _ in 0..<4 {
            scrollForm(in: app, upward: false)
        }
        app.buttons["visit-actions-menu"].tap()
        XCTAssertTrue(applyWork.waitForExistence(timeout: 3))
        XCTAssertTrue(applyWork.isHittable)
        applyWork.tap()
        let secondTarget = app.descendants(matching: .any)[
            "visit-batch-target-\(graph.notServicedHorseName)"
        ]
        let thirdTarget = app.descendants(matching: .any)[
            "visit-batch-target-\(thirdHorseName)"
        ]
        selectBatchTarget(secondTarget, in: app)
        selectBatchTarget(thirdTarget, in: app)

        let confirm = app.buttons["visit-batch-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        XCTAssertTrue(confirm.label.contains("Apply to 2 Horses"))
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()

        for horseName in [
            graph.notServicedHorseName,
            graph.servicedHorseName,
            thirdHorseName,
        ] {
            assertOutcome(.serviced, for: horseName, in: app)
            let workItem = app.buttons["visit-work-item-\(horseName)-\(serviceName)"]
            XCTAssertTrue(bringIntoView(workItem, in: app))
            XCTAssertTrue(workItem.waitForExistence(timeout: 3))
            XCTAssertTrue(accessibilityText(of: workItem).filter(\.isNumber).contains("7850"))
        }
        XCTAssertTrue(app.buttons["visit-complete"].isEnabled)
        XCTAssertFalse(applyWork.exists)

        saveProgress(in: app)
        app.terminate()
        app.launch()

        openAppointment(at: graph.primaryBarnName, in: app)
        if app.buttons["visit-resume-action"].waitForExistence(timeout: 2) {
            app.buttons["visit-resume-action"].tap()
        }
        for horseName in [
            graph.notServicedHorseName,
            graph.servicedHorseName,
            thirdHorseName,
        ] {
            assertOutcome(.serviced, for: horseName, in: app)
            let workItem = app.buttons["visit-work-item-\(horseName)-\(serviceName)"]
            XCTAssertTrue(bringIntoView(workItem, in: app))
            XCTAssertTrue(workItem.waitForExistence(timeout: 3))
        }
        XCTAssertTrue(app.buttons["visit-complete"].isEnabled)
    }

    @MainActor
    func testPendingAndMissingServicesBlockCompletionAndDirtyCancelKeepsEditor() throws {
        let graph = makeGraph(prefix: "Draft")
        let app = launch(
            storeName: "VisitDraftRules-\(UUID().uuidString)",
            forcesCameraUnavailable: true
        )
        createConnectedGraph(graph, in: app, includesSecondaryBarn: false)

        openAppointment(at: graph.primaryBarnName, in: app)
        app.buttons["visit-start-action"].tap()
        let complete = app.buttons["visit-complete"]
        XCTAssertFalse(complete.exists)

        expandHorse(graph.servicedHorseName, in: app)
        let chooseService = app.buttons["visit-add-service-\(graph.servicedHorseName)"]
        XCTAssertEqual(chooseService.label, "Choose Service for \(graph.servicedHorseName)")
        tapAfterBringingIntoView(chooseService, in: app)
        let servicePicker = app.navigationBars["Add Service"]
        XCTAssertTrue(servicePicker.waitForExistence(timeout: 3))
        servicePicker.buttons["Cancel"].tap()
        XCTAssertTrue(servicePicker.waitForNonExistence(timeout: 3))
        XCTAssertEqual(app.buttons["visit-horse-toggle-\(graph.servicedHorseName)"].value as? String, "Expanded")
        assertOutcome(.pending, for: graph.servicedHorseName, in: app)
        XCTAssertFalse(complete.exists)

        tapAfterBringingIntoView(app.buttons["visit-add-photos"], in: app)
        let photoHorse = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@ OR label BEGINSWITH %@",
            "visit-add-photos-horse-\(graph.servicedHorseName)", graph.servicedHorseName, "\(graph.servicedHorseName) · "
        )).firstMatch
        XCTAssertTrue(photoHorse.waitForExistence(timeout: 3))
        photoHorse.tap()
        XCTAssertTrue(app.navigationBars["Photos"].waitForExistence(timeout: 3))
        app.buttons["photograph-add-menu"].tap()
        app.buttons["Camera"].tap()
        XCTAssertTrue(app.alerts["Camera Unavailable"].waitForExistence(timeout: 3))
        app.alerts.buttons["OK"].tap()

        app.buttons["photograph-add-menu"].tap()
        app.buttons["photograph-add-library-option"].tap()
        let pickerCancel = app.navigationBars.matching(identifier: "Photos").buttons["Cancel"].firstMatch
        XCTAssertTrue(pickerCancel.waitForExistence(timeout: 5))
        pickerCancel.tap()
        XCTAssertTrue(pickerCancel.waitForNonExistence(timeout: 5))
        let visitBackButton = app.navigationBars["Photos"].buttons["Visit"]
        XCTAssertTrue(visitBackButton.waitForExistence(timeout: 3))
        XCTAssertTrue(visitBackButton.isHittable)
        visitBackButton.tap()

        performOutcomeAction("Mark Not Serviced", setting: .notServiced, for: graph.servicedHorseName, in: app)
        performOutcomeAction("Mark Not Serviced", setting: .notServiced, for: graph.notServicedHorseName, in: app)
        XCTAssertTrue(complete.isEnabled)
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)

        performOutcomeAction("Undo Not Serviced", setting: .pending, for: graph.servicedHorseName, in: app)
        XCTAssertFalse(complete.exists)
        XCTAssertTrue(app.staticTexts["visit-unsaved-state"].waitForExistence(timeout: 3))
        app.buttons["visit-close"].tap()
        XCTAssertTrue(app.staticTexts["Discard Unsaved Changes?"].waitForExistence(timeout: 3))
        keepEditing(in: app)
        XCTAssertTrue(
            app.buttons["visit-outcome-\(graph.servicedHorseName)"]
                .waitForExistence(timeout: 3)
        )
        XCTAssertTrue(app.staticTexts["visit-unsaved-state"].exists)
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
    }

    @MainActor
    func testInProgressVisitDeletionCancelsAndKeepsRecordedWork() {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "VisitDeletion-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "schedule-rows"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        app.selectFarrierFlowTab("Schedule")
        let appointment = app.buttons["appointment-row-East Barn"]
        XCTAssertTrue(bringIntoView(appointment, in: app))
        appointment.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
        app.buttons["appointment-delete-action"].tap()
        let appointmentConfirmation = app.alerts["Delete Appointment?"]
        XCTAssertTrue(appointmentConfirmation.waitForExistence(timeout: 3))
        XCTAssertTrue(appointmentConfirmation.buttons["Cancel"].isHittable)
        appointmentConfirmation.buttons["Cancel"].tap()

        app.buttons["visit-resume-action"].tap()
        let record = app.buttons["visit-record-planned-Horse 4-1"]
        XCTAssertTrue(bringIntoView(record, in: app))
        record.tap()
        expandHorse("Horse 4-1", in: app)
        let work = app.buttons["visit-work-item-Horse 4-1-Trim"]
        XCTAssertTrue(work.waitForExistence(timeout: 3))
        app.buttons["visit-actions-menu"].tap()
        app.buttons["Delete Visit"].tap()
        let visitConfirmation = app.alerts["Delete Visit?"]
        XCTAssertTrue(visitConfirmation.waitForExistence(timeout: 3))
        XCTAssertTrue(visitConfirmation.staticTexts[
            "Your unsaved visit changes will be lost."
        ].exists)
        XCTAssertTrue(visitConfirmation.buttons["Cancel"].isHittable)
        visitConfirmation.buttons["Cancel"].tap()
        XCTAssertTrue(visitConfirmation.waitForNonExistence(timeout: 3))
        XCTAssertTrue(work.exists)
        saveProgress(in: app)
        app.buttons["visit-actions-menu"].tap()
        app.buttons["Delete Visit"].tap()
        XCTAssertTrue(visitConfirmation.waitForExistence(timeout: 3))
        visitConfirmation.buttons.matching(identifier: "visit-delete-confirmation").firstMatch.tap()
        let schedule = app.navigationBars["Schedule"]
        XCTAssertTrue(schedule.waitForExistence(timeout: 5), app.debugDescription)
        guard schedule.exists else { return }
        XCTAssertTrue(appointment.waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Appointment Unavailable"].exists)

        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        app.openBusinessRoot()
        let recordedWork = app.buttons["business-recorded-work"]
        XCTAssertTrue(bringIntoView(recordedWork, in: app))
        recordedWork.tap()
        let kept = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
            "business-completed-visit-", "East Barn"
        )).firstMatch
        XCTAssertTrue(bringIntoView(kept, in: app))
        kept.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))
        let keptWork = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "visit-detail-work-item-", "Trim"
        )).firstMatch
        XCTAssertTrue(bringIntoView(keptWork, in: app))
    }

    @MainActor
    private func launch(
        storeName: String,
        forcesCameraUnavailable: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLocale", "en_US"]
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = storeName
        if forcesCameraUnavailable {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_CAMERA_UNAVAILABLE"] = "1"
        }
        app.launch()
        return app
    }

    @MainActor
    private func keepEditing(in app: XCUIApplication) {
        let confirmation = app.alerts["Discard Unsaved Changes?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        let cancel = confirmation.buttons["Cancel"]
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 3))
    }

    @MainActor
    private func tapAfterBringingIntoView(
        _ element: XCUIElement,
        in app: XCUIApplication
    ) {
        guard bringIntoView(element, in: app) else {
            XCTFail("Expected element to become visible and hittable")
            return
        }
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    @MainActor
    private func tapUntilDestinationAppears(
        _ action: XCUIElement,
        destination: XCUIElement
    ) -> Bool {
        for _ in 0..<2 {
            guard action.waitForExistence(timeout: 5) else { continue }
            action.tap()
            if destination.waitForExistence(timeout: 5) {
                return true
            }
        }
        XCTFail("Expected action to open its destination")
        return false
    }

    @MainActor
    private func selectBatchTarget(
        _ target: XCUIElement,
        in app: XCUIApplication
    ) {
        XCTAssertTrue(bringIntoView(target, in: app))
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let selected = expectation(
            for: NSPredicate { evaluated, _ in
                guard let element = evaluated as? XCUIElement else { return false }
                return (element.value as? String) == "Selected"
            },
            evaluatedWith: target
        )
        XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: 5), .completed)
    }

    @MainActor
    private func bringIntoView(
        _ element: XCUIElement,
        in app: XCUIApplication,
        towardTop: Bool = false
    ) -> Bool {
        for _ in 0..<12 {
            let top = app.navigationBars.allElementsBoundByIndex.filter(\.isHittable)
                .map { $0.frame.maxY }.max() ?? app.frame.minY + 100
            var bottom = app.frame.maxY - 12
            let tabBar = app.tabBars.firstMatch
            if tabBar.exists && tabBar.isHittable { bottom = min(bottom, tabBar.frame.minY) }
            let footer = app.otherElements["visit-footer"].firstMatch
            if footer.exists && footer.frame.minY > top { bottom = min(bottom, footer.frame.minY) }
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists && keyboard.frame.minY > top { bottom = min(bottom, keyboard.frame.minY) }
            if element.exists, element.isHittable,
               element.frame.midY > top + 8, element.frame.midY < bottom - 8 { return true }
            let offset = element.exists
                ? (top + bottom) / 2 - element.frame.midY
                : (towardTop ? 1 : -1) * (bottom - top) * 0.45
            let distance = min(max(abs(offset), 20), (bottom - top) * 0.45)
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let middle = (top + bottom) / 2
            let upper = origin.withOffset(CGVector(dx: 18, dy: middle - distance / 2))
            let lower = origin.withOffset(CGVector(dx: 18, dy: middle + distance / 2))
            if offset > 0 {
                upper.press(forDuration: 0.05, thenDragTo: lower, withVelocity: .slow, thenHoldForDuration: 0.2)
            } else {
                lower.press(forDuration: 0.05, thenDragTo: upper, withVelocity: .slow, thenHoldForDuration: 0.2)
            }
        }
        return false
    }

    @MainActor
    private func bringIntoViewFromTop(
        _ element: XCUIElement,
        in app: XCUIApplication
    ) -> Bool {
        for _ in 0..<10 {
            scrollFormSlowly(in: app, upward: false)
        }
        return bringIntoView(element, in: app)
    }

    @MainActor
    private func scrollForm(in app: XCUIApplication, upward: Bool) {
        let collectionViews = app.collectionViews
        guard collectionViews.count > 0 else {
            if upward {
                app.swipeUp()
            } else {
                app.swipeDown()
            }
            return
        }

        let form = collectionViews.element(boundBy: min(1, collectionViews.count - 1))
        if upward {
            form.swipeUp()
        } else {
            form.swipeDown()
        }
    }

    @MainActor
    private func scrollFormSlowly(in app: XCUIApplication, upward: Bool) {
        let collectionViews = app.collectionViews
        guard collectionViews.count > 0 else {
            if upward {
                app.swipeUp(velocity: .slow)
            } else {
                app.swipeDown(velocity: .slow)
            }
            return
        }

        let form = collectionViews.element(boundBy: min(1, collectionViews.count - 1))
        if upward {
            form.swipeUp(velocity: .slow)
        } else {
            form.swipeDown(velocity: .slow)
        }
    }

    @MainActor
    private func makeGraph(prefix: String) -> ConnectedGraph {
        ConnectedGraph(
            clientName: "\(prefix) Client",
            primaryBarnName: "\(prefix) Barn",
            secondaryBarnName: "\(prefix) Relocation",
            servicedHorseName: "\(prefix) Serviced",
            notServicedHorseName: "\(prefix) Not Serviced"
        )
    }

    @MainActor
    private func createConnectedGraph(
        _ graph: ConnectedGraph,
        in app: XCUIApplication,
        includesSecondaryBarn: Bool = true,
        additionalHorseNames: [String] = []
    ) {
        createClient(graph.clientName, in: app)
        createBarn(graph.primaryBarnName, in: app)
        if includesSecondaryBarn {
            createBarn(graph.secondaryBarnName, in: app)
        }
        openClient(graph.clientName, in: app)
        createHorse(
            graph.servicedHorseName,
            barnName: graph.primaryBarnName,
            in: app
        )
        createHorse(graph.notServicedHorseName, barnName: graph.primaryBarnName, in: app)
        for horseName in additionalHorseNames {
            createHorse(horseName, barnName: graph.primaryBarnName, in: app)
        }
        scheduleAppointment(
            horseNames: [
                graph.servicedHorseName,
                graph.notServicedHorseName,
            ] + additionalHorseNames,
            barnName: graph.primaryBarnName,
            in: app
        )
    }

    @MainActor
    private func createClient(_ name: String, in app: XCUIApplication) {
        let addClient = app.navigationBars["Clients"].buttons["Add Client"]
        for _ in 0..<2 {
            app.tabBars.buttons["Clients"].tap()
            if addClient.waitForExistence(timeout: 2) {
                break
            }
        }
        XCTAssertTrue(addClient.waitForExistence(timeout: 3))
        guard addClient.exists else { return }
        let nameField = app.textFields["client-name-field"]
        guard tapUntilDestinationAppears(addClient, destination: nameField) else { return }
        focusAndType(name, in: nameField)
        let clientRow = app.buttons["client-row-\(name)"]
        guard tapUntilDestinationAppears(app.buttons["Save"], destination: clientRow) else {
            return
        }
    }

    @MainActor
    private func createBarn(_ name: String, in app: XCUIApplication) {
        if !app.navigationBars["Service Locations"].exists {
            app.openBusinessRoot()
            let serviceLocations = app.buttons["Service Locations"].firstMatch
            XCTAssertTrue(serviceLocations.waitForExistence(timeout: 3))
            guard serviceLocations.exists else { return }
            guard tapUntilDestinationAppears(
                serviceLocations,
                destination: app.navigationBars["Service Locations"]
            ) else { return }
        }
        let addServiceLocation = app.buttons["Add Service Location"].firstMatch
        XCTAssertTrue(addServiceLocation.waitForExistence(timeout: 3))
        let nameField = app.textFields["barn-name-field"]
        guard tapUntilDestinationAppears(addServiceLocation, destination: nameField) else {
            return
        }
        focusAndType(name, in: nameField)
        let barnRow = app.buttons["barn-row-\(name)"]
        guard tapUntilDestinationAppears(app.buttons["Save"], destination: barnRow) else {
            return
        }
    }

    @MainActor
    private func openClient(_ name: String, in app: XCUIApplication) {
        let clientRow = app.buttons["client-row-\(name)"]
        if app.navigationBars["Service Locations"].exists {
            let clientsBackButton = app.tabBars.buttons["Clients"]
            XCTAssertTrue(clientsBackButton.waitForExistence(timeout: 3))
            clientsBackButton.tap()
            XCTAssertTrue(clientRow.waitForExistence(timeout: 5))
            guard clientRow.exists else { return }
            _ = tapUntilDestinationAppears(
                clientRow,
                destination: app.buttons["Add Horse"].firstMatch
            )
            return
        }
        for _ in 0..<2 {
            if clientRow.waitForExistence(timeout: 2) {
                _ = tapUntilDestinationAppears(
                    clientRow,
                    destination: app.buttons["Add Horse"].firstMatch
                )
                return
            }
            let clientsBackButton = app.navigationBars.buttons["Clients"]
            if clientsBackButton.exists {
                clientsBackButton.tap()
            } else {
                app.tabBars.buttons["Clients"].tap()
            }
        }
        XCTFail("Expected to return to the created Client")
    }

    @MainActor
    private func createHorse(
        _ name: String,
        barnName: String,
        in app: XCUIApplication
    ) {
        let addHorse = app.buttons["Add Horse"].firstMatch
        XCTAssertTrue(addHorse.waitForExistence(timeout: 5))
        let nameField = app.textFields["horse-name-field"]
        guard tapUntilDestinationAppears(addHorse, destination: nameField) else { return }
        focusAndType(name, in: nameField)
        let barnPicker = app.buttons["horse-barn-picker"]
        let barnOptions = app.buttons.matching(identifier: barnName)
        guard tapUntilDestinationAppears(
            barnPicker,
            destination: barnOptions.firstMatch
        ) else { return }
        XCTAssertGreaterThan(barnOptions.count, 0)
        guard barnOptions.count > 0 else { return }
        barnOptions.element(boundBy: barnOptions.count - 1).tap()
        let horseRow = app.buttons["horse-row-\(name)"]
        guard tapUntilDestinationAppears(
            app.navigationBars["New Horse"].buttons["Save"],
            destination: horseRow
        ) else { return }
    }

    @MainActor
    private func createService(_ name: String, price: String, in app: XCUIApplication) {
        app.openBusinessRoot()
        let services = app.buttons["Services"].firstMatch
        XCTAssertTrue(services.exists)
        guard services.exists else { return }
        let addService = app.buttons["service-add-action"]
        for _ in 0..<2 where !addService.exists {
            services.tap()
            _ = addService.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(addService.exists)
        guard addService.exists else { return }
        let serviceNameField = app.textFields["service-name-field"]
        for _ in 0..<2 where !serviceNameField.exists {
            addService.tap()
            _ = serviceNameField.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(serviceNameField.exists)
        guard serviceNameField.exists else { return }
        focusAndType(name, in: serviceNameField)
        focusAndType(price, in: app.textFields["service-price-field"])
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["service-row-\(name)"].waitForExistence(timeout: 3))
        app.selectFarrierFlowTab("Clients")
    }

    @MainActor
    private func scheduleAppointment(
        horseNames: [String],
        barnName: String,
        in app: XCUIApplication
    ) {
        let addAppointment = app.buttons["Schedule Appointment"].firstMatch
        for tabName in ["Home", "Schedule"] {
            app.tabBars.buttons[tabName].tap()
            if addAppointment.waitForExistence(timeout: 2) {
                break
            }
        }
        XCTAssertTrue(addAppointment.waitForExistence(timeout: 3))
        guard addAppointment.exists else { return }
        let barnPicker = app.buttons["appointment-barn-picker"]
        for _ in 0..<2 where !barnPicker.exists {
            addAppointment.tap()
            _ = barnPicker.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(barnPicker.exists)
        guard barnPicker.exists else { return }
        barnPicker.tap()
        let barnOptions = app.buttons.matching(identifier: barnName)
        XCTAssertTrue(barnOptions.firstMatch.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(barnOptions.count, 0)
        guard barnOptions.count > 0 else { return }
        barnOptions.element(boundBy: barnOptions.count - 1).tap()
        for horseName in horseNames {
            let horseButton = app.buttons["appointment-horse-\(horseName)"].firstMatch
            XCTAssertTrue(horseButton.waitForExistence(timeout: 5))
            guard horseButton.exists else { return }
            for _ in 0..<2 {
                if accessibilityText(of: horseButton).contains("Selected") {
                    break
                }
                horseButton.tap()
            }
            XCTAssertTrue(accessibilityText(of: horseButton).contains("Selected"))
        }
        let newAppointmentNavigationBar = app.navigationBars["New Appointment"]
        XCTAssertTrue(newAppointmentNavigationBar.waitForExistence(timeout: 3))
        let save = newAppointmentNavigationBar.buttons["Save"]
        for _ in 0..<2 where newAppointmentNavigationBar.exists {
            XCTAssertTrue(save.waitForExistence(timeout: 3))
            guard save.isHittable else { continue }
            save.tap()
            _ = newAppointmentNavigationBar.waitForNonExistence(timeout: 5)
        }
        XCTAssertFalse(newAppointmentNavigationBar.exists)
        guard !newAppointmentNavigationBar.exists else { return }
        // The next half-hour can fall tomorrow, outside the Today run sheet.
        let scheduleNavigationBar = app.navigationBars["Schedule"]
        let scheduleTab = app.tabBars.buttons["Schedule"]
        for _ in 0..<2 where !scheduleNavigationBar.exists {
            guard scheduleTab.waitForExistence(timeout: 3), scheduleTab.isHittable else {
                continue
            }
            scheduleTab.tap()
            _ = scheduleNavigationBar.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(scheduleNavigationBar.exists)
        let appointmentRow = app.buttons["appointment-row-\(barnName)"]
        XCTAssertTrue(appointmentRow.waitForExistence(timeout: 3))
    }

    @MainActor
    private func openAppointment(at barnName: String, in app: XCUIApplication) {
        if isPresentingAppointmentDetail(in: app) {
            return
        }
        app.tabBars.buttons["Home"].tap()
        if isPresentingAppointmentDetail(in: app) {
            return
        }
        let activeVisit = app.buttons["today-run-sheet-active"]
        if activeVisit.waitForExistence(timeout: 2) {
            guard tapUntilAppointmentDetailAppears(activeVisit, in: app) else { return }
            return
        }
        let promotedAppointment = app.buttons["today-run-sheet-scheduled"]
        if promotedAppointment.waitForExistence(timeout: 2) {
            guard tapUntilAppointmentDetailAppears(promotedAppointment, in: app) else {
                return
            }
            return
        }
        app.tabBars.buttons["Schedule"].tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 3))
        let appointment = app.buttons["appointment-row-\(barnName)"]
        if appointment.waitForExistence(timeout: 3) {
            guard tapUntilAppointmentDetailAppears(appointment, in: app) else { return }
            return
        }
        let completed = app.segmentedControls["schedule-status-tabs"].buttons["Completed"]
        if completed.exists {
            completed.tap()
            if appointment.waitForExistence(timeout: 3) {
                _ = tapUntilAppointmentDetailAppears(appointment, in: app)
                return
            }
        }
        let scheduleRow = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", barnName)
        ).firstMatch
        XCTAssertTrue(scheduleRow.waitForExistence(timeout: 3))
        guard scheduleRow.exists else { return }
        _ = tapUntilAppointmentDetailAppears(scheduleRow, in: app)
    }

    @MainActor
    private func tapUntilAppointmentDetailAppears(
        _ appointment: XCUIElement,
        in app: XCUIApplication
    ) -> Bool {
        for _ in 0..<2 {
            guard bringIntoView(appointment, in: app) else { continue }
            appointment.coordinate(
                withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)
            ).tap()
            if app.buttons["visit-start-action"].waitForExistence(timeout: 2)
                || app.buttons["visit-resume-action"].waitForExistence(timeout: 2)
                || app.buttons["visit-view-action"].waitForExistence(timeout: 2)
                || app.buttons["visit-save-progress"].waitForExistence(timeout: 2)
                || (app.navigationBars["Visit"].exists && app.buttons["visit-close"].exists)
            {
                return true
            }
        }
        XCTFail("Expected appointment to open its detail")
        return false
    }

    @MainActor
    private func openHorseDetail(_ horseName: String, for clientName: String, in app: XCUIApplication) {
        if app.descendants(matching: .any)["horse-detail-service-location"].exists {
            return
        }
        let stopDetails = app.navigationBars.buttons["Stop Details"]
        if stopDetails.exists { stopDetails.tap() }
        let closeStop = app.buttons["stop-details-close"]
        if closeStop.waitForExistence(timeout: 1) {
            closeStop.tap()
            XCTAssertTrue(closeStop.waitForNonExistence(timeout: 3))
        }
        app.selectFarrierFlowTab("Clients")
        if app.descendants(matching: .any)["horse-detail-service-location"].exists {
            return
        }
        let existingHorse = app.buttons["horse-row-\(horseName)"]
        if existingHorse.exists {
            existingHorse.tap()
            return
        }
        let client = app.buttons["client-row-\(clientName)"]
        XCTAssertTrue(client.waitForExistence(timeout: 3))
        client.tap()
        let horse = app.buttons["horse-row-\(horseName)"]
        XCTAssertTrue(horse.waitForExistence(timeout: 3))
        horse.tap()
    }

    @MainActor
    private func attemptRelocation(
        of horseName: String,
        for clientName: String,
        to barnName: String,
        in app: XCUIApplication
    ) {
        openHorseDetail(horseName, for: clientName, in: app)
        app.buttons["Edit"].tap()
        app.buttons["horse-barn-picker"].tap()
        app.buttons[barnName].tap()
        app.buttons["Save"].tap()
    }

    @MainActor
    private func expandHorse(_ horseName: String, in app: XCUIApplication) {
        let header = app.buttons["visit-horse-toggle-\(horseName)"]
        guard bringIntoView(header, in: app) || bringIntoView(header, in: app, towardTop: true) else {
            XCTFail("Expected the horse header to become visible: \(horseName)")
            return
        }
        if header.value as? String == "Collapsed" { header.tap() }
    }

    @MainActor
    private func showSaveProgress(in app: XCUIApplication) {
        let save = app.buttons["visit-save-progress"]
        if !save.exists || !save.isHittable { app.buttons["visit-actions-menu"].tap() }
    }

    @MainActor
    private func saveProgress(in app: XCUIApplication) {
        showSaveProgress(in: app)
        app.buttons["visit-save-progress"].tap()
    }

    @MainActor
    private func performOutcomeAction(
        _ title: String,
        setting outcome: VisitOutcome,
        for horseName: String,
        in app: XCUIApplication
    ) {
        expandHorse(horseName, in: app)
        let action = app.buttons["visit-outcome-\(horseName)"]
        XCTAssertTrue(bringIntoView(action, in: app))
        XCTAssertEqual(action.label, title)
        action.press(forDuration: 0.1)
        assertOutcome(outcome, for: horseName, in: app)
    }

    @MainActor
    private func addExistingService(
        _ serviceName: String,
        for horseName: String,
        in app: XCUIApplication
    ) {
        expandHorse(horseName, in: app)
        tapAfterBringingIntoView(
            app.buttons["visit-add-service-\(horseName)"],
            in: app
        )
        let recordedService = app.buttons[
            "visit-work-item-\(horseName)-\(serviceName)"
        ]
        if recordedService.waitForExistence(timeout: 2) {
            return
        }
        XCTAssertTrue(app.navigationBars["Add Service"].waitForExistence(timeout: 3))
        guard app.navigationBars["Add Service"].exists else { return }
        let serviceOption = app.buttons["visit-service-option-\(serviceName)"]
        XCTAssertTrue(serviceOption.waitForExistence(timeout: 3))
        guard serviceOption.exists else { return }
        serviceOption.tap()
    }

    @MainActor
    private func assertOutcome(_ outcome: VisitOutcome, for horseName: String, in app: XCUIApplication) {
        expandHorse(horseName, in: app)
        let header = app.buttons["visit-horse-toggle-\(horseName)"]
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@", "\(horseName), \(outcome.title)"),
            object: header
        )
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 3), .completed)
    }

    @MainActor
    private func openWorkNotes(for horseName: String, in app: XCUIApplication) -> XCUIElement {
        expandHorse(horseName, in: app)
        let editor = app.descendants(matching: .any)["visit-work-notes-\(horseName)"].firstMatch
        if !editor.exists {
            tapAfterBringingIntoView(app.buttons["visit-work-notes-toggle-\(horseName)"], in: app)
        }
        return editor
    }

    @MainActor
    private func assertWorkNotes(_ expected: String, for horseName: String, in app: XCUIApplication) {
        let workNotes = openWorkNotes(for: horseName, in: app)
        XCTAssertTrue(workNotes.waitForExistence(timeout: 3))
        XCTAssertTrue(accessibilityText(of: workNotes).contains(expected))
    }

    @MainActor
    private func openHistoryVisit(for horseName: String, in app: XCUIApplication) {
        let history = app.descendants(matching: .any)["horse-history-visit-\(horseName)"]
        XCTAssertTrue(history.waitForExistence(timeout: 3))
        history.tap()
    }

    @MainActor
    private func assertCompletedVisitDetail(_ graph: ConnectedGraph, in app: XCUIApplication) {
        let status = app.staticTexts["visit-detail-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 3))
        XCTAssertTrue(accessibilityText(of: status).contains("Completed"))
        let snapshot = app.descendants(matching: .any)["visit-detail-service-location-snapshot"].firstMatch
        XCTAssertTrue(snapshot.waitForExistence(timeout: 3))
        XCTAssertTrue(accessibilityText(of: snapshot).contains(graph.primaryBarnName))
        _ = assertVisitResult(
            .serviced,
            horseName: graph.servicedHorseName,
            in: app
        )
        let notes = app.descendants(matching: .any)["visit-result-notes-\(graph.servicedHorseName)"]
        XCTAssertTrue(bringIntoView(notes, in: app))
        XCTAssertTrue(accessibilityText(of: notes).contains("Work Notes"))
        XCTAssertTrue(accessibilityText(of: notes).contains("Front shoes"))
        _ = assertVisitResult(.notServiced, horseName: graph.notServicedHorseName, in: app)
    }

    @MainActor
    private func assertVisitResult(
        _ outcome: VisitOutcome,
        horseName: String,
        in app: XCUIApplication
    ) -> XCUIElement {
        let result = app.descendants(matching: .any)["visit-result-\(horseName)"]
        XCTAssertTrue(result.waitForExistence(timeout: 3))
        XCTAssertTrue(accessibilityText(of: result).contains(horseName))
        XCTAssertTrue(accessibilityText(of: result).contains(outcome.title))
        return result
    }

    @MainActor
    private func isPresentingAppointmentDetail(in app: XCUIApplication) -> Bool {
        app.buttons["visit-start-action"].exists
            || app.buttons["visit-resume-action"].exists
            || app.buttons["visit-view-action"].exists
            || (app.navigationBars["Visit"].exists && app.buttons["visit-close"].exists)
    }

    @MainActor
    private func focusAndType(_ text: String, in element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 3))
        XCTAssertTrue(element.isHittable)
        for attempt in 0..<4 {
            if attempt == 0 { element.tap() }
            else {
                element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)).tap()
            }
            if waitForKeyboardFocus(in: element) {
                element.typeText(text)
                return
            }
        }
        XCTFail("Expected keyboard focus before entering text")
    }

    @MainActor
    private func replaceText(with text: String, in element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 3))
        element.tap()
        element.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 32))
        element.typeText(text)
    }

    @MainActor
    private func waitForKeyboardFocus(in element: XCUIElement) -> Bool {
        let focusExpectation = expectation(
            for: NSPredicate(format: "hasKeyboardFocus == true"),
            evaluatedWith: element
        )
        return XCTWaiter().wait(for: [focusExpectation], timeout: 2) == .completed
    }

    @MainActor
    private func accessibilityText(of element: XCUIElement) -> String {
        [element.label, element.value as? String]
            .compactMap { $0 }
            .joined(separator: " ")
    }

}

private struct ConnectedGraph {
    let clientName: String
    let primaryBarnName: String
    let secondaryBarnName: String
    let servicedHorseName: String
    let notServicedHorseName: String
}

private enum VisitOutcome {
    case pending
    case serviced
    case notServiced

    var title: String {
        switch self {
        case .pending:
            "In Progress"
        case .serviced:
            "Serviced"
        case .notServiced:
            "Not Serviced"
        }
    }
}
