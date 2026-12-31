import XCTest

/// Exercise installed reference apps independently of their generated event APIs.
@MainActor
final class SyncUpsSaveCancelUITests: XCTestCase {
    private let bundleIdentifier = "dev.stebe.test.syncupsapplication"
    private let rootTitle = "Daily Sync-ups"
    private let newTitle = "New Sync-up"
    private let titleFieldName = "Sync-up title"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testCreateFirstTaskFromEmptyList() {
        let app = XCUIApplication(bundleIdentifier: "dev.stebe.test.fieldtasksapplication")
        app.launch()
        let create = app.buttons["New Task"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 15))
        XCTAssertTrue(create.isHittable)
        create.tap()
        let field = app.textFields["Task title"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("First task")
        app.buttons["Save"].tap()
        let row = app.buttons["First task"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
        row.tap()
        XCTAssertTrue(app.navigationBars["First task"].waitForExistence(timeout: 10), app.debugDescription)
        app.terminate()
    }

    func testSavePersistsAndCancelDiscardsDraft() throws {
        let runID = String(UUID().uuidString.prefix(8))
        let savedTitle = "Stebe UI Saved \(runID)"
        let cancelledTitle = "Stebe UI Cancelled \(runID)"

        let app = XCUIApplication(bundleIdentifier: bundleIdentifier)
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "built SyncUps app did not reach foreground")
        XCTAssertTrue(app.navigationBars[rootTitle].waitForExistence(timeout: 15), "root catalogue did not appear")

        // Save: type a title in a new editor and tap the real Save control.
        openNewEditor(in: app)
        typeTitle(savedTitle, in: app)
        let saveButton = app.buttons["Save"]
        XCTAssertTrue(saveButton.exists, "editor is missing the Save control")
        saveButton.tap()
        XCTAssertTrue(app.buttons["Save"].waitForNonExistence(timeout: 15), "Save did not dismiss the editor")
        XCTAssertTrue(app.staticTexts[savedTitle].waitForExistence(timeout: 10), "saved title did not appear in the list")

        // Relaunch: the saved result must survive a cold process start.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts[savedTitle].waitForExistence(timeout: 15), "saved title did not persist across relaunch")

        // Cancel: type a second title and tap the real Cancel control.
        openNewEditor(in: app)
        typeTitle(cancelledTitle, in: app)
        let cancelButton = app.buttons["Cancel"]
        XCTAssertTrue(cancelButton.exists, "editor is missing the Cancel control")
        cancelButton.tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForNonExistence(timeout: 15), "Cancel did not dismiss the editor")
        XCTAssertFalse(app.staticTexts[cancelledTitle].waitForExistence(timeout: 1), "cancelled draft appeared in the list")
        XCTAssertTrue(app.staticTexts[savedTitle].exists, "previously saved title disappeared after Cancel")

        // Relaunch: Cancel must not have written anything to persistence.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts[savedTitle].waitForExistence(timeout: 15), "saved title did not survive relaunch after Cancel")
        XCTAssertFalse(app.staticTexts[cancelledTitle].waitForExistence(timeout: 1), "cancelled draft persisted across relaunch")
    }

    private func openNewEditor(in app: XCUIApplication) {
        let newButton = app.buttons[newTitle].firstMatch
        XCTAssertTrue(newButton.waitForExistence(timeout: 10), "New Sync-up control is missing")
        newButton.tap()
        XCTAssertTrue(app.textFields[titleFieldName].waitForExistence(timeout: 10), "editor title field did not appear")
    }

    private func typeTitle(_ title: String, in app: XCUIApplication) {
        let field = app.textFields[titleFieldName]
        field.tap()
        field.typeText(title)
        XCTAssertTrue(app.buttons["Save"].exists, "Save control is missing after typing a title")
        XCTAssertTrue(app.buttons["Cancel"].exists, "Cancel control is missing after typing a title")
    }
}
