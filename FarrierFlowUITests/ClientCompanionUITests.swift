import XCTest

final class ClientCompanionUITests: XCTestCase {
    override func setUp() { super.setUp(); continueAfterFailure = false }
    @MainActor private func launch(_ mode: String = "library", accessibility: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "ClientCompanion-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = mode == "chooser" ? "owner-setup" : "visit-summary"
        app.launchEnvironment["FARRIERFLOW_CLIENT_FIXTURE"] = mode
        if accessibility {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
            app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        return app
    }
    @MainActor func testHorseLibraryLoadingIsCenteredAtStandardAndAccessibilityTextSizes() {
        for accessibility in [false, true] {
            let app = launch("slow-feed", accessibility: accessibility)
            defer { app.terminate() }
            let label = app.staticTexts["Loading Shared Records…"]
            XCTAssertTrue(label.waitForExistence(timeout: 5))
            XCTAssertEqual(label.frame.midX, app.frame.midX, accuracy: 2)
            capture(accessibility ? "Centered Horses loading at AX5" : "Centered Horses loading at standard size")
            XCTAssertTrue(app.buttons["client-horse-Milo"].waitForExistence(timeout: 12))
            XCTAssertFalse(label.exists)
        }
    }

    @MainActor func testHorseLibraryHistoryPhotoAndModeSwitch() {
        let app = launch()
        defer { app.terminate() }
        XCTAssertTrue(app.navigationBars["My Horses"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["client-horse-Milo"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Upcoming"].exists)
        XCTAssertFalse(app.staticTexts["Last Updated"].exists)
        capture("Horse Owner library")
        app.buttons["client-horse-Milo"].coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
        let summary = app.cells.containing(.staticText, identifier: "Trim").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        capture("Shared horse history and live upcoming appointment")
        summary.tap()
        XCTAssertTrue(app.navigationBars["Visit Summary"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Milo was comfortable today. Keep an eye on the left front hoof."].exists)
        XCTAssertFalse(app.staticTexts["SAFETY_SECRET"].exists)
        XCTAssertTrue(app.staticTexts["Milo"].exists)
        let notes = app.staticTexts["Care Notes"]
        let service = app.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH %@ AND label CONTAINS %@", "Service", "Trim"
        )).firstMatch
        XCTAssertTrue(notes.exists)
        XCTAssertTrue(service.exists)
        XCTAssertLessThan(notes.frame.minY, service.frame.minY)
        XCTAssertFalse(app.staticTexts["View Photo"].exists)
        let photo = app.buttons["View photo 1 of 1 for Milo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        capture("Client-facing shared visit with selected photo")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["Shared visit photo"].firstMatch.waitForExistence(timeout: 5))
        capture("Client opens a selected private photo")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.navigationBars["My Horses"].waitForExistence(timeout: 10), "Private navigation and content clear on background")
        XCTAssertFalse(app.images["Shared visit photo"].exists)
        XCTAssertTrue(app.buttons["client-horse-Milo"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Account")
        app.buttons["client-app-mode"].tap()
        app.buttons["switch-farrier"].tap()
        XCTAssertTrue(app.tabBars.buttons["Clients"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Clients")
        XCTAssertTrue(app.buttons["client-row-Alex Carter"].waitForExistence(timeout: 10),
                      "Switching preserves existing business records\n\(app.debugDescription)")
    }

    @MainActor func testAppointmentsShowAuthorizedHorsesAndKeepTheHorseNavigationPath() {
        let app = launch()
        defer { app.terminate() }
        let horse = app.buttons["client-horse-Milo"]
        XCTAssertTrue(horse.waitForExistence(timeout: 10))
        horse.tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))

        app.selectFarrierFlowTab("Appointments")
        XCTAssertTrue(app.navigationBars["Appointments"].waitForExistence(timeout: 5))
        let appointments = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "client-appointment-"
        ))
        let appointment = appointments.firstMatch
        XCTAssertTrue(appointment.waitForExistence(timeout: 5))
        XCTAssertEqual(appointments.count, 1)
        XCTAssertTrue(appointment.label.contains("Milo"), appointment.label)
        XCTAssertTrue(appointment.label.contains("North Field"), appointment.label)
        XCTAssertTrue(appointment.label.contains("Carter Farrier Care"), appointment.label)
        XCTAssertFalse(appointment.label.contains("Willow"), appointment.label)
        capture("Horse Owner Appointments")

        app.selectFarrierFlowTab("Account")
        XCTAssertTrue(app.navigationBars["Account"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["client-account-join"].exists)
        app.selectFarrierFlowTab("Horses")
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
    }

    @MainActor func testDirectSummaryFailureShowsRetryAndKeepsTheRoute() {
        let app = launch("summary-retry")
        defer { app.terminate() }
        let horse = app.buttons["client-horse-Milo"]
        XCTAssertTrue(horse.waitForExistence(timeout: 10))
        horse.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let summary = app.cells.containing(.staticText, identifier: "Trim").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        summary.tap()
        let retry = app.buttons["owner-summary-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Visit Summary"].exists)
        XCTAssertFalse(app.staticTexts["Care Notes"].exists)
        capture("Shared summary connection error with Retry")
        retry.tap()
        XCTAssertTrue(app.staticTexts["Care Notes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Visit Summary"].exists)
        XCTAssertFalse(retry.exists)
    }

    @MainActor func testSharedPhotoShowsLoadingThenOffersRetryAfterFailure() {
        let app = launch("photo-retry")
        defer { app.terminate() }
        let horse = app.buttons["client-horse-Milo"]
        XCTAssertTrue(horse.waitForExistence(timeout: 10))
        horse.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let summary = app.cells.containing(.staticText, identifier: "Trim").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        summary.tap()
        let photo = app.buttons["View photo 1 of 1 for Milo"]
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 5))
        let retry = app.buttons["owner-photo-retry"]
        XCTAssertTrue(app.staticTexts["Loading Photo…"].waitForExistence(timeout: 5))
        XCTAssertFalse(retry.exists)
        capture("Shared photo waits without a premature error")
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        XCTAssertTrue(retry.isHittable)
        capture("Shared photo failure offers Retry")
        retry.press(forDuration: 0.1)
        XCTAssertTrue(retry.waitForNonExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.images["Shared visit photo"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        capture("Shared photo opens after retry")
    }

    @MainActor func testHorseDetailRetriesAConnectionFailureWithoutLeavingTheRoute() {
        let app = launch("offline-retry")
        defer { app.terminate() }
        let horse = app.buttons["client-horse-Milo"]
        XCTAssertTrue(horse.waitForExistence(timeout: 10))
        horse.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
        let history = app.cells.containing(.staticText, identifier: "Trim").firstMatch
        XCTAssertTrue(history.waitForExistence(timeout: 5))

        let list = app.collectionViews.containing(.staticText, identifier: "Trim").firstMatch
        let top = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.20))
        let bottom = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        top.press(forDuration: 0.12, thenDragTo: bottom)
        let retry = app.buttons["owner-shared-refresh-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(retry.isHittable)
        XCTAssertTrue(retry.isEnabled)
        XCTAssertGreaterThanOrEqual(retry.frame.height, 44)
        XCTAssertFalse(app.navigationBars["My Horses"].exists)
        XCTAssertFalse(history.exists)
        capture("Horse Owner retries from the same redacted detail screen")

        retry.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 8))
        XCTAssertTrue(history.waitForExistence(timeout: 5))
        XCTAssertFalse(retry.exists)
    }

    @MainActor func testSigningInKeepsLibraryNavigationUsable() {
        let app = launch("sign-in")
        defer { app.terminate() }
        let signIn = app.buttons["client-sign-in"]
        let signInFrame = signIn.exists ? signIn.frame : nil
        let progress = app.descendants(matching: .any)["client-signing-in"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 10))
        if let signInFrame {
            XCTAssertEqual(progress.frame.midX, signInFrame.midX, accuracy: 3)
            XCTAssertEqual(progress.frame.midY, signInFrame.midY, accuracy: 3)
        }
        XCTAssertTrue(app.navigationBars["My Horses"].exists)
        XCTAssertTrue(app.tabBars.buttons["Horses"].isSelected)
        capture("Horse Owner uses the same inline sign-in progress")
        let horse = app.buttons["client-horse-Milo"]
        XCTAssertTrue(horse.waitForExistence(timeout: 10))
        XCTAssertFalse(progress.exists)
        horse.tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
    }

