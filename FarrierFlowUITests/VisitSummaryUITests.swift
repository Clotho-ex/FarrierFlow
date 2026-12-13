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
    func testThumbnailStackOpensGalleryAndPreviewStaysReachable() {
        let app = launch()
        defer { app.terminate() }
        openSummary(in: app)
        chooseRecipient("Alex Carter", in: app)
        let preview = app.navigationBars["Visit Summary"].buttons["visit-summary-preview"]
        XCTAssertTrue(preview.exists && preview.isHittable, "Preview belongs in the navigation toolbar")
        let stack = app.buttons["visit-summary-photo-stack-Milo"]
        reveal(stack, in: app)
        XCTAssertTrue(stack.exists)
        XCTAssertTrue((stack.value as? String ?? "").contains("3"))
        XCTAssertFalse(app.switches["visit-summary-photo-Milo-1"].exists)
        capture("Compact content selection with stacked photo thumbnails")
        stack.tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["visit-summary-gallery-include"].exists)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
        capture("Large photo gallery before explicit inclusion")
        XCTAssertEqual(app.switches["visit-summary-gallery-include"].value as? String, "0")
        app.swipeLeft()
        XCTAssertTrue(app.staticTexts["2 of 3"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.switches["visit-summary-gallery-include"].value as? String, "0")
        setToggle(app.switches["visit-summary-gallery-include"], in: app)
        back(in: app, title: "Milo").tap()
        XCTAssertTrue((app.buttons["visit-summary-photo-stack-Milo"].value as? String ?? "").contains("1 of 3"))
    }

    @MainActor
    func testClientNoteCopiesSurviveGalleryPreviewAndGuardDiscard() {
        let app = launch()
        defer { app.terminate() }
        openSummary(in: app)
        chooseRecipient("Alex Carter", in: app)
        let review = app.buttons.matching(identifier: "visit-summary-note-review-Milo").firstMatch
        reveal(review, in: app)
        review.tap()
        let editor = app.textViews["visit-summary-note-editor-Milo"]
        reveal(editor, in: app)
        editor.tap()
        editor.typeText("Client copy only.\n")
        app.buttons["visit-summary-keyboard-done"].tap()
        let edited = editor.value as? String
        XCTAssertTrue(edited?.contains("Client copy only") == true)
        setToggle(app.switches["visit-summary-notes-Milo"], in: app)
        let stack = app.buttons["visit-summary-photo-stack-Milo"]
        reveal(stack, in: app)
        stack.tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
        back(in: app, title: "Milo").tap()
        preview(in: app)
        back(in: app, title: "Preview").tap()
        back(in: app, title: "Visit Summary").tap()
        XCTAssertTrue(app.buttons["Keep Editing"].firstMatch.waitForExistence(timeout: 3))
        app.buttons["Keep Editing"].firstMatch.tap()
        reveal(editor, in: app)
        XCTAssertEqual(editor.value as? String, edited)
        capture("Editable summary copy with saved work notes untouched")
        let picker = app.buttons.matching(identifier: "visit-summary-recipient").firstMatch
        reveal(picker, in: app, upwards: true)
        picker.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Casey Morgan")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Keep Editing"].firstMatch.waitForExistence(timeout: 3))
        app.buttons["Keep Editing"].firstMatch.tap()
        XCTAssertTrue(picker.label.contains("Alex Carter") || (picker.value as? String ?? "").contains("Alex Carter"))
        back(in: app, title: "Visit Summary").tap()
        app.buttons["visit-summary-discard"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        let action = app.buttons["visit-summary-action"]
        reveal(action, in: app)
        action.tap()
        chooseRecipient("Alex Carter", in: app)
        reveal(review, in: app)
        review.tap()
        reveal(editor, in: app)
        XCTAssertFalse((editor.value as? String ?? "").contains("Client copy only"))
    }

    @MainActor
    func testSelectsApprovedContentPreviewsPDFAndCancelsManualSharing() {
        let app = launch()
        defer { app.terminate() }
        openSummary(in: app)
        XCTAssertFalse(app.buttons["visit-summary-preview"].isEnabled)
        chooseRecipient("Alex Carter", in: app)
        XCTAssertFalse(app.descendants(matching: .any)["visit-summary-service-Willow"].firstMatch.exists)
        XCTAssertFalse(app.switches["visit-summary-notes-Milo"].exists)
        XCTAssertFalse(app.switches["visit-summary-photo-Milo-1"].exists)
        capture("Visit summary choices with notes and photos excluded")
        let noteReview = app.buttons.matching(identifier: "visit-summary-note-review-Milo").firstMatch
        reveal(noteReview, in: app)
        noteReview.tap()
        let notes = app.switches["visit-summary-notes-Milo"]
        reveal(notes, in: app)
        XCTAssertEqual(notes.value as? String, "0")
        setToggle(notes, in: app)
        let photoReview = app.buttons.matching(identifier: "visit-summary-photo-stack-Milo").firstMatch
        reveal(photoReview, in: app)
        photoReview.tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
        let photo = app.switches["visit-summary-gallery-include"]
        reveal(photo, in: app)
        XCTAssertEqual(photo.value as? String, "0")
        setToggle(photo, in: app)
        back(in: app, title: "Milo").tap()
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
        XCTAssertFalse(app.buttons.matching(identifier: "visit-summary-note-review-Milo").firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(identifier: "visit-summary-photo-stack-Milo").firstMatch.exists)
        preview(in: app)
        capture("Separate client summary without another owners horses")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        openSummary(in: app)
        XCTAssertFalse(app.buttons["visit-summary-preview"].isEnabled, "Summary choices and sent state must not be persisted")
    }

    @MainActor
    func testManualHorseSelectionAtLargestTextInDarkMode() {
        let app = launch(largestText: true)
        defer { app.terminate() }
        openSummary(in: app)
        chooseRecipient("Someone Else", in: app)
        XCTAssertFalse(app.buttons["visit-summary-preview"].isEnabled)
        let horses = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Horses")).firstMatch
        reveal(horses, in: app)
        horses.tap()
        let horse = app.switches["visit-summary-horse-Milo"]
        reveal(horse, in: app)
        setToggle(horse, in: app)
        XCTAssertGreaterThan(horse.frame.height, 100, "This flow must actually render accessibility-sized text")
        capture("Largest text manual recipient and explicit horse selection")
        let noteReview = app.buttons.matching(identifier: "visit-summary-note-review-Milo").firstMatch
        reveal(noteReview, in: app)
        noteReview.tap()
        setToggle(app.switches["visit-summary-notes-Milo"], in: app)
        let photoReview = app.buttons.matching(identifier: "visit-summary-photo-stack-Milo").firstMatch
        reveal(photoReview, in: app)
        photoReview.tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
        let photo = app.switches["visit-summary-gallery-include"]
        setToggle(photo, in: app)
        XCTAssertLessThan(photo.frame.height, app.frame.height, "Photo selection must reflow into a readable row")
        capture("Largest text photo gallery with explicit inclusion")
        back(in: app, title: "Milo").tap()
        capture("Largest text approved notes and photo selection")
        preview(in: app)
        capture("Dark largest text client summary PDF preview")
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
        picker.tap()
        let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.press(forDuration: 0.1)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", name, name), object: picker)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
    }

    @MainActor
    private func preview(in app: XCUIApplication) {
        let action = app.buttons["visit-summary-preview"]
        XCTAssertTrue(action.isHittable && action.isEnabled)
        action.tap()
        XCTAssertTrue(app.navigationBars["Preview"].waitForExistence(timeout: 5))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: app.buttons["visit-summary-share"])
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["visit-summary-pdf"].firstMatch.exists)
    }

    @MainActor
    private func back(in app: XCUIApplication, title: String) -> XCUIElement {
        app.navigationBars[title].buttons.firstMatch
    }

    @MainActor
    private func setToggle(_ toggle: XCUIElement, in app: XCUIApplication) {
        reveal(toggle, in: app)
        if toggle.value as? String != "1" {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).press(forDuration: 0.1)
        }
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: toggle)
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
    private func launch(largestText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "VisitSummary-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "visit-summary"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_NOW"] = "2026-10-22T18:00:00Z"
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        }
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        return app
    }

    @MainActor
    private func openVisit(in app: XCUIApplication) {
        app.segmentedControls["schedule-status-tabs"].buttons["Completed"].tap()
        let row = app.buttons["appointment-row-North Field"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.press(forDuration: 0.1)
        let open = app.buttons["visit-view-action"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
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
