import XCTest
import UIKit

final class SavedElementFailureInteractionTests: WritingToolsInteractionCase {
    func testTemporaryReadFailureCanRetryTheSameRowAndInsertAfterStorageRecovers() {
        let app = launch(extraArguments: ["-uiTestingSavedElementRetryFixture"])
        createQuickNote(in: app)
        tap("editor-insert", in: app); tap("editor-saved-elements", in: app)
        tap("saved-element-Temporarily unavailable image", in: app)
        let error = app.staticTexts["saved-elements-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertFalse(error.label.isEmpty, "The actual filesystem read error must be visible")
        XCTAssertTrue(app.buttons["saved-elements-close"].exists)
        XCTAssertTrue(app.buttons["saved-element-Temporarily unavailable image"].exists,
                      "A temporary read error must retain the same reusable row")
        XCTAssertTrue(app.buttons["saved-element-Available companion image"].isHittable)
        capture("Real storage outage retains unavailable and healthy reusable rows", in: app)

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["saved-elements-close"].waitForExistence(timeout: 5))
        XCTAssertTrue(error.exists, "Filesystem recovery alone must not bypass the user's Retry action")
        tap("saved-elements-retry", in: app)
        XCTAssertTrue(error.waitForNonExistence(timeout: 5), "Actual Retry reloads the restored source and clears the read error")
        XCTAssertTrue(app.buttons["saved-element-Available companion image"].exists)
        tap("saved-element-Temporarily unavailable image", in: app)
        XCTAssertTrue(app.buttons["saved-elements-close"].waitForNonExistence(timeout: 5))
        let image = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        expectFourColorImage(in: image)
        capture("Retry recovered the original four-color reusable image", in: app)
        tap("editor-more", in: app); tap("Rename…", in: app)
        replaceText(in: app.alerts.textFields.firstMatch, with: "Retried reusable image")
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        tap("editor-back", in: app)
        app.terminate()

        let reopened = launch(keepLibrary: true, extraArguments: ["-uiTestingSavedElementRetryFixture"])
        tap("note-tile-Retried reusable image", in: reopened)
        let saved = reopened.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        expectFourColorImage(in: saved)
        tap("editor-insert", in: reopened); tap("editor-saved-elements", in: reopened)
        XCTAssertFalse(reopened.staticTexts["saved-elements-error"].exists)
        XCTAssertTrue(reopened.buttons["saved-element-Temporarily unavailable image"].exists)
        XCTAssertTrue(reopened.buttons["saved-element-Available companion image"].exists)
        capture("Retried source and rendered insertion survive restart without quarantine", in: reopened)
        tap("saved-elements-close", in: reopened)
        expectFourColorImage(in: saved)
    }

