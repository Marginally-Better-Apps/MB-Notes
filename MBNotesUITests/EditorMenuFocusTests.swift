import UIKit
import XCTest

final class EditorMenuFocusTests: CanvasSelectionInteractionCase {
    func testWritingMenusKeepKeyboardDismissedAndCopiedTextAndInkPersist() throws {
        let app = canvasApp(extraArguments: ["-captureKeyboardResponder"])
        let content = "Menus keep text and ink"
        enterText(content, in: app)
        tap("editor-mode-pen", in: app)
        drawLine(y: 0.25, in: app)
        let original = try expectDrawing(in: app) { $0.count == 1 }
        expectNoKeyboard(in: app, stage: "Actual Pen stroke after Text Done")
        capture("Actual Pen canvas and native tool palette after Text Done", in: app)

        openLassoWithoutKeyboard(in: app)
        capture("Writing and Lasso menus retain dismissed text input", in: app)
        tapNativeControl("editor-selection-options", in: app)
        XCTAssertTrue(app.switches["selection-filter-ink"].waitForExistence(timeout: 5))
        tapNativeControl("selection-options-done", in: app)
        XCTAssertTrue(app.switches["selection-filter-ink"].waitForNonExistence(timeout: 5))
        expectNoKeyboard(in: app, stage: "Selection Options Done restores drawing focus")

        openLassoWithoutKeyboard(in: app)
        tapNativeControl("editor-lasso-rectangle", in: app)
        let overlay = app.images["canvas-mixed-selection"]
        XCTAssertTrue(overlay.waitForExistence(timeout: 5))
        let region = app.scrollViews["note-canvas"].frame
            .intersection(interactionWindow(in: app).frame)
            .intersection(app.images["page-surface-1"].frame).insetBy(dx: 8, dy: 8)
        XCTAssertGreaterThan(region.width, 40)
        XCTAssertGreaterThan(region.height, 40)
        try NativeDrawingGesture.draw(points: [CGPoint(x: region.minX, y: region.minY),
                                              CGPoint(x: region.maxX, y: region.maxY)], duration: 0.6)
        expectSelection(strokes: 1, objects: 1, in: app)
        expectNoKeyboard(in: app, stage: "Real mixed rectangle selection")
        openLassoWithoutKeyboard(in: app)
        tapNativeControl("editor-selection-copy", in: app)
        XCTAssertTrue(app.buttons["editor-selection-copy"].waitForNonExistence(timeout: 5))
        expectNoKeyboard(in: app, stage: "Copy Selection dismisses its actual menu")
        selectionMenu("selection-paste", in: app)
        let pasted = try expectDrawing(in: app) { $0.count == 2 }
        try expectSamePath(pasted.strokes[0], original.strokes[0])
        expectTextCopies(content, in: app)
        expectNoKeyboard(in: app, stage: "Paste Content preserves non-text input ownership")
        capture("Copied text and actual ink pasted without restoring the keyboard", in: app)

        tap("editor-back", in: app)
        app.terminate()
        let reopened = canvasApp(keepLibrary: true)
        let saved = try expectDrawing(in: reopened) { $0.count == 2 }
        for index in pasted.strokes.indices {
            try expectSamePath(saved.strokes[index], pasted.strokes[index])
        }
        expectTextCopies(content, in: reopened)
        expectNoKeyboard(in: reopened, stage: "Saved text and ink after process restart")
        capture("Saved menu clipboard content after restart with keyboard dismissed", in: reopened)
    }

    private func openLassoWithoutKeyboard(in app: XCUIApplication) {
        tap("editor-more", in: app)
        expectNoKeyboard(in: app, stage: "editor-more")
        for identifier in ["editor-writing", "editor-canvas-selection"] {
            tapNativeControl(identifier, in: app)
            expectNoKeyboard(in: app, stage: identifier)
        }
        XCTAssertTrue(app.buttons["editor-lasso-rectangle"].waitForExistence(timeout: 5))
    }

    private func tapNativeControl(_ identifier: String, in app: XCUIApplication) {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), identifier)
        XCTAssertTrue(button.isHittable, identifier)
        XCTAssertTrue(button.isEnabled, identifier)
        // Native popup rows and toolbar actions use the standard XCTest tap,
        // consistent with the existing selection-popup helper. One action only.
        button.tap()
    }

    private func expectTextCopies(_ content: String, in app: XCUIApplication) {
        let boxes = app.textViews.matching(identifier: "note-text-editor")
        XCTAssertEqual(boxes.count, 2)
        for box in boxes.allElementsBoundByIndex { XCTAssertEqual(box.value as? String, content) }
    }

    private func expectNoKeyboard(in app: XCUIApplication, stage: String) {
        let owners = [app, XCUIApplication(bundleIdentifier: "com.apple.UIKit.ColorPickerUIService"),
                      XCUIApplication(bundleIdentifier: "com.apple.springboard")]
        let absent = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !owners.contains { owner in
                guard owner.state != .notRunning else { return false }
                let keyboard = owner.keyboards.firstMatch
                return keyboard.exists && keyboard.isHittable
            }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [absent], timeout: 5), .completed,
                       "\(stage) must keep the actual software keyboard dismissed")
    }
}
