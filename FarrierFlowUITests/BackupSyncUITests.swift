import XCTest

final class BackupSyncUITests: XCTestCase {
    @MainActor
    func testReturningKeepsExpandedBackupDetailsInPlace() {
        continueAfterFailure = false
        let app = openCloudFixture(state: "foreground-resume")
        defer { app.terminate() }
        let disclosure = app.descendants(matching: .any)["backup-sync-protection-progress"].firstMatch
        XCTAssertTrue(disclosure.waitForExistence(timeout: 10), app.debugDescription)
        for _ in 0..<5 where !disclosure.isHittable { app.swipeUp() }
        XCTAssertTrue(disclosure.isHittable)
        disclosure.press(forDuration: 0.1)
        let detail = app.descendants(matching: .any)["backup-detail-client"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<4 where !detail.isHittable { app.swipeUp() }
        XCTAssertTrue(detail.isHittable)
        let before = detail.frame.midY

        XCUIDevice.shared.press(.home)
        app.activate()

        XCTAssertTrue(app.navigationBars["Backup & Sync"].exists)
        XCTAssertTrue(detail.exists && detail.isHittable, app.debugDescription)
        XCTAssertEqual(detail.frame.midY, before, accuracy: 12)
        attachHistoryScreenshot(app, name: "Expanded Backup details after returning")
    }

    @MainActor
    func testPhoneOnlyConflictsIdentifyTheCustomerBeforeAnyChoice() {
        for largeText in [false, true] {
            let app = openCloudFixture(state: "conflicts", dark: largeText, accessibility: largeText)
            let review = app.buttons["backup-sync-review"]
            XCTAssertTrue(review.waitForExistence(timeout: 5))
            for _ in 0..<6 where !review.isHittable { app.swipeUp() }
            review.tap()
            XCTAssertTrue(app.navigationBars["Review Changes"].waitForExistence(timeout: 3))
            let customerNames = ["Casey Bennett", "Jordan Ellis", "Morgan Reed"]
            var seen = Set<String>()
            for _ in 0..<24 {
                for name in customerNames where !seen.contains(name) && app.staticTexts[name].isHittable {
                    seen.insert(name)
                    attachHistoryScreenshot(app, name: "Named conflict \(name) \(largeText ? "AX dark" : "light")")
                }
                if seen.count == customerNames.count { break }
                app.swipeUp()
            }
            XCTAssertEqual(seen, Set(customerNames), "Every phone-only conflict must identify its customer")
            XCTAssertFalse(app.buttons["Choose a Version"].exists)
            let apply = app.buttons["backup-sync-apply-choices"]
            for _ in 0..<10 where !apply.exists { app.swipeUp() }
            XCTAssertTrue(apply.exists && !apply.isEnabled)
            app.terminate()
        }
    }

    @MainActor
    func testMultipleConflictsCanKeepIPhoneVersionsInOneReview() {
        continueAfterFailure = false
        let app = openCloudFixture(state: "conflicts")
        defer { app.terminate() }
        let review = app.buttons["backup-sync-review"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        review.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Review Changes"].waitForExistence(timeout: 5))
        let keep = app.buttons["backup-sync-keep-all-iphone"]
        XCTAssertTrue(keep.isHittable)
        keep.tap()
        let confirmation = app.alerts["Apply These Choices?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Apply"].tap()
        XCTAssertTrue(app.navigationBars["Backup & Sync"].waitForExistence(timeout: 5))
        XCTAssertTrue(review.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testConflictComparesLocationsAndKeepsExplicitChoiceAfterRejection() {
        continueAfterFailure = false
        let app = openCloudFixture(state: "appointment-conflict")
        defer { app.terminate() }
        let review = app.buttons["backup-sync-review"]
        XCTAssertTrue(review.waitForExistence(timeout: 5))
        XCTAssertTrue(review.isHittable)
        XCTAssertTrue(app.descendants(matching: .any)["backup-sync-status"].label.contains("Review Needed"))
        XCTAssertGreaterThanOrEqual(review.frame.height, 44 - 0.001)
        XCTAssertLessThanOrEqual(review.frame.height, 52)
        XCTAssertGreaterThanOrEqual(review.frame.width, app.frame.width - 96)
        attachHistoryScreenshot(app, name: "Prominent Review Changes action")
        review.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Review Changes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Review Horse"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Phone Test Barn")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Cloud Test Barn")).firstMatch.exists)

        let phone = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "backup-sync-keep-iphone-")).firstMatch
        let cloud = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "backup-sync-use-cloud-")).firstMatch
        let apply = app.buttons["backup-sync-apply-choices"]
        for _ in 0..<6 where !apply.exists { app.swipeUp() }
        XCTAssertTrue(apply.exists && !apply.isEnabled)
        XCTAssertTrue(phone.exists && !phone.isSelected)
        XCTAssertTrue(cloud.exists && !cloud.isSelected)
        XCTAssertFalse(app.buttons["Choose a Version"].exists)
        attachHistoryScreenshot(app, name: "Conflict values and unselected version choices")