    func testDamagedSavedBodyStaysRecoverableWhileHealthyImageInsertsAndPersists() {
        let app = launch(extraArguments: ["-uiTestingSavedElementFailureFixture"])
        createQuickNote(in: app)
        tap("editor-insert", in: app); tap("editor-saved-elements", in: app)
        XCTAssertTrue(app.buttons["saved-element-Healthy four-color image"].exists)
        tap("saved-element-Damaged reusable element", in: app)
        let error = app.staticTexts["saved-elements-error"]
        XCTAssertTrue(error.waitForExistence(timeout: 5))
        XCTAssertTrue(error.label.contains("damaged content"))
        XCTAssertTrue(app.buttons["saved-elements-close"].exists, "Failed selected-body loading keeps the sheet open")
        XCTAssertTrue(app.buttons["saved-element-Damaged reusable element"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["saved-element-Healthy four-color image"].isHittable)
        capture("Damaged selected record reports an error and leaves healthy content usable", in: app)
        tap("saved-element-Healthy four-color image", in: app)
        XCTAssertTrue(app.buttons["saved-elements-close"].waitForNonExistence(timeout: 5))
        let image = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        expectFourColorImage(in: image)
        tap("editor-more", in: app); tap("Rename…", in: app)
        replaceText(in: app.alerts.textFields.firstMatch, with: "Recovered healthy image")
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        tap("editor-back", in: app)
        app.terminate()
        // The fixture performs a read-only byte comparison of the retained damaged
        // file and logs the result for Gala output capture on this second launch.
        let reopened = launch(keepLibrary: true, extraArguments: ["-uiTestingSavedElementFailureFixture"])
        tap("note-tile-Recovered healthy image", in: reopened)
        let saved = reopened.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        expectFourColorImage(in: saved)
        tap("editor-insert", in: reopened); tap("editor-saved-elements", in: reopened)
        let warning = reopened.staticTexts["saved-elements-error"]
        XCTAssertTrue(warning.waitForExistence(timeout: 5))
        XCTAssertTrue(warning.label.contains("Damaged records are retained for recovery"))
        XCTAssertFalse(reopened.buttons["saved-element-Damaged reusable element"].exists)
        XCTAssertTrue(reopened.buttons["saved-element-Healthy four-color image"].exists)
        capture("Retained damage warning and healthy reusable record survive process restart", in: reopened)
        tap("saved-elements-close", in: reopened)
        expectFourColorImage(in: saved)
    }

    func testUnreadableSelectedImageCannotSaveAnOlderClipboardSelection() {
        let app = launch(extraArguments: ["-uiTestingMissingImageFixture"])
        createQuickNote(in: app)
        enterText("Previously copied content", in: app)
        let previous = app.textViews["note-text-editor"].firstMatch
        selectWithRectangle(previous, in: app)
        openSelection(in: app); tapSelectionMenuRow("editor-selection-copy", prefix: "editor-", in: app)
        XCTAssertTrue(app.buttons["editor-selection-copy"].waitForNonExistence(timeout: 5))
        tap("editor-back", in: app)
        tap("note-tile-Unreadable image fixture", in: app)
        let unreadable = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        XCTAssertTrue(unreadable.waitForExistence(timeout: 5))
        selectWithRectangle(unreadable, in: app)
        openSelection(in: app); tapSelectionMenuRow("editor-selection-save-element", prefix: "editor-", in: app)
        let alert = app.alerts["Something Went Wrong"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        XCTAssertTrue(alert.staticTexts["An image in the selection could not be read."].exists)
        XCTAssertFalse(app.textFields["save-element-name"].exists,
                       "A failed capture must never open a save form with the previous clipboard content")
        capture("Unreadable current selection reports its actual image read failure", in: app)
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        let overlay = app.images["canvas-mixed-selection"]
        XCTAssertEqual(overlay.value as? String, "0 strokes, 1 objects", "Failure must retain the user's actual selection")
        openSelection(in: app)
        XCTAssertTrue(app.buttons["editor-selection-save-element"].isEnabled)
        tapSelectionMenuRow("editor-selection-delete-content", prefix: "editor-", in: app)
        XCTAssertTrue(unreadable.waitForNonExistence(timeout: 5), "The retained selection remains actionable")
        tap("editor-mode-finish-tool", in: app)
        XCTAssertTrue(overlay.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["editor-mode-view"].isSelected)
        tap("editor-insert", in: app); tap("editor-saved-elements", in: app)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "saved-element-")).firstMatch.exists)
        capture("Failed capture created no saved element", in: app)
        tap("saved-elements-close", in: app)
    }

    func testInvalidSelectionHexStaysEditableUntilAValidColorIsApplied() {
        let app = launch()
        createQuickNote(in: app)
        enterText("Keep this selected text", in: app)
        let text = app.textViews["note-text-editor"].firstMatch
        selectWithRectangle(text, in: app)
        openSelection(in: app); tapSelectionMenuRow("editor-selection-options", prefix: "editor-", in: app)
        let field = app.textFields["selection-color-hex"]
        replaceVisibleField(field, with: "NOT-A-COLOR", in: app)
        for _ in 0..<4 { if app.buttons["selection-color-apply"].isHittable { break }; app.swipeUp() }
        XCTAssertTrue(app.staticTexts["selection-color-invalid"].exists)
        XCTAssertFalse(app.buttons["selection-color-apply"].isEnabled)
        XCTAssertEqual(field.value as? String, "NOT-A-COLOR")
        capture("Invalid custom selection color remains editable", in: app)
        replaceVisibleField(field, with: "#F76CA0", in: app)
        for _ in 0..<4 { if app.buttons["selection-color-apply"].isHittable { break }; app.swipeUp() }
        XCTAssertTrue(app.buttons["selection-color-apply"].isEnabled)
        tap("selection-color-apply", in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        tap("editor-mode-text", in: app)
        text.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["text-format-color"].value as? String, "#F76CA0")
        XCTAssertEqual(text.value as? String, "Keep this selected text")
        finishTyping(in: app)
        capture("Corrected custom color applies to the actual selected text", in: app)
    }

    private func openSelection(in app: XCUIApplication) {
        tap("editor-more", in: app); tap("editor-writing", in: app); tap("editor-canvas-selection", in: app)
    }

    private func selectWithRectangle(_ target: XCUIElement, in app: XCUIApplication) {
        let frame = target.frame
        tap("editor-mode-select", in: app)
        openSelection(in: app); tapSelectionMenuRow("editor-lasso-rectangle", prefix: "editor-", in: app)
        let paper = app.images["page-surface-1"]
        let origin = paper.coordinate(withNormalizedOffset: .zero)
        let bounds = paper.frame
        let start = origin.withOffset(CGVector(dx: max(1, frame.minX - bounds.minX - 10), dy: max(1, frame.minY - bounds.minY - 10)))
        let end = origin.withOffset(CGVector(dx: min(bounds.width - 1, frame.maxX - bounds.minX + 10), dy: min(bounds.height - 1, frame.maxY - bounds.minY + 10)))
        start.press(forDuration: 0.05, thenDragTo: end)
        let overlay = app.images["canvas-mixed-selection"]
        XCTAssertEqual(overlay.value as? String, "0 strokes, 1 objects")
    }
}