    @MainActor func testJoinValidationFailureAndSuccess() {
        let app = launch("empty")
        defer { app.terminate() }
        app.selectFarrierFlowTab("Appointments")
        XCTAssertTrue(app.staticTexts["No Upcoming Appointments"].waitForExistence(timeout: 10))
        app.selectFarrierFlowTab("Horses")
        let join = app.buttons["client-join"]
        XCTAssertTrue(join.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["No Shared Records Yet"].exists)
        XCTAssertTrue(join.isHittable)
        XCTAssertGreaterThanOrEqual(join.frame.height, 44)
        XCTAssertLessThan(join.frame.height, 56)
        XCTAssertGreaterThan(join.frame.width, app.frame.width * 0.80)
        let joinTarget = join.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        joinTarget.press(forDuration: 0.1)
        let field = app.secureTextFields["client-invitation-code"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let submit = app.navigationBars["Invitation"].buttons["Join"]
        XCTAssertFalse(submit.isEnabled)
        field.tap()
        field.typeText("FF-00000000-0000-4000-8000-000000000001." + String(repeating: "b", count: 64))
        submit.tap()
        XCTAssertTrue(app.staticTexts["This invitation is invalid, expired or already used. Ask your farrier for a new one."].waitForExistence(timeout: 5))
        app.navigationBars["Invitation"].buttons["Cancel"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(join.isHittable)
        joinTarget.press(forDuration: 0.1)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("FF-00000000-0000-4000-8000-000000000001." + String(repeating: "a", count: 64))
        submit.tap()
        XCTAssertTrue(app.buttons["client-horse-Milo"].waitForExistence(timeout: 10))
    }
    @MainActor func testLargestTextLibraryAndAccount() {
        let app = launch(accessibility: true)
        defer { app.terminate() }
        XCTAssertTrue(app.navigationBars["My Horses"].waitForExistence(timeout: 15))
        capture("Horse Owner library at largest text in Dark mode")
        let horse = app.buttons["client-horse-Milo"]
        reveal(horse, in: app)
        XCTAssertTrue(horse.waitForExistence(timeout: 15))
        XCTAssertGreaterThan(horse.frame.height, 80)
        app.selectFarrierFlowTab("Appointments")
        XCTAssertTrue(app.staticTexts["Upcoming"].waitForExistence(timeout: 5))
        capture("Horse Owner appointments at largest text")
        app.selectFarrierFlowTab("Account")
        XCTAssertTrue(app.navigationBars["Account"].waitForExistence(timeout: 5))
        capture("Horse Owner account and connections at largest text")
        app.selectFarrierFlowTab("Horses")
        reveal(horse, in: app)
        horse.press(forDuration: 0.1)
        let summary = app.cells.containing(.staticText, identifier: "Trim").firstMatch
        reveal(summary, in: app)
        XCTAssertTrue(summary.isHittable)
        summary.tap()
        XCTAssertTrue(app.navigationBars["Visit Summary"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Milo"].waitForExistence(timeout: 5))
        capture("Visit summary at largest text in Dark mode")
    }
    @MainActor func testRevokedAuthenticationClearsPrivateNavigationAndHorseTitle() {
        let app = launch("revocation"); defer { app.terminate() }
        let horse = app.buttons["client-horse-Milo"]
        XCTAssertTrue(horse.waitForExistence(timeout: 10)); horse.tap()
        XCTAssertTrue(app.navigationBars["Milo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["My Horses"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.navigationBars["Milo"].exists)
        XCTAssertFalse(app.staticTexts["Milo was comfortable today. Keep an eye on the left front hoof."].exists)
    }
    @MainActor func testClientDeletionKeepsLocalFarrierRecordsAndConfirmsCompletion() {
        let app = launch()
        defer { app.terminate() }
        app.selectFarrierFlowTab("Account")
        let delete = app.buttons["client-delete-account"]
        reveal(delete, in: app); delete.tap()
        let begin = app.buttons["Delete Cloud Account"].firstMatch
        XCTAssertTrue(begin.waitForExistence(timeout: 5)); begin.tap()
        let confirm = app.alerts["Delete Cloud Account?"].buttons["Continue"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        let fallback = app.buttons["Delete Without Apple Confirmation"]
        XCTAssertTrue(fallback.waitForExistence(timeout: 5)); reveal(fallback, in: app); fallback.tap()
        let finalDelete = app.alerts["Delete without Apple confirmation?"].buttons["Delete"]
        XCTAssertTrue(finalDelete.waitForExistence(timeout: 5)); finalDelete.tap()
        XCTAssertTrue(app.navigationBars["Account"].waitForExistence(timeout: 10))
        let status = app.buttons["Check Deletion Status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5)); status.tap()
        XCTAssertTrue(app.staticTexts["Your cloud account was deleted."].waitForExistence(timeout: 5))
        app.buttons["client-app-mode"].tap(); app.buttons["switch-farrier"].tap()
        XCTAssertTrue(app.tabBars.buttons["Clients"].waitForExistence(timeout: 5)); app.selectFarrierFlowTab("Clients")
        XCTAssertTrue(app.staticTexts["Alex Carter"].waitForExistence(timeout: 5))
    }
    @MainActor func testNewInstallChoosesHorseOwnerBeforeBusinessSetup() {
        let app = launch("chooser")
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["choose-farrier"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["choose-horse-owner"].exists)
        capture("New install chooses Farrier or Horse Owner")
        app.buttons["choose-horse-owner"].tap()
        XCTAssertTrue(app.navigationBars["My Horses"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["client-sign-in"].exists)
        XCTAssertFalse(app.tabBars.buttons["Business"].exists)
        app.selectFarrierFlowTab("Appointments")
        XCTAssertTrue(app.staticTexts["Sign In to See Appointments"].waitForExistence(timeout: 5))
        app.buttons["Open Horses"].tap()
        XCTAssertTrue(app.navigationBars["My Horses"].waitForExistence(timeout: 5))
        capture("Horse Owner sign-in and unavailable-backend state")
    }
    @MainActor func testFarrierCreatesPrivateInvitationAndCanRevokeIt() {
        let app = launch("farrier-invite")
        defer { app.terminate() }
        XCTAssertTrue(app.tabBars.buttons["Clients"].waitForExistence(timeout: 15))
        app.selectFarrierFlowTab("Clients")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Alex Carter")).firstMatch.tap()
        let sharing = app.buttons["client-sharing-open"]
        reveal(sharing, in: app); sharing.tap()
        let navigation = app.navigationBars["Client Sharing"]
        XCTAssertTrue(navigation.waitForExistence(timeout: 5))
        let toggle = app.switches["Milo"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let create = navigation.buttons["sharing-create-invitation"]
        XCTAssertTrue(create.waitForExistence(timeout: 5))
        XCTAssertFalse(create.isEnabled)
        let control = toggle.switches.firstMatch
        if control.exists {
            control.tap()
        } else {
            let tap = app.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: toggle.frame.maxX - app.frame.minX - 28, dy: toggle.frame.midY - app.frame.minY))
            tap.tap()
        }
        XCTAssertTrue(create.isEnabled, "Selecting a horse enables the invitation action")
        XCTAssertEqual(app.staticTexts["client-sharing-status"].label, "Sharing off")
        XCTAssertFalse(app.staticTexts["Checking Sharing…"].exists)
        capture("Farrier chooses horses for a private invitation")
        create.tap()
        XCTAssertTrue(app.navigationBars["Scan to Join"].waitForExistence(timeout: 5))
        let qr = app.descendants(matching: .any)["client-invitation-qr-code"].firstMatch
        XCTAssertTrue(qr.waitForExistence(timeout: 5))
        XCTAssertFalse(qr.label.contains("FF-"))
        XCTAssertTrue(app.buttons["client-invitation-share"].isEnabled)
        capture("Farrier invitation with branded QR code")
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5)); close.tap()
        XCTAssertTrue(app.staticTexts["Invitation Pending"].waitForExistence(timeout: 5))
        let revoke = app.buttons["Revoke Access"]
        reveal(revoke, in: app); revoke.tap()
        let confirm = app.alerts["End sharing?"].buttons["Revoke"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        XCTAssertTrue(create.waitForExistence(timeout: 5))
    }

    @MainActor func testClientSharingRoutesSyncConflictsToBackupAndSync() {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "ClientSharing-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "app-store-showcase"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_CLOUD_STATE"] = "appointment-conflict"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }

        app.selectFarrierFlowTab("Clients")
        let client = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Review Client")).firstMatch
        XCTAssertTrue(client.waitForExistence(timeout: 10))
        reveal(client, in: app)
        client.tap()
        let sharing = app.buttons["client-sharing-open"]
        XCTAssertTrue(sharing.waitForExistence(timeout: 5))
        reveal(sharing, in: app)
        sharing.tap()

        let recovery = app.buttons["client-sharing-open-backup"]
        XCTAssertTrue(recovery.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["client-sharing-status"].label, "Backup & Sync needs attention")
        XCTAssertFalse(app.buttons["client-sharing-retry"].exists)
        XCTAssertFalse(app.buttons["sharing-create-invitation"].exists)
        XCTAssertTrue(recovery.isHittable)
        XCTAssertGreaterThanOrEqual(recovery.frame.height, 44)
        XCTAssertLessThan(recovery.frame.height, 52)
        XCTAssertGreaterThanOrEqual(recovery.frame.width, app.frame.width - 84)
        capture("Client Sharing recovery for a backup conflict")
        recovery.tap()
        XCTAssertTrue(app.navigationBars["Backup & Sync"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["backup-sync-review"].waitForExistence(timeout: 5))
    }

    @MainActor func testClientSharingPendingBackupKeepsHorsePickerReachableAtLargestText() {
        let app = launch("farrier-invite-syncing", accessibility: true)
        defer { app.terminate() }
        app.selectFarrierFlowTab("Clients")
        let client = app.buttons["client-row-Alex Carter"]
        XCTAssertTrue(client.waitForExistence(timeout: 10))
        client.tap()
        let sharing = app.buttons["client-sharing-open"]
        reveal(sharing, in: app)
        XCTAssertTrue(sharing.isHittable)
        sharing.press(forDuration: 0.1)

        let recovery = app.buttons["client-sharing-invitation-open-backup"]
        XCTAssertTrue(recovery.waitForExistence(timeout: 5))
        XCTAssertTrue(recovery.isHittable)
        XCTAssertFalse(app.buttons["sharing-create-invitation"].exists)
        XCTAssertFalse(app.buttons["client-sharing-open-backup"].exists)
        let explanation = app.staticTexts["client-sharing-invitation-sync-note"]
        XCTAssertTrue(explanation.exists)
        let footer = recovery.frame
        XCTAssertLessThan(footer.height, app.frame.height * 0.25)
        capture("Client Sharing shows one pending backup action at largest text")
        let horse = app.switches["Milo"]
        reveal(horse, in: app)
        XCTAssertTrue(horse.isHittable)
        XCTAssertEqual(recovery.frame.minY, footer.minY, accuracy: 2)
        recovery.tap()
        XCTAssertTrue(app.navigationBars["Backup & Sync"].waitForExistence(timeout: 5))
    }

    @MainActor func testFarrierPublishesReviewedSummaryToConnectedClient() {
        let app = launch("farrier")
        defer { app.terminate() }
        openSummaryPreview(in: app)
        let publish = app.buttons["summary-publish-open"]
        XCTAssertTrue(publish.waitForExistence(timeout: 10))
        capture("Structured visit summary PDF preview")
        publish.tap()
        let confirm = app.buttons["summary-publish-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: confirm)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        XCTAssertGreaterThanOrEqual(confirm.frame.height, 44)
        XCTAssertLessThan(confirm.frame.height, 52)
        XCTAssertGreaterThanOrEqual(confirm.frame.width, app.frame.width - 48)
        XCTAssertTrue(app.staticTexts["To Alex Carter"].exists)
        XCTAssertFalse(app.staticTexts["Included"].exists)
        XCTAssertFalse(app.staticTexts["Client Library"].exists)
        XCTAssertFalse(app.staticTexts["Client"].exists)
        capture("Farrier reviews destination and selected content before publishing")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["summary-publish-success"].waitForExistence(timeout: 10))
        XCTAssertFalse(confirm.exists)
        capture("Publication confirmed after server finalization")
    }

    @MainActor func testDisconnectedClientShowsSharingDetailsAndInvitationPath() {
        let app = launch("farrier-invite")
        defer { app.terminate() }
        openSummaryPreview(in: app)
        let details = app.buttons["summary-sharing-details"]
        XCTAssertTrue(details.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["visit-summary-share"].isEnabled)
        XCTAssertFalse(app.buttons["summary-publish-open"].exists)
        let status = app.descendants(matching: .any)["summary-sharing-status"].firstMatch
        XCTAssertTrue(details.label.contains("Client not connected"))
        XCTAssertFalse(status.exists)
        capture("Preview shows the compact publishing status")
        details.tap()
        XCTAssertTrue(app.navigationBars["Review Sharing"].waitForExistence(timeout: 5))
        let openSharing = app.buttons["summary-open-client-sharing"]
        XCTAssertTrue(openSharing.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.contains("Client not connected"))
        XCTAssertFalse(app.buttons["summary-sharing-retry"].exists)
        XCTAssertFalse(app.buttons["summary-publish-confirm"].exists)
        capture("Review Sharing gives the client invitation path")
        openSharing.tap()
        XCTAssertTrue(app.navigationBars["Client Sharing"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["sharing-create-invitation"].waitForExistence(timeout: 5))
    }

    @MainActor func testReviewSharingRetryChecksTheConnectionAgain() {
        let app = launch("farrier-review-retry")
        defer { app.terminate() }
        openSummaryPreview(in: app)
        let publish = app.buttons["summary-publish-open"]
        XCTAssertTrue(publish.waitForExistence(timeout: 10))
        publish.tap()

        let retry = app.buttons["summary-sharing-retry"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        let confirm = app.buttons["summary-publish-confirm"]
        XCTAssertFalse(confirm.exists)
        retry.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(retry.exists)
    }

    @MainActor private func openSummaryPreview(in app: XCUIApplication) {
        XCTAssertTrue(app.tabBars.buttons["Schedule"].waitForExistence(timeout: 15))
        app.selectFarrierFlowTab("Schedule")
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        let completed = app.segmentedControls["schedule-status-tabs"].buttons["Completed"]
        XCTAssertTrue(completed.waitForExistence(timeout: 5))
        for _ in 0..<2 where !completed.isSelected {
            completed.tap()
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: completed)
            if XCTWaiter.wait(for: [selected], timeout: 3) == .completed { break }
        }
        XCTAssertTrue(completed.isSelected, app.debugDescription)
        let row = app.buttons["appointment-row-North Field"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5)); row.press(forDuration: 0.1)
        let visit = app.buttons["visit-view-action"]
        XCTAssertTrue(visit.waitForExistence(timeout: 5)); visit.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        let summary = app.buttons["visit-summary-action"]
        reveal(summary, in: app); summary.tap()
        let recipient = app.buttons.matching(identifier: "visit-summary-recipient").firstMatch
        XCTAssertTrue(recipient.waitForExistence(timeout: 5)); recipient.tap()
        let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Alex Carter")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.press(forDuration: 0.1)
        let chosen = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Alex Carter", "Alex Carter"),
            object: recipient
        )
        XCTAssertEqual(XCTWaiter.wait(for: [chosen], timeout: 5), .completed, app.debugDescription)
        let save = app.navigationBars["Visit Summary"].buttons["visit-summary-save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        save.tap()
        let preview = app.navigationBars["Visit Summary"].buttons["visit-summary-preview"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true AND hittable == true"), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed, app.debugDescription)
        preview.press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Preview"].waitForExistence(timeout: 5))
    }
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<12 {
            if element.exists && element.isHittable && element.frame.midY > 110 && element.frame.midY < app.frame.maxY - 85 { return }
            app.swipeUp()
        }
    }
    @MainActor private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
    }
}
