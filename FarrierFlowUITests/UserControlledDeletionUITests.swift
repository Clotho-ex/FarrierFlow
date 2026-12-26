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
        XCTAssertFalse(app.buttons["photograph-delete-1"].exists)
        let select = app.buttons["photograph-select-action"]
        select.tap()
        let deletePhoto = app.buttons["photograph-delete-selection"]
        XCTAssertTrue(deletePhoto.waitForExistence(timeout: 3))
        XCTAssertFalse(deletePhoto.isEnabled)
        XCTAssertGreaterThanOrEqual(deletePhoto.frame.width, 44)
        XCTAssertGreaterThanOrEqual(deletePhoto.frame.height, 44)
        photo.tap()
        XCTAssertEqual(photo.value as? String, "Selected")
        capture(app, "Photo in selection mode light")
        deletePhoto.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.15)).tap()
        let alert = app.alerts["Delete Photo?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertFalse(app.navigationBars["Milo · 1 of 1"].exists)
        XCTAssertTrue(alert.staticTexts["This cannot be undone"].exists)
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(cancel.isHittable)
        XCTAssertTrue(alert.buttons["Delete"].isHittable)
        capture(app, "Native photo deletion confirmation")
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCTAssertEqual(photo.value as? String, "Selected")

        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        openMiloPhotos(in: app)
        XCTAssertTrue(photo.waitForExistence(timeout: 3))
        XCTAssertFalse(deletePhoto.exists)
        select.tap()
        photo.tap()
        deletePhoto.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["No Photos"].waitForExistence(timeout: 5))
        XCTAssertFalse(photo.exists)
        XCTAssertFalse(deletePhoto.exists)

        app.terminate()
        app.launch()
        openMiloPhotos(in: app, usingAddPhotos: true)
        XCTAssertTrue(app.staticTexts["No Photos"].waitForExistence(timeout: 5))
        XCTAssertFalse(photo.exists)
    }

    @MainActor
    func testBatchPhotoDeletionKeepsUnselectedPhotosInDarkMode() {
        let app = launch(appearance: "dark", scenario: "photo-batch")
        defer { app.terminate() }
        openMiloPhotos(in: app)
        let first = app.buttons["Photo 1 of 10"]
        let second = app.buttons["Photo 2 of 10"]
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let add = app.navigationBars["Photos"].buttons["photograph-add-menu"]
        XCTAssertTrue(add.exists)
        capture(app, "Photo grid in dark mode")
        add.tap()
        XCTAssertTrue(app.buttons["Camera"].waitForExistence(timeout: 5))
        let library = app.buttons["Photo Library"].firstMatch
        XCTAssertTrue(library.isHittable)
        capture(app, "Native Add Photo options in dark mode")
        library.tap()
        let cancelPicker = app.navigationBars.matching(identifier: "Photos").buttons["Cancel"].firstMatch
        XCTAssertTrue(cancelPicker.waitForExistence(timeout: 5))
        cancelPicker.press(forDuration: 0.1)
        XCTAssertTrue(first.waitForExistence(timeout: 5))

        app.buttons["photograph-select-action"].tap()
        first.tap()
        second.tap()
        XCTAssertEqual(first.value as? String, "Selected")
        XCTAssertEqual(second.value as? String, "Selected")
        let status = app.staticTexts["photograph-selection-status"]
        XCTAssertEqual(status.label, "2 selected")
        let delete = app.buttons["photograph-delete-selection"]
        XCTAssertTrue(delete.isHittable)
        XCTAssertGreaterThan(delete.frame.midX, app.frame.width * 0.75)
        XCTAssertGreaterThan(delete.frame.midY, app.frame.height * 0.70)
        capture(app, "Two photos selected with one bottom trash action")

        let last = app.buttons["Photo 10 of 10"]
        reveal(last, in: app)
        app.swipeUp()
        XCTAssertLessThanOrEqual(last.frame.maxY, delete.frame.minY)
        last.tap()
        XCTAssertEqual(last.value as? String, "Selected")
        last.tap()
        XCTAssertEqual(status.label, "2 selected")

        delete.tap()
        let alert = app.alerts["Delete Selected Photos?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts["This cannot be undone"].exists)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertEqual(status.label, "2 selected")

        delete.tap()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Photo 1 of 8"].waitForExistence(timeout: 5))
        XCTAssertFalse(delete.exists)
        XCTAssertFalse(first.exists)
    }

    @MainActor
    func testPhotoSelectionAtLargestTextSize() {
        let app = launch(scenario: "photo-batch", largestText: true)
        defer { app.terminate() }
        openMiloPhotos(in: app)
        let photo = app.buttons["Photo 1 of 10"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(photo.frame.width, app.frame.width * 0.60)
        let selectionMode = app.buttons["photograph-select-action"]
        let add = app.buttons["photograph-add-menu"]
        XCTAssertTrue(selectionMode.isHittable && add.isHittable)
        XCTAssertEqual(selectionMode.label, "Select")
        selectionMode.press(forDuration: 0.12)
        XCTAssertFalse(add.exists)
        let status = app.staticTexts["photograph-selection-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(selectionMode.label, "Cancel")
        XCTAssertEqual(status.label, "Select photos")
        photo.tap()
        XCTAssertEqual(photo.value as? String, "Selected")
        XCTAssertEqual(status.label, "1 selected")
        XCTAssertTrue(app.buttons["photograph-delete-selection"].isHittable)
        capture(app, "Photo selection at largest text size")

        photo.tap()
        XCTAssertEqual(status.label, "Select photos")
        selectionMode.press(forDuration: 0.12)
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertTrue(add.isHittable)
        XCTAssertEqual(selectionMode.label, "Select")
        XCTAssertFalse(status.exists)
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
    private func launch(
        appearance: String = "light",
        scenario: String = "payment-pending",
        largestText: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "UserDeletion-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = scenario
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = appearance
        if largestText {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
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
