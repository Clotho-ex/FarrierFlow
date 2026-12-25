import XCTest

final class UserControlledDeletionUITests: XCTestCase {
    @MainActor
    func testScheduleRemovalKeepsRecordedWorkAndInvoiceUntilExplicitWorkDeletion() {
        let app = launch()
        defer { app.terminate() }
        openClient(in: app)
        app.buttons["horse-row-Milo"].tap()
        let history = app.buttons["horse-history-visit-Milo"].firstMatch
        reveal(history, in: app)
        history.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))
        app.buttons["visit-delete-action"].tap()
        let confirm = app.buttons["visit-delete-confirmation"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["visit-edit-action"].isHittable)
        app.buttons["visit-delete-action"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "horse-history-visit-Milo").count, 2)
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        openClient(in: app)
        app.buttons["horse-row-Milo"].tap()
        reveal(history, in: app)
        history.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Trim"].firstMatch.exists)
        XCTAssertTrue(app.buttons["visit-edit-action"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["visit-delete-action"].exists)
        app.tap()
        app.openBusinessRoot()
        let recordedWork = app.buttons["business-recorded-work"]
        reveal(recordedWork, in: app)
        recordedWork.tap()
        XCTAssertTrue(app.navigationBars["Recorded Work"].waitForExistence(timeout: 3))
        let workRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "business-completed-visit-"))
        let before = workRows.count
        XCTAssertEqual(before, 2)
        workRows.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))
        let deletion = app.buttons["visit-delete-action"]
        XCTAssertTrue(deletion.waitForExistence(timeout: 3))
        deletion.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        capture(app, "Explicit Recorded Work deletion")
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Recorded Work"].waitForExistence(timeout: 5))
        XCTAssertEqual(workRows.count, before - 1)
        app.terminate()
        app.launch()
        openClient(in: app)
        let invoice = app.buttons["client-invoice-0001"]
        reveal(invoice, in: app)
        invoice.tap()
        XCTAssertTrue(app.navigationBars["Invoice 0001"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Trim"].exists)
        capture(app, "Invoice intact after schedule and Recorded Work deletion")
    }

    @MainActor
    func testRecordedWorkDeletionReturnsToListWithoutAnUnavailableError() {
        let app = launch()
        defer { app.terminate() }
        app.openBusinessRoot()
        let recordedWork = app.buttons["business-recorded-work"]
        reveal(recordedWork, in: app)
        recordedWork.tap()
        XCTAssertTrue(app.navigationBars["Recorded Work"].waitForExistence(timeout: 5))
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "business-completed-visit-"))
        let count = rows.count
        XCTAssertGreaterThan(count, 0)
        rows.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        app.buttons["visit-delete-action"].tap()
        let confirmation = app.alerts["Delete Recorded Work?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        XCTAssertTrue(confirmation.staticTexts["Also permanently deletes the recorded work and photos."].exists)
        capture(app, "Native Recorded Work deletion confirmation")
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Visit"].exists)
        app.buttons["visit-delete-action"].tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 3))
        confirmation.buttons["visit-delete-confirmation"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Recorded Work"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["Visit Unavailable"].exists)
        XCTAssertEqual(rows.count, count - 1)
        capture(app, "Recorded Work returns to list without a load error")
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        app.openBusinessRoot()
        reveal(recordedWork, in: app)
        recordedWork.tap()
        XCTAssertTrue(app.navigationBars["Recorded Work"].waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, count - 1)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    func testPhotoDeletionRequiresVisibleCancelAndPersistsOnlyAfterConfirmation() {
        let app = launch()
        defer { app.terminate() }
        openMiloPhotos(in: app)
        let photo = app.buttons["Photo 1 of 1"]
        XCTAssertTrue(photo.waitForExistence(timeout: 3))
        let deletePhoto = app.buttons["photograph-delete-1"]
        XCTAssertEqual(deletePhoto.label, "Delete photo 1 of 1 for Milo")
        XCTAssertGreaterThanOrEqual(deletePhoto.frame.width, 44)
        XCTAssertGreaterThanOrEqual(deletePhoto.frame.height, 44)
        XCTAssertGreaterThanOrEqual(deletePhoto.frame.minY, photo.frame.maxY - 1)
        capture(app, "Photo thumbnail and delete target light")
        deletePhoto.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.15)).tap()
        let alert = app.alerts["Delete Photo?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertFalse(app.navigationBars["Milo · 1 of 1"].exists)
        XCTAssertTrue(alert.staticTexts["You can’t recover this photo after deleting it."].exists)
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(cancel.isHittable)
        XCTAssertTrue(alert.buttons["Delete"].isHittable)
        capture(app, "Native photo deletion confirmation")
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCTAssertTrue(photo.exists)

        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        openMiloPhotos(in: app)
        XCTAssertTrue(photo.waitForExistence(timeout: 3))
        deletePhoto.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["No Photos"].waitForExistence(timeout: 5))
        XCTAssertFalse(photo.exists)

        app.terminate()
        app.launch()
        openMiloPhotos(in: app, usingAddPhotos: true)
        XCTAssertTrue(app.staticTexts["No Photos"].waitForExistence(timeout: 5))
        XCTAssertFalse(photo.exists)
    }

    @MainActor
    func testPhotoDeleteTargetWorksAtItsEdgeInDarkMode() {
        let app = launch(appearance: "dark")
        defer { app.terminate() }
        openMiloPhotos(in: app)
        let deletePhoto = app.buttons["photograph-delete-1"]
        XCTAssertTrue(deletePhoto.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(deletePhoto.frame.width, 44)
        XCTAssertGreaterThanOrEqual(deletePhoto.frame.height, 44)
        capture(app, "Photo thumbnail and delete target dark")
        deletePhoto.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.15)).tap()
        let alert = app.alerts["Delete Photo?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertFalse(app.navigationBars["Milo · 1 of 1"].exists)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Photo 1 of 1"].isHittable)
    }

    @MainActor
    private func openMiloPhotos(in app: XCUIApplication, usingAddPhotos: Bool = false) {
        openClient(in: app)
        app.buttons["horse-row-Milo"].tap()
        let visit = app.buttons["horse-history-visit-Milo"].firstMatch
        reveal(visit, in: app)
        visit.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 3))
        let photos = app.buttons[usingAddPhotos ? "visit-add-photos" : "visit-result-photographs-Milo"]
        reveal(photos, in: app)
        photos.tap()
        if usingAddPhotos {
            let milo = app.buttons.matching(NSPredicate(
                format: "identifier == %@ OR label BEGINSWITH %@",
                "visit-add-photos-horse-Milo", "Milo · "
            )).firstMatch
            XCTAssertTrue(milo.waitForExistence(timeout: 3))
            milo.tap()
        }
        XCTAssertTrue(app.navigationBars["Photos"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testPaidInvoiceCanBeDeletedUsingNativeAlertWithoutDeletingHorseOrVisit() {
        let app = launch()
        defer { app.terminate() }
        openClient(in: app)
        let row = app.buttons["client-invoice-0001"]
        reveal(row, in: app)
        row.tap()
        app.buttons["invoice-mark-paid-action"].tap()
        XCTAssertTrue(app.buttons["payment-method-picker"].waitForExistence(timeout: 3))
        app.buttons["payment-method-picker"].tap()
        app.buttons["Cash"].tap()
        app.buttons["payment-confirm"].tap()
        XCTAssertTrue(app.staticTexts["Status, Paid"].waitForExistence(timeout: 3))
        app.buttons["invoice-delete-action"].tap()
        let confirm = app.buttons["invoice-delete-confirmation"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Invoice 0001"].exists)
        app.buttons["invoice-delete-action"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Invoice Client"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["client-invoice-0001"].exists)
        app.buttons["horse-row-Milo"].tap()
        let history = app.buttons["horse-history-visit-Milo"].firstMatch
        reveal(history, in: app)
        XCTAssertTrue(history.exists)
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        openClient(in: app)
        XCTAssertFalse(app.buttons["client-invoice-0001"].exists)
        XCTAssertTrue(app.buttons["horse-row-Milo"].exists)
    }

    @MainActor
    func testFailedDeletionShowsErrorAfterConfirmationAndKeepsRecordsForRetry() {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "FailedDeletion-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "payment-pending"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_DELETE_FAILURE"] = "1"
        app.launch()
        defer { app.terminate() }
        openClient(in: app)
        app.buttons["client-delete-action"].tap()
        let confirm = app.buttons["client-delete-confirmation"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        let alert = app.alerts["Couldn’t Delete"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.exists)
        XCTAssertTrue(alert.staticTexts["Your records and photos are unchanged. Please try again."].exists)
        alert.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["horse-row-Milo"].exists)
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_DELETE_FAILURE")
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        openClient(in: app)
        XCTAssertTrue(app.buttons["horse-row-Milo"].exists)
        app.buttons["client-delete-action"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Clients"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["client-row-Invoice Client"].exists)
        app.openBusinessRoot()
        app.buttons["Invoices"].tap()
        XCTAssertTrue(app.buttons["invoice-row-0001"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func launch(appearance: String = "light") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "UserDeletion-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "payment-pending"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = appearance
        app.launch()
        return app
    }

    @MainActor
    private func openClient(in app: XCUIApplication) {
        app.selectFarrierFlowTab("Clients")
        let row = app.buttons["client-row-Invoice Client"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        XCTAssertTrue(app.navigationBars["Invoice Client"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.isHittable)
    }
}
