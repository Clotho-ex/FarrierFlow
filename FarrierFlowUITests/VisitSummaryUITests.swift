import XCTest

final class VisitSummaryUITests: XCTestCase {
    override func setUp() { super.setUp(); continueAfterFailure = false }

    @MainActor
    func testCompletedVisitOffersClientSummary() {
        let app = launch()
        defer { app.terminate() }
        openVisit(in: app)
        let action = app.buttons["visit-summary-action"]
        reveal(action, in: app)
        XCTAssertTrue(action.exists, "Completed visits need a client-facing summary action")
    }

    @MainActor
    func testSingleClientSummaryStartsReadyWithNotesExcluded() {
        let app = launch(singleClient: true)
        defer { app.terminate() }
        openSummary(in: app)
        let recipientName = app.descendants(matching: .any)["visit-summary-recipient-name"].firstMatch
        XCTAssertTrue(recipientName.exists)
        XCTAssertTrue(recipientName.label.contains("Alex Carter") || app.staticTexts["Alex Carter"].exists)
        XCTAssertFalse(app.buttons["visit-summary-recipient"].exists)
        XCTAssertTrue(app.buttons["visit-summary-preview"].isEnabled)
        let milo = app.staticTexts["visit-summary-horse-heading-Milo"]
        reveal(milo, in: app)
        XCTAssertEqual(milo.label, "Milo")
        let service = app.staticTexts["visit-summary-service-Milo"]
        XCTAssertEqual(service.label, "Basic Trim")
        XCTAssertLessThan(milo.frame.maxY, service.frame.minY)
        XCTAssertFalse(app.staticTexts["Work performed"].exists)

        let notes = app.switches["visit-summary-notes-Milo"]
        reveal(notes, in: app)
        XCTAssertEqual(notes.value as? String, "0")
        XCTAssertFalse(app.staticTexts["Not Included"].exists)
        XCTAssertFalse(app.staticTexts["Edits apply to this summary only."].exists)
        XCTAssertFalse(app.buttons["visit-summary-note-edit-Milo"].exists)
        capture("Single recipient summary with opt-in saved notes")

        let booking = app.descendants(matching: .any)["visit-summary-booking-Milo"].firstMatch
        reveal(booking, in: app)
        XCTAssertTrue(booking.exists)
        XCTAssertFalse(app.buttons["Next Appointment"].exists)

        let peanut = app.staticTexts["visit-summary-service-Peanut"]
        reveal(peanut, in: app)
        XCTAssertTrue(peanut.exists)
        let noNotes = app.staticTexts["visit-summary-no-notes-Peanut"]
        reveal(noNotes, in: app)
        XCTAssertEqual(noNotes.label, "No saved work notes")
        XCTAssertFalse(app.switches["visit-summary-notes-Peanut"].exists)
        XCTAssertFalse(app.buttons["visit-summary-note-edit-Peanut"].exists)
        capture("Summary horse with no saved work notes")
    }

    @MainActor
    func testCompletedVisitInvoiceChoosesEligibleClientAndKeepsSummaryBillingOptional() {
        checkCompletedVisitInvoicing(appearance: "light")
    }

    @MainActor
    func testCompletedVisitInvoicingInDarkMode() {
        checkCompletedVisitInvoicing(appearance: "dark")
    }

