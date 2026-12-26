import XCTest

final class AppointmentMessageUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testSavedAppointmentZoneSurvivesRelaunchAndDrivesTheClientDraft() {
        let app = launch(singleClient: true)
        defer { app.terminate() }
        app.buttons["appointment-row-North Field"].tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
        app.buttons["appointment-edit-action"].tap()
        XCTAssertTrue(app.navigationBars["Edit Appointment"].waitForExistence(timeout: 3))
        app.buttons["appointment-time-zone"].tap()
        XCTAssertTrue(app.navigationBars["Time Zone"].waitForExistence(timeout: 3), app.debugDescription)
        let search = app.searchFields.firstMatch
        if !search.waitForExistence(timeout: 2) { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 3), app.debugDescription)
        search.tap(); search.typeText("New York")
        app.buttons["America/New York"].tap()
        XCTAssertTrue(app.navigationBars["Edit Appointment"].waitForExistence(timeout: 3))
        app.navigationBars["Edit Appointment"].buttons["Save"].tap()
        openMessage(in: app, opensAppointment: false)
        let editor = app.textViews["appointment-message-body"]
        reveal(editor, in: app)
        XCTAssertTrue((editor.value as? String ?? "").contains("EDT"))
        capture("Saved barn time zone in client draft")
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        app.selectFarrierFlowTab("Schedule")
        openMessage(in: app)
        reveal(editor, in: app)
        XCTAssertTrue((editor.value as? String ?? "").contains("EDT"))
    }

    @MainActor
    func testSingleClientOpensWithReadyDraftAndAutomaticallyUpdatesTheTemplate() {
        let app = launch(singleClient: true)
        defer { app.terminate() }
        openMessage(in: app)
        let editor = app.textViews["appointment-message-body"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["appointment-message-generate"].exists)
        let draft = editor.value as? String ?? ""
        XCTAssertTrue(draft.contains("Alex Carter") && draft.contains("Milo") && draft.contains("Willow"), draft)
        chooseKind("Get Horses Ready", in: app)
        reveal(editor, in: app)
        XCTAssertTrue((editor.value as? String ?? "").contains("Please have"))
        XCTAssertFalse(app.buttons["appointment-message-generate"].exists)
        capture("Ready-to-review single-client message")
    }

    @MainActor
    func testMessageUsesPushedNavigationAndConciseLabels() {
        let app = launch()
        defer { app.terminate() }
        let baselineRow = app.buttons["appointment-row-North Field"]
        XCTAssertTrue(baselineRow.waitForExistence(timeout: 5))
        baselineRow.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        let parentAcceptsEdgeSwipe = app.navigationBars["Schedule"].waitForExistence(timeout: 3)
        if !parentAcceptsEdgeSwipe {
            app.navigationBars["Appointment"].buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        }
        openMessage(in: app)
        let navigation = app.navigationBars.firstMatch
        XCTAssertTrue(nativeMessageBack(in: app).exists, "Message preparation must use the appointment's navigation stack")
        XCTAssertFalse(navigation.buttons["Cancel"].exists)
        let recipient = app.buttons.matching(identifier: "appointment-message-recipient").firstMatch
        XCTAssertTrue(recipient.label.contains("To"))
        chooseRecipient("Alex Carter", in: app)
        generate(in: app)
        let editor = app.textViews["appointment-message-body"]
        reveal(editor, in: app)
        XCTAssertFalse(app.descendants(matching: .any)["appointment-message-preview-recipient"].firstMatch.exists)
        XCTAssertFalse(app.collectionViews["appointment-message-form"].staticTexts["Draft"].exists)
        capture("Pushed message screen without duplicate draft labels")
        nativeMessageBack(in: app).tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        openMessage(in: app, opensAppointment: false)
        chooseRecipient("Alex Carter", in: app)
        generate(in: app)
        reveal(editor, in: app)
        editor.tap()
        editor.typeText(" protected navigation edit")
        app.buttons["appointment-message-keyboard-done"].tap()
        let edited = editor.value as? String
        XCTAssertTrue(edited?.contains("protected navigation edit") == true)
        for startX in [0.01, 0.3] {
            app.coordinate(withNormalizedOffset: CGVector(dx: startX, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
            XCTAssertTrue(app.navigationBars["Message Client"].exists)
        }
        let back = nativeMessageBack(in: app)
        back.press(forDuration: 1)
        XCTAssertFalse(app.buttons["Schedule"].exists, "Back history must not bypass unsaved-edit protection")
        let discardAlert = app.alerts["Discard Message Draft?"]
        if !discardAlert.waitForExistence(timeout: 2) { back.tap() }
        XCTAssertTrue(discardAlert.waitForExistence(timeout: 3))
        discardAlert.buttons["Cancel"].firstMatch.tap()
        reveal(editor, in: app)
        XCTAssertEqual(editor.value as? String, edited)
        capture("Native back preserves unsaved message edits")
        nativeMessageBack(in: app).tap()
        app.buttons["appointment-message-discard"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertEqual(app.navigationBars["Schedule"].waitForExistence(timeout: 3), parentAcceptsEdgeSwipe,
                       "Leaving an edited message must preserve the parent's original swipe behavior")
        if !parentAcceptsEdgeSwipe {
            app.navigationBars["Appointment"].buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        }
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 3))
    }

    @MainActor
    func testExplicitTextAndEmailChoicesBelowTheDraft() {
        let app = launch()
        defer { app.terminate() }
        openMessage(in: app)
        chooseRecipient("Alex Carter", in: app)
        generate(in: app)
        let text = app.buttons["appointment-message-sms"]
        reveal(text, in: app)
        XCTAssertTrue(text.exists && text.isEnabled, app.debugDescription)
        let email = app.buttons["appointment-message-email"]
        reveal(email, in: app)
        XCTAssertTrue(email.exists && email.isEnabled, app.debugDescription)
        capture("Explicit text and email delivery choices")
        let editor = app.textViews["appointment-message-body"]
        reveal(editor, in: app)
        editor.tap()
        editor.typeText(" keep my delivery edit")
        app.buttons["appointment-message-keyboard-done"].tap()
        let reviewed = editor.value as? String
        XCTAssertTrue(reviewed?.contains("keep my delivery edit") == true)
        reveal(text, in: app)
        text.tap()
        let unavailableText = app.alerts["Messages Unavailable"]
        XCTAssertTrue(unavailableText.waitForExistence(timeout: 5), app.debugDescription)
        unavailableText.buttons["OK"].tap()
        reveal(email, in: app)
        email.tap()
        let unavailableEmail = app.alerts["Email Unavailable"]
        if unavailableEmail.waitForExistence(timeout: 5) {
            capture("Email unavailable keeps the edited draft")
            unavailableEmail.buttons["OK"].tap()
        } else {
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5), "Expected the default email app to open")
            app.activate()
        }
        reveal(editor, in: app)
        XCTAssertEqual(editor.value as? String, reviewed)
        let share = app.buttons["appointment-message-share"]
        reveal(share, in: app)
        share.tap()
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        nativeMessageBack(in: app).tap()
        let discardAlert = app.alerts["Discard Message Draft?"]
        XCTAssertTrue(discardAlert.waitForExistence(timeout: 3))
        discardAlert.buttons["Cancel"].firstMatch.tap()
        reveal(editor, in: app)
        XCTAssertEqual(editor.value as? String, reviewed)
    }

    @MainActor
    func testSecondaryDetailsStayCollapsedUntilRequested() {
        let app = launch()
        defer { app.terminate() }
        openMessage(in: app)
        chooseRecipient("Alex Carter", in: app)
        let form = app.collectionViews["appointment-message-form"]
        XCTAssertFalse(form.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Phone")).firstMatch.exists)
        XCTAssertFalse(app.switches["appointment-message-horse-Milo"].exists)
        XCTAssertFalse(app.switches["Include Address"].exists)
        capture("Compact message setup with secondary choices collapsed")
        generate(in: app)
        assertNoRepeatedRecipient(in: app)
        XCTAssertFalse(app.descendants(matching: .any)["appointment-message-preview-horses"].firstMatch.exists)
        capture("Compact draft with details collapsed")
        XCTAssertFalse(app.buttons["appointment-message-preview-details"].exists)
        let sms = app.buttons["appointment-message-sms"]
        reveal(sms, in: app)
        XCTAssertTrue(sms.label.contains("Alex Carter") && sms.label.contains("+15550101001"))
        let email = app.buttons["appointment-message-email"]
        reveal(email, in: app)
        XCTAssertTrue(email.label.contains("alex@example.test"))

    }

    @MainActor
    func testWritingToolbarAndSwipeDismissKeepTheDraft() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Requires the rich-text editor on iOS 26 or later.") }
        let app = launch(singleClient: true)
        defer { app.terminate() }
        openMessage(in: app)
        let draft = app.textViews["appointment-message-body"]
        reveal(draft, in: app)
        let bold = app.buttons["appointment-message-format-bold"].firstMatch
        XCTAssertFalse(bold.exists)

        draft.tap()
        XCTAssertTrue(bold.waitForExistence(timeout: 5), app.debugDescription)
        for control in ["format-bold", "format-italic", "format-underline", "format-bullets", "format-numbers", "keyboard-done"] {
            XCTAssertTrue(app.buttons["appointment-message-\(control)"].firstMatch.isHittable, control)
        }
        let keyboard = app.keyboards.firstMatch
        let softwareKeyboardWasVisible = keyboard.exists && keyboard.frame.minY < app.frame.maxY
        app.buttons["appointment-message-format-bullets"].firstMatch.tap()
        XCTAssertTrue(bold.isHittable)
        if softwareKeyboardWasVisible { XCTAssertTrue(keyboard.frame.minY < app.frame.maxY) }
        let formatted = draft.value as? String ?? ""
        XCTAssertTrue(formatted.contains("• "))
        capture("Message keyboard formatting controls")

        let dragStart = draft.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.25))
        let dragEnd = dragStart.withOffset(CGVector(dx: 0, dy: 170))
        dragStart.press(forDuration: 0.05, thenDragTo: dragEnd)
        XCTAssertTrue(bold.waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(!keyboard.exists || keyboard.frame.minY >= app.frame.maxY)
        XCTAssertEqual(draft.value as? String, formatted)
        capture("Message draft after swipe down")
    }

    @MainActor
    func testMessageFormattingButtonsAndReturnContinueLists() throws {
        guard #available(iOS 26, *) else { throw XCTSkip("Requires the rich-text editor on iOS 26 or later.") }
        let app = launch(singleClient: true)
        defer { app.terminate() }
        openMessage(in: app)
        let draft = app.textViews["appointment-message-body"]
        reveal(draft, in: app)
        capture("Structured appointment reminder")
        draft.tap()
        let italic = app.buttons["appointment-message-format-italic"].firstMatch
        XCTAssertTrue(italic.waitForExistence(timeout: 5))
        italic.tap()
        XCTAssertTrue(italic.isSelected)
        draft.typeText("Italic sample")
        capture("Italic text and highlighted format button")
        italic.tap()
        XCTAssertFalse(italic.isSelected)
        for identifier in ["bold", "underline"] {
            let control = app.buttons["appointment-message-format-\(identifier)"].firstMatch
            let wasSelected = control.isSelected
            control.tap()
            XCTAssertNotEqual(control.isSelected, wasSelected)
            control.tap()
            XCTAssertEqual(control.isSelected, wasSelected)
        }

        draft.typeText("\n")
        let bullets = app.buttons["appointment-message-format-bullets"].firstMatch
        bullets.tap()
        XCTAssertTrue(bullets.isSelected)
        draft.typeText("Check boots")
        draft.typeText("\n")
        draft.typeText("Open gate")
        XCTAssertTrue((draft.value as? String ?? "").contains("• Check boots\n• Open gate"), draft.debugDescription)
        XCTAssertTrue(bullets.isSelected)

        draft.typeText("\n")
        let numbering = app.buttons["appointment-message-format-numbers"].firstMatch
        numbering.tap()
        XCTAssertTrue(numbering.isSelected)
        XCTAssertFalse(bullets.isSelected)
        draft.typeText("Bring apron")
        draft.typeText("\n")
        draft.typeText("Bring tools")
        XCTAssertTrue((draft.value as? String ?? "").contains("1. Bring apron\n2. Bring tools"), draft.debugDescription)
        capture("Message list continuation and active numbered button")
    }

    @MainActor
    func testAppointmentOpensEditableMessageDraft() {
        let app = launch()
        defer { app.terminate() }
        openMessage(in: app)
        let share = app.buttons["appointment-message-share"]
        XCTAssertFalse(share.exists)
        chooseRecipient("Alex Carter", in: app)
        let horses = app.buttons.matching(identifier: "appointment-message-horses").firstMatch
        reveal(horses, in: app)
        horses.tap()
        XCTAssertTrue(app.switches["appointment-message-horse-Milo"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.switches["appointment-message-horse-Willow"].exists)
        generate(in: app)
        assertNoRepeatedRecipient(in: app)
        let editor = app.textViews["appointment-message-body"]
        reveal(editor, in: app)
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let text = editor.value as? String ?? ""
        XCTAssertTrue(text.contains("Alex Carter") && text.contains("Milo") && text.contains("Peanut"), text)
        for excluded in ["Willow", "Casey Morgan", "SAFETY_SECRET", "CLIENT_SECRET", "ARRIVAL_NOTE", "APPOINTMENT_NOTE"] {
            XCTAssertFalse(text.contains(excluded), text)
        }
        capture("Confirmation draft with explicit recipient and private notes excluded")
        reveal(share, in: app)
        capture("Grouped labelled sharing actions below the preview")
        share.tap()
        let copy = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Copy")).firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 5), app.debugDescription)
        capture("Native share sheet for manual sending")
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 3), app.debugDescription)
        close.press(forDuration: 0.1)
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        XCTAssertEqual(editor.value as? String, text)
        nativeMessageBack(in: app).tap()
        XCTAssertTrue(app.navigationBars["Message Client"].waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.homeNavigationBar.waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        app.buttons["appointment-row-North Field"].tap()
        XCTAssertTrue(app.buttons["visit-start-action"].waitForExistence(timeout: 5))
        openMessage(in: app, opensAppointment: false)
        XCTAssertFalse(share.exists, "Drafting/sharing must not mutate the appointment or persist a sent state")
    }

    @MainActor
    func testEditedDraftNeedsExplicitReplacementAndRecipientChangeResetsNotes() {
        let app = launch()
        defer { app.terminate() }
        openMessage(in: app)
        chooseRecipient("Alex Carter", in: app)
        generate(in: app)
        let editor = app.textViews["appointment-message-body"]
        reveal(editor, in: app)
        editor.tap()
        editor.typeText(" custom draft note")
        XCTAssertTrue((editor.value as? String ?? "").contains("custom draft note"))
        app.buttons["appointment-message-keyboard-done"].tap()
        chooseKind("Get Horses Ready", in: app)
        reveal(app.buttons["appointment-message-share"], in: app)
        XCTAssertFalse(app.buttons["appointment-message-share"].isEnabled)
        XCTAssertFalse(app.buttons["appointment-message-sms"].isEnabled)
        XCTAssertFalse(app.buttons["appointment-message-email"].isEnabled)
        openOptions(in: app)
        reviewNotes("appointment-message-arrival", in: app, upwards: true)
        let arrival = app.switches["appointment-message-arrival-notes"]
        setToggle(arrival, on: true, in: app)
        reviewNotes("appointment-message-appointment", in: app, upwards: true)
        setToggle(app.switches["appointment-message-appointment-notes"], on: true, in: app)
        generate(in: app)
        let confirmation = app.alerts["Replace Edited Draft?"]
        let cancel = confirmation.buttons["Cancel"]
        let replace = confirmation.buttons.matching(identifier: "appointment-message-replace").firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        XCTAssertTrue(replace.isHittable)
        XCTAssertEqual(cancel.frame.midY, replace.frame.midY, accuracy: 1)
        cancel.tap()
        reveal(editor, in: app)
        XCTAssertTrue((editor.value as? String ?? "").contains("custom draft note"))
        generate(in: app)
        replace.tap()
        reveal(editor, in: app)
        let prepared = editor.value as? String ?? ""
        XCTAssertFalse(prepared.contains("custom draft note"), prepared)
        XCTAssertTrue(prepared.contains("Please have the horses below ready")
            && prepared.contains("Horses: Milo and Peanut"), prepared)
        XCTAssertTrue(prepared.contains("ARRIVAL_NOTE") && prepared.contains("APPOINTMENT_NOTE"), prepared)
        chooseRecipient("Casey Morgan", in: app)
        XCTAssertFalse(app.descendants(matching: .any)["appointment-message-preview-recipient"].firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["appointment-message-preview-stale"].firstMatch.exists)
        reveal(app.buttons["appointment-message-share"], in: app)
        XCTAssertTrue(app.buttons["appointment-message-share"].isEnabled)
        capture("Recipient changes update an unedited draft automatically")
        generate(in: app)
        reveal(editor, in: app)
        let changed = editor.value as? String ?? ""
        XCTAssertTrue(changed.contains("Willow") && changed.contains("Casey Morgan"), changed)
        XCTAssertFalse(changed.contains("Alex Carter") || changed.contains("ARRIVAL_NOTE") || changed.contains("APPOINTMENT_NOTE"), changed)
        editor.tap()
        editor.typeText(" preserve this edit")
        app.buttons["appointment-message-keyboard-done"].tap()
        nativeMessageBack(in: app).tap()
        XCTAssertTrue(app.buttons["appointment-message-discard"].firstMatch.waitForExistence(timeout: 3))
        app.alerts["Discard Message Draft?"].buttons["Cancel"].firstMatch.tap()
        reveal(editor, in: app)
        XCTAssertTrue((editor.value as? String ?? "").contains("preserve this edit"))
        nativeMessageBack(in: app).tap()
        app.buttons.matching(identifier: "appointment-message-discard").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Message Client"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testRunningLateForSomeoneElseAtLargestTextInDarkMode() {
        let app = launch(largestText: true)
        defer { app.terminate() }
        openMessage(in: app)
        chooseRecipient("Someone Else", in: app)
        let willow = app.switches["appointment-message-horse-Willow"]
        reveal(willow, in: app)
        setToggle(willow, on: true, in: app)
        chooseKind("Running Late", in: app)
        let fifteen = app.buttons["appointment-message-arrive-15"]
        reveal(fifteen, in: app)
        fifteen.tap()
        let guidance = app.staticTexts["appointment-message-arrival-guidance"]
        reveal(guidance, in: app)
        XCTAssertTrue(guidance.exists)
        reveal(app.buttons["appointment-message-generate"], in: app)
        XCTAssertFalse(app.buttons["appointment-message-generate"].isEnabled)
        capture("Largest text invalid quick arrival guidance")
        let sixty = app.buttons["appointment-message-arrive-60"]
        reveal(sixty, in: app, upwards: true)
        sixty.tap()
        let arrival = app.descendants(matching: .any)["appointment-message-arrival"].firstMatch
        reveal(arrival, in: app)
        XCTAssertTrue(arrival.exists)
        let arrivalRow = app.collectionViews["appointment-message-form"].cells
            .containing(.datePicker, identifier: "appointment-message-arrival").firstMatch
        XCTAssertTrue(arrivalRow.exists)
        XCTAssertLessThan(arrivalRow.frame.height, app.frame.height / 2,
                          "The arrival label and controls must reflow without a narrow, vertical label column")
        capture("Dark largest text running-late controls")
        generate(in: app)
        assertNoRepeatedRecipient(in: app)
        capture("Largest text original draft context")
        let editor = app.textViews["appointment-message-body"]
        reveal(editor, in: app)
        let text = editor.value as? String ?? ""
        XCTAssertTrue(text.contains("Running late") && text.contains("ETA:") && text.contains("Willow"), text)
        XCTAssertFalse(text.contains("Milo") || text.contains("Casey Morgan") || text.contains("SAFETY_SECRET"), text)
        reveal(app.buttons["appointment-message-share"], in: app)
        XCTAssertTrue(app.buttons["appointment-message-share"].isEnabled)
        capture("Dark largest text editable message preview")
    }

    @MainActor
    func testQuickArrivalChoicesAtDefaultText() {
        let app = launch()
        defer { app.terminate() }
        openMessage(in: app)
        chooseRecipient("Alex Carter", in: app)
        chooseKind("Running Late", in: app)
        let sixty = app.buttons["appointment-message-arrive-60"]
        reveal(sixty, in: app)
        for minutes in [15, 30, 60] {
            XCTAssertTrue(app.buttons["appointment-message-arrive-\(minutes)"].isHittable)
        }
        sixty.tap()
        capture("Compact current-time arrival shortcuts at default text")
        generate(in: app)
        assertNoRepeatedRecipient(in: app)
        let editor = app.textViews["appointment-message-body"]
        reveal(editor, in: app)
        XCTAssertTrue((editor.value as? String ?? "").contains("ETA:"))
        let share = app.buttons["appointment-message-share"]
        reveal(share, in: app)
        XCTAssertTrue(share.isEnabled)
    }

    @MainActor
    func testNotesCanBeReviewedBeforeInclusion() {
        let app = launch()
        defer { app.terminate() }
        openMessage(in: app)
        chooseRecipient("Alex Carter", in: app)
        openOptions(in: app)
        reviewNotes("appointment-message-arrival", in: app)
        let include = app.switches["appointment-message-arrival-notes"]
        XCTAssertTrue(include.waitForExistence(timeout: 3))
        XCTAssertEqual(include.value as? String, "0")
        XCTAssertTrue(app.collectionViews["appointment-message-form"].staticTexts["ARRIVAL_NOTE"].firstMatch.exists)
        capture("Reading arrival notes without including them")
        generate(in: app)
        let editor = app.textViews["appointment-message-body"]
        reveal(editor, in: app)
        XCTAssertFalse((editor.value as? String ?? "").contains("ARRIVAL_NOTE"))
    }

    @MainActor
    private func launch(largestText: Bool = false, singleClient: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "AppointmentMessages-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = singleClient ? "appointment-messages-single-client" : "appointment-messages"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_NOW"] = "2026-10-22T18:00:00Z"
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        }
        app.launch()
        XCTAssertTrue(app.homeNavigationBar.waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Schedule")
        return app
    }

    @MainActor
    private func nativeMessageBack(in app: XCUIApplication) -> XCUIElement {
        let bar = app.navigationBars["Message Client"]
        let identifiedBack = bar.buttons["BackButton"]
        return identifiedBack.exists ? identifiedBack : bar.buttons["Appointment"]
    }

    @MainActor
    private func openMessage(in app: XCUIApplication, opensAppointment: Bool = true) {
        if opensAppointment {
            let row = app.buttons["appointment-row-North Field"]
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            for _ in 0..<2 {
                if app.navigationBars["Appointment"].exists { break }
                row.press(forDuration: 0.1)
                if app.navigationBars["Appointment"].waitForExistence(timeout: 3) { break }
            }
            XCTAssertTrue(app.navigationBars["Appointment"].exists, app.debugDescription)
        }
        let action = app.buttons["appointment-message-action"]
        reveal(action, in: app)
        action.tap()
        XCTAssertTrue(app.navigationBars["Message Client"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func chooseRecipient(_ name: String, in app: XCUIApplication) {
        let picker = app.buttons.matching(identifier: "appointment-message-recipient").firstMatch
        reveal(picker, in: app, upwards: true)
        picker.tap()
        let option = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.press(forDuration: 0.1)
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", name, name), object: picker)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed, "Recipient selection must finish before drafting")
    }

    @MainActor
    private func openOptions(in app: XCUIApplication) {
        let options = app.buttons.matching(identifier: "appointment-message-options").firstMatch
        reveal(options, in: app)
        options.tap()
    }

    @MainActor
    private func reviewNotes(_ identifier: String, in app: XCUIApplication, upwards: Bool = false) {
        let toggle = app.switches["\(identifier)-notes"]
        if toggle.exists { reveal(toggle, in: app, upwards: upwards); return }
        let review = app.buttons.matching(identifier: "\(identifier)-review").firstMatch
        reveal(review, in: app, upwards: upwards)
        review.tap()
        reveal(toggle, in: app)
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
    }

    @MainActor
    private func assertNoRepeatedRecipient(in app: XCUIApplication) {
        let editor = app.textViews["appointment-message-body"]
        reveal(editor, in: app)
        XCTAssertTrue(editor.exists)
        XCTAssertFalse(app.descendants(matching: .any)["appointment-message-preview-recipient"].firstMatch.exists)
    }

    @MainActor
    private func assertPreviewRecipient(_ name: String, in app: XCUIApplication) {
        let summary = app.descendants(matching: .any).matching(identifier: "appointment-message-preview-recipient").firstMatch
        reveal(summary, in: app)
        let labels = ([summary.label] + summary.descendants(matching: .staticText).allElementsBoundByIndex.map(\.label)).joined(separator: " ")
        XCTAssertTrue(labels.contains(name), labels)
    }

    @MainActor
    private func chooseKind(_ kind: String, in app: XCUIApplication) {
        let picker = app.buttons.matching(identifier: "appointment-message-kind").firstMatch
        reveal(picker, in: app, upwards: true)
        picker.tap()
        app.buttons[kind].firstMatch.tap()
    }

    @MainActor
    private func generate(in app: XCUIApplication) {
        let action = app.buttons["appointment-message-generate"]
        if action.exists {
            reveal(action, in: app)
            XCTAssertTrue(action.isEnabled, app.debugDescription)
            action.tap()
        } else {
            XCTAssertTrue(app.textViews["appointment-message-body"].waitForExistence(timeout: 3), app.debugDescription)
        }
    }

    @MainActor
    private func setToggle(_ toggle: XCUIElement, on: Bool, in app: XCUIApplication) {
        reveal(toggle, in: app)
        let value = on ? "1" : "0"
        for _ in 0..<2 {
            if toggle.value as? String == value { return }
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).press(forDuration: 0.1)
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: toggle)
            if XCTWaiter.wait(for: [changed], timeout: 2) == .completed { return }
        }
        XCTFail("Expected switch value \(value): \(toggle); \(app.debugDescription)")
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication, upwards: Bool = false) {
        var movesUp = upwards
        for attempt in 0..<18 {
            let top = app.navigationBars.allElementsBoundByIndex.map { $0.frame.maxY }.max() ?? 100
            if element.exists, element.isHittable, element.frame.midY > top + 8,
               element.frame.midY < app.frame.maxY - 65 { return }
            let surface = app.collectionViews["appointment-message-form"].exists
                ? app.collectionViews["appointment-message-form"] : app.collectionViews.firstMatch
            if element.exists {
                movesUp = element.frame.midY <= top + 8
            } else {
                let bar = surface.otherElements.matching(NSPredicate(format: "label BEGINSWITH %@", "Vertical scroll bar")).firstMatch
                if bar.exists, let value = bar.value as? String,
                   let percent = Double(value.replacingOccurrences(of: "%", with: "")) {
                    if percent >= 100 { movesUp = true }
                    else if percent <= 0 { movesUp = false }
                } else if attempt == 9 {
                    movesUp.toggle()
                }
            }
            surface.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: movesUp ? 0.25 : 0.8))
                .press(forDuration: 0.05, thenDragTo: surface.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.02, dy: movesUp ? 0.8 : 0.25)))
        }
        capture("Message control reveal failure")
        XCTFail("Expected visible control: \(element); \(app.debugDescription)")
    }

    @MainActor
    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
