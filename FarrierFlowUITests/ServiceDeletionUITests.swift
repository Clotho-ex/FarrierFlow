import XCTest

final class ServiceDeletionUITests: XCTestCase {
    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testNativeAlertCancelsAndDeletesOnlyAfterConfirmation() {
        let store = "ServiceDelete-\(UUID().uuidString)"
        var app = launch(store)
        openServices(in: app)
        app.buttons["service-add-action"].tap()
        let name = app.textFields["service-name-field"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        name.typeText("Delete Me")
        let price = app.textFields["service-price-field"]
        price.tap()
        price.typeText("50")
        app.buttons["Save"].tap()
        let row = app.buttons["service-row-Delete Me"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        app.buttons["service-edit-action"].tap()
        XCTAssertTrue(app.textFields["service-name-field"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.textFields["service-name-field"].value as? String, "Delete Me")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Delete Me"].waitForExistence(timeout: 3))
        let archive = app.buttons["service-archive-action"]
        XCTAssertTrue(archive.waitForExistence(timeout: 3))
        XCTAssertLessThan(app.buttons["service-edit-action"].frame.midX, archive.frame.midX)
        XCTAssertLessThan(archive.frame.midX, app.buttons["service-delete-action"].frame.midX)
        archive.tap()
        XCTAssertTrue(app.navigationBars["Services"].waitForExistence(timeout: 3))
        row.tap()
        XCTAssertTrue(app.buttons["service-reactivate-action"].waitForExistence(timeout: 3))
        app.buttons["service-reactivate-action"].tap()
        XCTAssertTrue(archive.waitForExistence(timeout: 3))
        openConfirmation(in: app)
        let alert = app.alerts["Delete Service?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        capture(app, "Native service deletion light")
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Delete Me"].waitForExistence(timeout: 3))

        openConfirmation(in: app)
        app.buttons["service-delete-confirmation"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Services"].waitForExistence(timeout: 3))
        XCTAssertFalse(row.exists)
        app.terminate()
        app = launch(store)
        defer { app.terminate() }
        openServices(in: app)
        XCTAssertTrue(app.buttons["service-row-Trim"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["service-row-Delete Me"].exists)
    }

    @MainActor
    func testLargestTextDeletionKeepsRecordedWorkAfterRelaunch() {
        let app = launch("ServiceHistory-\(UUID().uuidString)", largestText: true)
        defer { app.terminate() }
        openServices(in: app)
        let row = app.buttons["service-row-Trim"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        let tabs = app.segmentedControls["service-history-tabs"]
        reveal(tabs, in: app)
        tabs.buttons["Recorded Work"].tap()
        let deletion = app.buttons["service-delete-action"]
        reveal(deletion, in: app)
        XCTAssertTrue(deletion.isEnabled)
        capture(app, "Centered text-only service deletion AX dark")
        deletion.tap()
        let alert = app.alerts["Delete Service?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Removes it from horse defaults and appointment plans.")
        ).firstMatch.exists)
        app.buttons["service-delete-confirmation"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Services"].waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
        app.terminate()
        app.launchEnvironment.removeValue(forKey: "FARRIERFLOW_UI_TEST_SCENARIO")
        app.launch()
        openServices(in: app)
        XCTAssertFalse(row.exists)
        app.openBusinessRoot()
        let history = app.buttons["business-recorded-work"]
        reveal(history, in: app)
        history.tap()
        XCTAssertTrue(app.navigationBars["Recorded Work"].waitForExistence(timeout: 5))
        let visit = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "business-completed-visit-"
        )).firstMatch
        reveal(visit, in: app)
        visit.tap()
        XCTAssertTrue(app.navigationBars["Visit"].waitForExistence(timeout: 5))
        let recordedService = app.staticTexts["Trim"].firstMatch
        reveal(recordedService, in: app)
        XCTAssertTrue(recordedService.exists)
        capture(app, "Deleted catalog service keeps recorded work after relaunch")
    }

    @MainActor
    func testArchivingUsedServiceReviewsTheHorseDefaultsInPlace() {
        let app = launch("ServiceArchive-\(UUID().uuidString)")
        defer { app.terminate() }
        openServices(in: app)
        let trim = app.buttons["service-row-Trim"]
        XCTAssertTrue(trim.waitForExistence(timeout: 5))
        trim.tap()
        let archive = app.buttons["service-archive-action"]
        XCTAssertTrue(archive.waitForExistence(timeout: 5))
        archive.tap()

        let confirm = app.buttons["service-archive-confirm"]
        let milo = app.buttons["service-archive-horse-Milo"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)
        XCTAssertTrue(milo.exists, app.debugDescription)
        XCTAssertTrue(app.buttons["service-archive-horse-Scout"].exists, app.debugDescription)
        capture(app, "Archive Service horse default review")

        app.navigationBars["Archive Service"].buttons["Cancel"].tap()
        XCTAssertTrue(archive.waitForExistence(timeout: 5))
        archive.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)

        milo.tap()
        let none = app.buttons["None"].firstMatch
        XCTAssertTrue(none.waitForExistence(timeout: 5), app.debugDescription)
        none.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)
        app.buttons["Set All Defaults"].tap()
        XCTAssertTrue(none.waitForExistence(timeout: 5))
        none.tap()
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()

        XCTAssertTrue(app.navigationBars["Services"].waitForExistence(timeout: 5))
        reveal(trim, in: app)
        trim.tap()
        XCTAssertTrue(app.buttons["service-reactivate-action"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Horses that default to Trim"].exists)
    }

    @MainActor
    func testArchiveReviewKeepsHorseDefaultsAndConfirmationReachableAtLargestText() {
        let app = launch("ServiceArchiveAX-\(UUID().uuidString)", largestText: true)
        defer { app.terminate() }
        openServices(in: app)
        let trim = app.buttons["service-row-Trim"]
        reveal(trim, in: app)
        trim.tap()
        let archive = app.buttons["service-archive-action"]
        XCTAssertTrue(archive.waitForExistence(timeout: 5))
        archive.tap()

        let confirm = app.buttons["service-archive-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)
        XCTAssertGreaterThanOrEqual(confirm.frame.height, 44)
        let pinnedBottom = confirm.frame.maxY
        let milo = app.buttons["service-archive-horse-Milo"]
        let navigation = app.navigationBars["Archive Service"]
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let contentTop = navigation.frame.maxY
        let contentBottom = confirm.frame.minY
        let visibleHeight = contentBottom - contentTop
        for _ in 0..<6 {
            if milo.exists, milo.isHittable, milo.frame.minY > contentTop, milo.frame.maxY < contentBottom {
                break
            }
            let rowAboveNavigation = milo.exists && milo.frame.minY <= contentTop
            let offset = rowAboveNavigation ? contentTop - milo.frame.minY : milo.frame.maxY - contentBottom
            let distance = min(visibleHeight * 0.5, max(100, offset + 35))
            let startY = contentTop + visibleHeight * (rowAboveNavigation ? 0.22 : 0.78)
            let start = origin.withOffset(CGVector(dx: app.frame.width * 0.025, dy: startY))
            let end = start.withOffset(CGVector(dx: 0, dy: rowAboveNavigation ? distance : -distance))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        capture(app, "Archive Service at largest text in dark mode")
        XCTAssertTrue(milo.isHittable)
        XCTAssertGreaterThan(milo.frame.minY, contentTop)
        XCTAssertLessThan(milo.frame.maxY, contentBottom)
        XCTAssertEqual(confirm.frame.maxY, pinnedBottom, accuracy: 1)
        milo.tap()
        let none = app.buttons["None"].firstMatch
        XCTAssertTrue(none.waitForExistence(timeout: 5), app.debugDescription)
        none.tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)
        navigation.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Trim"].waitForExistence(timeout: 5))
    }

    @MainActor
    private func openServices(in app: XCUIApplication) {
        for _ in 0..<2 {
            if app.navigationBars["Clients"].exists { break }
            let tab = app.tabBars.buttons["Clients"]
            XCTAssertTrue(tab.waitForExistence(timeout: 5))
            tab.tap()
            if app.navigationBars["Clients"].waitForExistence(timeout: 5) { break }
        }
        XCTAssertTrue(app.navigationBars["Clients"].exists)
        app.openBusinessRoot()
        let services = app.buttons["Services"]
        for _ in 0..<8 {
            if services.exists && services.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(services.exists)
        services.tap()
        XCTAssertTrue(app.navigationBars["Services"].waitForExistence(timeout: 3))
    }

    @MainActor
    private func openConfirmation(in app: XCUIApplication) {
        let deletion = app.buttons["service-delete-action"]
        reveal(deletion, in: app)
        deletion.tap()
        XCTAssertTrue(app.buttons["service-delete-confirmation"].firstMatch.waitForExistence(timeout: 3))
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<14 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func launch(_ store: String, largestText: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if largestText {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = store
        app.launchEnvironment["FARRIERFLOW_UI_TEST_SCENARIO"] = "invoice-ready"
        app.launchEnvironment["FARRIERFLOW_UI_TEST_COLOR_SCHEME"] = largestText ? "dark" : "light"
        if largestText {
            app.launchEnvironment["FARRIERFLOW_UI_TEST_DYNAMIC_TYPE_SIZE"] = "accessibility5"
        }
        app.launch()
        return app
    }
}
