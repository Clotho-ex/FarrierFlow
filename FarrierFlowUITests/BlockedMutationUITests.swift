import XCTest

final class BlockedMutationUITests: XCTestCase {
    @MainActor
    func testHorseClientAndLocationEditThenDeleteWithoutInvalidatedRows() {
        continueAfterFailure = false
        let store = "DeletionSnapshots-\(UUID().uuidString)"
        var app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = store
        app.launch()
        createClient("Safe Client", in: app)
        createBarn("Safe Barn", in: app)
        app.openBusinessRoot()
        app.selectFarrierFlowTab("Clients")
        app.buttons["client-row-Safe Client"].tap()
        createHorse("Safe Horse", barnName: "Safe Barn", in: app)
        app.buttons["horse-row-Safe Horse"].tap()
        app.buttons["Edit"].tap()
        let horseName = app.textFields["horse-name-field"]
        XCTAssertTrue(horseName.waitForExistence(timeout: 3))
        guard focusAndType(" Edited", in: horseName) else { return }
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Safe Horse Edited"].waitForExistence(timeout: 3))
        app.buttons["horse-actions-menu"].tap()
        app.buttons["Delete Horse"].tap()
        app.buttons.matching(identifier: "horse-delete-confirmation").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Safe Client"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["No horses yet"].waitForExistence(timeout: 3))

        app.buttons["Actions"].tap()
        app.buttons["Edit"].tap()
        let clientName = app.textFields["client-name-field"]
        XCTAssertTrue(clientName.waitForExistence(timeout: 3))
        guard focusAndType(" Edited", in: clientName) else { return }
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Safe Client Edited"].waitForExistence(timeout: 3))
        app.buttons["Actions"].tap()
        app.buttons["Delete"].tap()
        let deleteClient = app.buttons["client-delete-confirmation"].firstMatch
        XCTAssertTrue(deleteClient.waitForExistence(timeout: 3))
        deleteClient.tap()
        XCTAssertTrue(app.navigationBars["Clients"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["No clients"].waitForExistence(timeout: 3))

        app.openBusinessRoot()
        app.buttons["Service Locations"].tap()
        app.buttons["barn-row-Safe Barn"].tap()
        app.buttons["Actions"].tap()
        app.buttons["Edit"].tap()
        let barnName = app.textFields["barn-name-field"]
        XCTAssertTrue(barnName.waitForExistence(timeout: 3))
        guard focusAndType(" Edited", in: barnName) else { return }
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Safe Barn Edited"].waitForExistence(timeout: 3))
        app.buttons["Actions"].tap()
        app.buttons["Delete"].tap()
        app.buttons.matching(identifier: "barn-delete-confirmation").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["No Service Locations"].waitForExistence(timeout: 3))
        app.terminate()
        app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] = store
        app.launch()
        defer { app.terminate() }
        app.tabBars.buttons["Clients"].tap()
        XCTAssertTrue(app.staticTexts["No clients"].waitForExistence(timeout: 5))
        app.openBusinessRoot()
        app.buttons["Service Locations"].tap()
        XCTAssertTrue(app.staticTexts["No Service Locations"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testCancelledDeletionKeepsReferencedRecordsUntilAppointmentIsDeleted() throws {
        continueAfterFailure = false
        let clientName = "Blocked Client"
        let firstBarn = "Blocked Barn"
        let secondBarn = "Open Barn"
        let horseName = "Anchor"
        let app = XCUIApplication()
        app.launchEnvironment["FARRIERFLOW_UI_TEST_STORE"] =
            "BlockedMutation-\(UUID().uuidString)"
        app.launch()
        defer { app.terminate() }

        createClient(clientName, in: app)
        createBarn(firstBarn, in: app)
        createBarn(secondBarn, in: app)
        app.openBusinessRoot()
        app.selectFarrierFlowTab("Clients")
        app.buttons["client-row-\(clientName)"].tap()
        createHorse(horseName, barnName: firstBarn, in: app)
        scheduleAppointment(horseName: horseName, barnName: firstBarn, in: app)

        app.selectFarrierFlowTab("Clients")
        let horseRow = app.buttons["horse-row-\(horseName)"]
        if !horseRow.waitForExistence(timeout: 3) {
            app.buttons["client-row-\(clientName)"].tap()
        }
        XCTAssertTrue(
            horseRow.waitForExistence(timeout: 3)
        )
        guard tapUntilDestinationAppears(
            horseRow,
            destination: app.buttons["Edit"]
        ) else { return }

        guard tapUntilDestinationAppears(
            app.buttons["Edit"],
            destination: app.buttons["horse-barn-picker"]
        ) else { return }
        app.buttons["horse-barn-picker"].tap()
        app.buttons[secondBarn].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.alerts["Can’t Change Service Location"].waitForExistence(timeout: 3))
        app.alerts.buttons["OK"].tap()
        app.buttons["Cancel"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["horse-detail-service-location"].exists
        )

        app.buttons["horse-actions-menu"].tap()
        app.buttons["Delete Horse"].tap()
        let horseDeletion = app.alerts["Delete Horse?"]
        XCTAssertTrue(horseDeletion.waitForExistence(timeout: 3))
        XCTAssertTrue(horseDeletion.buttons.matching(identifier: "horse-delete-confirmation").firstMatch.isHittable)
        XCTAssertTrue(horseDeletion.buttons["Cancel"].isHittable)
        horseDeletion.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars[horseName].exists)

        guard tapUntilDestinationAppears(
            app.navigationBars.buttons.firstMatch,
            destination: app.buttons["Actions"]
        ) else { return }
        app.buttons["Actions"].tap()
        app.buttons["Delete"].tap()
        let clientDeletion = app.alerts["Delete Client?"]
        XCTAssertTrue(clientDeletion.waitForExistence(timeout: 3))
        XCTAssertTrue(clientDeletion.buttons.matching(identifier: "client-delete-confirmation").firstMatch.isHittable)
        XCTAssertTrue(clientDeletion.buttons["Cancel"].isHittable)
        clientDeletion.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["horse-row-\(horseName)"].exists)

