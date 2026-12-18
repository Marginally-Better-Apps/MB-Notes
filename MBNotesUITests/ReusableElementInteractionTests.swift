import XCTest
import UIKit

final class ReusableElementInteractionTests: UIInteractionTestCase {
    func testSavedVectorStickerRendersAfterWhiteboardProcessRestartAndUndoRedo() {
        reuseVectorOnWhiteboard(fallback: false)
    }

    func testSavedVectorStickerRendersAfterFallbackJournalRecoveryAndUndoRedo() {
        reuseVectorOnWhiteboard(fallback: true)
    }

    private func reuseVectorOnWhiteboard(fallback: Bool) {
        let arguments = ["-uiTestingVectorElementFixture"] + (fallback ? ["-uiTestingBlockWhiteboardHistory"] : [])
        let app = launch(extraArguments: arguments)
        tap("note-tile-Vector reuse fixture", in: app)
        let source = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sticker-")).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.label, "Recovery triangle")
        expectRenderedColors([(CGPoint(x: 0.5, y: 0.5), [247, 108, 160])], in: source)
        selectWithRectangle(source, in: app)
        openSelection(in: app); tap("editor-selection-save-element", in: app)
        let name = app.textFields["save-element-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Vector triangle")
        tap("save-element-save", in: app)
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        tap("editor-back", in: app)
        tap("library-add-button", in: app); tap("create-whiteboard", in: app)
        XCTAssertTrue(app.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
        tap("whiteboard-insert", in: app); tap("whiteboard-saved-elements", in: app)
        tap("saved-element-Vector triangle", in: app)
        let inserted = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sticker-")).firstMatch
        XCTAssertTrue(inserted.waitForExistence(timeout: 5))
        XCTAssertEqual(inserted.label, "Recovery triangle", "The pasted unique reference must resolve its embedded definition")
        expectRenderedColors([(CGPoint(x: 0.5, y: 0.5), [247, 108, 160])], in: inserted)
        capture("Actual vector saved element pasted into whiteboard", in: app)
        // Terminate directly without Back. Exact recovery before any manifest save
        // is covered by native model tests; inactivity may also trigger a save here.
        app.terminate()
        let reopened = launch(keepLibrary: true)
        let board = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10)); board.tap()
        XCTAssertTrue(reopened.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
        let saved = reopened.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sticker-")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.label, "Recovery triangle")
        expectRenderedColors([(CGPoint(x: 0.5, y: 0.5), [247, 108, 160])], in: saved)
        tap("whiteboard-undo", in: reopened)
        XCTAssertTrue(saved.waitForNonExistence(timeout: 5), "Undo removes the real pasted object")
        tap("whiteboard-redo", in: reopened)
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.label, "Recovery triangle", "Redo must retain the definition while its object is absent")
        expectRenderedColors([(CGPoint(x: 0.5, y: 0.5), [247, 108, 160])], in: saved)
        capture(fallback ? "Fallback journal restores rendered vector and redo" : "Primary journal restores rendered vector and redo", in: reopened)
        tap("whiteboard-back", in: reopened)
        reopened.terminate()
        let final = launch(keepLibrary: true)
        let finalBoard = final.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(finalBoard.waitForExistence(timeout: 10)); finalBoard.tap()
        let finalSticker = final.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sticker-")).firstMatch
        XCTAssertTrue(finalSticker.waitForExistence(timeout: 5))
        XCTAssertEqual(finalSticker.label, "Recovery triangle")
        expectRenderedColors([(CGPoint(x: 0.5, y: 0.5), [247, 108, 160])], in: finalSticker)
    }

    func testRealSelectionCanBeSavedRenamedInsertedAndReopened() {
        let app = launch()
        createQuickNote(in: app)
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
        let label = app.descendants(matching: .any).matching(identifier: "shape-label-field").firstMatch
        bringIntoView(label, in: app)
        label.tap(); label.typeText("Reusable flow step")
        tap("shape-picker-add", in: app)
        let source = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        selectWithRectangle(source, in: app)
        openSelection(in: app); tap("editor-selection-save-element", in: app)
        XCTAssertFalse(app.buttons["save-element-save"].isEnabled)
        tap("save-element-cancel", in: app)
        openSelection(in: app); tap("editor-selection-save-element", in: app)
        let name = app.textFields["save-element-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Flow step snippet")
        tap("save-element-save", in: app)
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        let finish = app.buttons["editor-mode-finish-tool"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(finish.frame.height, 44)
        tap("editor-mode-finish-tool", in: app)
        XCTAssertTrue(app.images["canvas-mixed-selection"].waitForNonExistence(timeout: 5),
                      "Finish selection after saving before using the normal Insert action")
        XCTAssertTrue(app.buttons["editor-mode-view"].isSelected)
        tap("editor-insert", in: app); tap("editor-saved-elements", in: app)
        tap("saved-element-actions-Flow step snippet", in: app)
        tap("saved-element-rename", in: app)
        replaceText(in: app.alerts.textFields.firstMatch, with: "Reviewed flow snippet")
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["saved-element-Reviewed flow snippet"].exists)
        XCTAssertFalse(app.buttons["saved-element-Flow step snippet"].exists)
        tap("saved-elements-close", in: app)
        tap("editor-back", in: app)
        createQuickNote(in: app)
        rename("Reusable element destination", in: app)
        tap("editor-insert", in: app); tap("editor-saved-elements", in: app)
        tap("saved-element-Reviewed flow snippet", in: app)
        let inserted = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).firstMatch
        XCTAssertTrue(inserted.waitForExistence(timeout: 5))
        XCTAssertEqual(inserted.value as? String, "Reusable flow step")
        capture("Saved selection inserted into a different note", in: app)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("note-tile-Reusable element destination", in: reopened)
        let savedShape = reopened.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).firstMatch
        XCTAssertTrue(savedShape.waitForExistence(timeout: 5))
        XCTAssertEqual(savedShape.value as? String, "Reusable flow step")
        tap("editor-insert", in: reopened); tap("editor-saved-elements", in: reopened)
        XCTAssertTrue(reopened.buttons["saved-element-Reviewed flow snippet"].exists)
        tap("saved-element-actions-Reviewed flow snippet", in: reopened)
        tap("saved-element-delete", in: reopened)
        tap("saved-element-delete-confirm", in: reopened)
        XCTAssertTrue(reopened.buttons["saved-element-Reviewed flow snippet"].waitForNonExistence(timeout: 5))
        tap("saved-elements-close", in: reopened)
        XCTAssertEqual(savedShape.value as? String, "Reusable flow step", "Removing the reusable record must keep inserted content")
        capture("Saved inserted content remains after deleting its reusable record", in: reopened)
    }

    func testSavedImageIncludesDependenciesAfterSourceNoteDeletion() {
        let app = launch(extraArguments: ["-uiTestingImageFixture"])
        tap("note-tile-Image editing fixture", in: app)
        let image = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 5))
        selectWithRectangle(image, in: app)
        XCTAssertEqual(app.images["canvas-mixed-selection"].value as? String, "0 strokes, 1 objects")
        openSelection(in: app)
        XCTAssertTrue(app.buttons["editor-selection-save-element"].exists)
        XCTAssertFalse(app.buttons["editor-selection-color"].exists, "An image-only selection must not offer an ineffective recolor action")
        tap("editor-selection-options", in: app)
        let colorApply = app.buttons["selection-color-apply"]
        bringIntoView(colorApply, in: app)
        XCTAssertFalse(colorApply.isEnabled)
        XCTAssertTrue(app.staticTexts["selection-color-unavailable"].exists)
        capture("Image-only selection explains why recoloring is unavailable", in: app)
        tap("selection-options-done", in: app)
        XCTAssertEqual(app.images["canvas-mixed-selection"].value as? String, "0 strokes, 1 objects", "Inspecting color options must retain the actual selection")
        openSelection(in: app); tap("editor-selection-save-element", in: app)
        let name = app.textFields["save-element-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Four-color image")
        tap("save-element-save", in: app)
        tap("editor-back", in: app)
        let source = app.buttons["note-tile-Image editing fixture"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.press(forDuration: 1)
        tap("Delete", in: app)
        XCTAssertTrue(source.waitForNonExistence(timeout: 5))
        createQuickNote(in: app)
        rename("Independent saved image", in: app)
        tap("editor-insert", in: app); tap("editor-saved-elements", in: app)
        tap("saved-element-Four-color image", in: app)
        let inserted = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        XCTAssertTrue(inserted.waitForExistence(timeout: 5))
        capture("Saved image bytes inserted after deleting the source note", in: app)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true)
        XCTAssertFalse(reopened.buttons["note-tile-Image editing fixture"].exists)
        tap("note-tile-Independent saved image", in: reopened)
        let savedImage = reopened.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        XCTAssertTrue(savedImage.waitForExistence(timeout: 5))
        tap("editor-mode-select", in: reopened)
        savedImage.tap()
        tap("editor-more", in: reopened); tap("editor-selected-object", in: reopened)
        tap("editor-image-crop", in: reopened)
        XCTAssertTrue(reopened.descendants(matching: .any).matching(identifier: "image-crop-preview").firstMatch.waitForExistence(timeout: 5),
                      "The destination must contain actual image bytes, not just a selectable missing reference")
        capture("Reopened independent image contains the four-color source", in: reopened)
        tap("image-crop-cancel", in: reopened)
    }

    private func selectWithRectangle(_ target: XCUIElement, in app: XCUIApplication) {
        let targetFrame = target.frame
        tap("editor-mode-select", in: app)
        openSelection(in: app); tap("editor-lasso-rectangle", in: app)
        let paper = app.images["page-surface-1"]
        let bounds = paper.frame
        let start = paper.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: max(1, targetFrame.minX - bounds.minX - 10), dy: max(1, targetFrame.minY - bounds.minY - 10)))
        let end = paper.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: min(bounds.width - 1, targetFrame.maxX - bounds.minX + 10),
            dy: min(bounds.height - 1, targetFrame.maxY - bounds.minY + 10)))
        start.press(forDuration: 0.05, thenDragTo: end)
        openSelection(in: app)
        XCTAssertTrue(app.buttons["editor-selection-save-element"].waitForExistence(timeout: 5))
        tap("editor-selection-copy", in: app)
        XCTAssertTrue(app.buttons["editor-selection-save-element"].waitForNonExistence(timeout: 5))
    }

    private func openSelection(in app: XCUIApplication) {
        tap("editor-more", in: app); tap("editor-writing", in: app); tap("editor-canvas-selection", in: app)
    }
    private func rename(_ title: String, in app: XCUIApplication) {
        tap("editor-more", in: app); tap("Rename…", in: app)
        replaceText(in: app.alerts.textFields.firstMatch, with: title)
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
    }
    private func bringIntoView(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 { if element.exists && element.isHittable { return }; app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable)
    }
}
