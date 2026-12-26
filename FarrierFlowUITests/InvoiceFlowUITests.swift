import XCTest

final class InvoiceFlowUITests: XCTestCase {
    @MainActor
    func testEmptyInvoiceListLinksDirectlyToEligibleClientWork() {
        continueAfterFailure = false
        let app = launch(storeName: "InvoiceEmptyReady-\(UUID())")
        defer { app.terminate() }
        openInvoices(in: app)
        XCTAssertTrue(app.staticTexts["Ready to Invoice"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        let create = app.buttons["invoice-empty-create-Invoice Client"]
        XCTAssertTrue(create.waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.buttons["invoice-empty-create-Mixed Client"].isHittable)
        XCTAssertGreaterThanOrEqual(create.frame.height, 44)
        create.tap()
        XCTAssertTrue(app.buttons["invoice-visit-choice-0"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Create Invoice"].exists)
    }

    @MainActor
    func testPopulatedInvoiceListCreatesForMultipleThenSingleEligibleClient() {
        continueAfterFailure = false
        let app = launch(storeName: "PopulatedInvoices-\(UUID())")
        defer { app.terminate() }
        openInvoices(in: app)

        let firstClient = app.buttons["invoice-empty-create-Invoice Client"]
        XCTAssertTrue(firstClient.waitForExistence(timeout: 5))
        firstClient.tap()
        generateInvoiceForFirstVisit(in: app, number: "0001")

        let add = app.navigationBars["Invoices"].buttons["invoice-list-create"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), app.debugDescription)
        add.press(forDuration: 0.1)
        let mixed = app.buttons["Mixed Client"]
        XCTAssertTrue(mixed.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Invoice Client"].exists)
        mixed.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Create Invoice"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Mixed Client"].exists)
        generateInvoiceForFirstVisit(in: app, number: "0002")

        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Create Invoice"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Invoice Client"].exists)
        generateInvoiceForFirstVisit(in: app, number: "0003")
        XCTAssertTrue(add.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testMatchingClientNamesShowEligibleHorsesThroughInvoiceCreation() {
        continueAfterFailure = false
        let app = launch(storeName: "InvoiceMatchingNames-\(UUID())", scenario: "invoice-matching-names")
        defer { app.terminate() }
        openInvoices(in: app)

        let milo = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Invoice Client · Milo")).firstMatch
        let scout = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Invoice Client · Scout")).firstMatch
        XCTAssertTrue(milo.waitForExistence(timeout: 5))
        XCTAssertTrue(scout.exists)
        milo.tap()
        XCTAssertTrue(app.navigationBars["Create Invoice"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Milo"].exists)
        generateInvoiceForFirstVisit(in: app, number: "0001")

        let add = app.navigationBars["Invoices"].buttons["invoice-list-create"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.press(forDuration: 0.1)
        let scoutOption = app.buttons["Invoice Client · Scout"]
        XCTAssertTrue(scoutOption.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Invoice Client · Milo"].exists)
        scoutOption.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Create Invoice"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Scout"].exists)
        generateInvoiceForFirstVisit(in: app, number: "0002")
    }

    @MainActor
    func testMatchingClientsAtDifferentLocationsKeepTheirLocationThroughInvoiceCreation() {
        continueAfterFailure = false
        let app = launch(storeName: "InvoiceMatchingLocations-\(UUID())", scenario: "invoice-matching-locations")
        defer { app.terminate() }
        openInvoices(in: app)

        let firstSite = "Invoice Service Location"
        let secondSite = "South Field"
        let firstClient = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "Invoice Client · \(firstSite)")).firstMatch
        let secondClient = app.buttons.matching(NSPredicate(
            format: "label CONTAINS %@", "Invoice Client · \(secondSite)")).firstMatch
        XCTAssertTrue(firstClient.waitForExistence(timeout: 5))
        XCTAssertTrue(secondClient.exists)
        firstClient.tap()
        XCTAssertTrue(app.navigationBars["Create Invoice"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["invoice-recipient-detail"].label, firstSite)
        generateInvoiceForFirstVisit(in: app, number: "0001")

        let add = app.navigationBars["Invoices"].buttons["invoice-list-create"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.press(forDuration: 0.1)
        let choice = app.buttons["Invoice Client · \(secondSite)"]
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Invoice Client · \(firstSite)"].exists)
        choice.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Create Invoice"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["invoice-recipient-detail"].label, secondSite)
        generateInvoiceForFirstVisit(in: app, number: "0002")
    }

    @MainActor
    private func generateInvoiceForFirstVisit(in app: XCUIApplication, number: String) {
        let visit = app.buttons["invoice-visit-choice-0"]
        XCTAssertTrue(visit.waitForExistence(timeout: 5))
        visit.tap()
        let generate = app.buttons["invoice-generate-action"]
        XCTAssertTrue(generate.isEnabled)
        generate.tap()
        let invoice = app.navigationBars["Invoice \(number)"]
        XCTAssertTrue(invoice.waitForExistence(timeout: 5), app.debugDescription)
        invoice.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Invoices"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testEmptyInvoiceListWithOneEligibleClientShowsFullWidthCreateAction() {
        checkSingleClientCreateAction(colorScheme: "light")
    }

    @MainActor
    func testEmptyInvoiceListWithOneEligibleClientShowsCreateActionInDarkMode() {
        checkSingleClientCreateAction(colorScheme: "dark")
    }

    @MainActor
    private func checkSingleClientCreateAction(colorScheme: String) {
        continueAfterFailure = false
        let app = launch(storeName: "InvoiceEmptyOneClient-\(UUID())", colorScheme: colorScheme, scenario: "next-appointment")
        defer { app.terminate() }
        openInvoices(in: app)

        let create = app.buttons["invoice-empty-create-Next Appointment Client"]
        XCTAssertTrue(create.waitForExistence(timeout: 3), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Completed work for Next Appointment Client"].exists)
        XCTAssertTrue(create.isHittable)
        XCTAssertGreaterThanOrEqual(create.frame.height, 44)
        XCTAssertLessThan(create.frame.height, 56)
        XCTAssertGreaterThan(create.frame.width, app.frame.width * 0.80)
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "Business Invoices Create Invoice - \(colorScheme)"
        attachment.lifetime = .keepAlways
        add(attachment)
        assertCreateInvoiceFill(in: screenshot, buttonFrame: create.frame, appFrame: app.frame)

        create.tap()
        XCTAssertTrue(app.buttons["invoice-visit-choice-0"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Create Invoice"].exists)
        app.navigationBars.buttons["Invoices"].tap()
        XCTAssertTrue(create.waitForExistence(timeout: 3))
    }

    @MainActor
    private func assertCreateInvoiceFill(in screenshot: XCUIScreenshot, buttonFrame: CGRect, appFrame: CGRect) {
        guard let image = screenshot.image.cgImage else { return XCTFail("Missing screen image") }
        let scale = CGFloat(image.width) / appFrame.width
        // Sample inside the capsule, away from its curved edge and centered label.
        let sample = CGRect(
            x: (buttonFrame.minX - appFrame.minX + 32) * scale,
            y: (buttonFrame.midY - appFrame.minY) * scale,
            width: 1, height: 1
        ).integral
        guard let fill = image.cropping(to: sample), let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            return XCTFail("Missing Create Invoice fill sample")
        }
        var channels = [UInt8](repeating: 0, count: 4)
        let drewSample = channels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(fill, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        XCTAssertTrue(drewSample)
        XCTAssertGreaterThan(Int(channels[0]) - Int(channels[1]), 60, "Create Invoice should have an orange fill. Sample RGBA \(channels)")
        XCTAssertLessThan(channels[2], 70)
    }

    @MainActor
    func testEmptyInvoiceListWithoutCompletedWorkOpensSchedule() {
        continueAfterFailure = false
        let app = launch(storeName: "InvoiceEmptySchedule-\(UUID())", scenario: "today-empty")
        defer { app.terminate() }
        openInvoices(in: app)
        XCTAssertTrue(app.staticTexts["Complete a visit to create your first invoice."].waitForExistence(timeout: 3))
        XCTAssertFalse(app.searchFields.firstMatch.exists)
        let schedule = app.buttons["invoice-empty-open-schedule"]
        XCTAssertTrue(schedule.isHittable)
        XCTAssertGreaterThanOrEqual(schedule.frame.height, 44)
        XCTAssertLessThan(schedule.frame.height, 56)
        XCTAssertGreaterThan(schedule.frame.width, app.frame.width * 0.80)
        schedule.tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testSelectAllTogglesSelectionAndTracksIndividualVisits() {
        continueAfterFailure = false
        let app = launch(storeName: "InvoiceSelectAll-\(UUID().uuidString)")
        defer { app.terminate() }
        let create = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let all = app.switches["invoice-select-all-action"]
        let first = app.buttons["invoice-visit-choice-0"]
        let second = app.buttons["invoice-visit-choice-1"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(all.frame.height, 44)
        XCTAssertTrue(second.exists)

        all.tap()
        XCTAssertEqual(all.value as? String, "Selected", app.debugDescription)
        XCTAssertEqual(first.value as? String, "Selected")
        XCTAssertEqual(second.value as? String, "Selected")
        XCTAssertTrue(app.buttons["invoice-generate-action"].isEnabled)
        XCTAssertTrue(accessibilityText(of: app.descendants(matching: .any)["invoice-selection-visit-count"].firstMatch).contains("2"))
        let selected = XCTAttachment(screenshot: app.screenshot())
        selected.name = "Create Invoice all selected"
        selected.lifetime = .keepAlways
        add(selected)

        all.tap()
        XCTAssertEqual(all.value as? String, "Not selected")
        XCTAssertEqual(first.value as? String, "Not selected")
        XCTAssertEqual(second.value as? String, "Not selected")
        XCTAssertFalse(app.buttons["invoice-generate-action"].isEnabled)
        XCTAssertTrue(accessibilityText(of: app.descendants(matching: .any)["invoice-selection-visit-count"].firstMatch).contains("0"))
        let cleared = XCTAttachment(screenshot: app.screenshot())
        cleared.name = "Create Invoice all deselected"
        cleared.lifetime = .keepAlways
        add(cleared)

        first.tap()
        XCTAssertEqual(all.value as? String, "Some selected")
        XCTAssertEqual(first.value as? String, "Selected")
        XCTAssertEqual(second.value as? String, "Not selected")
        all.tap()
        XCTAssertEqual(second.value as? String, "Selected")
        second.tap()
        XCTAssertEqual(second.value as? String, "Not selected")
        XCTAssertEqual(all.value as? String, "Some selected")
        all.tap()
        XCTAssertEqual(second.value as? String, "Selected")
        all.tap()
        XCTAssertFalse(app.buttons["invoice-generate-action"].isEnabled)
    }

    @MainActor
    func testInvoiceDatesStayTogetherWhenOptionalDueDateIsToggled() {
        continueAfterFailure = false
        let app = launch(storeName: "InvoiceDueDate-\(UUID())")
        defer { app.terminate() }

        let create = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let visit = app.buttons["invoice-visit-choice-0"]
        XCTAssertTrue(visit.waitForExistence(timeout: 5))
        XCTAssertTrue(visit.label.hasPrefix("Invoice Service Location, visit date "))
        XCTAssertTrue(visit.label.contains("visit subtotal "))
        XCTAssertTrue(visit.label.contains("50.00"))
        let visitScreenshot = XCTAttachment(screenshot: app.screenshot())
        visitScreenshot.name = "Create Invoice completed visit date and subtotal"
        visitScreenshot.lifetime = .keepAlways
        add(visitScreenshot)

        let invoiceDate = app.datePickers["invoice-date-picker"]
        let dueDate = app.datePickers["invoice-due-date-picker"]
        let addDueDate = app.switches["invoice-add-due-date"]
        for _ in 0..<4 where !addDueDate.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(addDueDate.isHittable)
        XCTAssertTrue(invoiceDate.exists)
        XCTAssertFalse(dueDate.exists)

        let switchControl = addDueDate.switches.firstMatch
        if switchControl.isHittable {
            switchControl.press(forDuration: 0.1)
        } else {
            addDueDate.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).press(forDuration: 0.1)
        }
        XCTAssertTrue(dueDate.waitForExistence(timeout: 5))
        XCTAssertLessThan(invoiceDate.frame.midY, addDueDate.frame.midY)
        XCTAssertLessThan(addDueDate.frame.midY, dueDate.frame.midY)

        if switchControl.isHittable {
            switchControl.press(forDuration: 0.1)
        } else {
            addDueDate.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).press(forDuration: 0.1)
        }
        XCTAssertTrue(dueDate.waitForNonExistence(timeout: 5))
        XCTAssertTrue(invoiceDate.exists)
    }

    @MainActor
    func testSelectAllIsHiddenWithOneEligibleVisit() {
        continueAfterFailure = false
        let app = launch(storeName: "InvoiceSingleVisit-\(UUID().uuidString)")
        defer { app.terminate() }
        let create = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        XCTAssertTrue(app.switches["invoice-select-all-action"].waitForExistence(timeout: 5))
        let first = app.buttons["invoice-visit-choice-0"]
        if first.value as? String != "Selected" { first.tap() }
        app.buttons["invoice-generate-action"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["invoice-detail-0001"].waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["invoice-visit-choice-1"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["invoice-select-all-action"].exists)
        if first.value as? String == "Selected" { first.tap() }
        XCTAssertFalse(app.buttons["invoice-generate-action"].isEnabled)
        first.tap()
        XCTAssertEqual(first.value as? String, "Selected")
        XCTAssertTrue(app.buttons["invoice-generate-action"].isEnabled)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Create Invoice with one visit and no Select All"
        capture.lifetime = .keepAlways
        add(capture)
    }

    @MainActor
    func testSelectAllToggleAtLargestTextInDarkMode() {
        continueAfterFailure = false
        let app = launch(
            storeName: "InvoiceSelectAllLarge-\(UUID().uuidString)",
            largestText: true,
            colorScheme: "dark"
        )
        defer { app.terminate() }
        let create = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        for _ in 0..<4 where !create.isHittable { app.swipeUp() }
        XCTAssertTrue(create.isHittable)
        create.tap()
        let all = app.switches["invoice-select-all-action"]
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        for _ in 0..<4 where !all.isHittable { app.swipeUp() }
        XCTAssertTrue(all.isHittable)
        XCTAssertGreaterThanOrEqual(all.frame.height, 44)
        XCTAssertEqual(all.value as? String, "Some selected")
        all.tap()
        XCTAssertEqual(all.value as? String, "Selected")
        XCTAssertTrue(app.buttons["invoice-generate-action"].isEnabled)
        let selected = XCTAttachment(screenshot: app.screenshot())
        selected.name = "Create Invoice native selection at largest text dark"
        selected.lifetime = .keepAlways
        add(selected)
        all.tap()
        XCTAssertEqual(all.value as? String, "Not selected")
        XCTAssertFalse(app.buttons["invoice-generate-action"].isEnabled)

        let total = app.descendants(matching: .any)["invoice-selection-total"].firstMatch
        for _ in 0..<4 where !total.isHittable { app.swipeUp() }
        XCTAssertTrue(total.isHittable)
        let summary = XCTAttachment(screenshot: app.screenshot())
        summary.name = "Invoice Selection Summary at largest text dark"
        summary.lifetime = .keepAlways
        add(summary)
    }

    @MainActor
    func testShortInvoiceDeletionConfirmationCancelsWithoutChangingInvoice() {
        continueAfterFailure = false
        let app = launch(storeName: "InvoiceDeleteCopy-\(UUID().uuidString)")
        defer { app.terminate() }
        let create = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let first = app.buttons["invoice-visit-choice-0"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        selectAllVisits(firstVisit: first, in: app)
        app.buttons["invoice-generate-action"].tap()
        let delete = app.buttons["invoice-delete-action"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let alert = app.alerts["Delete Invoice?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@",
            "Any recorded payment is also deleted."
        )).firstMatch.exists)
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "Short invoice deletion confirmation"
        capture.lifetime = .keepAlways
        add(capture)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["invoice-detail-0001"].exists)
        XCTAssertTrue(accessibilityText(of: app.descendants(matching: .any)["invoice-detail-total"]).contains("$100.00"))
    }

    @MainActor
    func testMarkUnpaidKeepsConfirmationCancellationAndPersistence() {
        verifyMarkUnpaid(colorScheme: "light")
    }

    @MainActor
    func testMarkUnpaidMenuInDarkAppearance() {
        verifyMarkUnpaid(colorScheme: "dark")
    }

    @MainActor
    private func verifyMarkUnpaid(colorScheme: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] =
            "InvoiceUnpaidStyle-\(UUID().uuidString)"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "invoice-ready"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = colorScheme
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        let create = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let visit = app.buttons["invoice-visit-choice-0"]
        XCTAssertTrue(visit.waitForExistence(timeout: 5))
        if !accessibilityText(of: visit).contains("Selected") { visit.tap() }
        app.buttons["invoice-generate-action"].tap()

        let markPaid = app.buttons["invoice-mark-paid-action"]
        XCTAssertTrue(markPaid.waitForExistence(timeout: 5))
        markPaid.tap()
        XCTAssertTrue(app.navigationBars["Record Payment"].waitForExistence(timeout: 3))
        app.buttons["payment-method-picker"].tap()
        let cash = app.buttons["Cash"]
        XCTAssertTrue(cash.waitForExistence(timeout: 3))
        cash.tap()
        app.buttons["payment-confirm"].tap()
        XCTAssertTrue(app.staticTexts["Status, Paid"].waitForExistence(timeout: 5))

        let more = app.buttons["invoice-more-actions"]
        more.tap()
        let markUnpaid = app.buttons["invoice-mark-unpaid-action"]
        XCTAssertTrue(markUnpaid.waitForExistence(timeout: 3))
        XCTAssertTrue(markUnpaid.isEnabled)
        let menuCapture = XCTAttachment(screenshot: app.screenshot())
        menuCapture.name = "Neutral Mark as Unpaid menu \(colorScheme)"
        menuCapture.lifetime = .keepAlways
        add(menuCapture)
        markUnpaid.tap()

        let confirmation = app.alerts["Mark Invoice Unpaid?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        XCTAssertTrue(confirmation.staticTexts[
            "This clears the recorded payment."
        ].exists)
        let confirmationCapture = XCTAttachment(screenshot: app.screenshot())
        confirmationCapture.name = "Neutral payment reversal confirmation \(colorScheme)"
        confirmationCapture.lifetime = .keepAlways
        add(confirmationCapture)
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Status, Paid"].exists)

        more.tap()
        XCTAssertTrue(markUnpaid.waitForExistence(timeout: 3))
        markUnpaid.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        confirmation.buttons["invoice-mark-unpaid-confirmation"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Status, Unpaid"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["invoice-delete-action"].isHittable)
        XCTAssertFalse(markUnpaid.exists)
        let deleteCapture = XCTAttachment(screenshot: app.screenshot())
        deleteCapture.name = "Direct Delete Invoice action \(colorScheme)"
        deleteCapture.lifetime = .keepAlways
        add(deleteCapture)

        app.terminate()
        app.launch()
        openInvoices(in: app)
        let invoice = app.buttons["invoice-row-0001"]
        XCTAssertTrue(invoice.waitForExistence(timeout: 5))
        XCTAssertTrue(accessibilityText(of: invoice).contains("Unpaid"))
    }

    @MainActor
    func testPaymentSheetHasContentOnEveryPresentation() {
        continueAfterFailure = false
        let app = launch(storeName: "PaymentFirstPresentation-\(UUID())")
        defer { app.terminate() }
        let create = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        create.tap()
        let visit = app.buttons["invoice-visit-choice-0"]
        XCTAssertTrue(visit.waitForExistence(timeout: 5))
        if !accessibilityText(of: visit).contains("Selected") { visit.tap() }
        app.buttons["invoice-generate-action"].tap()
        let paid = app.buttons["invoice-mark-paid-action"]
        XCTAssertTrue(paid.waitForExistence(timeout: 5))
        for index in 0..<3 {
            paid.tap()
            XCTAssertTrue(app.navigationBars["Record Payment"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["payment-method-picker"].exists)
            XCTAssertTrue(app.buttons["payment-confirm"].exists)
            if index == 0 {
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.name = "First payment presentation contains form"
                screenshot.lifetime = .keepAlways
                add(screenshot)
            }
            app.navigationBars["Record Payment"].buttons["Cancel"].tap()
            XCTAssertTrue(paid.waitForExistence(timeout: 3))
        }
    }

    @MainActor
    func testInvoiceToolbarKeepsPrimaryActionsAndDeleteAtTop() {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] =
            "InvoiceToolbar-\(UUID().uuidString)"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "app-store-showcase"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = "full"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        openClients(in: app)
        openInvoices(in: app)
        let invoice = app.buttons["invoice-row-0148"]
        XCTAssertTrue(invoice.waitForExistence(timeout: 5))
        invoice.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["invoice-detail-0148"]
                .waitForExistence(timeout: 5)
        )
        XCTAssertTrue(app.navigationBars["Invoice 0148"].exists)
        let content = app.descendants(matching: .any)["invoice-native-detail-content"]
        XCTAssertFalse(content.staticTexts["Invoice 0148"].exists)
        let business = app.staticTexts["invoice-detail-business-name"]
        let status = app.staticTexts["Status, Unpaid"]
        XCTAssertTrue(business.exists && status.exists)
        XCTAssertGreaterThan(status.frame.minX, business.frame.minX)
        XCTAssertLessThan(abs(status.frame.midY - business.frame.minY), 42)
        let issueDate = app.descendants(matching: .any)["invoice-detail-issue-date"]
        let dueDate = app.descendants(matching: .any)["invoice-detail-due-date"]
        let amount = app.staticTexts["invoice-detail-total"]
        XCTAssertTrue(issueDate.exists && dueDate.exists && amount.exists)
        XCTAssertLessThan(issueDate.frame.midX, amount.frame.midX)
        XCTAssertLessThan(issueDate.frame.minY, amount.frame.maxY)
        XCTAssertLessThan(dueDate.frame.midX, amount.frame.midX)
        let headerCapture = XCTAttachment(screenshot: app.screenshot())
        headerCapture.name = "Invoice dates beside amount at standard text"
        headerCapture.lifetime = .keepAlways
        add(headerCapture)
        let markPaid = app.buttons["invoice-mark-paid-action"]
        let share = app.buttons["invoice-share-pdf-action"]
        XCTAssertTrue(markPaid.waitForExistence(timeout: 3))
        XCTAssertTrue(share.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["invoice-delete-action"].isHittable)
        XCTAssertLessThan(markPaid.frame.midY, app.frame.height * 0.2)

        let services = app.staticTexts["Services Provided"]
        let location = app.staticTexts["Willow Creek Stables"]
        let firstItem = app.descendants(matching: .any).matching(NSPredicate(
            format: "label == %@", "Atlas, Full Set"
        )).firstMatch
        for _ in 0..<4 where !firstItem.isHittable { app.swipeUp() }
        XCTAssertTrue(services.exists && location.exists && firstItem.isHittable)
        XCTAssertLessThan(services.frame.minY, location.frame.minY)
        XCTAssertLessThan(location.frame.minY, firstItem.frame.minY)
        let servicesCapture = XCTAttachment(screenshot: app.screenshot())
        servicesCapture.name = "Invoice services grouped under their location"
        servicesCapture.lifetime = .keepAlways
        add(servicesCapture)

        markPaid.tap()
        XCTAssertTrue(app.navigationBars["Record Payment"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testInvoiceEntryRemainsUsableAtLargeDynamicType() {
        let app = launch(
            storeName: "InvoiceLargeType-\(UUID().uuidString)",
            largestText: true
        )
        defer { app.terminate() }

        let createInvoice = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(createInvoice.waitForExistence(timeout: 3))
        for _ in 0..<4 where !createInvoice.isHittable { app.swipeUp() }
        XCTAssertTrue(createInvoice.isHittable)
        XCTAssertTrue(accessibilityText(of: createInvoice).contains("Create Invoice"))
        createInvoice.tap()

        let firstVisit = app.buttons["invoice-visit-choice-0"]
        if !firstVisit.waitForExistence(timeout: 3), createInvoice.exists {
            createInvoice.tap()
        }
        XCTAssertTrue(firstVisit.waitForExistence(timeout: 5))
        for _ in 0..<4 where !firstVisit.isHittable { app.swipeUp() }
        XCTAssertTrue(firstVisit.isHittable)
        XCTAssertTrue(firstVisit.label.hasPrefix("Invoice Service Location, visit date "))
        XCTAssertTrue(firstVisit.label.contains("visit subtotal "))
        XCTAssertTrue(accessibilityText(of: firstVisit).contains("50"))
        let top = app.navigationBars["Create Invoice"].frame.maxY
        let bottom = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : app.frame.maxY
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: app.frame.width * 0.025, dy: bottom - 30))
        let end = origin.withOffset(CGVector(dx: app.frame.width * 0.025, dy: top + 100))
        if firstVisit.frame.maxY > bottom {
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        let visitScreenshot = XCTAttachment(screenshot: app.screenshot())
        visitScreenshot.name = "Create Invoice completed visit date and subtotal at largest text"
        visitScreenshot.lifetime = .keepAlways
        add(visitScreenshot)
        if !accessibilityText(of: firstVisit).contains("Selected") {
            firstVisit.tap()
        }
        XCTAssertTrue(accessibilityText(of: firstVisit).contains("Selected"))

        let generate = app.buttons["invoice-generate-action"]
        XCTAssertEqual(generate.label, "Generate Invoice")
        XCTAssertTrue(generate.isEnabled)
        generate.tap()

        let detail = app.descendants(matching: .any)["invoice-detail-0001"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        let business = app.staticTexts["invoice-detail-business-name"]
        let status = app.staticTexts["Status, Unpaid"]
        XCTAssertTrue(business.exists && status.exists)
        XCTAssertTrue(app.navigationBars["Invoice"].exists)
        let number = app.staticTexts["invoice-detail-number"]
        XCTAssertTrue(number.exists && number.isHittable)
        XCTAssertEqual(number.label, "Invoice 0001")
        XCTAssertGreaterThanOrEqual(status.frame.minY, business.frame.maxY - 1)
        XCTAssertEqual(status.frame.minX, business.frame.minX, accuracy: 2)
        let issueDate = app.descendants(matching: .any)["invoice-detail-issue-date"]
        let amount = app.staticTexts["invoice-detail-total"]
        XCTAssertTrue(issueDate.exists && amount.exists)
        XCTAssertGreaterThanOrEqual(issueDate.frame.minY, amount.frame.maxY - 1)
        XCTAssertEqual(issueDate.frame.minX, amount.frame.minX, accuracy: 2)
        let headerCapture = XCTAttachment(screenshot: app.screenshot())
        headerCapture.name = "Invoice identity and stacked payment status at largest text"
        headerCapture.lifetime = .keepAlways
        add(headerCapture)
        XCTAssertTrue(
            app.descendants(matching: .any)["invoice-native-detail-content"]
                .waitForExistence(timeout: 3)
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["invoice-detail-amount-due"]
                .waitForExistence(timeout: 3)
        )
        let lineItem = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Milo, Trim")
        ).firstMatch
        for _ in 0..<6 where !lineItem.isHittable { detail.swipeUp() }
        XCTAssertTrue(lineItem.isHittable)
        XCTAssertFalse(lineItem.label.contains("50"))
        XCTAssertTrue((lineItem.value as? String)?.contains("50") == true)
    }

    @MainActor
    func testGBPCurrencyFlowsThroughInvoicePaymentAndLockedBusinessUI() {
        let app = launch(
            storeName: "InvoiceGBP-\(UUID().uuidString)",
            currencyCode: "GBP",
            localeIdentifier: "en_GB"
        )
        defer { app.terminate() }

        let createInvoice = app.buttons["today-create-invoice-action"]
        XCTAssertTrue(createInvoice.waitForExistence(timeout: 3))
        createInvoice.tap()

        let firstVisit = app.buttons["invoice-visit-choice-0"]
        XCTAssertTrue(firstVisit.waitForExistence(timeout: 5))
        XCTAssertTrue(accessibilityText(of: firstVisit).contains("£50.00"))
        selectAllVisits(firstVisit: firstVisit, in: app)
        XCTAssertTrue(
            accessibilityText(
                of: app.descendants(matching: .any)["invoice-selection-total"]
            ).contains("£100.00")
        )
        app.buttons["invoice-generate-action"].tap()

        let detail = app.descendants(matching: .any)["invoice-detail-0001"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(
            accessibilityText(
                of: app.descendants(matching: .any)["invoice-detail-total"]
            ).contains("£100.00")
        )
        app.buttons["invoice-mark-paid-action"].tap()
        XCTAssertTrue(app.navigationBars["Record Payment"].waitForExistence(timeout: 3))
        XCTAssertTrue(
            accessibilityText(of: app.descendants(matching: .any)["payment-amount"])
                .contains("£100.00")
        )
        app.navigationBars["Record Payment"].buttons["Cancel"].tap()

        app.navigationBars["Invoice 0001"].buttons.firstMatch.tap()
        openClients(in: app)
        for _ in 0..<2 where !app.buttons["Business Profile"].exists {
            app.openBusinessRoot()
            _ = app.buttons["Business Profile"].waitForExistence(timeout: 2)
        }
        app.buttons["Business Profile"].tap()
        let currency = app.descendants(matching: .any)["business-profile-currency-locked"]
        XCTAssertTrue(currency.waitForExistence(timeout: 3))
        XCTAssertTrue(accessibilityText(of: currency).contains("GBP"))
        XCTAssertTrue(accessibilityText(of: currency).contains("Locked because services or financial records"))
        XCTAssertFalse(app.buttons["business-profile-currency-picker"].exists)
        let currencyCapture = XCTAttachment(screenshot: app.screenshot())
        currencyCapture.name = "Locked currency in its own Business Profile card"
        currencyCapture.lifetime = .keepAlways
        add(currencyCapture)
    }

    @MainActor
    func testInvoiceFlowPersistsPaidSnapshotHistoryAcrossRelaunch() throws {
        let app = launch(storeName: "InvoiceFlow-\(UUID().uuidString)")
        defer { app.terminate() }

        openClients(in: app)
        let invoices = app.buttons["Invoices"]
        for _ in 0..<2 where !invoices.exists {
            app.openBusinessRoot()
            _ = invoices.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(invoices.exists)
        XCTAssertTrue(app.buttons["Business Profile"].exists)
        openInvoices(in: app)
        XCTAssertTrue(app.staticTexts["Ready to Invoice"].waitForExistence(timeout: 3))
        let invoicesBackButton = app.tabBars.buttons["Clients"]
        invoicesBackButton.tap()

        let clientRow = app.buttons["client-row-Invoice Client"]
        if !clientRow.waitForExistence(timeout: 2), invoicesBackButton.exists {
            invoicesBackButton.tap()
        }
        XCTAssertTrue(clientRow.waitForExistence(timeout: 3))
        clientRow.tap()
        app.buttons["client-create-invoice-action"].tap()
        let firstVisit = app.buttons["invoice-visit-choice-0"]
        let secondVisit = app.buttons["invoice-visit-choice-1"]
        XCTAssertTrue(firstVisit.waitForExistence(timeout: 3))
        XCTAssertTrue(secondVisit.exists)
        XCTAssertTrue(accessibilityText(of: firstVisit).contains("Invoice Service Location"))
        XCTAssertTrue(accessibilityText(of: firstVisit).contains("50"))
        selectAllVisits(firstVisit: firstVisit, in: app)
        XCTAssertTrue(accessibilityText(of: secondVisit).contains("Selected"))
        XCTAssertTrue(
            accessibilityText(
                of: app.descendants(matching: .any)["invoice-selection-visit-count"]
            ).contains("2")
        )
        XCTAssertTrue(
            accessibilityText(
                of: app.descendants(matching: .any)["invoice-selection-service-count"]
            ).contains("2")
        )
        XCTAssertTrue(
            accessibilityText(
                of: app.descendants(matching: .any)["invoice-selection-total"]
            ).contains("100")
        )
        XCTAssertTrue(app.buttons["invoice-generate-action"].isEnabled)
        app.buttons["invoice-generate-action"].tap()

        let detail = app.descendants(matching: .any)["invoice-detail-0001"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["invoice-share-pdf-action"].exists)
        let markPaid = app.buttons["invoice-mark-paid-action"]
        XCTAssertTrue(markPaid.waitForExistence(timeout: 3))
        XCTAssertTrue(markPaid.isHittable)
        XCTAssertLessThan(markPaid.frame.midY, app.frame.height * 0.2)
        XCTAssertTrue(app.buttons["invoice-delete-action"].isHittable)
        XCTAssertTrue(app.staticTexts["Milo"].exists)
        XCTAssertTrue(app.staticTexts["Trim"].exists)
        XCTAssertFalse(app.staticTexts["Scout"].exists)
        XCTAssertTrue(app.staticTexts["Services Provided"].exists)
        let total = app.descendants(matching: .any)["invoice-detail-total"]
        XCTAssertTrue(total.waitForExistence(timeout: 3))
        XCTAssertTrue(accessibilityText(of: total).contains("100"))

        let nativeInvoiceScreenshot = XCTAttachment(screenshot: app.screenshot())
        nativeInvoiceScreenshot.name = "Native Invoice Detail"
        nativeInvoiceScreenshot.lifetime = .keepAlways
        add(nativeInvoiceScreenshot)

        for _ in 0..<3 where !app.staticTexts["Test Farrier"].exists {
            detail.swipeUp()
        }
        XCTAssertTrue(app.staticTexts["UI Test Farrier"].waitForExistence(timeout: 3))
        for _ in 0..<3 where !app.staticTexts["Invoice Client"].exists {
            detail.swipeUp()
        }
        XCTAssertTrue(app.staticTexts["Invoice Client"].waitForExistence(timeout: 3))
        XCTAssertTrue(
            app.descendants(matching: .any)["invoice-first-payment-hint"].exists
        )

        markPaid.tap()
        XCTAssertTrue(app.navigationBars["Record Payment"].waitForExistence(timeout: 3))
        let method = app.buttons["payment-method-picker"]
        XCTAssertTrue(method.waitForExistence(timeout: 3))
        let bankTransfer = app.buttons["Bank Transfer"]
        for _ in 0..<2 where !bankTransfer.exists {
            method.tap()
            _ = bankTransfer.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(bankTransfer.exists)
        bankTransfer.tap()
        let reference = app.textFields["payment-reference"]
        XCTAssertTrue(reference.waitForExistence(timeout: 3))
        let appFrame = app.frame
        let referenceFrame = reference.frame
        app.coordinate(
            withNormalizedOffset: CGVector(
                dx: referenceFrame.midX / appFrame.width,
                dy: referenceFrame.midY / appFrame.height
            )
        ).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText("BANK-UI-42")
        XCTAssertEqual(reference.value as? String, "BANK-UI-42")
        app.buttons["payment-confirm"].tap()
        let paidStatus = app.staticTexts["Status, Paid"].firstMatch
        for _ in 0..<6 where !paidStatus.exists {
            detail.swipeDown()
        }
        XCTAssertTrue(paidStatus.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["invoice-share-pdf-action"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["invoice-mark-paid-action"].exists)
        XCTAssertTrue(app.buttons["invoice-delete-action"].waitForExistence(timeout: 3))
        let methodDetail = app.staticTexts.matching(identifier: "invoice-payment-details")
            .matching(NSPredicate(format: "label CONTAINS %@", "Bank Transfer"))
            .firstMatch
        let referenceDetail = app.staticTexts.matching(identifier: "invoice-payment-details")
            .matching(NSPredicate(format: "label CONTAINS %@", "BANK-UI-42"))
            .firstMatch
        for _ in 0..<4 where !methodDetail.exists { detail.swipeUp() }
        XCTAssertTrue(methodDetail.waitForExistence(timeout: 3))
        XCTAssertTrue(referenceDetail.waitForExistence(timeout: 3))
        detail.tap()

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(
            app.buttons["client-create-invoice-action"]
                .waitForNonExistence(timeout: 3)
        )

        app.terminate()
        app.launch()

        openClients(in: app)
        openInvoices(in: app)
        let row = app.buttons["invoice-row-0001"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(accessibilityText(of: row).contains("Paid"))
        XCTAssertTrue(
            accessibilityText(of: row).contains(
                String(Calendar.current.component(.year, from: Date()))
            )
        )
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["invoice-detail-0001"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Status, Paid"].exists)

        app.navigationBars.buttons["Invoices"].tap()
        app.selectFarrierFlowTab("Clients")
        app.buttons["client-row-Invoice Client"].tap()
        XCTAssertTrue(app.buttons["client-invoice-0001"].waitForExistence(timeout: 3))
        app.buttons["horse-row-Milo"].tap()
        let history = app.descendants(matching: .any)["horse-history-visit-Milo"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 3))
        history.tap()
        let invoiceWarning = app.descendants(matching: .any)["visit-invoice-warning"].firstMatch
        for _ in 0..<8 where !invoiceWarning.isHittable { app.swipeDown() }
        XCTAssertTrue(invoiceWarning.isHittable)
        let warningText = accessibilityText(of: invoiceWarning)
        XCTAssertTrue(warningText.contains("This visit has invoiced work."), warningText)
        XCTAssertTrue(warningText.contains("Corrections do not change saved invoices."), warningText)
        XCTAssertTrue(app.buttons["visit-edit-action"].isHittable)
        let visitInvoice = app.buttons["visit-invoice-0001"]
        for _ in 0..<8 where !visitInvoice.isHittable { app.swipeUp() }
        XCTAssertTrue(visitInvoice.isHittable)
        guard visitInvoice.isHittable else { return }
        visitInvoice.tap()
        let paidMoreActions = app.buttons["invoice-more-actions"]
        XCTAssertTrue(paidMoreActions.waitForExistence(timeout: 3))
        paidMoreActions.tap()
        let markUnpaid = app.buttons["invoice-mark-unpaid-action"]
        XCTAssertTrue(markUnpaid.waitForExistence(timeout: 3))
        markUnpaid.tap()
        let correction = app.alerts["Mark Invoice Unpaid?"]
        XCTAssertTrue(correction.waitForExistence(timeout: 3))
        correction.buttons["invoice-mark-unpaid-confirmation"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Status, Unpaid"].waitForExistence(timeout: 3))
        XCTAssertFalse(
            app.descendants(matching: .any)["invoice-first-payment-hint"].exists
        )

        app.terminate()
        app.launch()
        openClients(in: app)
        openInvoices(in: app)
        let correctedRow = app.buttons["invoice-row-0001"]
        XCTAssertTrue(correctedRow.waitForExistence(timeout: 5))
        XCTAssertTrue(accessibilityText(of: correctedRow).contains("Unpaid"))
    }

    @MainActor
    func testFullScreenPhotographExposesHorsePositionAndCreatedDate() {
        let app = launch(storeName: "PhotographAccessibility-\(UUID().uuidString)")
        defer { app.terminate() }

        openClients(in: app)
        app.buttons["client-row-Invoice Client"].tap()
        app.buttons["horse-row-Milo"].tap()
        let history = app.descendants(matching: .any)["horse-history-visit-Milo"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 3))
        history.tap()

        let photographs = app.buttons["visit-result-photographs-Milo"]
        XCTAssertTrue(photographs.waitForExistence(timeout: 3))
        photographs.tap()
        let thumbnail = app.buttons["Photo 1 of 1"]
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 3))
        thumbnail.tap()

        let fullImage = app.images.matching(
            NSPredicate(
                format: "label BEGINSWITH %@",
                "Photo for Milo, 1 of 1, created "
            )
        ).firstMatch
        XCTAssertTrue(fullImage.waitForExistence(timeout: 3))
        XCTAssertTrue(fullImage.isHittable)
        XCTAssertTrue(app.navigationBars["Milo · 1 of 1"].exists)
        XCTAssertFalse(app.switches["visit-summary-gallery-include"].exists)
    }

    @MainActor
    private func launch(
        storeName: String,
        largestText: Bool = false,
        currencyCode: String = "USD",
        localeIdentifier: String = "en_US",
        colorScheme: String? = nil,
        scenario: String = "invoice-ready"
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = storeName
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = scenario
        app.launchEnvironment["FARRIERFLOW_UI_TEST_BUSINESS_CURRENCY"] = currencyCode
        if let colorScheme {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = colorScheme
        }
        app.launchArguments = [
            "-AppleLanguages", "(en)",
            "-AppleLocale", localeIdentifier,
        ]
        if largestText {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXXXL",
            ]
        }
        app.launch()
        return app
    }

    @MainActor
    private func openClients(in app: XCUIApplication) {
        for _ in 0..<2 {
            app.tabBars.buttons["Clients"].tap()
            if app.navigationBars["Clients"].waitForExistence(timeout: 2) {
                return
            }
        }
        XCTFail("Clients tab did not open")
    }

    @MainActor
    private func openInvoices(in app: XCUIApplication) {
        if app.navigationBars["Invoices"].exists { return }
        app.openBusinessRoot()
        let invoices = app.buttons["Invoices"]
        XCTAssertTrue(invoices.waitForExistence(timeout: 3))
        invoices.tap()
        XCTAssertTrue(app.navigationBars["Invoices"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func selectAllVisits(
        firstVisit: XCUIElement,
        in app: XCUIApplication
    ) {
        let selectAll = app.switches["invoice-select-all-action"]
        if selectAll.value as? String != "Selected" {
            selectAll.tap()
        }
        XCTAssertEqual(selectAll.value as? String, "Selected")
        XCTAssertEqual(firstVisit.value as? String, "Selected")
    }

    @MainActor
    private func accessibilityText(of element: XCUIElement) -> String {
        [element.label, element.value as? String]
            .compactMap { $0 }
            .joined(separator: " ")
    }
}