    @MainActor
    private func checkCompletedVisitInvoicing(appearance: String) {
        let app = launch(appearance: appearance)
        defer { app.terminate() }
        openVisit(in: app, captureAppointment: true)
        let trash = app.buttons["visit-delete-action"]
        XCTAssertTrue(trash.waitForExistence(timeout: 5))
        XCTAssertTrue(trash.isHittable)
        capture("Visit toolbar - \(appearance)")
        let shortcut = app.buttons["visit-create-invoice"]
        let summary = app.buttons["visit-summary-action"]
        let creation = app.navigationBars["Create Invoice"]
        reveal(shortcut, in: app)
        XCTAssertTrue(shortcut.isHittable)
        XCTAssertGreaterThanOrEqual(shortcut.frame.height, 44)
        XCTAssertLessThan(shortcut.frame.height, 56)
        XCTAssertGreaterThan(shortcut.frame.width, app.frame.width * 0.80)
        XCTAssertLessThan(shortcut.frame.midY, summary.frame.midY)
        XCTAssertFalse(app.buttons["schedule-next-appointment"].exists)
        capture("Create Invoice for multiple clients - \(appearance)")

        for save in [false, true] {
            reveal(shortcut, in: app)
            shortcut.press(forDuration: 0.1)
            let alex = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Alex Carter")).firstMatch
            let casey = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Casey Morgan")).firstMatch
            XCTAssertTrue(alex.waitForExistence(timeout: 5))
            XCTAssertTrue(casey.exists)
            alex.tap()
            XCTAssertTrue(creation.waitForExistence(timeout: 5), app.debugDescription)
            let visit = app.buttons["invoice-visit-choice-0"]
            XCTAssertTrue(visit.waitForExistence(timeout: 5))
            XCTAssertEqual(visit.value as? String, "Selected")
            XCTAssertTrue(app.staticTexts["Alex Carter"].exists)
            XCTAssertTrue(app.staticTexts["$100.00"].exists, "Only Alex’s eligible work is billed")
            if save {
                let generate = app.buttons["invoice-generate-action"]
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: generate)
                XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
                generate.press(forDuration: 0.1)
            } else {
                creation.buttons["Cancel"].press(forDuration: 0.1)
                XCTAssertTrue(creation.waitForNonExistence(timeout: 5))
                XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
            }
        }

