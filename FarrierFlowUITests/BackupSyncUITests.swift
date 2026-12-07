import XCTest

final class BackupSyncUITests: XCTestCase {
    @MainActor
    func testPhoneOnlyConflictsIdentifyTheCustomerBeforeAnyChoice() {
        for largeText in [false, true] {
            let app = openCloudFixture(state: "conflicts", dark: largeText, accessibility: largeText)
            let review = app.buttons["backup-sync-review"]
            XCTAssertTrue(review.waitForExistence(timeout: 5))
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
            let apply = app.buttons["Apply Reviewed Choices"]
            for _ in 0..<10 where !apply.exists { app.swipeUp() }
            XCTAssertFalse(apply.isEnabled)
            app.terminate()
        }
    }
    @MainActor
    func testBackupSettingsHierarchyIsCompactAndNative() {
        verifySettingsHierarchy(dark: false, accessibility: false)
    }

    @MainActor
    func testBackupSettingsHierarchyRemainsReadableInDarkModeAtAccessibilityXXXL() {
        verifySettingsHierarchy(dark: true, accessibility: true)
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
        let backup = app.staticTexts["backup-sync-backup-heading"]
        XCTAssertTrue(backup.waitForExistence(timeout: 3))
        guard backup.exists else { return }
        XCTAssertFalse(app.tabBars.element.exists, "The settings detail should hide the app tab bar.")
        let status = app.descendants(matching: .any)["backup-sync-status"]
        XCTAssertTrue(status.exists)
        // This connected-account fixture has no sync runtime or completed backup.
        XCTAssertTrue(status.label.contains("Waiting to Sync"), status.label)
        XCTAssertTrue(status.label.contains("No successful sync yet"), status.label)
        let retry = app.buttons["backup-sync-retry"]
        for _ in 0..<8 where !retry.isHittable { app.swipeUp() }
        XCTAssertTrue(retry.isHittable)
        // Native accessibility frames can differ from 44 by floating-point rounding.
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44 - 0.001)
        XCTAssertTrue(app.staticTexts["backup-sync-protection-explanation"].exists)
        attachHistoryScreenshot(app, name: "Backup settings \(dark ? "Dark XXXL" : "Light")")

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
        XCTAssertTrue(app.staticTexts["backup-sync-danger-heading"].exists)
        XCTAssertTrue(delete.isHittable)
        guard delete.exists else { return }
        XCTAssertGreaterThanOrEqual(delete.frame.height, 44 - 0.001)
        let deletionHint = app.staticTexts["backup-sync-delete-hint"]
        for _ in 0..<8 where !deletionHint.isHittable { app.swipeUp() }
        XCTAssertTrue(deletionHint.isHittable)
        attachHistoryScreenshot(app, name: "Account and danger zones \(dark ? "Dark XXXL" : "Light")")
    }

    @MainActor
    func testFreeBusinessStillAllowsEditingDefaults() {
        let app = openCloudFixture(state: "connected", dark: true, accessibility: true)
        defer { app.terminate() }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.openBusinessRoot()
        app.buttons["Business Profile"].tap()
        XCTAssertTrue(app.navigationBars["My Business"].waitForExistence(timeout: 3))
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
        for _ in 0..<8 where !app.buttons["Use Cloud Settings"].isHittable { app.swipeDown() }
        app.buttons["Use Cloud Settings"].tap()
        for _ in 0..<10 where !save.isHittable || save.frame.maxY > app.frame.maxY - 44 { app.swipeUp() }
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let alert = app.alerts["Keep History & Continue"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@",
            "Invoices stay on this iPhone only, with unchanged numbers and payments.")).firstMatch.exists)
        let cancel = alert.buttons["Cancel"]
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.navigationBars["Review Invoice History"].exists)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let confirm = alert.buttons["Keep History & Continue"]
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
        XCTAssertFalse(app.staticTexts["backup-sync-deletion-state"].exists)
        XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
        XCTAssertTrue(delete.isEnabled)
        delete.tap()
        let confirm = alert.buttons["Delete Cloud Account"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()
        XCTAssertTrue(app.navigationBars["Delete Cloud Account"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["backup-sync-deletion-retention"].exists)
        XCTAssertTrue(app.buttons["backup-sync-deletion-apple"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["backup-sync-delete"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["backup-sync-deletion-state"].exists)
    }

    @MainActor
    func testQueuedDeletionCanConfirmCompletionWithoutOfferingOrdinarySignIn() {
        let app = openCloudFixture(state: "pending")
        defer { app.terminate() }
        let progress = app.staticTexts["backup-sync-deletion-state"]
        for _ in 0..<8 where !progress.isHittable { app.swipeUp() }
        XCTAssertTrue(progress.exists)
        XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
        let check = app.buttons["backup-sync-deletion-check"]
        // The worker may finish before this screen opens. Both timing paths
        // must show confirmed completion without exposing ordinary sign-in.
        if app.staticTexts["Cloud account deletion is complete. Your records and photos on this iPhone have been kept."].exists {
            XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
            return
        }
        for _ in 0..<4 where !check.isHittable { app.swipeUp() }
        XCTAssertTrue(check.isHittable)
        guard check.isHittable else { return }
        check.tap()
        XCTAssertTrue(app.staticTexts["Cloud account deletion is complete. Your records and photos on this iPhone have been kept."].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["backup-sync-sign-in"].exists)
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
            let confirm = confirmation.buttons["Delete Cloud Account"]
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
            XCTAssertFalse(app.staticTexts["backup-sync-deletion-state"].exists)
            guard final.exists && cancel.isHittable else { app.terminate(); return }
            cancel.tap()
            XCTAssertTrue(fallbackAlert.waitForNonExistence(timeout: 3))
            XCTAssertTrue(app.navigationBars["Delete Cloud Account"].exists)
            XCTAssertTrue(manual.isEnabled)
            XCTAssertFalse(app.staticTexts["backup-sync-deletion-state"].exists)
            manual.tap()
            XCTAssertTrue(final.waitForExistence(timeout: 3))
            final.tap()
            XCTAssertTrue(app.staticTexts["backup-sync-deletion-state"].waitForExistence(timeout: 5))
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
        selectClients(app)
        XCTAssertTrue(app.tabBars.buttons["Business"].waitForExistence(timeout: 3))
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
            let benefits = app.staticTexts["backup-sync-benefits"]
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
        XCTAssertTrue(app.staticTexts["backup-sync-benefits"].exists)
        let signIn = app.buttons["backup-sync-sign-in"]
        for _ in 0..<6 where !signIn.isHittable { app.swipeUp() }
        XCTAssertTrue(signIn.exists)
        XCTAssertFalse(signIn.isEnabled, "The isolated UI host must not authenticate against Dev.")
        XCTAssertGreaterThanOrEqual(signIn.frame.height, 44)
        let privacy = app.staticTexts["backup-sync-privacy"]
        for _ in 0..<6 where !privacy.isHittable { app.swipeUp() }
        XCTAssertTrue(privacy.isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "Backup & Sync \(dark ? "Dark" : "Light") \(accessibility ? "XXXL" : "Default")"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
