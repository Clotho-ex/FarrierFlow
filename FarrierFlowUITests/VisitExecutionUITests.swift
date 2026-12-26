import CoreImage
import XCTest

final class VisitExecutionUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testBothWorkOutcomesCanBeUndoneInTheVisit() {
        let app = launch(appearance: "light")
        defer { app.terminate() }
        openPendingVisit(in: app)
        expand("Milo", in: app)
        let actions = app.buttons["visit-actions-menu"]
        let save = app.buttons["visit-save-progress"]
        let plan = app.buttons["visit-record-planned-Milo"]
        let undoServiced = app.buttons["visit-undo-serviced-Milo"]
        let recordedWork = app.buttons["visit-work-item-Milo-Front Shoes"]
        XCTAssertTrue(actions.isHittable)
        let cleanActionsPosition = actions.frame.midX

        reveal(plan, in: app)
        plan.tap()
        assertOutcome("Serviced", horse: "Milo", in: app)
        let milo = app.buttons["visit-horse-toggle-Milo"]
        XCTAssertEqual(milo.value as? String, "Collapsed")
        XCTAssertTrue(milo.label.contains("Service: Front Shoes"), milo.label)
        let serviced = app.staticTexts["visit-horse-status-Milo"]
        XCTAssertTrue(serviced.exists)
        XCTAssertEqual(serviced.label, "Serviced")
        XCTAssertEqual(serviced.frame.midY, milo.frame.midY, accuracy: 3)
        XCTAssertFalse(recordedWork.exists)
        XCTAssertTrue(save.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(save.isHittable)
        XCTAssertLessThan(actions.frame.midX, save.frame.midX)
        capture("Centered Serviced status in the collapsed horse card", in: app)

        expand("Milo", in: app)
        reveal(undoServiced, in: app)
        undoServiced.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertFalse(recordedWork.exists)
        XCTAssertTrue(plan.exists)
        XCTAssertEqual(actions.frame.midX, cleanActionsPosition, accuracy: 1)
        capture("Visit action group after Undo Serviced", in: app)

        performOutcomeAction("Mark Not Serviced", setting: "Not Serviced", horse: "Milo", in: app)
        XCTAssertTrue(save.isHittable)
        performOutcomeAction("Undo Not Serviced", setting: "In Progress", horse: "Milo", in: app)
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertEqual(actions.frame.midX, cleanActionsPosition, accuracy: 1)
        XCTAssertTrue(app.navigationBars["Visit"].isHittable)

        reveal(plan, in: app)
        plan.tap()
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))

        expand("Milo", in: app)
        reveal(undoServiced, in: app)
        undoServiced.tap()
        let confirmation = app.alerts["Undo Serviced?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(recordedWork.exists)
        undoServiced.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Undo Serviced"].firstMatch.tap()
        XCTAssertTrue(recordedWork.waitForNonExistence(timeout: 5))
        XCTAssertTrue(save.isHittable)
    }

    @MainActor
    func testEmptyPhotosOffersTheLibraryWhenTheCameraIsUnavailable() {
        let app = launch(forcesCameraUnavailable: true)
        defer { app.terminate() }
        openPendingVisit(in: app)
        expand("Milo", in: app)
        openPhotos(for: "Milo", in: app)

        XCTAssertTrue(app.staticTexts["Add a photo from your photo library."].waitForExistence(timeout: 5))
        let add = app.buttons["photograph-empty-add-action"]
        XCTAssertEqual(add.label, "Photo Library")
        XCTAssertTrue(add.isHittable)
        XCTAssertGreaterThanOrEqual(add.frame.height, 44)
        XCTAssertLessThan(add.frame.height, 56)
        XCTAssertGreaterThan(add.frame.width, app.frame.width * 0.80)
        capture("Regular Photo Library action in empty Photos", in: app)
        add.tap()

        let cancel = app.navigationBars.matching(identifier: "Photos").buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.press(forDuration: 0.1)
        let returnedToPhotos = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"), object: add
        )
        let result = XCTWaiter.wait(for: [returnedToPhotos], timeout: 8)
        if result != .completed { capture("Photo picker cancel failure", in: app) }
        XCTAssertEqual(result, .completed, app.debugDescription)
    }

    @MainActor
    func testPendingVisitPreservesCollapsedDraftPhotosAndCompletionAcrossRelaunch() {
        let app = launch(now: "2026-10-22T18:00:00Z")
        defer { app.terminate() }
        openPendingVisit(in: app)
        let summary = app.staticTexts["visit-progress-summary"]
        XCTAssertTrue(summary.label == "0 services recorded")
        XCTAssertTrue(app.staticTexts["visit-shared-client"].label.contains("Morgan Reed"))
        XCTAssertFalse(app.descendants(matching: .any)["visit-saved-total"].exists)
        XCTAssertFalse(app.buttons["visit-complete"].exists)
        XCTAssertFalse(app.buttons["visit-save-progress"].exists)
        expand("Milo", in: app)
        XCTAssertFalse(app.buttons["visit-outcome-Scout"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["visit-work-item-subtotal-Milo"].exists)
        capture("Visit pending, one horse expanded", in: app)
        let plan = app.buttons["visit-record-planned-Milo"]
        reveal(plan, in: app)
        plan.tap()
        assertOutcome("Serviced", horse: "Milo", in: app)
        XCTAssertFalse(app.buttons["visit-outcome-Milo"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["visit-draft-total"].exists)
        let notes = notesEditor("Milo", in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        if #available(iOS 26, *) {
            let italics = app.buttons["visit-work-notes-format-italic"].firstMatch
            XCTAssertTrue(italics.waitForExistence(timeout: 5))
            italics.tap()
            XCTAssertTrue(italics.isSelected)
        }
        notes.typeText("Gate code 1428; rear shoe checked.")
        capture("Formatted Visit Work Notes", in: app)
        app.buttons["visit-dismiss-keyboard"].tap()
        XCTAssertTrue(notes.waitForNonExistence(timeout: 3))
        openPhotos(for: "Milo", in: app)
        app.navigationBars["Photos"].buttons["Visit"].tap()
        let reopenedNotes = notesEditor("Milo", in: app)
        XCTAssertEqual(reopenedNotes.value as? String, "Gate code 1428; rear shoe checked.")
        app.buttons["visit-dismiss-keyboard"].tap()
        app.buttons["visit-close"].tap()
        XCTAssertTrue(app.staticTexts["Discard Unsaved Changes?"].waitForExistence(timeout: 3))
        app.alerts["Discard Unsaved Changes?"].buttons["Cancel"].tap()
        expand("Scout", in: app)
        XCTAssertFalse(notes.exists)
        performOutcomeAction("Mark Not Serviced", setting: "Not Serviced", horse: "Scout", in: app)
        XCTAssertFalse(app.buttons["visit-add-service-Scout"].exists)
        XCTAssertFalse(app.buttons["visit-record-planned-Scout"].exists)
        XCTAssertTrue(app.buttons["visit-work-notes-toggle-Scout"].label.contains("Reason"))
        XCTAssertFalse(app.buttons["visit-photographs-Scout"].exists)
        XCTAssertFalse(app.buttons["Clear Recorded Work"].exists)
        XCTAssertTrue(app.buttons["visit-complete"].waitForExistence(timeout: 3))
        reveal(summary, in: app, towardTop: true)
        XCTAssertTrue(summary.label == "1 service recorded")
        app.buttons["visit-save-progress"]
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["Delete Visit"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertTrue(app.staticTexts["visit-unsaved-state"].waitForNonExistence(timeout: 3))
        let total = app.descendants(matching: .any)["visit-saved-total"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 3))
        XCTAssertTrue(total.label.contains("$135.00"), total.label)
        app.buttons["visit-close"].tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForNonExistence(timeout: 3))
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        let appointment = app.buttons["appointment-row-Oak Ridge Farm"]
        reveal(appointment, in: app)
        appointment.tap()
        app.buttons["visit-resume-action"].tap()
        expand("Milo", in: app)
        _ = notesEditor("Milo", in: app)
        reveal(notes, in: app)
        XCTAssertEqual(notes.value as? String, "Gate code 1428; rear shoe checked.")
        app.buttons["visit-dismiss-keyboard"].tap()
        XCTAssertTrue(app.buttons["visit-complete"].waitForExistence(timeout: 3))
        let work = app.buttons["visit-work-item-Milo-Front Shoes"]
        reveal(work, in: app)
        XCTAssertTrue(work.exists)
        let photos = app.buttons["visit-add-photos"]
        reveal(photos, in: app)
        XCTAssertEqual(photos.label, "Add Photos")
        XCTAssertFalse(photos.label.contains("0"), photos.label)
        XCTAssertLessThanOrEqual(photos.frame.maxY, app.buttons["visit-complete"].frame.minY)
        capture("Visit final controls above completion footer", in: app)
        openPhotos(for: "Milo", in: app)
        XCTAssertTrue(app.staticTexts["No Photos"].exists)
        app.navigationBars["Photos"].buttons["Visit"].tap()
        app.buttons["visit-actions-menu"].tap()
        app.buttons["Delete Visit"].tap()
        XCTAssertTrue(app.alerts["Delete Visit?"].waitForExistence(timeout: 3))
        capture("Visit native deletion alert", in: app)
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Visit"].exists)
        app.buttons["visit-complete"].tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        let completed = app.segmentedControls["schedule-status-tabs"].buttons["Completed"]
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: completed)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 3), .completed)
        XCTAssertTrue(app.buttons["appointment-row-Oak Ridge Farm"].exists)
        appointment.tap()
        let viewVisit = app.buttons["visit-view-action"]
        reveal(viewVisit, in: app)
        viewVisit.press(forDuration: 0.1)
        let done = app.buttons["visit-detail-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        let savedNote = app.staticTexts["Gate code 1428; rear shoe checked."]
        reveal(savedNote, in: app)
        capture("Formatted Work Note on completed Visit card", in: app)
        done.tap()
        app.selectFarrierFlowTab("Home")
        XCTAssertTrue(app.homeNavigationBar.waitForExistence(timeout: 5))
        XCTAssertFalse(app.navigationBars["Next Appointment"].exists)
        reveal(app.buttons["today-next-appointment-open"], in: app)
        XCTAssertTrue(app.buttons["today-next-appointment-open"].isHittable)
    }

    @MainActor
    func testLargestTextLeavesRoomToReviewVisit() {
        let app = launch(largestText: true)
        defer { app.terminate() }
        capture("Today active action visible at largest text", in: app)
        openActiveVisit(in: app)
        let complete = app.buttons["visit-complete"]
        let save = app.buttons["visit-save-progress"]
        XCTAssertTrue(complete.isHittable)
        XCTAssertFalse(save.exists)
        XCTAssertGreaterThan(complete.frame.minY, app.frame.height * 0.72,
                             "Visit actions must leave room to review the scrolling records.")
        XCTAssertLessThanOrEqual(complete.frame.maxY, app.frame.maxY - 8)
        capture("Visit accessible action area leaves room for records", in: app)
    }

    @MainActor
    func testSafetyCollapsingAndFooterAtLargestTextInDarkMode() {
        let app = launch(largestText: true)
        defer { app.terminate() }
        openActiveVisit(in: app)
        let total = app.descendants(matching: .any)["visit-saved-total"].firstMatch
        reveal(total, in: app)
        XCTAssertTrue(total.label.contains("$355.00"), total.label)
        let atlas = app.buttons["visit-horse-toggle-Atlas"]
        reveal(atlas, in: app)
        XCTAssertTrue(atlas.label.contains("Jordan Ellis"))
        XCTAssertFalse(atlas.label.contains("watch the right-front flare"))
        let safety = app.staticTexts["visit-safety-notes-Atlas"]
        reveal(safety, in: app, towardTop: true)
        XCTAssertTrue(safety.label.contains("Atlas"), safety.label)
        XCTAssertTrue(safety.label.contains("watch the right-front flare"), safety.label)
        expand("Beacon", in: app, towardTop: false)
        XCTAssertFalse(app.buttons["visit-work-item-Atlas-Full Set"].exists)
        reveal(atlas, in: app, towardTop: true)
        reveal(safety, in: app, towardTop: true)
        XCTAssertTrue(safety.isHittable)
        capture("Visit compact safety remains visible when horse collapsed AX dark", in: app)
        let photos = app.buttons["visit-add-photos"]
        reveal(photos, in: app)
        let complete = app.buttons["visit-complete"]
        XCTAssertTrue(complete.isHittable)
        let footer = app.otherElements["visit-footer"].firstMatch
        XCTAssertTrue(footer.exists)
        XCTAssertLessThanOrEqual(photos.frame.maxY, footer.frame.minY)
        capture("Visit Photos and footer remain separate AX dark", in: app)
        let notes = app.buttons["visit-work-notes-toggle-Beacon"]
        reveal(notes, in: app, towardTop: true)
        XCTAssertLessThanOrEqual(notes.frame.maxY, footer.frame.minY)
        capture("Visit final Notes row above native action footer AX dark", in: app)
        openPhotos(for: "Beacon", in: app)
        app.navigationBars["Photos"].buttons["Visit"].tap()
        app.buttons["visit-close"].tap()
        XCTAssertTrue(app.homeNavigationBar.waitForExistence(timeout: 5))
    }

    @MainActor
    func testSafetyHeaderRemainsReadableWithStandardText() {
        let app = launch()
        defer { app.terminate() }
        openActiveVisit(in: app)
        let header = app.buttons["visit-horse-toggle-Atlas"]
        reveal(header, in: app)
        XCTAssertLessThan(header.frame.height, 180)
        XCTAssertFalse(header.label.contains("watch the right-front flare"))
        let safety = app.staticTexts["visit-safety-notes-Atlas"]
        reveal(safety, in: app, towardTop: true)
        XCTAssertTrue(safety.label.contains("watch the right-front flare"), safety.label)
        XCTAssertTrue(safety.label.contains("Safety note for Atlas"), safety.label)
        XCTAssertGreaterThanOrEqual(safety.frame.minY, header.frame.maxY - 1)
        XCTAssertLessThan(safety.frame.minY - header.frame.maxY, 25)
        XCTAssertFalse(app.staticTexts["Safety Notes"].exists)
        XCTAssertEqual(header.value as? String, "Collapsed")
        XCTAssertTrue(header.label.contains("Serviced"))
        XCTAssertFalse(app.buttons["visit-work-item-Atlas-Full Set"].exists)
        capture("Visit compact warning directly below horse name", in: app)
        let photos = app.buttons["visit-add-photos"]
        reveal(photos, in: app)
        XCTAssertEqual(photos.label, "Add Photos")
        XCTAssertFalse(photos.label.contains("0"), photos.label)
        capture("One Add Photos action for the visit", in: app)
        openPhotos(for: "Atlas", in: app)
        XCTAssertTrue(app.staticTexts["No Photos"].exists)
        app.navigationBars["Photos"].buttons["Visit"].tap()
        XCTAssertTrue(photos.waitForExistence(timeout: 3))
    }

    @MainActor
    func testApplyWorkMenuCancellationPreservesIndependentHorseDrafts() {
        let app = launch()
        defer { app.terminate() }
        app.buttons["today-run-sheet-active"]
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        performOutcomeAction("Undo Not Serviced", setting: "In Progress", horse: "Clover", in: app)
        XCTAssertFalse(app.buttons["visit-complete"].exists)
        app.buttons["visit-actions-menu"].tap()
        let apply = app.buttons["visit-apply-work-action"]
        XCTAssertTrue(apply.waitForExistence(timeout: 3))
        apply.tap()
        let picker = app.navigationBars["Apply Work to Horses"]
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        picker.buttons["Cancel"].tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "visit-work-item-Clover-")).firstMatch.exists)
        expand("Atlas", in: app)
        XCTAssertTrue(app.buttons["visit-work-item-Atlas-Full Set"].exists)
        XCTAssertFalse(app.buttons["visit-work-item-Clover-Full Set"].exists)
    }

    @MainActor
    func testServiceSelectionAlwaysOpensAndRemovalUsesNativeConfirmation() {
        let app = launch()
        defer { app.terminate() }
        openPendingVisit(in: app)
        expand("Milo", in: app)
        let planned = app.buttons["visit-record-planned-Milo"]
        reveal(planned, in: app)
        planned.tap()
        expand("Milo", in: app)
        for service in ["Trim", "Full Set"] {
            let add = app.buttons["visit-add-service-Milo"]
            reveal(add, in: app)
            add.tap()
            XCTAssertTrue(app.navigationBars["Add Service"].waitForExistence(timeout: 3))
            XCTAssertFalse(app.navigationBars["New Service"].exists)
            let option = app.buttons["visit-service-option-\(service)"]
            reveal(option, in: app)
            option.tap()
            XCTAssertTrue(app.navigationBars["Add Service"].waitForNonExistence(timeout: 3))
        }
        XCTAssertFalse(app.descendants(matching: .any)["visit-work-item-subtotal-Milo"].exists)
        let add = app.buttons["visit-add-service-Milo"]
        reveal(add, in: app)
        add.tap()
        XCTAssertTrue(app.navigationBars["Add Service"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["No Services Available"].exists)
        XCTAssertFalse(app.navigationBars["New Service"].exists)
        let create = app.buttons["visit-create-service-action"]
        reveal(create, in: app)
        XCTAssertTrue(create.label.contains("Create New Service"))
        create.tap()
        XCTAssertTrue(app.navigationBars["New Service"].waitForExistence(timeout: 3))
        app.navigationBars["New Service"].buttons["Cancel"].tap()
        app.navigationBars["Add Service"].buttons["Cancel"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["visit-saved-total"].exists)
        assertOutcome("Serviced", horse: "Milo", in: app)
        XCTAssertFalse(app.buttons["visit-outcome-Milo"].exists)
        app.buttons["visit-save-progress"].tap()
        let total = app.descendants(matching: .any)["visit-saved-total"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 3))
        XCTAssertTrue(total.label.contains("$410.00"), total.label)
        capture("Recorded total in visit details", in: app)
        let trim = app.buttons["visit-work-item-Milo-Trim"]
        reveal(trim, in: app)
        trim.tap()
        let remove = app.buttons["visit-remove-service"]
        reveal(remove, in: app)
        remove.tap()
        let confirmation = app.alerts["Remove Service?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        capture("Native remove recorded service confirmation", in: app)
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Edit Visit Service"].exists)
        remove.tap()
        confirmation.buttons["Remove"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Edit Visit Service"].waitForNonExistence(timeout: 3))
        XCTAssertFalse(trim.exists)
        let draftTotal = app.descendants(matching: .any)["visit-draft-total"].firstMatch
        XCTAssertTrue(draftTotal.label.contains("$355.00"), draftTotal.label)
        app.buttons["visit-save-progress"].tap()
        XCTAssertTrue(total.label.contains("$355.00"), total.label)
        reveal(app.buttons["visit-work-item-Milo-Front Shoes"], in: app)
        XCTAssertTrue(app.buttons["visit-work-item-Milo-Front Shoes"].exists)
    }

    @MainActor
    func testCompletedVisitPhotosRemainReadableAtLargestText() throws {
        let app = launch(largestText: true, scenario: "payment-pending")
        defer { app.terminate() }
        app.selectFarrierFlowTab("Schedule")
        app.segmentedControls["schedule-status-tabs"].buttons["Completed"].tap()
        let appointment = app.buttons["appointment-row-Invoice Service Location"].firstMatch
        reveal(appointment, in: app)
        appointment.tap()
        let visit = app.buttons["visit-view-action"]
        XCTAssertTrue(visit.waitForExistence(timeout: 3))
        reveal(visit, in: app)
        XCTAssertTrue(visit.isHittable)
        XCTAssertEqual(app.descendants(matching: .any)["appointment-summary"].firstMatch.value as? String, "Completed")
        capture("Completed Appointment pill AX dark", in: app)
        visit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        openPhotos(for: "Milo", in: app)
        let thumbnail = app.buttons["Photo 1 of 1"]
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 3))
        capture("Completed visit Photos at largest text", in: app)
        thumbnail.tap()
        let photo = app.images["visit-photo-zoom-image"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        XCTAssertLessThan(try photoFlowCanvasBrightness(app.screenshot(), height: 0.12), 0.25)
        XCTAssertEqual(photo.value as? String, "100%")
        photo.pinch(withScale: 1.8, velocity: 1)
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "100%"), object: photo)],
             timeout: 4)
        XCTAssertTrue(app.buttons["Done"].isHittable)
        capture("Completed visit photo pinch zoom at largest text", in: app)
    }

    @MainActor
    func testPhotoViewerMatchesLightAppearanceThroughActiveVisit() throws {
        let app = launch(scenario: "active-visit-photo", appearance: "light")
        defer { app.terminate() }
        openActiveVisit(in: app)
        let gallery = app.buttons["visit-photographs-Burger"]
        reveal(gallery, in: app)
        let visitBrightness = try photoFlowCanvasBrightness(app.screenshot())
        XCTAssertGreaterThan(visitBrightness, 0.7)

        gallery.tap()
        let thumbnail = app.buttons["Photo 1 of 1"]
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 5))
        let galleryBrightness = try photoFlowCanvasBrightness(app.screenshot())
        XCTAssertGreaterThan(galleryBrightness, 0.7)
        thumbnail.tap()
        let photo = app.images["visit-photo-zoom-image"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        XCTAssertEqual(try photoFlowCanvasBrightness(app.screenshot(), height: 0.12), galleryBrightness, accuracy: 0.12)
        capture("Light photo viewer over light Visit", in: app)

        app.buttons["Done"].tap()
        XCTAssertTrue(photo.waitForNonExistence(timeout: 5))
        XCTAssertTrue(thumbnail.isHittable)
        XCTAssertEqual(try photoFlowCanvasBrightness(app.screenshot()), galleryBrightness, accuracy: 0.08)
        capture("Light Photos after dismissing its photo viewer", in: app)

        let selectionMode = app.buttons["photograph-select-action"]
        XCTAssertTrue(selectionMode.isHittable)
        selectionMode.tap()
        let status = app.staticTexts["photograph-selection-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(selectionMode.label, "Cancel")
        XCTAssertEqual(status.label, "Select photos")
        thumbnail.tap()
        XCTAssertEqual(status.label, "1 selected")
        selectionMode.tap()
        XCTAssertTrue(app.buttons["photograph-add-menu"].waitForExistence(timeout: 5))
        XCTAssertTrue(status.waitForNonExistence(timeout: 5))

        app.navigationBars["Photos"].buttons.firstMatch.tap()
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        XCTAssertEqual(try photoFlowCanvasBrightness(app.screenshot()), visitBrightness, accuracy: 0.08)
        capture("Light active Visit after returning from Photos", in: app)
    }

    @MainActor
    func testNativeDeleteVisitReturnsToScheduleAndKeepsOtherAppointments() {
        let app = launch()
        defer { app.terminate() }
        openPendingVisit(in: app)
        app.buttons["visit-actions-menu"].tap()
        XCTAssertTrue(app.buttons["Directions"].exists)
        app.buttons["Delete Visit"].tap()
        let alert = app.alerts["Delete Visit?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.staticTexts[
            "Removes the booking from Schedule."
        ].exists)
        XCTAssertTrue(alert.buttons["Cancel"].isHittable)
        alert.buttons["visit-delete-confirmation"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Appointment Unavailable"].exists)
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        XCTAssertFalse(app.buttons["appointment-row-Oak Ridge Farm"].exists)
        XCTAssertTrue(app.buttons["appointment-row-Cedar Run Equestrian"].exists)
    }

    @MainActor
    private func launch(
        largestText: Bool = false, scenario: String = "app-store-showcase",
        forcesCameraUnavailable: Bool = false, appearance: String? = nil, now: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "VisitExecution-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = scenario
        app.launchEnvironment["FARRIERFLOW_UI_TEST_NOW"] = now
        if forcesCameraUnavailable { app.launchEnvironment["FARRIERFLOW_UI_TEST_CAMERA_UNAVAILABLE"] = "1" }
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        }
        if let appearance { app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = appearance }
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    private func photoFlowCanvasBrightness(_ screenshot: XCUIScreenshot, height: CGFloat = 0.34) throws -> Double {
        let image = try XCTUnwrap(CIImage(image: screenshot.image))
        // Sample the open canvas inside the left screen edge, outside the grouped content rows.
        let sample = CGRect(x: image.extent.width * 0.02, y: image.extent.height * height, width: 4, height: 4)
        let filter = try XCTUnwrap(CIFilter(name: "CIAreaAverage"))
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgRect: sample), forKey: kCIInputExtentKey)
        let average = try XCTUnwrap(filter.outputImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(average, toBitmap: &pixel, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
                           colorSpace: CGColorSpaceCreateDeviceRGB())
        return pixel.prefix(3).map(Double.init).reduce(0, +) / (255 * 3)
    }

    @MainActor
    private func openActiveVisit(in app: XCUIApplication) {
        let active = app.buttons["today-run-sheet-active"]
        XCTAssertTrue(active.waitForExistence(timeout: 5))
        let action = active.staticTexts["Resume Visit"].firstMatch
        if action.exists {
            XCTAssertTrue(action.isHittable)
            XCTAssertLessThanOrEqual(action.frame.maxY, app.tabBars.firstMatch.frame.minY)
            action.tap()
        } else {
            active.tap()
        }
        if !app.navigationBars["Visit"].waitForExistence(timeout: 5), active.exists {
            active.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func openPendingVisit(in app: XCUIApplication) {
        app.selectFarrierFlowTab("Schedule")
        let appointment = app.buttons["appointment-row-Oak Ridge Farm"]
        reveal(appointment, in: app)
        let appointmentBar = app.navigationBars["Appointment"]
        appointment.press(forDuration: 0.1)
        if !appointmentBar.waitForExistence(timeout: 4), appointment.isHittable {
            appointment.press(forDuration: 0.1)
        }
        XCTAssertTrue(appointmentBar.waitForExistence(timeout: 5))
        let start = app.buttons["visit-start-action"]
        reveal(start, in: app)
        start.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func notesEditor(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let editor = app.descendants(matching: .any)["visit-work-notes-\(name)"].firstMatch
        if !editor.exists {
            expand(name, in: app)
            let toggle = app.buttons["visit-work-notes-toggle-\(name)"]
            reveal(toggle, in: app)
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)).tap()
        }
        XCTAssertTrue(editor.waitForExistence(timeout: 4), app.debugDescription)
        reveal(editor, in: app)
        return editor
    }

    @MainActor
    private func openPhotos(for name: String, in app: XCUIApplication) {
        let action = app.buttons["visit-add-photos"]
        reveal(action, in: app)
        XCTAssertTrue(action.isHittable)
        action.tap()
        let choice = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR label == %@ OR label BEGINSWITH %@",
            "visit-add-photos-horse-\(name)", name, "\(name) · "
        )).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 3))
        choice.tap()
        XCTAssertTrue(app.navigationBars["Photos"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func expand(_ name: String, in app: XCUIApplication, towardTop: Bool = true) {
        let toggle = app.buttons["visit-horse-toggle-\(name)"]
        reveal(toggle, in: app, towardTop: towardTop)
        if toggle.value as? String == "Collapsed" { toggle.tap() }
    }

    @MainActor
    private func performOutcomeAction(_ title: String, setting status: String, horse: String, in app: XCUIApplication) {
        expand(horse, in: app)
        let action = app.buttons["visit-outcome-\(horse)"]
        reveal(action, in: app)
        XCTAssertTrue(action.isHittable)
        XCTAssertEqual(action.label, title)
        action.press(forDuration: 0.1)
        assertOutcome(status, horse: horse, in: app)
    }

    @MainActor
    private func assertOutcome(_ status: String, horse: String, in app: XCUIApplication) {
        let header = app.buttons["visit-horse-toggle-\(horse)"]
        reveal(header, in: app, towardTop: true)
        let outcome = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@", "\(horse), \(status)"),
            object: header
        )
        XCTAssertEqual(XCTWaiter.wait(for: [outcome], timeout: 3), .completed)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, towardTop: Bool = false) {
        for _ in 0..<14 {
            let navigationBar = app.navigationBars.allElementsBoundByIndex.filter(\.isHittable).max {
                $0.frame.maxY < $1.frame.maxY
            }
            let top = navigationBar?.frame.maxY ?? 100
            let isVisit = navigationBar?.identifier == "Visit"
            let footer = isVisit ? [app.buttons["visit-complete"], app.buttons["visit-save-progress"]]
                .first { $0.exists && $0.isHittable && $0.frame.minY > app.frame.midY } : nil
            let actionArea = app.otherElements["visit-footer"].firstMatch
            let footerTop = isVisit && actionArea.exists ? actionArea.frame.minY : footer?.frame.minY ?? app.frame.maxY
            let bottom = min(footerTop, app.keyboards.firstMatch.exists
                             ? app.keyboards.firstMatch.frame.minY : app.frame.maxY)
            let frame = element.exists ? element.frame : .zero
            let fits = frame.height <= bottom - top - 8
            let visible = fits ? frame.minY >= top + 4 && frame.maxY <= bottom - 4
                : frame.midY > top + 4 && frame.midY < bottom - 4
            if element.exists, element.isHittable, visible { return }
            let scrollDown: Bool
            let distance: CGFloat
            let limit = (bottom - top) * 0.6
            if element.exists {
                let offset = fits
                    ? (frame.minY < top + 8 ? top + 16 - frame.minY : bottom - 16 - frame.maxY)
                    : (top + bottom) / 2 - frame.midY
                scrollDown = offset > 0
                distance = min(max(abs(offset), 20), limit)
            } else {
                scrollDown = towardTop
                distance = limit
            }
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let center = (top + bottom) / 2
            let upper = origin.withOffset(CGVector(dx: 18, dy: center - distance / 2))
            let lower = origin.withOffset(CGVector(dx: 18, dy: center + distance / 2))
            if scrollDown {
                upper.press(forDuration: 0.05, thenDragTo: lower, withVelocity: .slow, thenHoldForDuration: 0.2)
            } else {
                lower.press(forDuration: 0.05, thenDragTo: upper, withVelocity: .slow, thenHoldForDuration: 0.2)
            }
        }
        capture("Visit execution scroll failure", in: app)
        XCTFail("Expected visible element: \(element); \(app.debugDescription)")
    }

    @MainActor
    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
