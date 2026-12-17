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
    @MainActor func testHorseLibraryHistoryPhotoAndModeSwitch() {
        let app = launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["client-library-title"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["client-horse-Milo"].waitForExistence(timeout: 10))
        let upcoming = app.staticTexts["Next Appointment"]
        XCTAssertTrue(upcoming.exists)
        XCTAssertFalse(app.staticTexts["client-updated"].exists)
        XCTAssertFalse(app.staticTexts["Horses"].exists)
        XCTAssertFalse(app.staticTexts["Last Updated"].exists)
        XCTAssertLessThan(upcoming.frame.midY, app.buttons["client-horse-Milo"].frame.minY)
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
        let photo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "View photo from")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        capture("Client-facing shared visit with selected photo")
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).press(forDuration: 0.1)
        XCTAssertTrue(app.navigationBars["Photo"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["Shared visit photo"].firstMatch.waitForExistence(timeout: 5))
        capture("Client opens a selected private photo")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["client-library-title"].waitForExistence(timeout: 10), "Private navigation and content clear on background")
        XCTAssertTrue(app.buttons["client-horse-Milo"].waitForExistence(timeout: 10))
        app.buttons["client-account"].tap()
        app.buttons["client-app-mode"].tap()
        app.buttons["switch-farrier"].tap()
        XCTAssertTrue(app.tabBars.buttons["Clients"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Clients"].tap()
        XCTAssertTrue(app.staticTexts["Alex Carter"].waitForExistence(timeout: 5), "Switching preserves existing business records")
    }
    @MainActor func testJoinValidationFailureAndSuccess() {
        let app = launch("empty")
        defer { app.terminate() }
        let join = app.buttons["client-join"]
        XCTAssertTrue(join.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["No Shared Records Yet"].exists)
        XCTAssertTrue(join.isHittable)
        XCTAssertGreaterThanOrEqual(join.frame.height, 44)
        XCTAssertLessThan(join.frame.height, 56)
        XCTAssertGreaterThan(join.frame.width, app.frame.width * 0.80)
        XCTAssertFalse(app.staticTexts["Next Appointment"].exists)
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
        XCTAssertTrue(app.staticTexts["Next Appointment"].waitForExistence(timeout: 15))
        capture("Horse Owner library at largest text in Dark mode")
        let horse = app.buttons["client-horse-Milo"]
        reveal(horse, in: app)
        XCTAssertTrue(horse.waitForExistence(timeout: 15))
        XCTAssertGreaterThan(horse.frame.height, 80)
        app.buttons["client-account"].tap()
        XCTAssertTrue(app.navigationBars["Account"].waitForExistence(timeout: 5))
        capture("Horse Owner account and connections at largest text")
        app.navigationBars["Account"].buttons.firstMatch.tap()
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
        XCTAssertTrue(app.staticTexts["client-library-title"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.navigationBars["Milo"].exists)
        XCTAssertFalse(app.staticTexts["Milo was comfortable today. Keep an eye on the left front hoof."].exists)
    }
    @MainActor func testClientDeletionKeepsLocalFarrierRecordsAndConfirmsCompletion() {
        let app = launch()
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["client-account"].waitForExistence(timeout: 15)); app.buttons["client-account"].tap()
        let delete = app.buttons["client-delete-account"]
        reveal(delete, in: app); delete.tap()
        let begin = app.buttons["Delete Cloud Account"].firstMatch
        XCTAssertTrue(begin.waitForExistence(timeout: 5)); begin.tap()
        let confirm = app.buttons["Continue"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        let fallback = app.buttons["Delete Without Apple Confirmation"]
        XCTAssertTrue(fallback.waitForExistence(timeout: 5)); reveal(fallback, in: app); fallback.tap()
        let finalDelete = app.buttons["Delete Cloud Account"].firstMatch
        XCTAssertTrue(finalDelete.waitForExistence(timeout: 5)); finalDelete.tap()
        XCTAssertTrue(app.staticTexts["Deletion is queued. You can check its status in Account."].waitForExistence(timeout: 10))
        app.navigationBars["Delete Cloud Account"].buttons.firstMatch.tap()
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
        XCTAssertTrue(app.staticTexts["client-library-title"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["client-sign-in"].exists)
        XCTAssertFalse(app.tabBars.buttons["Business"].exists)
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
        XCTAssertTrue(app.navigationBars["Client Sharing"].waitForExistence(timeout: 5))
        let toggle = app.switches["Milo"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        capture("Farrier chooses horses for a private invitation")
        let create = app.buttons["sharing-create-invitation"]
        reveal(create, in: app); create.tap()
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5)); close.tap()
        XCTAssertTrue(app.staticTexts["Invitation Pending"].waitForExistence(timeout: 5))
        let revoke = app.buttons["Revoke Access"]
        reveal(revoke, in: app); revoke.tap()
        let confirm = app.buttons["Remove Access"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        XCTAssertTrue(create.waitForExistence(timeout: 5))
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
        XCTAssertTrue(status.label.contains("Client not connected"))
        capture("Preview explains why publishing to this client is unavailable")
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
        let completed = app.segmentedControls["schedule-status-tabs"].buttons["Completed"]
        completed.press(forDuration: 0.1)
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: completed)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed, app.debugDescription)
        let row = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS[c] %@",
                                                   "appointment-row-North Field", "Completed")).firstMatch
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
