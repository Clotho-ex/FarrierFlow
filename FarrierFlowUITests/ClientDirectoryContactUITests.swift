import XCTest

final class ClientDirectoryContactUITests: XCTestCase {
    private let longName = "Alexandria Montgomery-Wellington and Family"
    private let longEmail = "alexandria.montgomery.wellington.appointments@northfield.example"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCancelAfterAnEditCanKeepEditingOrDiscardTheDraft() {
        let app = launch()
        defer { app.terminate() }
        app.buttons["client-row-Jeremy Clarkson"].tap()
        XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].waitForExistence(timeout: 3))

        app.buttons["client-edit-action"].tap()
        let editor = app.navigationBars["Edit Client"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        let name = app.textFields["client-name-field"]
        name.tap()
        name.typeText(" Temporary")
        let draftName = name.value as? String
        XCTAssertTrue(draftName?.contains("Temporary") == true)

        let cancel = editor.buttons["Cancel"]
        let confirmation = app.alerts["Discard Unsaved Changes?"]
        cancel.press(forDuration: 0.1)
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        confirmation.buttons["Cancel"].firstMatch.press(forDuration: 0.1)
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, draftName)

        cancel.press(forDuration: 0.1)
        let discard = confirmation.buttons["Discard"].firstMatch
        if !discard.waitForExistence(timeout: 3), cancel.isHittable {
            cancel.press(forDuration: 0.1)
        }
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.press(forDuration: 0.1)
        XCTAssertTrue(editor.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].exists)

        let edit = app.buttons["client-edit-action"]
        edit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1)
        if !editor.waitForExistence(timeout: 3), edit.isHittable {
            edit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1)
        }
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Jeremy Clarkson")
        cancel.press(forDuration: 0.1)
        XCTAssertTrue(editor.waitForNonExistence(timeout: 3))
        XCTAssertFalse(confirmation.exists)
    }

    @MainActor
    func testQuickCallIsIndependentAndDetailContactActionsOpenTheCorrectDestination() {
        let app = launch()
        defer { app.terminate() }
        let row = app.buttons["client-row-Jeremy Clarkson"]
        let call = app.buttons["client-call-Jeremy Clarkson"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("2 horses"))
        XCTAssertFalse(row.label.contains("555-0124"))
        XCTAssertEqual(call.label, "Call Jeremy Clarkson")
        XCTAssertGreaterThanOrEqual(call.frame.width, 43.99)
        XCTAssertGreaterThanOrEqual(call.frame.height, 43.99)
        capture(app, "Clients — Light")

        // Capture OpenURLAction in the isolated fixture; never contact a real recipient.
        call.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        assertDispatch("tel:+19285550124", count: 1, in: app)
        XCTAssertFalse(app.buttons["client-email-Jeremy Clarkson"].exists)
        XCTAssertTrue(app.navigationBars["Clients"].exists)
        XCTAssertFalse(app.navigationBars["Jeremy Clarkson"].exists)
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].waitForExistence(timeout: 3))
        app.navigationBars.buttons["Clients"].tap()
        // Blank space beside the labels belongs to navigation, not quick calling.
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].waitForExistence(timeout: 3))
        assertDispatch("tel:+19285550124", count: 1, in: app)
        XCTAssertTrue(app.staticTexts["Contact"].exists)
        XCTAssertFalse(app.staticTexts["Profile"].exists)
        XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].exists)
        let phone = element("client-phone-information", in: app)
        XCTAssertEqual(phone.label, "Call Jeremy Clarkson")
        XCTAssertFalse(app.staticTexts["+1 928-555-0124"].exists)
        XCTAssertGreaterThanOrEqual(phone.frame.height, 43.99)
        phone.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        let email = element("client-email-information", in: app)
        XCTAssertEqual(email.label, "Email Jeremy Clarkson")
        XCTAssertFalse(app.staticTexts["jeremy@example.com"].exists)
        XCTAssertEqual(phone.frame.width, email.frame.width, accuracy: 1)
        XCTAssertEqual(phone.frame.midY, email.frame.midY, accuracy: 1)
        assertDispatch("tel:+19285550124", count: 2, in: app)
        XCTAssertEqual(phone.elementType, .button)
        XCTAssertNotEqual(phone.elementType, .link)
        XCTAssertEqual(email.elementType, .button)
        XCTAssertNotEqual(email.elementType, .link)
        email.tap()
        assertDispatch("mailto:jeremy@example.com", count: 3, in: app)
        XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].exists)
        let notes = element("client-notes", in: app)
        XCTAssertTrue(notes.label.contains("Likes beer."))
        XCTAssertTrue(notes.label.contains("Call before arrival"))
        XCTAssertTrue(notes.label.contains("\n\n"))
        let horse = app.buttons["horse-row-Burger"]
        reveal(horse, in: app)
        XCTAssertTrue(horse.label.contains("Diddly Squat Farm"))
        horse.tap()
        XCTAssertTrue(app.navigationBars["Burger"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.firstMatch.tap()
        reveal(app.buttons["Add Horse"], in: app)
        app.buttons["Add Horse"].tap()
        XCTAssertTrue(app.navigationBars["New Horse"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons["horse-client-picker"].value as? String, "Jeremy Clarkson")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testClientDetailHierarchyInLightAndDarkMode() {
        for dark in [false, true] {
            let app = launch(dark: dark)
            app.buttons["client-row-Jeremy Clarkson"].tap()
            XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].waitForExistence(timeout: 3))
            XCTAssertTrue(app.staticTexts["Contact"].exists)
            XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].exists)
            let phone = element("client-phone-information", in: app)
            XCTAssertEqual(phone.label, "Call Jeremy Clarkson")
            XCTAssertEqual(element("client-email-information", in: app).label, "Email Jeremy Clarkson")
            XCTAssertTrue(element("client-notes", in: app).label.contains("Likes beer."))
            capture(app, "Client — \(dark ? "Dark" : "Light"), standard text")
            reveal(app.buttons["horse-row-Burger"], in: app)
            XCTAssertTrue(app.buttons["horse-row-Burger"].label.contains("Diddly Squat Farm"))
            capture(app, "Client — \(dark ? "Dark" : "Light"), notes and horses")
            app.terminate()
        }
    }

    @MainActor
    func testHiddenPhoneAndHorseSearchAndMissingContactStates() {
        let app = launch()
        defer { app.terminate() }
        let jeremy = app.buttons["client-row-Jeremy Clarkson"]
        XCTAssertTrue(jeremy.waitForExistence(timeout: 3))
        let names = [longName, "Jeremy Clarkson", "Morgan Reed", "Nora Wells"]
        let rows = names.map { app.buttons["client-row-\($0)"] }
        XCTAssertEqual(rows.map { $0.frame.minY }, rows.map { $0.frame.minY }.sorted())
        XCTAssertTrue(app.buttons["client-row-Morgan Reed"].label.contains("1 horse"))
        XCTAssertFalse(app.buttons["client-call-Morgan Reed"].exists)
        XCTAssertFalse(app.buttons["client-call-Nora Wells"].exists)
        XCTAssertFalse(app.buttons["client-email-Morgan Reed"].exists)
        XCTAssertFalse(app.buttons["client-email-Nora Wells"].exists)
        search("9285550124", in: app)
        XCTAssertTrue(jeremy.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["client-row-Morgan Reed"].exists)
        search("Burger", in: app)
        XCTAssertTrue(jeremy.waitForExistence(timeout: 3))
        search("Nobody here", in: app)
        XCTAssertFalse(jeremy.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "No Results")).firstMatch.exists)
        search("Morgan", in: app)
        app.buttons["client-row-Morgan Reed"].tap()
        XCTAssertTrue(app.buttons["Add Contact Details"].waitForExistence(timeout: 3))
        XCTAssertFalse(element("client-notes", in: app).exists)
        XCTAssertFalse(element("client-phone-information", in: app).exists)
        app.buttons["Add Contact Details"].tap()
        let emailField = app.textFields["client-email-field"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 3))
        emailField.tap()
        emailField.typeText("morgan@example.com")
        app.buttons["client-keyboard-done"].tap()
        app.navigationBars["Edit Client"].buttons["Save"].tap()
        let emailOnly = app.buttons["client-email-information"]
        XCTAssertTrue(emailOnly.waitForExistence(timeout: 3))
        XCTAssertTrue(emailOnly.isEnabled)
        let unavailableCall = app.buttons["client-phone-information"]
        XCTAssertTrue(unavailableCall.exists)
        XCTAssertFalse(unavailableCall.isEnabled)
        emailOnly.tap()
        assertDispatch("mailto:morgan@example.com", count: 1, in: app)
        app.navigationBars.buttons["Clients"].tap()
        search("Nora", in: app)
        app.buttons["client-row-Nora Wells"].tap()
        XCTAssertTrue(app.buttons["Add Contact Details"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Ask at the barn"].exists)
        XCTAssertFalse(app.buttons["client-phone-information"].exists)
        XCTAssertEqual(app.links.count, 0)
        assertDispatch("mailto:morgan@example.com", count: 1, in: app)
    }

    @MainActor
    func testLongContactAndMultilineNotesAtLargestTextInDarkMode() {
        let app = launch(largestText: true)
        defer { app.terminate() }
        let row = app.buttons["client-row-\(longName)"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(row.label.contains(longName))
        XCTAssertTrue(row.label.contains("0 horses"))
        let call = app.buttons["client-call-\(longName)"]
        XCTAssertGreaterThanOrEqual(call.frame.width, 43.99)
        XCTAssertGreaterThanOrEqual(call.frame.height, 43.99)
        XCTAssertLessThanOrEqual(call.frame.maxX, app.frame.maxX)
        reveal(call, in: app)
        XCTAssertFalse(app.buttons["client-email-\(longName)"].exists)
        capture(app, "Clients — Dark, largest text, before actions")
        call.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        assertDispatch("tel:+447700900123", count: 1, in: app)
        capture(app, "Clients — Dark, largest text")
        row.tap()
        XCTAssertTrue(app.navigationBars[longName].waitForExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars[longName].exists)
        capture(app, "Client — Dark, largest text, identity")
        let phone = element("client-phone-information", in: app)
        reveal(phone, in: app)
        XCTAssertEqual(phone.label, "Call \(longName)")
        let phoneWidth = phone.frame.width
        phone.tap()
        assertDispatch("tel:+447700900123", count: 2, in: app)
        XCTAssertEqual(phone.elementType, .button)
        XCTAssertNotEqual(phone.elementType, .link)
        let email = element("client-email-information", in: app)
        reveal(email, in: app)
        XCTAssertEqual(email.label, "Email \(longName)")
        XCTAssertFalse(app.staticTexts[longEmail].exists)
        XCTAssertGreaterThanOrEqual(email.frame.height, 43.99)
        XCTAssertEqual(email.frame.width, phoneWidth, accuracy: 1)
        XCTAssertLessThanOrEqual(email.frame.maxX, app.frame.maxX)
        capture(app, "Client — Dark, largest text, contact")
        XCTAssertEqual(email.elementType, .button)
        XCTAssertNotEqual(email.elementType, .link)
        email.tap()
        assertDispatch("mailto:\(longEmail)", count: 3, in: app)
        let notes = element("client-notes", in: app)
        reveal(notes, in: app)
        XCTAssertTrue(notes.label.contains("Please call before arrival."))
        XCTAssertTrue(notes.label.contains("Bring the horses into the yard"))
        capture(app, "Client — Dark, largest text, notes")
        reveal(app.buttons["Add Horse"], in: app)
        XCTAssertTrue(app.navigationBars[longName].exists)
        capture(app, "Client — Dark, largest text, horses")
        app.buttons["Add Horse"].tap()
        XCTAssertTrue(app.navigationBars["New Horse"].waitForExistence(timeout: 3))
        reveal(app.buttons["horse-client-picker"], in: app)
        XCTAssertEqual(app.buttons["horse-client-picker"].value as? String, longName)
        app.buttons["Cancel"].tap()
    }

    @MainActor
    func testClientContactAndHorseCreationRemainUsableWithoutSubscription() {
        let app = launch(readOnly: true)
        defer { app.terminate() }
        app.buttons["client-call-Jeremy Clarkson"].tap()
        assertDispatch("tel:+19285550124", count: 1, in: app)
        app.buttons["client-row-Jeremy Clarkson"].tap()
        XCTAssertTrue(app.navigationBars["Jeremy Clarkson"].waitForExistence(timeout: 3))
        element("client-email-information", in: app).tap()
        assertDispatch("mailto:jeremy@example.com", count: 2, in: app)
        XCTAssertTrue(app.buttons["Add Horse"].exists)
    }

    @MainActor
    private func launch(largestText: Bool = false, readOnly: Bool = false, dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "ClientContacts-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "client-directory"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_CAPTURE_CONTACT_ACTIONS"] = "1"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = largestText || dark ? "dark" : "light"
        if largestText { app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5" }
        if readOnly { app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = "read-only" }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.selectFarrierFlowTab("Clients")
        return app
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    @MainActor
    private func assertDispatch(_ url: String, count: Int, in app: XCUIApplication) {
        let capture = element("ui-test-contact-url", in: app)
        XCTAssertTrue(capture.waitForExistence(timeout: 3))
        XCTAssertEqual(capture.label, url)
        XCTAssertEqual(capture.value as? String, String(count))
    }

    @MainActor
    private func search(_ query: String, in app: XCUIApplication) {
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 2) { app.swipeDown() }
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        let previous = field.value as? String ?? ""
        if previous != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count))
        }
        field.typeText(query)
    }

    @MainActor
    private func reveal(_ target: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<20 {
            let top = app.navigationBars.allElementsBoundByIndex.filter(\.isHittable).map { $0.frame.maxY }.max() ?? 100
            let bottom = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : app.frame.maxY
            if target.exists, target.isHittable, target.frame.midY > top + 4, target.frame.midY < bottom - 4 { return }
            let down = target.exists && target.frame.midY < top
            let origin = app.coordinate(withNormalizedOffset: .zero)
            let height = bottom - top
            let start = origin.withOffset(CGVector(dx: 5, dy: top + height * (down ? 0.25 : 0.75)))
            let end = origin.withOffset(CGVector(dx: 5, dy: top + height * (down ? 0.75 : 0.25)))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTFail("Unable to reveal \(target.identifier): \(app.debugDescription)")
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
