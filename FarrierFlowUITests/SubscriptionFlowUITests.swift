import XCTest

final class SubscriptionFlowUITests: XCTestCase {
    @MainActor
    func testFreeWithoutIdentityStartsReleaseOnboarding() {
        let app = launch(
            storeName: "SubscriptionWelcome-\(UUID().uuidString)",
            scenario: "owner-setup"
        )
        defer { app.terminate() }

        XCTAssertTrue(
            app.descendants(matching: .any)["onboarding-welcome"]
                .waitForExistence(timeout: 5)
        )
        XCTAssertFalse(app.textFields["business-profile-name-field"].exists)
    }

    @MainActor
    func testFreeProfileOffersFullAccessAndManualSubscriptionFromBusiness() {
        let app = launch(storeName: "SubscriptionFree-\(UUID().uuidString)")
        defer { app.terminate() }
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["subscription-read-only-notice"].exists)
        XCTAssertFalse(app.buttons["subscription-upgrade-invitation"].exists)
        openClients(in: app)
        XCTAssertTrue(app.buttons["Add Client"].exists)
        openBusinessSubscription(in: app).tap()
        XCTAssertTrue(app.navigationBars["Subscription"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["Support FarrierFlow’s development with an optional subscription. All features are free."].exists)
    }

    @MainActor
    func testOptionalUpgradeShowsLocalizedPlansAndPurchasesPro() {
        let app = launchUpgrade(access: "read-only")
        defer { app.terminate() }

        let monthly = app.buttons["subscription-plan-monthly"]
        let annual = app.buttons["subscription-plan-annual"]
        XCTAssertTrue(monthly.waitForExistence(timeout: 5))
        XCTAssertTrue(annual.exists)
        XCTAssertTrue(accessibilityText(of: monthly).contains("$14.99"))
        XCTAssertTrue(accessibilityText(of: monthly).contains("2 weeks free"))
        XCTAssertTrue(accessibilityText(of: annual).contains("$119.99"))
        XCTAssertTrue(accessibilityText(of: annual).contains("$10.00 per month"))
        XCTAssertTrue(accessibilityText(of: annual).contains("2 weeks free"))
        XCTAssertTrue(accessibilityText(of: annual).contains("Save 33%"))
        XCTAssertEqual(monthly.frame.midY, annual.frame.midY, accuracy: 2)
        XCTAssertLessThan(monthly.frame.minX, annual.frame.minX)
        XCTAssertFalse(monthly.isSelected)
        XCTAssertTrue(annual.isSelected)
        XCTAssertTrue(app.staticTexts["Yearly Pro"].exists)
        XCTAssertTrue(
            app.staticTexts["Save 33% compared with monthly"].exists
        )
        XCTAssertFalse(app.buttons["subscription-continue-read-only"].exists)
        let purchase = app.buttons["subscription-primary-purchase"]
        XCTAssertTrue(purchase.waitForExistence(timeout: 3))
        XCTAssertEqual(purchase.label, "Start 2-Week Free Trial")
        XCTAssertTrue(
            app.staticTexts["2 weeks free, then $119.99/year. Cancel anytime."]
                .exists
        )
        XCTAssertTrue(app.staticTexts["$10.00/month, billed annually."].exists)
        XCTAssertFalse(app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH[c] %@", "Just")
        ).firstMatch.exists)
        monthly.tap()
        XCTAssertTrue(monthly.isSelected)
        XCTAssertFalse(annual.isSelected)
        XCTAssertTrue(app.staticTexts["Monthly Pro"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Flexible monthly billing"].exists)
        annual.tap()
        XCTAssertTrue(annual.isSelected)
        XCTAssertTrue(app.staticTexts["Yearly Pro"].waitForExistence(timeout: 2))
        purchase.tap()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFreshFreeWorkspaceEntersFullAppWithoutPurchaseOrUpgradePrompt() {
        let app = launchFresh(access: "read-only")
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["today-add-first-client"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["subscription-primary-purchase"].exists)
        XCTAssertFalse(app.buttons["subscription-upgrade-invitation"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["today-add-first-client"].exists)
    }

    @MainActor
    func testPurchaseCancellationLeavesUpgradeDismissibleWithoutError() {
        let app = launchUpgrade(access: "purchase-cancellation")
        defer { app.terminate() }

        let annual = app.buttons["subscription-plan-annual"]
        XCTAssertTrue(annual.waitForExistence(timeout: 5))
        annual.tap()
        app.buttons["subscription-primary-purchase"].tap()
        XCTAssertTrue(annual.waitForExistence(timeout: 3))
        XCTAssertFalse(app.otherElements["subscription-error"].exists)
        XCTAssertTrue(app.buttons["subscription-dismiss"].isHittable)
        XCTAssertTrue(app.buttons["subscription-primary-purchase"].isEnabled)
        app.buttons["subscription-dismiss"].tap()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 3))
        openClients(in: app)
        XCTAssertTrue(app.buttons["Add Client"].isEnabled)
    }

    @MainActor
    func testPlanWithoutIntroductoryOfferUsesSubscribeAction() {
        let app = launchUpgrade(access: "no-trial")
        defer { app.terminate() }

        let monthly = app.buttons["subscription-plan-monthly"]
        XCTAssertTrue(monthly.waitForExistence(timeout: 5))
        monthly.tap()
        let purchase = app.buttons["subscription-primary-purchase"]
        XCTAssertTrue(purchase.waitForExistence(timeout: 5))
        XCTAssertEqual(purchase.label, "Subscribe")
        XCTAssertFalse(accessibilityText(of: monthly)
            .contains("free"))
        XCTAssertTrue(
            app.staticTexts[
                "$14.99/month. Renews automatically. Cancel anytime."
            ].exists
        )
    }

    @MainActor
    func testPurchaseFailureShowsRecoverableError() {
        let app = launchUpgrade(access: "purchase-failure")
        defer { app.terminate() }

        let monthly = app.buttons["subscription-plan-monthly"]
        XCTAssertTrue(monthly.waitForExistence(timeout: 5))
        monthly.tap()
        app.buttons["subscription-primary-purchase"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["subscription-error"]
                .waitForExistence(timeout: 3)
        )
    }

    @MainActor
    func testRestoreSuccessGrantsPro() {
        let app = launchUpgrade(access: "restore-success")
        defer { app.terminate() }

        let restore = app.buttons["subscription-restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        restore.tap()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSubscriptionOutageDoesNotBlockFreshSetupOrCreation() {
        let app = launchFresh(access: "outage")
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["today-add-first-client"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["subscription-upgrade-invitation"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 5))
        openBusinessSubscription(in: app).tap()
        let retry = app.buttons["subscription-retry"]
        let restore = app.buttons["subscription-restore"]
        XCTAssertTrue(retry.waitForExistence(timeout: 5))
        retry.tap()
        let result = app.descendants(matching: .any)["subscription-recovery-result"].firstMatch
        reveal(result, in: app)
        XCTAssertTrue(accessibilityText(of: result).contains("Couldn’t refresh subscription information"))
        XCTAssertFalse(app.staticTexts["We couldn’t check your subscription status"].exists)
        reveal(restore, in: app)
        restore.tap()
        let restoreFailure = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS[c] %@", "couldn’t restore purchases"),
            object: result
        )
        XCTAssertEqual(XCTWaiter.wait(for: [restoreFailure], timeout: 5), .completed)
    }

    @MainActor
    func testRestoreWithNoActivePurchaseShowsResult() {
        let app = launch(storeName: "SubscriptionRestoreEmpty-\(UUID())")
        defer { app.terminate() }
        openBusinessSubscription(in: app).tap()
        let restore = app.buttons["subscription-restore"]
        reveal(restore, in: app)
        restore.tap()
        let result = app.descendants(matching: .any)["subscription-recovery-result"].firstMatch
        reveal(result, in: app)
        XCTAssertTrue(accessibilityText(of: result).contains("No active FarrierFlow Pro subscription was found."))
    }

    @MainActor
    func testPendingVerificationDoesNotBlockFreshSetupOrCreation() {
        let app = launchFresh(access: "verification-pending")
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["today-add-first-client"].waitForExistence(timeout: 3))
        app.buttons["today-add-first-client"].tap()
        XCTAssertTrue(app.navigationBars["New Client"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testUpgradeInvitationDismissalPersistsAfterRelaunch() {
        let app = launch(storeName: "ProInvitation-\(UUID())", scenario: "invoice-ready")
        defer { app.terminate() }
        let dismiss = app.buttons["subscription-upgrade-dismiss"]
        reveal(dismiss, in: app)
        dismiss.tap()
        XCTAssertTrue(dismiss.waitForNonExistence(timeout: 3))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["subscription-upgrade-invitation"].exists)
        openClients(in: app)
        XCTAssertTrue(app.buttons["Add Client"].isEnabled)
    }

    @MainActor
    func testUpgradeCanBeClosedAndDoesNotPromptAgain() {
        let app = launchUpgrade(access: "read-only")
        defer { app.terminate() }
        XCTAssertTrue(app.buttons["subscription-dismiss"].isHittable)
        app.buttons["subscription-dismiss"].tap()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["subscription-upgrade-invitation"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["subscription-upgrade-invitation"].exists)
    }

    @MainActor
    func testProDoesNotShowUpgradeInvitationAfterCompletedWork() {
        let app = launch(storeName: "ProNoInvitation-\(UUID())", scenario: "invoice-ready", access: "full")
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["subscription-upgrade-invitation"].exists)
    }

    @MainActor
    func testOptionalProFooterHasAccessibleTargetsAtDefaultTextSize() {
        let app = launchUpgrade(access: "read-only")
        defer { app.terminate() }
        for identifier in ["subscription-restore", "Terms", "Privacy"] {
            let control = app.buttons[identifier]
            reveal(control, in: app)
            XCTAssertGreaterThanOrEqual(control.frame.width, 44, identifier)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44, identifier)
        }
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Native Restore Purchases and policy links"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["subscription-dismiss"].tap()
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testInvitationAndDismissalAtLargestTextInDarkMode() {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "ProInvitationAX-\(UUID())"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "invoice-ready"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = "read-only"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = "dark"
        app.launch()
        defer { app.terminate() }
        let viewPro = app.buttons["subscription-upgrade-invitation"]
        reveal(viewPro, in: app)
        XCTAssertGreaterThanOrEqual(viewPro.frame.height, 44)
        XCTAssertTrue(app.staticTexts["Support FarrierFlow"].exists)
        XCTAssertTrue(app.staticTexts["Every feature stays free."].exists)
        let dismiss = app.buttons["subscription-upgrade-dismiss"]
        reveal(dismiss, in: app)
        XCTAssertGreaterThanOrEqual(dismiss.frame.height, 44)
        XCTAssertGreaterThanOrEqual(dismiss.frame.width, 44)
        XCTAssertEqual(dismiss.label, "Dismiss Pro invitation")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Optional Pro invitation, dark, largest text"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        dismiss.tap()
        XCTAssertTrue(dismiss.waitForNonExistence(timeout: 3))
    }

    @MainActor
    private func launch(
        storeName: String,
        scenario: String? = nil,
        access: String = "read-only"
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = storeName
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = access
        if let scenario {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = scenario
        }
        app.launch()
        return app
    }

    @MainActor
    private func launchFresh(access: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = "Subscription-\(UUID().uuidString)"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "owner-setup"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SUBSCRIPTION_ACCESS"] = access
        app.launch()
        let getStarted = app.buttons["onboarding-briefing-continue"]
        XCTAssertTrue(waitUntilEnabled(getStarted))
        let name = app.textFields["business-profile-name-field"]
        for _ in 0..<2 where !name.exists {
            getStarted.tap()
            _ = name.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(name.exists)
        for _ in 0..<2 where !app.keyboards.firstMatch.exists {
            name.tap()
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        name.typeText("Carter Field Farrier")
        let save = app.buttons["business-profile-save-action"]
        let today = app.navigationBars["Today"]
        for _ in 0..<2 where !today.exists {
            XCTAssertTrue(save.isHittable)
            save.tap()
            _ = today.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(today.exists)
        return app
    }

    @MainActor
    private func launchUpgrade(access: String) -> XCUIApplication {
        let app = launch(storeName: "Upgrade-\(UUID())", scenario: "invoice-ready", access: access)
        XCTAssertTrue(app.staticTexts["today-date"].waitForExistence(timeout: 5))
        let invitation = app.buttons["subscription-upgrade-invitation"]
        reveal(invitation, in: app)
        invitation.tap()
        XCTAssertTrue(app.buttons["subscription-dismiss"].waitForExistence(timeout: 3))
        return app
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable)
    }

    @MainActor
    private func waitUntilEnabled(_ element: XCUIElement) -> Bool {
        guard element.waitForExistence(timeout: 5) else { return false }
        let enabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true"),
            object: element
        )
        return XCTWaiter.wait(for: [enabled], timeout: 3) == .completed
    }

    @MainActor
    private func openClients(in app: XCUIApplication) {
        let clients = app.tabBars.buttons["Clients"]
        for _ in 0..<2 {
            clients.tap()
            if app.navigationBars["Clients"].waitForExistence(timeout: 2) {
                return
            }
        }
        XCTFail("Clients did not open")
    }

    @MainActor
    private func openBusinessSubscription(in app: XCUIApplication) -> XCUIElement {
        app.openBusinessRoot()
        let subscription = app.buttons["Subscription"]
        for _ in 0..<5 where !subscription.isHittable { app.swipeUp() }
        XCTAssertTrue(subscription.waitForExistence(timeout: 3))
        return subscription
    }

    @MainActor
    private func accessibilityText(of element: XCUIElement) -> String {
        [element.label, element.value as? String]
            .compactMap { $0 }
            .joined(separator: " ")
    }
}