        app.openBusinessRoot()
        guard tapUntilDestinationAppears(
            app.buttons["Service Locations"],
            destination: app.buttons["barn-row-\(firstBarn)"]
        ) else { return }
        guard tapUntilDestinationAppears(
            app.buttons["barn-row-\(firstBarn)"],
            destination: app.buttons["Actions"]
        ) else { return }
        app.buttons["Actions"].tap()
        app.buttons["Delete"].tap()
        let locationDeletion = app.alerts["Delete Service Location?"]
        XCTAssertTrue(locationDeletion.waitForExistence(timeout: 3))
        XCTAssertTrue(locationDeletion.buttons.matching(identifier: "barn-delete-confirmation").firstMatch.isHittable)
        XCTAssertTrue(locationDeletion.buttons["Cancel"].isHittable)
        locationDeletion.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts[firstBarn].exists)

        app.openBusinessRoot()
        guard tapUntilDestinationAppears(
            app.tabBars.buttons["Schedule"],
            destination: app.navigationBars["Schedule"]
        ) else { return }
        XCTAssertTrue(app.buttons["appointment-row-\(firstBarn)"].waitForExistence(timeout: 3))
        guard tapUntilDestinationAppears(
            app.buttons["appointment-row-\(firstBarn)"],
            destination: app.buttons["appointment-actions-menu"]
        ) else { return }
        app.buttons["appointment-actions-menu"].tap()
        app.buttons["appointment-delete-action"].tap()
        let deleteAppointment = app.buttons["appointment-delete-confirmation"].firstMatch
        XCTAssertTrue(deleteAppointment.waitForExistence(timeout: 3))
        deleteAppointment.tap()
        XCTAssertTrue(
            app.staticTexts["No upcoming appointments"].waitForExistence(timeout: 3)
        )
        XCTAssertTrue(
            app.staticTexts["Use + to schedule work."].exists
        )
        XCTAssertEqual(
            app.buttons.matching(identifier: "Schedule Appointment").count,
            1,
            "The empty Schedule should expose only the toolbar creation action."
        )
    }

    @MainActor
    private func createClient(_ name: String, in app: XCUIApplication) {
        let addClient = app.buttons["Add Client"].firstMatch
        for _ in 0..<2 where !app.navigationBars["Clients"].exists {
            app.tabBars.buttons["Clients"].tap()
            _ = app.navigationBars["Clients"].waitForExistence(timeout: 5)
        }
        XCTAssertTrue(app.navigationBars["Clients"].exists)
        XCTAssertTrue(addClient.waitForExistence(timeout: 10))
        guard addClient.exists else { return }
        let nameField = app.textFields["client-name-field"]
        for _ in 0..<2 where !nameField.exists {
            addClient.tap()
            _ = nameField.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(nameField.exists)
        guard nameField.exists else { return }
        XCTAssertTrue(app.navigationBars["New Client"].waitForExistence(timeout: 5))
        guard focusAndType(name, in: nameField) else { return }
        app.buttons["Save"].tap()
    }

    @MainActor
    private func tapUntilDestinationAppears(
        _ action: XCUIElement,
        destination: XCUIElement
    ) -> Bool {
        for _ in 0..<2 {
            guard action.waitForExistence(timeout: 5) else { continue }
            action.tap()
            if destination.waitForExistence(timeout: 5) {
                return true
            }
        }
        XCTFail("Expected action to open its destination")
        return false
    }

    @MainActor
    private func createBarn(_ name: String, in app: XCUIApplication) {
        if !app.navigationBars["Service Locations"].exists {
            app.openBusinessRoot()
            let serviceLocations = app.buttons["Service Locations"].firstMatch
            XCTAssertTrue(serviceLocations.exists)
            for _ in 0..<2 where !app.navigationBars["Service Locations"].exists {
                serviceLocations.tap()
                _ = app.navigationBars["Service Locations"]
                    .waitForExistence(timeout: 5)
            }
        }
        XCTAssertTrue(app.navigationBars["Service Locations"].waitForExistence(timeout: 10))
        let addServiceLocation = app.buttons["Add Service Location"].firstMatch
        XCTAssertTrue(addServiceLocation.waitForExistence(timeout: 10))
        let nameField = app.textFields["barn-name-field"]
        for _ in 0..<2 where !nameField.exists {
            addServiceLocation.tap()
            _ = nameField.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(nameField.exists)
        guard nameField.exists else { return }
        XCTAssertTrue(
            app.navigationBars["New Service Location"].waitForExistence(timeout: 5)
        )
        guard focusAndType(name, in: nameField) else { return }
        app.buttons["Save"].tap()
    }

    @MainActor
    private func createHorse(
        _ name: String,
        barnName: String,
        in app: XCUIApplication
    ) {
        let addHorse = app.buttons["Add Horse"].firstMatch
        XCTAssertTrue(addHorse.waitForExistence(timeout: 3))
        addHorse.tap()
        XCTAssertTrue(app.navigationBars["New Horse"].waitForExistence(timeout: 5))
        guard focusAndType(name, in: app.textFields["horse-name-field"]) else { return }
        app.buttons["horse-barn-picker"].tap()
        app.buttons[barnName].tap()
        app.buttons["Save"].tap()
    }

    @MainActor
    private func focusAndType(_ text: String, in element: XCUIElement) -> Bool {
        XCTAssertTrue(element.waitForExistence(timeout: 3))
        XCTAssertTrue(element.isHittable)
        for attempt in 0..<3 {
            if attempt == 0 {
                element.tap()
            } else {
                element.coordinate(
                    withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)
                ).tap()
            }
            if waitForKeyboardFocus(in: element) {
                element.typeText(text)
                return true
            }
        }
        XCTFail("Text field did not receive keyboard focus")
        return false
    }

    @MainActor
    private func waitForKeyboardFocus(in element: XCUIElement) -> Bool {
        let focusExpectation = expectation(
            for: NSPredicate(format: "hasKeyboardFocus == true"),
            evaluatedWith: element
        )
        return XCTWaiter().wait(for: [focusExpectation], timeout: 2) == .completed
    }

    @MainActor
    private func scheduleAppointment(
        horseName: String,
        barnName: String,
        in app: XCUIApplication
    ) {
        app.openBusinessRoot()
        app.selectFarrierFlowTab("Today")
        let addAppointment = app.buttons["Schedule Appointment"].firstMatch
        XCTAssertTrue(addAppointment.waitForExistence(timeout: 5))
        addAppointment.tap()
        app.buttons["appointment-barn-picker"].tap()
        let barnOptions = app.buttons.matching(identifier: barnName)
        XCTAssertTrue(barnOptions.firstMatch.waitForExistence(timeout: 3))
        XCTAssertGreaterThan(barnOptions.count, 0)
        guard barnOptions.count > 0 else { return }
        barnOptions.element(boundBy: barnOptions.count - 1).tap()
        let horseButton = app.buttons["appointment-horse-\(horseName)"].firstMatch
        XCTAssertTrue(horseButton.waitForExistence(timeout: 5))
        horseButton.tap()
        app.buttons["Save"].tap()
    }
}
