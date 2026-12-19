import XCTest

final class LinkedRecordNavigationUITests: XCTestCase {
    @MainActor
    func testHorseAndServiceOpenTheirBlockingAppointmentsVisitsAndInvoices() {
        let store = "LinkedRecords-\(UUID().uuidString)"
        var app = launch(store)
        openHorse(in: app)
        let appointment = app.buttons["linked-appointment-Invoice Service Location"].firstMatch
        reveal(appointment, in: app)
        appointment.tap()
        XCTAssertTrue(app.navigationBars["Appointment"].waitForExistence(timeout: 3))
        let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Review linked appointments")).firstMatch
        reveal(note, in: app)
        XCTAssertTrue(note.exists)
        app.navigationBars.buttons["Milo"].tap()

        let active = app.buttons["linked-visit-Milo"].firstMatch
        reveal(active, in: app)
        active.tap()
        XCTAssertTrue(app.buttons["visit-resume-action"].waitForExistence(timeout: 3))
        app.navigationBars.buttons["Milo"].tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons["Clients"].tap()
        app.openBusinessRoot()
        app.buttons["Services"].tap()
        app.buttons["service-row-Trim"].tap()
        XCTAssertTrue(app.buttons["service-edit-action"].waitForExistence(timeout: 5))
        let serviceHistory = app.segmentedControls["service-history-tabs"]
        reveal(serviceHistory, in: app)
        serviceHistory.buttons["Recorded Work"].tap()
        let billedVisit = app.buttons["linked-visit-Milo, Scout"]
        reveal(billedVisit, in: app)
        let billedVisitText = [billedVisit.label, billedVisit.value as? String]
            .compactMap { $0 }.joined(separator: ", ")
        XCTAssertTrue(billedVisitText.contains("Invoice 0001"), billedVisitText)
        capture(app, "Service shows linked recorded work and invoice")
        billedVisit.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))
        let service = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label == %@", "visit-detail-work-item-", "Trim"
        )).firstMatch
        reveal(service, in: app)
        service.tap()
        XCTAssertTrue(app.navigationBars["Trim"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["service-edit-action"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["horse-row-Milo"].firstMatch.exists)
        XCTAssertFalse(app.buttons["horse-row-Milo"].exists)
        let referenceHistory = app.segmentedControls["service-history-tabs"]
        reveal(referenceHistory, in: app)
        referenceHistory.buttons["Recorded Work"].tap()
        let reference = app.descendants(matching: .any)["linked-visit-Milo, Scout"].firstMatch
        reveal(reference, in: app)
        XCTAssertFalse(app.buttons["linked-visit-Milo, Scout"].exists)
        capture(app, "Visit opens read-only service reference without misleading links")
        app.navigationBars["Trim"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))
        let invoice = app.buttons["visit-invoice-0001"]
        reveal(invoice, in: app)
        invoice.tap()
        XCTAssertTrue(app.navigationBars["Invoice 0001"].waitForExistence(timeout: 3))
        app.terminate()

        app = launch(store)
        defer { app.terminate() }
        openHorse(in: app)
        XCTAssertTrue(app.buttons["horse-delete-action"].isHittable)
        let linked = app.buttons["linked-appointment-Invoice Service Location"].firstMatch
        reveal(linked, in: app)
        XCTAssertTrue(linked.exists, "Inspection must not delete or rewrite the linked records")
    }

    @MainActor
    private func launch(_ store: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = store
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "deletion-references"
        app.launch()
        return app
    }

    @MainActor
    private func openHorse(in app: XCUIApplication) {
        app.tabBars.buttons["Clients"].tap()
        let client = app.buttons["client-row-Invoice Client"]
        XCTAssertTrue(client.waitForExistence(timeout: 5))
        client.tap()
        let horse = app.buttons["horse-row-Milo"]
        XCTAssertTrue(horse.waitForExistence(timeout: 3))
        horse.tap()
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<15 {
            if element.exists, element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