        let invoice = app.navigationBars["Invoice 0001"]
        XCTAssertTrue(invoice.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["invoice-delete-action"].isHittable)
        capture("Invoice toolbar - \(appearance)")
        back(in: app, title: "Invoice 0001").tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        reveal(app.buttons["visit-invoice-0001"], in: app)
        XCTAssertTrue(app.buttons["visit-invoice-0001"].exists)
        reveal(shortcut, in: app)
        capture("Create Invoice for one client - \(appearance)")
        shortcut.press(forDuration: 0.1)
        XCTAssertTrue(creation.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Casey Morgan"].exists, "The only remaining eligible client opens directly")
        creation.buttons["Cancel"].press(forDuration: 0.1)
        XCTAssertTrue(creation.waitForNonExistence(timeout: 5))

        reveal(summary, in: app)
        summary.tap()
        XCTAssertTrue(app.navigationBars["Visit Summary"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["visit-summary-create-invoice"].exists)
        chooseRecipient("Alex Carter", in: app)
        let billing = app.switches["visit-summary-billing"]
        reveal(billing, in: app)
        XCTAssertEqual(billing.value as? String, "0")
        let amount = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@ OR value CONTAINS %@", "$100.00 USD", "$100.00 USD"
        )).firstMatch
        reveal(amount, in: app)
        XCTAssertTrue(amount.exists, app.debugDescription)
        includeBilling(in: app)
        preview(in: app)
    }

    @MainActor
    func testBillingStartsOffAndResetsWhenTheRecipientChanges() {
        let app = launch(includesBilling: true)
        defer { app.terminate() }
        openSummary(in: app)
        let billing = app.switches["visit-summary-billing"]
        XCTAssertFalse(billing.exists)
        let menu = app.buttons["visit-summary-recipient"]
        menu.press(forDuration: 0.1)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Alex Carter")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Casey Morgan")).firstMatch.exists)
        XCTAssertFalse(app.buttons["Choose Recipient"].exists)
        XCTAssertFalse(app.buttons["Someone Else"].exists)

        chooseRecipient("Alex Carter", in: app)
        reveal(billing, in: app)
        XCTAssertEqual(billing.value as? String, "0")
        XCTAssertTrue(app.staticTexts["This invoice also covers other visits."].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Invoice Balance")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "$150.00 USD")).firstMatch.exists)
        capture("Optional billing shows the saved invoice balance and scope")
        includeBilling(in: app)

        chooseRecipient("Casey Morgan", in: app)
        XCTAssertTrue(app.buttons["visit-summary-save"].isEnabled)
        XCTAssertFalse(billing.exists)
        chooseRecipient("Alex Carter", in: app)
        reveal(billing, in: app)
        XCTAssertEqual(billing.value as? String, "0")
    }

    @MainActor
    func testApprovedBillingStaysInThePDFWhenPublishing() {
        let app = launch(includesBilling: true, sharingFixture: "farrier")
        defer { app.terminate() }
        openSummary(in: app)
        chooseRecipient("Alex Carter", in: app)
        includeBilling(in: app)
        preview(in: app)

        let publish = app.buttons["summary-publish-open"]
        XCTAssertTrue(publish.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Billing is only in the PDF."].exists)
        capture("PDF preview identifies billing as PDF-only")
        publish.tap()
        XCTAssertTrue(app.navigationBars["Review Sharing"].waitForExistence(timeout: 5))
        let confirm = app.buttons["summary-publish-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Invoice Balance"].exists)
        XCTAssertFalse(app.staticTexts["This invoice also covers other visits."].exists)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: confirm)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        confirm.press(forDuration: 0.1)
        let success = app.staticTexts["summary-publish-success"]
        if !success.waitForExistence(timeout: 4), confirm.isHittable, confirm.label == "Publish" {
            confirm.press(forDuration: 0.1)
        }
        XCTAssertTrue(success.waitForExistence(timeout: 10), app.debugDescription)
    }

    @MainActor
    func testThumbnailStackOpensGalleryAndPreviewStaysReachable() {
        let app = launch()
        defer { app.terminate() }
        openSummary(in: app)
        chooseRecipient("Alex Carter", in: app)
        saveChoices(in: app)
        let previewButton = app.navigationBars["Visit Summary"].buttons["visit-summary-preview"]
        XCTAssertTrue(previewButton.exists && previewButton.isHittable, "Preview belongs in the navigation toolbar")
        let stack = app.buttons["visit-summary-photo-stack-Milo"]
        reveal(stack, in: app)
        XCTAssertTrue(stack.exists)
        XCTAssertTrue((stack.value as? String ?? "").contains("3"))
        XCTAssertFalse(app.switches["visit-summary-photo-Milo-1"].exists)
        capture("Compact content selection with stacked photo thumbnails")
        stack.tap()
        XCTAssertTrue(app.navigationBars["Photos"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches["visit-summary-gallery-include"].exists)
        XCTAssertFalse(app.buttons["Add Photo"].exists)
        XCTAssertFalse(app.buttons["Delete"].exists)
        openPhoto(1, in: app)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.navigationBars["Milo · 1 of 3"].waitForExistence(timeout: 5))
        let photo = app.images["visit-photo-zoom-image"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        XCTAssertEqual(photo.value as? String, "100%")
        capture("Full photo viewer before explicit inclusion")
        photo.doubleTap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "200%"), object: photo)],
             timeout: 4)
        XCTAssertTrue(app.switches["visit-summary-gallery-include"].isHittable)
        capture("Visit Summary photo zoomed with Include in Summary available")
        photo.doubleTap()
        wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "100%"), object: photo)],
             timeout: 4)
        XCTAssertEqual(app.switches["visit-summary-gallery-include"].value as? String, "0")
        app.buttons["Done"].tap()
        openPhoto(2, in: app)
        XCTAssertEqual(app.switches["visit-summary-gallery-include"].value as? String, "0")
        setToggle(app.switches["visit-summary-gallery-include"], in: app, scrollIntoView: false)
        closePhotoGallery(in: app)
        XCTAssertTrue((stack.value as? String ?? "").contains("1 of 3"))
        XCTAssertTrue(app.buttons["visit-summary-save"].isEnabled)
        preview(in: app)
    }

    @MainActor
    func testUnreadablePhotoCanBeRemovedButCannotBeAddedToThePDF() {
        let app = launch()
        defer { app.terminate() }
        openSummary(in: app)
        chooseRecipient("Alex Carter", in: app)
        let stack = app.buttons["visit-summary-photo-stack-Milo"]
        reveal(stack, in: app)
        stack.tap()
        openPhoto(1, in: app)
        let include = app.switches["visit-summary-gallery-include"]
        XCTAssertTrue(app.images["visit-photo-zoom-image"].waitForExistence(timeout: 5))
        setToggle(include, in: app, scrollIntoView: false)
        closePhotoGallery(in: app)
        saveChoices(in: app)

        app.terminate()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_UNREADABLE_SUMMARY_PHOTOS"] = "1"
        app.launch()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        openSummary(in: app)
        reveal(stack, in: app)
        stack.tap()
        openPhoto(1, in: app)
        XCTAssertTrue(app.staticTexts["This photo couldn’t be opened."].waitForExistence(timeout: 5))
        XCTAssertEqual(include.value as? String, "1")
        XCTAssertTrue(include.isEnabled)
        setToggle(include, in: app, scrollIntoView: false, included: false)
        XCTAssertFalse(include.isEnabled)
        capture("Unreadable photo remains excluded")
        app.buttons["Done"].tap()
        openPhoto(2, in: app)
        XCTAssertTrue(app.staticTexts["This photo couldn’t be opened."].waitForExistence(timeout: 5))
        XCTAssertEqual(include.value as? String, "0")
        XCTAssertFalse(include.isEnabled)
        closePhotoGallery(in: app)
        preview(in: app)
    }

    @MainActor
    func testSavedNotesRemainReadOnlyAndKeepApprovalThroughPreview() {
        let app = launch()
        defer { app.terminate() }
        openSummary(in: app)
        chooseRecipient("Alex Carter", in: app)
        let note = app.staticTexts["visit-summary-note-preview-Milo"]
        reveal(note, in: app)
        XCTAssertEqual(note.label, "Front feet balanced. Check again in six weeks.")
        XCTAssertFalse(app.buttons["visit-summary-note-edit-Milo"].exists)
        XCTAssertFalse(app.textViews["visit-summary-note-editor-Milo"].exists)
        let notes = app.switches["visit-summary-notes-Milo"]
        XCTAssertEqual(notes.value as? String, "0")
        setToggle(notes, in: app)
        let stack = app.buttons["visit-summary-photo-stack-Milo"]
        reveal(stack, in: app)
        stack.tap()
        XCTAssertTrue(app.navigationBars["Photos"].waitForExistence(timeout: 5))
        back(in: app, title: "Photos").tap()
        preview(in: app)
        back(in: app, title: "Preview").tap()
        reveal(notes, in: app, upwards: true)
        XCTAssertEqual(notes.value as? String, "1")
        capture("Saved notes display after explicit approval")
        chooseRecipient("Casey Morgan", in: app)
        XCTAssertFalse(note.exists)
        XCTAssertFalse(notes.exists)
        let caseyNotes = app.switches["visit-summary-notes-Willow"]
        reveal(caseyNotes, in: app)
        XCTAssertEqual(caseyNotes.value as? String, "0")
        back(in: app, title: "Visit Summary").tap()
        let discard = app.buttons["visit-summary-discard"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["visit-summary-discard"].exists)
    }

    @MainActor
    func testSelectsApprovedContentPreviewsPDFAndCancelsManualSharing() {
        let app = launch()
        defer { app.terminate() }
        openSummary(in: app)
        XCTAssertFalse(app.buttons["visit-summary-preview"].isEnabled)
        chooseRecipient("Alex Carter", in: app)
        XCTAssertFalse(app.descendants(matching: .any)["visit-summary-service-Willow"].firstMatch.exists)
        XCTAssertFalse(app.switches["visit-summary-photo-Milo-1"].exists)
        capture("Visit summary choices with notes and photos excluded")
        let notes = app.switches["visit-summary-notes-Milo"]
        reveal(notes, in: app)
        XCTAssertEqual(notes.value as? String, "0")
        setToggle(notes, in: app)
        let photoReview = app.buttons.matching(identifier: "visit-summary-photo-stack-Milo").firstMatch
        reveal(photoReview, in: app)
        photoReview.tap()
        openPhoto(1, in: app)
        let photo = app.switches["visit-summary-gallery-include"]
        XCTAssertEqual(photo.value as? String, "0")
        setToggle(photo, in: app, scrollIntoView: false)
        closePhotoGallery(in: app)
        capture("Explicitly approved visit notes and selected photo")
        preview(in: app)
        capture("Client PDF preview with performed services and approved notes")
        app.swipeUp()
        capture("Client PDF selected photo page")
        app.buttons["visit-summary-share"].tap()
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), app.debugDescription)
        capture("Native PDF sharing for manual recipient choice")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["visit-summary-share"].isEnabled)
        back(in: app, title: "Preview").tap()
        XCTAssertTrue(app.navigationBars["Visit Summary"].waitForExistence(timeout: 5))
        reveal(notes, in: app)
        XCTAssertEqual(notes.value as? String, "1")
        chooseRecipient("Casey Morgan", in: app)
        XCTAssertFalse(app.switches["visit-summary-notes-Milo"].exists)
        XCTAssertFalse(app.buttons.matching(identifier: "visit-summary-photo-stack-Milo").firstMatch.exists)
        preview(in: app)
        capture("Separate client summary without another owners horses")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        openSummary(in: app)
        XCTAssertTrue(app.buttons["visit-summary-preview"].isEnabled)
        let recipient = app.buttons["visit-summary-recipient"]
        XCTAssertTrue(recipient.waitForExistence(timeout: 5))
        XCTAssertTrue((recipient.value as? String ?? recipient.label).contains("Casey Morgan"))
        XCTAssertFalse(app.switches["visit-summary-notes-Milo"].exists)
    }

    @MainActor
    func testToolbarKeepsItsLayoutWhileSummaryChangesAreUnsaved() {
        let app = launch(singleClient: true)
        defer { app.terminate() }
        openSummary(in: app)

        let bar = app.navigationBars["Visit Summary"]
        let backButton = back(in: app, title: "Visit Summary")
        let preview = bar.buttons["visit-summary-preview"]
        XCTAssertTrue(backButton.exists && preview.exists)
        XCTAssertEqual(preview.label, "Preview")
        let backFrame = backButton.frame
        let actionFrame = preview.frame

        setToggle(app.switches["visit-summary-notes-Milo"], in: app)
        let save = bar.buttons["visit-summary-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        XCTAssertEqual(save.label, "Save")
        XCTAssertEqual(save.frame, actionFrame)
        XCTAssertEqual(backButton.frame, backFrame)
        capture("Native back and Save with unsaved summary choices")

        backButton.tap()
        let alert = app.alerts["Discard Unsaved Changes?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        let cancel = alert.buttons["Cancel"].firstMatch
        let discard = alert.buttons["Discard"].firstMatch
        XCTAssertTrue(cancel.exists && discard.exists)
        XCTAssertFalse(alert.buttons["Save"].exists)
        XCTAssertEqual(cancel.frame.midY, discard.frame.midY, accuracy: 2)
        XCTAssertFalse(cancel.frame.intersects(discard.frame))
        capture("Discard and Cancel sit side by side in the native alert")
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        save.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(preview.frame, actionFrame)
        XCTAssertEqual(backButton.frame, backFrame)
        capture("Native back and Preview after saving summary choices")
    }

    @MainActor
    func testSavingNotesAndBillingRestoresTheSwitchesAfterGoingBackAndRelaunching() {
        let app = launch(includesBilling: true)
        defer { app.terminate() }
        openSummary(in: app)
        chooseRecipient("Alex Carter", in: app)
        let notes = app.switches["visit-summary-notes-Milo"]
        setToggle(notes, in: app)
        includeBilling(in: app)
        let save = app.navigationBars["Visit Summary"].buttons["visit-summary-save"]
        XCTAssertTrue(save.exists)
        XCTAssertEqual(save.label, "Save")
        capture("Save replaces Preview when summary options change")
        saveChoices(in: app)
        XCTAssertTrue(app.buttons["visit-summary-preview"].isEnabled)
        back(in: app, title: "Visit Summary").tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        let summary = app.buttons["visit-summary-action"]
        reveal(summary, in: app)
        summary.tap()
        XCTAssertTrue(app.navigationBars["Visit Summary"].waitForExistence(timeout: 5))
        reveal(notes, in: app)
        XCTAssertEqual(notes.value as? String, "1")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        openSummary(in: app)
        reveal(notes, in: app)
        XCTAssertEqual(notes.value as? String, "1")
        let billing = app.switches["visit-summary-billing"]
        reveal(billing, in: app)
        XCTAssertEqual(billing.value as? String, "1")
        capture("Saved summary choices restored after relaunch")
    }

    @MainActor
    func testShareSheetNamesTheFarrierAndVisitLocation() {
        let app = launch(singleClient: true)
        defer { app.terminate() }
        openSummary(in: app)
        preview(in: app)
        capture("Visit Summary PDF with paired work labels and services")
        app.buttons["visit-summary-share"].tap()
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), app.debugDescription)
        let title = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", "UI Test Farrier — North Field")
        ).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
        capture("Visit PDF share preview with business and location")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testPreviewDisclosureShowsScrollableSharingDetailsAtLargestText() {
        let app = launch(largestText: true, singleClient: true)
        defer { app.terminate() }
        openSummary(in: app)
        preview(in: app)
        let details = app.buttons["summary-sharing-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 5))
        XCTAssertTrue(details.isHittable)
        XCTAssertEqual(details.label, "Publishing unavailable")
        let pdf = app.descendants(matching: .any)["visit-summary-pdf"].firstMatch
        XCTAssertGreaterThan(pdf.frame.height, app.frame.height / 2)
        capture("Largest-text PDF shows publishing status with disclosure")

        details.tap()
        XCTAssertTrue(app.navigationBars["Review Sharing"].waitForExistence(timeout: 5))
        let notice = app.descendants(matching: .any)["summary-sharing-status"].firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(notice.label.contains("Publishing unavailable"))
        capture("Largest-text sharing notice spans its full width")
        if app.buttons["Close"].exists {
            app.buttons["Close"].tap()
        } else {
            back(in: app, title: "Review Sharing").tap()
        }
        XCTAssertTrue(app.navigationBars["Preview"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["visit-summary-share"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
    }

    @MainActor
    func testManualHorseSelectionAtLargestTextInDarkMode() {
        let app = launch(largestText: true)
        defer { app.terminate() }
        openSummary(in: app)
        XCTAssertFalse(app.buttons["visit-summary-preview"].isEnabled)
        chooseRecipient("Alex Carter", in: app)
        let horses = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Horses")).firstMatch
        reveal(horses, in: app)
        horses.tap()
        let horse = app.switches["visit-summary-horse-Milo"]
        reveal(horse, in: app)
        XCTAssertEqual(horse.value as? String, "1")
        XCTAssertGreaterThan(horse.frame.height, 52, "The horse row should reflow at accessibility text sizes")
        XCTAssertFalse(app.switches["visit-summary-horse-Willow"].exists)
        capture("Largest text named recipient and scoped horse selection")
        setToggle(app.switches["visit-summary-notes-Milo"], in: app)
        let photoReview = app.buttons.matching(identifier: "visit-summary-photo-stack-Milo").firstMatch
        reveal(photoReview, in: app)
        photoReview.tap()
        openPhoto(1, in: app)
        let photo = app.switches["visit-summary-gallery-include"]
        setToggle(photo, in: app, scrollIntoView: false)
        XCTAssertLessThan(photo.frame.height, app.frame.height, "Photo selection must reflow into a readable row")
        capture("Largest text photo gallery with explicit inclusion")
        closePhotoGallery(in: app)
        XCTAssertTrue((photoReview.value as? String ?? "").contains("1 of 3"))
        let noteApproval = app.switches["visit-summary-notes-Milo"]
        reveal(noteApproval, in: app, upwards: true)
        XCTAssertEqual(noteApproval.value as? String, "1")
        XCTAssertTrue(app.buttons["visit-summary-save"].isEnabled)
        capture("Largest text approved notes and photo selection")
        preview(in: app)
        let sharingDetails = app.buttons["summary-sharing-details"]
        XCTAssertTrue(sharingDetails.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["summary-sharing-status"].firstMatch.exists)
        let pdf = app.descendants(matching: .any)["visit-summary-pdf"].firstMatch
        XCTAssertGreaterThan(pdf.frame.height, app.frame.height / 2)
        capture("Dark largest text client summary PDF preview")
        sharingDetails.tap()
        XCTAssertTrue(app.navigationBars["Review Sharing"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["summary-sharing-status"].firstMatch.waitForExistence(timeout: 5))
        capture("Largest text sharing explanation in the scrollable review")
        if app.buttons["Close"].exists {
            app.buttons["Close"].tap()
        } else {
            app.navigationBars["Review Sharing"].buttons.firstMatch.tap()
        }
        XCTAssertTrue(app.navigationBars["Preview"].waitForExistence(timeout: 5))
        let shareReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: app.buttons["visit-summary-share"])
        XCTAssertEqual(XCTWaiter.wait(for: [shareReady], timeout: 10), .completed)
        app.buttons["visit-summary-share"].tap()
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["visit-summary-share"].isEnabled)
    }

    @MainActor
    private func openSummary(in app: XCUIApplication) {
        openVisit(in: app)
        let action = app.buttons["visit-summary-action"]
        reveal(action, in: app)
        action.tap()
        XCTAssertTrue(app.navigationBars["Visit Summary"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func chooseRecipient(_ name: String, in app: XCUIApplication) {
        let picker = app.buttons.matching(identifier: "visit-summary-recipient").firstMatch
        reveal(picker, in: app, upwards: true)
        let pickerValue = picker.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.5))
        let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        let selected = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", name, name)
        for attempt in 0..<2 {
            if !choice.exists || !choice.isHittable {
                if attempt == 0 { picker.press(forDuration: 0.1) }
                else { pickerValue.press(forDuration: 0.1) }
            }
            guard choice.waitForExistence(timeout: 3) else { continue }
            choice.press(forDuration: 0.1)
            let changed = XCTNSPredicateExpectation(predicate: selected, object: picker)
            if XCTWaiter.wait(for: [changed], timeout: 3) == .completed { return }
        }
        XCTFail("The recipient picker did not select \(name). \(app.debugDescription)")
    }

    @MainActor
    private func preview(in app: XCUIApplication) {
        if app.buttons["visit-summary-save"].exists { saveChoices(in: app) }
        let action = app.buttons["visit-summary-preview"]
        XCTAssertTrue(action.isHittable && action.isEnabled)
        action.tap()
        XCTAssertTrue(app.navigationBars["Preview"].waitForExistence(timeout: 5))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: app.buttons["visit-summary-share"])
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["visit-summary-pdf"].firstMatch.exists)
    }

    @MainActor
    private func saveChoices(in app: XCUIApplication) {
        let save = app.buttons["visit-summary-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        XCTAssertTrue(app.buttons["visit-summary-preview"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func openPhoto(_ position: Int, in app: XCUIApplication) {
        XCTAssertTrue(app.navigationBars["Photos"].waitForExistence(timeout: 5))
        let thumbnail = app.buttons["Photo \(position) of 3"]
        reveal(thumbnail, in: app)
        XCTAssertTrue(thumbnail.isHittable, app.debugDescription)
        thumbnail.tap()
        XCTAssertTrue(app.navigationBars["Milo · \(position) of 3"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["visit-summary-gallery-include"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func closePhotoGallery(in app: XCUIApplication) {
        app.buttons["Done"].tap()
        let backButton = back(in: app, title: "Photos")
        XCTAssertTrue(backButton.waitForExistence(timeout: 5))
        backButton.tap()
        XCTAssertTrue(app.navigationBars["Visit Summary"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func back(in app: XCUIApplication, title: String) -> XCUIElement {
        app.navigationBars[title].buttons.firstMatch
    }

    @MainActor
    private func setToggle(
        _ toggle: XCUIElement, in app: XCUIApplication, scrollIntoView: Bool = true, included: Bool = true
    ) {
        if scrollIntoView {
            reveal(toggle, in: app)
        } else {
            XCTAssertTrue(toggle.isHittable, app.debugDescription)
        }
        let value = included ? "1" : "0"
        if toggle.value as? String != value {
            XCTAssertTrue(toggle.wait(for: \.isEnabled, toEqual: true, timeout: 5))
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).press(forDuration: 0.1)
        }
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 3), .completed)
    }

    @MainActor
    private func includeBilling(in app: XCUIApplication) {
        let billing = app.switches["visit-summary-billing"]
        reveal(billing, in: app)
        XCTAssertEqual(billing.value as? String, "0")
        let nativeSwitch = billing.switches.firstMatch
        if nativeSwitch.exists {
            nativeSwitch.press(forDuration: 0.1)
        } else {
            billing.tap()
        }
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: billing)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 3), .completed)
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func launch(
        largestText: Bool = false, includesBilling: Bool = false, sharingFixture: String? = nil,
        singleClient: Bool = false, appearance: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "VisitSummary-\(UUID())"
        if singleClient { app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "visit-summary-single-client" }
        else { app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = includesBilling ? "visit-summary-billing" : "visit-summary" }
        app.launchEnvironment["FARRIERFLOW_UI_TEST_NOW"] = "2026-10-22T18:00:00Z"
        app.launchEnvironment["FARRIERFLOW_CLIENT_FIXTURE"] = sharingFixture
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = appearance
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        }
        app.launch()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        return app
    }

    @MainActor
    private func openVisit(in app: XCUIApplication, captureAppointment: Bool = false) {
        app.segmentedControls["schedule-status-tabs"].buttons["Completed"].tap()
        let row = app.buttons["appointment-row-North Field"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.press(forDuration: 0.1)
        let open = app.buttons["visit-view-action"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        if captureAppointment {
            XCTAssertTrue(app.buttons["appointment-delete-action"].isHittable)
            capture("Appointment toolbar")
        }
        open.press(forDuration: 0.1)
        if !app.navigationBars["Visit"].waitForExistence(timeout: 5),
           app.navigationBars["Appointment"].exists, open.exists {
            open.press(forDuration: 0.1)
        }
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, upwards: Bool = false) {
        var movesUp = upwards
        for attempt in 0..<16 {
            let top = app.navigationBars.allElementsBoundByIndex.map { $0.frame.maxY }.max() ?? 100
            if element.exists, element.isHittable, element.frame.midY > top + 8,
               element.frame.midY < app.frame.maxY - 65 { return }
            if element.exists { movesUp = element.frame.midY <= top + 8 }
            else if attempt == 8 { movesUp.toggle() }
            let form = app.collectionViews["visit-summary-form"].exists ? app.collectionViews["visit-summary-form"] : app.collectionViews.firstMatch
            if movesUp { form.swipeDown() } else { form.swipeUp() }
        }
    }
}