        for _ in 0..<6 where !cloud.isHittable { app.swipeUp() }
        cloud.tap()
        XCTAssertTrue(cloud.isSelected)
        XCTAssertFalse(phone.isSelected)
        for _ in 0..<6 where !apply.isHittable { app.swipeUp() }
        XCTAssertTrue(apply.isEnabled)
        apply.tap()
        let confirmation = app.alerts["Apply These Choices?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.staticTexts["Applies the choices shown here. Existing invoice numbers stay the same."].exists)
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(cloud.isSelected)
        apply.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Apply"].tap()
        let failure = app.alerts["Horse and Appointment Locations Differ"]
        XCTAssertTrue(failure.waitForExistence(timeout: 5))
        let detail = failure.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS %@",
            "Review Horse", "Phone Test Barn"
        )).firstMatch
        XCTAssertTrue(detail.exists, app.debugDescription)
        attachHistoryScreenshot(app, name: "Sync location conflict names the horse and appointment")
        failure.buttons["Review Choices"].tap()
        XCTAssertTrue(phone.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertTrue(cloud.isSelected)
        XCTAssertFalse(phone.isSelected)
        attachHistoryScreenshot(app, name: "Review returns to the affected horse without replacing the selected version")
        phone.tap()
        XCTAssertTrue(phone.isSelected)
        XCTAssertFalse(cloud.isSelected)
        for _ in 0..<6 where !apply.isHittable { app.swipeUp() }
        apply.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Apply"].tap()
        XCTAssertTrue(app.navigationBars["Backup & Sync"].waitForExistence(timeout: 5))
    }
    @MainActor
    func testBackupSettingsHierarchyIsCompactAndNative() {
        verifySettingsHierarchy(dark: false, accessibility: false)
    }

    @MainActor
    func testBackupSettingsHierarchyInDarkMode() {
        verifySettingsHierarchy(dark: true, accessibility: false)
    }

    @MainActor
    func testBackupSettingsHierarchyRemainsReadableInDarkModeAtAccessibilityXXXL() {
        verifySettingsHierarchy(dark: true, accessibility: true)
    }

    @MainActor
    func testBackupIdentifiesTheInvoicingPhoneInOneRow() {
        let app = openCloudFixture(state: "invoicing-phone")
        defer { app.terminate() }
        let device = app.descendants(matching: .any)["backup-sync-invoicing-device"].firstMatch
        let signOut = app.buttons["backup-sync-sign-out"]
        for _ in 0..<8 where !device.isHittable { app.swipeUp() }
        XCTAssertTrue(device.isHittable)
        let description = "\(device.label) \(device.value as? String ?? "")"
        XCTAssertTrue(description.contains("Invoicing iPhone"))
        XCTAssertTrue(description.contains("This iPhone"))
        XCTAssertLessThan(device.frame.maxY, signOut.frame.minY)
        attachHistoryScreenshot(app, name: "Invoicing iPhone and backup spacing")
    }

    @MainActor
    func testBackupDetailsRevealProtectedCountsByCategoryAboveHelp() {
        continueAfterFailure = false
        let app = openCloudFixture(state: "appointment-conflict")
        defer { app.terminate() }
        let disclosure = app.buttons["backup-sync-protection-progress"]
        let appointment = app.descendants(matching: .any)["backup-detail-appointment"].firstMatch
        XCTAssertTrue(disclosure.waitForExistence(timeout: 5))
        let status = app.descendants(matching: .any)["backup-sync-status"].firstMatch
        XCTAssertTrue(status.exists)
        XCTAssertGreaterThanOrEqual(disclosure.frame.height, 44 - 0.001)
        XCTAssertLessThan(disclosure.frame.minY - status.frame.maxY, 20)
        XCTAssertFalse(appointment.exists)
        disclosure.tap()

        let settings = app.collectionViews.firstMatch
        for _ in 0..<6 {
            if appointment.exists && appointment.isHittable { break }
            settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
                .press(forDuration: 0.05, thenDragTo: settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28)))
        }
        attachHistoryScreenshot(app, name: "Expanded backup breakdown and bottom Help")
        XCTAssertTrue(appointment.exists && appointment.isHittable, app.debugDescription)
        XCTAssertTrue(appointment.label.contains("Appointments"), appointment.label)
        XCTAssertTrue("\(appointment.label) \(appointment.value as? String ?? "")".contains(" of "))
        let help = settings.descendants(matching: .any)["backup-sync-faq"].firstMatch
        for _ in 0..<8 where !help.isHittable { settings.swipeUp() }
        XCTAssertTrue(help.isHittable)
    }

    @MainActor
    func testSignOutStillRequiresConfirmationFromTheCautionGroup() {
        let app = openCloudFixture(state: "connected")
        defer { app.terminate() }
        let signOut = app.buttons["backup-sync-sign-out"]
        for _ in 0..<8 where !signOut.isHittable { app.swipeUp() }
        XCTAssertTrue(signOut.isHittable)
        guard signOut.isHittable else { return }
        signOut.tap()
        XCTAssertTrue(app.staticTexts["Stop syncing this iPhone?"].waitForExistence(timeout: 3))
        attachHistoryScreenshot(app, name: "Sign out confirmation")
        let alert = app.alerts["Stop syncing this iPhone?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCTAssertTrue(signOut.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
    }

    @MainActor
    private func verifySettingsHierarchy(dark: Bool, accessibility: Bool) {
        let app = openCloudFixture(state: "connected", dark: dark, accessibility: accessibility)
        defer { app.terminate() }
        let appearance = dark ? (accessibility ? "Dark XXXL" : "Dark") : "Light"
        let backup = app.staticTexts["backup-sync-backup-heading"]
        XCTAssertTrue(backup.waitForExistence(timeout: 3))
        guard backup.exists else { return }
        XCTAssertFalse(app.tabBars.element.exists, "The settings detail should hide the app tab bar.")
        let status = app.descendants(matching: .any)["backup-sync-status"]
        XCTAssertTrue(status.exists)
        // This connected-account fixture has no sync runtime or completed backup.
        XCTAssertTrue(status.label.contains("Waiting to Sync"), status.label)
        XCTAssertTrue(status.label.contains("No successful sync yet"), status.label)
        let form = app.collectionViews.firstMatch
        let help = form.descendants(matching: .any)["backup-sync-faq"].firstMatch
        let privacy = form.descendants(matching: .any)["backup-sync-privacy"].firstMatch
        let retry = app.buttons["backup-sync-retry"]
        for _ in 0..<8 where !retry.isHittable { app.swipeUp() }
        XCTAssertTrue(retry.isHittable)
        XCTAssertEqual(retry.label, "Sync Now")
        // Native accessibility frames can differ from 44 by floating-point rounding.
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44 - 0.001)
        XCTAssertTrue(app.staticTexts["backup-sync-protection-explanation"].exists)
        attachHistoryScreenshot(app, name: "Backup settings \(appearance)")

        let signOut = app.buttons["backup-sync-sign-out"]
        for _ in 0..<10 where !signOut.isHittable { app.swipeUp() }
        XCTAssertTrue(app.staticTexts["backup-sync-account-heading"].exists)
        XCTAssertTrue(signOut.isHittable)
        guard signOut.exists else { return }
        XCTAssertGreaterThanOrEqual(signOut.frame.height, 44 - 0.001)
        // At XXXL, scrolling to Account removes offscreen Backup rows from
        // the native accessibility tree. Compare frames only when both exist.
        if retry.exists {
            XCTAssertLessThan(retry.frame.midY, signOut.frame.midY,
                "Manual sync should remain in the backup group above the lower-priority sign-out row.")
        }

        let delete = app.buttons["backup-sync-delete"]
        for _ in 0..<10 where !delete.isHittable { app.swipeUp() }
        let dangerHeading = app.staticTexts["backup-sync-danger-heading"]
        XCTAssertTrue(dangerHeading.exists)
        XCTAssertTrue(delete.isHittable)
        guard delete.exists else { return }
        XCTAssertGreaterThanOrEqual(delete.frame.height, 44 - 0.001)
        if !accessibility {
            // Form includes card insets in the focus frame of a single-action row.
            XCTAssertEqual(delete.frame.height, signOut.frame.height, accuracy: 0.5)
            XCTAssertGreaterThan(delete.frame.width, app.frame.width * 0.8)
        }
        let deletionHint = app.staticTexts["backup-sync-delete-hint"]
        for _ in 0..<8 where !deletionHint.isHittable { app.swipeUp() }
        XCTAssertTrue(deletionHint.isHittable)
        if !accessibility {
            XCTAssertLessThanOrEqual(dangerHeading.frame.maxY, delete.frame.minY + 0.001)
            XCTAssertLessThanOrEqual(delete.frame.maxY, deletionHint.frame.minY + 0.001)
            deletionHint.tap()
            XCTAssertFalse(app.alerts["Delete Cloud Account?"].exists)
        }
        attachHistoryScreenshot(app, name: "Account and danger zones \(appearance)")
        for _ in 0..<8 where !help.isHittable { form.swipeUp() }
        XCTAssertTrue(help.isHittable, app.debugDescription)
        XCTAssertGreaterThanOrEqual(help.frame.height, 44 - 0.001)
        if !accessibility {
            for _ in 0..<6 where !privacy.isHittable { form.swipeUp() }
            XCTAssertTrue(privacy.isHittable)
            XCTAssertGreaterThanOrEqual(privacy.frame.height, 44 - 0.001)
            XCTAssertLessThan(help.frame.height, 60)
            XCTAssertLessThan(privacy.frame.height, 60)
        }
        attachHistoryScreenshot(app, name: "Scrollable Help \(appearance)")
    }

    @MainActor
    func testFreeBusinessStillAllowsEditingDefaults() {
        let app = openCloudFixture(state: "connected", dark: true, accessibility: true)
        defer { app.terminate() }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.openBusinessRoot()
        app.buttons["Business Profile"].tap()
        XCTAssertTrue(app.navigationBars["Business Profile"].waitForExistence(timeout: 3))
        let note = app.textFields["business-profile-default-invoice-note-field"]
        let multiline = app.textViews["business-profile-default-invoice-note-field"]
        for _ in 0..<8 where !note.isHittable && !multiline.isHittable { app.swipeUp() }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "My Business free editing Dark XXXL"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(note.isHittable || multiline.isHittable, "Free business details must remain editable and scrollable.")
        XCTAssertTrue(app.buttons["business-profile-save-action"].exists)
        if note.exists { XCTAssertTrue(note.isEnabled) }
        if multiline.exists { XCTAssertTrue(multiline.isEnabled) }
    }

    @MainActor
    func testOfflineRetryKeepsTheSyncActionInPlace() {
        verifyOfflineRetryPosition(accessibility: false)
    }

    @MainActor
    func testFailedSyncShowsWhyAndOffersRetry() {
        let app = openCloudFixture(state: "sync-failed")
        defer { app.terminate() }
        let status = app.descendants(matching: .any)["backup-sync-status"].firstMatch
        let expected = NSPredicate(format: "label CONTAINS %@", "couldn’t verify the backup service’s response")
        let reasonShown = XCTNSPredicateExpectation(predicate: expected, object: status)
        XCTAssertEqual(XCTWaiter.wait(for: [reasonShown], timeout: 8), .completed)
        let retry = app.buttons["backup-sync-retry"]
        XCTAssertTrue(retry.isHittable)
        XCTAssertTrue(retry.label.contains("Try Again"), retry.label)
        attachHistoryScreenshot(app, name: "Backup sync failure reason")
    }

    @MainActor
    func testOfflineRetryKeepsTheSyncActionInPlaceAtAccessibilityXXXL() {
        verifyOfflineRetryPosition(accessibility: true)
    }

    @MainActor
    private func verifyOfflineRetryPosition(accessibility: Bool) {
        let app = openCloudFixture(state: "offline", accessibility: accessibility)
        defer { app.terminate() }
        let retry = app.buttons["backup-sync-retry"]
        for _ in 0..<8 where !retry.isHittable { app.swipeUp() }
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        let before = retry.frame.midY
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Backup offline before retry"
        shot.lifetime = .keepAlways
        add(shot)
        retry.tap()
        XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: false, timeout: 2))
        XCTAssertEqual(retry.frame.midY, before, accuracy: 2, "Retry must not move the action while status changes.")
        attachHistoryScreenshot(app, name: "Offline retry in progress \(accessibility ? "XXXL" : "default")")
        XCTAssertTrue(retry.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        XCTAssertEqual(retry.frame.midY, before, accuracy: 2)
    }

    @MainActor
    func testLocalHistoryIsReadOnlyAndExportableWithoutProOrSignIn() {
        let app = openCloudFixture(state: "history")
        defer { app.terminate() }
        let history = app.buttons["backup-sync-local-history"]
        for _ in 0..<10 where !history.isHittable { app.swipeUp() }
        XCTAssertTrue(history.isHittable)
        guard history.isHittable else { return }
        history.tap()
        XCTAssertTrue(app.navigationBars["Invoice History"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["invoice-history-explanation"].exists)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "invoice-history-row-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        guard row.exists else { return }
        row.tap()
        XCTAssertTrue(app.staticTexts["Not cloud-protected"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["invoice-mark-paid-action"].exists)
        XCTAssertFalse(app.buttons["invoice-delete-action"].exists)
        assertArchivedVisitContext(app, screenshot: "Archived invoice visit details")
        for _ in 0..<12 where !app.buttons["invoice-history-share"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["invoice-history-share"].isEnabled)
        app.buttons["invoice-history-share"].tap()
        XCTAssertTrue(app.buttons["Close"].waitForExistence(timeout: 5))
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["invoice-history-share"].exists)
    }

    @MainActor
    func testRecoveryNeedsExplicitSettingsAndConfirmation() {
        let app = openCloudFixture(state: "recovery")
        defer { app.terminate() }
        let review = app.buttons["backup-sync-review"]
        for _ in 0..<8 where !review.isHittable { app.swipeUp() }
        XCTAssertTrue(review.isHittable)
        guard review.isHittable else { return }
        attachHistoryScreenshot(app, name: "Backup recovery status")
        review.tap()
        app.buttons["backup-sync-invoice-recovery"].tap()
        XCTAssertTrue(app.navigationBars["Review Invoice History"].waitForExistence(timeout: 5))
        let save = app.buttons["invoice-recovery-continue"]
        for _ in 0..<10 where !save.isHittable || save.frame.maxY > app.frame.maxY - 44 { app.swipeUp() }
        XCTAssertTrue(save.exists && !save.isEnabled)
        XCTAssertFalse(app.buttons["Choose a Version"].exists)
        for _ in 0..<8 where !app.buttons["Use Cloud Settings"].isHittable { app.swipeDown() }
        let cloudSettings = app.buttons["Use Cloud Settings"]
        XCTAssertFalse(cloudSettings.isSelected)
        cloudSettings.tap()
        XCTAssertTrue(cloudSettings.isSelected)
        for _ in 0..<10 where !save.isHittable || save.frame.maxY > app.frame.maxY - 44 { app.swipeUp() }
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let alert = app.alerts["Keep History & Continue"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.staticTexts["The listed invoices stay on this iPhone only, with their original numbers and payments."].exists)
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Review Invoice History"].exists)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let confirm = alert.buttons["Continue"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Review Changes"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let history = app.buttons["backup-sync-local-history"]
        for _ in 0..<10 where !history.isHittable { app.swipeUp() }
        XCTAssertTrue(history.isHittable)
    }
    @MainActor
    func testCloudDeletionRequiresConfirmationAndKeepsTheNativeAppleStep() {
        let app = openCloudFixture(state: "connected")
        defer { app.terminate() }
        let delete = app.buttons["backup-sync-delete"]
        for _ in 0..<8 where !delete.isHittable { app.swipeUp() }
        XCTAssertTrue(delete.exists)
        guard delete.exists else { return }
        delete.tap()
        let alert = app.alerts["Delete Cloud Account?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCTAssertFalse(app.navigationBars["Delete Cloud Account"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["backup-sync-deletion-state"].firstMatch.exists)
        XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
        XCTAssertTrue(delete.isEnabled)
        delete.tap()
        let confirm = alert.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Delete Cloud Account"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["backup-sync-deletion-retention"].exists)
        XCTAssertTrue(app.buttons["backup-sync-deletion-apple"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["backup-sync-delete"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.descendants(matching: .any)["backup-sync-deletion-state"].firstMatch.exists)
    }

    @MainActor
    func testQueuedDeletionCanConfirmCompletionWithoutOfferingOrdinarySignIn() {
        let app = openCloudFixture(state: "pending")
        defer { app.terminate() }
        let progress = app.descendants(matching: .any)["backup-sync-deletion-state"].firstMatch
        for _ in 0..<8 where !progress.isHittable { app.swipeUp() }
        XCTAssertTrue(progress.exists)
        XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
        let statusError = app.alerts["Couldn’t Check Backup"]
        XCTAssertFalse(statusError.exists)
        let completedTitle = "Cloud Account Deleted"
        let check = app.buttons["backup-sync-deletion-check"]
        // The worker may finish before this screen opens. Both timing paths
        // must show confirmed completion without exposing ordinary sign-in.
        if !progress.label.contains(completedTitle) {
            XCTAssertTrue(progress.label.contains("Cloud Deletion in Progress"), progress.label)
            attachHistoryScreenshot(app, name: "Cloud deletion pending")
            for _ in 0..<4 where !check.isHittable { app.swipeUp() }
            XCTAssertTrue(check.isHittable)
            guard check.isHittable else { return }
            check.tap()
        }
        let notice = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ AND label CONTAINS %@", "backup-sync-deletion-state", completedTitle
        )).firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(notice.label.contains("Your records and photos stay on this iPhone."))
        XCTAssertTrue(notice.label.contains("Backup is off for this business."))
        XCTAssertTrue(app.staticTexts["backup-sync-backup-heading"].exists)
        XCTAssertFalse(check.exists)
        XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)

        app.navigationBars["Backup & Sync"].buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Business"].waitForExistence(timeout: 3))
        let reopen = app.buttons["backup-sync-open"]
        for _ in 0..<8 where !reopen.isHittable { app.swipeUp() }
        reopen.press(forDuration: 0.15)
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertFalse(statusError.exists)
        XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
        attachHistoryScreenshot(app, name: "Cloud account deleted with local backup off")
    }

    @MainActor
    func testConfirmedDeletionOpensEmptySetupAndKeepsPreviousBusinessAccessible() {
        continueAfterFailure = false
        for largeText in [false, true] {
            let app = openCloudFixture(state: "pending", dark: largeText, accessibility: largeText)
            defer { app.terminate() }
            let start = app.buttons["backup-sync-start-new-business"]
            let check = app.buttons["backup-sync-deletion-check"]
            if !start.waitForExistence(timeout: 3), check.exists {
                for _ in 0..<8 where !check.isHittable { app.swipeUp() }
                check.tap()
            }
            XCTAssertTrue(start.waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
            for _ in 0..<8 where !start.isHittable || start.frame.midY > app.frame.maxY - 120 { app.swipeUp() }
            XCTAssertTrue(start.isHittable)
            start.tap()
            let confirmation = app.alerts["Start a New Business?"]
            XCTAssertTrue(confirmation.buttons["Start New Business"].waitForExistence(timeout: 4))
            confirmation.buttons["Start New Business"].tap()

            let backup = app.buttons["backup-sync-restore"]
            XCTAssertTrue(backup.waitForExistence(timeout: 10))
            XCTAssertFalse(app.tabBars.buttons["Clients"].exists)
            // Relaunch with the same test path to verify the fresh workspace is persisted.
            app.terminate()
            app.launch()
            XCTAssertTrue(backup.waitForExistence(timeout: 8))
            backup.tap()
            XCTAssertTrue(app.buttons["backup-sync-sign-in"].waitForExistence(timeout: 5))
            let previous = app.buttons["backup-sync-previous-businesses"]
            for _ in 0..<8 where !previous.isHittable || previous.frame.midY > app.frame.maxY - 120 { app.swipeUp() }
            XCTAssertTrue(previous.isHittable)
            previous.tap()
            let oldBusiness = app.buttons["previous-business-original"]
            XCTAssertTrue(oldBusiness.waitForExistence(timeout: 5))
            oldBusiness.tap()
            XCTAssertTrue(app.navigationBars["Previous Business"].waitForExistence(timeout: 5), app.debugDescription)
            attachHistoryScreenshot(app, name: largeText ? "Previous business at largest text size" : "Previous business archive")
            let clients = app.buttons["previous-business-clients"]
            for _ in 0..<8 where !clients.isHittable || clients.frame.midY > app.frame.maxY - 90 { app.swipeUp() }
            XCTAssertTrue(clients.isHittable, app.debugDescription)
            clients.tap()
            XCTAssertTrue(app.navigationBars["Clients"].waitForExistence(timeout: 5), app.debugDescription)
            let oldClient = app.buttons.matching(identifier: "previous-business-client")
                .matching(NSPredicate(format: "label == %@", "Casey Bennett")).firstMatch
            XCTAssertTrue(oldClient.waitForExistence(timeout: 5), app.debugDescription)
            oldClient.tap()
            XCTAssertTrue(app.navigationBars["Casey Bennett"].waitForExistence(timeout: 5), app.debugDescription)
            XCTAssertFalse(app.buttons["Add Client"].exists)
        }
    }

    @MainActor
    func testManualDeletionHasBillingGuidanceAndRequiresItsOwnConfirmation() {
        for largeText in [false, true] {
            let app = openCloudFixture(state: "connected", dark: largeText, accessibility: largeText)
            let delete = app.buttons["backup-sync-delete"]
            // iOS 18 can report a partially visible large-text row as hittable
            // while its center lies beneath the bottom safe area.
            for _ in 0..<10 where !delete.isHittable || delete.frame.maxY > app.frame.maxY - 60 { app.swipeUp() }
            XCTAssertTrue(delete.isHittable)
            guard delete.isHittable else { app.terminate(); return }
            delete.tap()
            let confirmation = app.alerts["Delete Cloud Account?"]
            let confirm = confirmation.buttons["Delete"]
            XCTAssertTrue(confirmation.buttons["Cancel"].waitForExistence(timeout: 3))
            XCTAssertTrue(confirmation.buttons["Cancel"].isHittable)
            XCTAssertTrue(confirm.waitForExistence(timeout: 3))
            guard confirm.exists else { app.terminate(); return }
            confirm.tap()
            let manage = app.buttons["backup-sync-deletion-subscriptions"]
            XCTAssertTrue(manage.waitForExistence(timeout: 3))
            let manual = app.buttons["backup-sync-deletion-session"]
            for _ in 0..<12 where !manual.isHittable { app.swipeUp() }
            XCTAssertTrue(manual.isHittable)
            guard manual.isHittable else { app.terminate(); return }
            attachHistoryScreenshot(app, name: "Deletion fallback \(largeText ? "AX dark" : "light")")
            manual.tap()
            let fallbackAlert = app.alerts["Delete Cloud Account?"]
            let final = fallbackAlert.buttons.matching(
                identifier: "backup-sync-deletion-session-confirm"
            ).firstMatch
            XCTAssertTrue(final.waitForExistence(timeout: 3))
            let cancel = fallbackAlert.buttons["Cancel"]
            XCTAssertTrue(cancel.isHittable)
            XCTAssertFalse(app.descendants(matching: .any)["backup-sync-deletion-state"].firstMatch.exists)
            guard final.exists && cancel.isHittable else { app.terminate(); return }
            cancel.tap()
            XCTAssertTrue(fallbackAlert.waitForNonExistence(timeout: 3))
            XCTAssertTrue(app.navigationBars["Delete Cloud Account"].exists)
            XCTAssertTrue(manual.isEnabled)
            XCTAssertFalse(app.descendants(matching: .any)["backup-sync-deletion-state"].firstMatch.exists)
            manual.tap()
            XCTAssertTrue(final.waitForExistence(timeout: 3))
            final.tap()
            XCTAssertTrue(app.descendants(matching: .any)["backup-sync-deletion-state"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
            app.terminate()
        }
    }

    @MainActor
    func testHistoryEntryPointsAtAccessibilityXXXLInDarkMode() {
        let app = openCloudFixture(state: "history", dark: true, accessibility: true)
        defer { app.terminate() }
        let history = app.buttons["backup-sync-local-history"]
        for _ in 0..<12 where !history.exists || !history.isHittable { app.swipeUp() }
        XCTAssertTrue(history.isHittable)
        guard history.isHittable else { return }
        history.tap()
        guard verifyHistoryDetailAndReturn(app, export: true) else { return }
        XCTAssertTrue(app.navigationBars["Backup & Sync"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        openInvoiceListHistory(app)
        guard verifyHistoryDetailAndReturn(app, export: false) else { return }
        XCTAssertTrue(app.navigationBars["Invoices"].waitForExistence(timeout: 3))

        // Reopen the same persisted archive, without either fixture reseeder.
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_CLOUD_STATE")
        app.launch()
        selectClients(app)
        openInvoiceListHistory(app)
        guard verifyHistoryDetailAndReturn(app, export: false) else { return }
        XCTAssertTrue(app.navigationBars["Invoices"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func openInvoiceListHistory(_ app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.buttons["Business"].waitForExistence(timeout: 3))
        app.openBusinessRoot()
        let invoices = app.buttons["Invoices"]
        // Returning from Backup & Sync preserves the Business list's scroll.
        for _ in 0..<8 where !invoices.isHittable { app.swipeDown() }
        for _ in 0..<8 where !invoices.isHittable { app.swipeUp() }
        XCTAssertTrue(invoices.isHittable)
        guard invoices.isHittable else { return }
        invoices.press(forDuration: 0.15)
        XCTAssertTrue(app.navigationBars["Invoices"].waitForExistence(timeout: 3))
        let history = app.buttons["Invoice History"].firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 3))
        history.tap()
    }

    @MainActor
    private func verifyHistoryDetailAndReturn(_ app: XCUIApplication, export: Bool) -> Bool {
        XCTAssertTrue(app.navigationBars["Invoice History"].waitForExistence(timeout: 3))
        attachHistoryScreenshot(app, name: "History Dark XXXL List")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "invoice-history-row-")).firstMatch
        // At accessibility5 the explanation fills the first screen, so the
        // native List has not materialized the invoice row until it is scrolled.
        for _ in 0..<12 where !row.exists || !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        guard row.exists else { return false }
        attachHistoryScreenshot(app, name: "History Dark XXXL Invoice Row")
        row.tap()
        XCTAssertTrue(app.staticTexts["Not cloud-protected"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["invoice-mark-paid-action"].exists)
        XCTAssertFalse(app.buttons["invoice-delete-action"].exists)
        attachHistoryScreenshot(app, name: "History Dark XXXL Detail")
        if export {
            assertArchivedVisitContext(app, screenshot: "Archived invoice visit details dark XXXL")
            let share = app.buttons["invoice-history-share"]
            for _ in 0..<20 where !share.exists || !share.isHittable { app.swipeUp() }
            XCTAssertTrue(share.isHittable && share.isEnabled)
            guard share.isHittable else { return false }
            attachHistoryScreenshot(app, name: "History Dark XXXL Export Action")
            share.tap()
            let close = app.buttons["Close"]
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            close.tap()
            // The system share UI is hosted by another process. App-idle does
            // not imply its dismissal completed; don't tap a covered Back.
            XCTAssertTrue(close.waitForNonExistence(timeout: 5))
            guard !close.exists else { return false }
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Invoice History"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        return true
    }

    @MainActor
    private func assertArchivedVisitContext(_ app: XCUIApplication, screenshot: String) {
        let visit = app.descendants(matching: .any)["invoice-history-visit-context"].firstMatch
        for _ in 0..<12 where !visit.isHittable { app.swipeUp() }
        XCTAssertTrue(visit.isHittable)
        XCTAssertTrue(visit.label.hasPrefix("Willow Creek Stables"))
        XCTAssertTrue(visit.label.contains("100 Willow Creek Road"))
        attachHistoryScreenshot(app, name: screenshot)
    }

    @MainActor
    private func attachHistoryScreenshot(_ app: XCUIApplication, name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func openCloudFixture(state: String, dark: Bool = false, accessibility: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "CloudDeletion-\(UUID().uuidString)"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "app-store-showcase"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_CLOUD_STATE"] = state
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = "read-only"
        if dark { app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark" }
        if accessibility { app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5" }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.openBusinessRoot()
        for _ in 0..<12 where !app.buttons["backup-sync-open"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["backup-sync-open"].waitForExistence(timeout: 3))
        app.buttons["backup-sync-open"].press(forDuration: 0.15)
        XCTAssertTrue(app.navigationBars["Backup & Sync"].waitForExistence(timeout: 3))
        return app
    }

    @MainActor
    private func selectClients(_ app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.buttons["Clients"].waitForExistence(timeout: 5))
        let clients = app.tabBars.buttons["Clients"]
        if #available(iOS 26, *) {
            // The floating tab accepts its normal center, not its lower label.
            clients.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.15)
        } else {
            // The legacy runner's default point can land above the active area.
            clients.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
        }
        if !app.navigationBars["Clients"].waitForExistence(timeout: 3),
           !app.tabBars.buttons["Clients"].isSelected {
            // A launch-time iOS 18 snapshot can still use the previous tab
            // geometry. Retry at the lower interior only after observing that
            // the original tap did not select Clients.
            if #available(iOS 26, *) {
                clients.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            } else {
                clients.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
            }
        }
        XCTAssertTrue(app.navigationBars["Clients"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testOptionalBackupIsAccessibleWithoutProInLightMode() {
        verifyAccountSurface(dark: false, accessibility: false)
    }

    @MainActor
    func testSigningInProgressReplacesAppleButtonWithoutAddingARow() {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "BackupSigningIn-\(UUID().uuidString)"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "app-store-showcase"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_CLOUD_STATE"] = "signing-in"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        app.openBusinessRoot()
        let backup = app.buttons["backup-sync-open"]
        for _ in 0..<12 where !backup.isHittable || backup.frame.maxY > app.frame.maxY - 60 {
            app.swipeUp()
        }
        XCTAssertTrue(backup.isHittable)
        backup.tap()

        let apple = app.buttons["backup-sync-sign-in"]
        let progress = app.descendants(matching: .any)["backup-sync-signing-in"].firstMatch
        let continueLocally = app.buttons["backup-sync-continue-local"]
        XCTAssertTrue(progress.waitForExistence(timeout: 5))
        XCTAssertFalse(apple.exists && apple.isHittable && apple.isEnabled)
        XCTAssertFalse(continueLocally.isEnabled)
        XCTAssertEqual(progress.frame.midX, continueLocally.frame.midX, accuracy: 2)
        XCTAssertEqual(progress.frame.height, 50, accuracy: 2)
        XCTAssertLessThan(progress.frame.maxY, continueLocally.frame.minY)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Inline Backup & Sync sign-in progress"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    @MainActor
    func testOptionalBackupIsReadableInDarkMode() {
        verifyAccountSurface(dark: true, accessibility: false)
    }

    @MainActor
    func testOptionalBackupIsReadableAtAccessibilityXXXL() {
        verifyAccountSurface(dark: true, accessibility: true)
    }

    @MainActor
    func testRestoreEntryIsAvailableBeforeBusinessSetupOrPurchase() {
        verifyRestoreEntry(accessibility: false)
    }

    @MainActor
    func testRestoreSheetKeepsLargestAccessibilityTextSize() {
        verifyRestoreEntry(accessibility: true)
    }

    @MainActor
    private func verifyRestoreEntry(accessibility: Bool) {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "BackupFresh-\(UUID().uuidString)"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "owner-setup"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = "read-only"
        if accessibility { app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5" }
        app.launch()
        defer { app.terminate() }
        let restore = app.buttons["backup-sync-restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        guard restore.exists else { return }
        restore.tap()
        XCTAssertTrue(app.navigationBars["Backup & Sync"].waitForExistence(timeout: 3))
        if accessibility {
            let benefits = app.staticTexts["backup-sync-unavailable"]
            XCTAssertTrue(benefits.waitForExistence(timeout: 3))
            XCTAssertGreaterThan(benefits.frame.height, 80, "The restore sheet must inherit the presenting screen’s Dynamic Type size.")
        }
        XCTAssertFalse(app.navigationBars["FarrierFlow Pro"].exists)
        XCTAssertTrue(app.buttons["Done"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["onboarding-welcome"].exists)
    }

    @MainActor
    private func verifyAccountSurface(dark: Bool, accessibility: Bool) {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "BackupSurface-\(UUID().uuidString)"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "app-store-showcase"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = "read-only"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = dark ? "dark" : "light"
        if accessibility { app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5" }
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.tabBars.buttons["Clients"].waitForExistence(timeout: 5))
        app.tabBars.buttons["Clients"].tap()
        app.openBusinessRoot()
        let backup = app.buttons["backup-sync-open"]
        for _ in 0..<12 where !backup.isHittable || backup.frame.maxY > app.frame.maxY - 60 {
            app.swipeUp()
        }
        XCTAssertTrue(backup.waitForExistence(timeout: 3))
        XCTAssertTrue(backup.isHittable)
        guard backup.isHittable else { return }
        backup.tap()
        XCTAssertTrue(app.navigationBars["Backup & Sync"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["backup-sync-unavailable"].exists)
        XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
        let continueLocally = app.buttons["backup-sync-continue-local"]
        for _ in 0..<6 where !continueLocally.isHittable { app.swipeUp() }
        XCTAssertTrue(continueLocally.isHittable)
        XCTAssertEqual(continueLocally.frame.midX, app.frame.midX, accuracy: 2)
        XCTAssertEqual(app.staticTexts["backup-sync-unavailable"].label, "Your records remain on this iPhone.")
        XCTAssertFalse(app.staticTexts["Optional. Free for every user."].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Backup & Sync \(dark ? "Dark" : "Light") \(accessibility ? "XXXL" : "Default")"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
