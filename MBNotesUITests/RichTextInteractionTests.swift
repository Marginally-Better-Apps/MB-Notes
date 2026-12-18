import XCTest
import UIKit

/// Real keyboard/menu interactions verify saved rich text on both device sizes.
final class RichTextInteractionTests: UIInteractionTestCase {
    func testTextTraitsFontsAndLineSpacingSurviveRestart() {
        let app = launch()
        createQuickNote(in: app)
        let content = "Readable rich text\nA second line"
        enterText(content, in: app, closeKeyboard: false)
        for trait in ["Bold", "Italic", "Underline", "Strikethrough"] {
            format(trait, in: app)
            expectFormatContains(trait, in: app)
            XCTAssertTrue(app.keyboards.firstMatch.exists)
        }
        for font in ["Rounded", "Serif", "Monospaced", "System", "Monospaced"] {
            format("Font", choice: font, in: app)
            expectFormatContains(font, in: app)
        }
        format("Line Spacing", choice: "8 Points", in: app)
        expectFormatContains("8 point line spacing", in: app)
        tap("text-format-color", in: app)
        tap("Pink", in: app)
        tap("text-format-larger", in: app)
        tap("text-format-alignment", in: app)
        tap("Center", in: app)
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, content)
        XCTAssertEqual(app.buttons["text-format-color"].value as? String, "Pink")
        XCTAssertEqual(app.buttons["text-format-alignment"].value as? String, "Center")
        expectFormatContains("19 points", in: app)
        capture("Bold italic underlined struck monospaced text with paragraph spacing", in: app)
        finishTyping(in: app)
        tap("editor-back", in: app)
        app.terminate()

        let reopened = restartPreservingTextDefaults(from: app)
        openSavedQuickNote(in: reopened)
        tap("editor-mode-text", in: reopened)
        let saved = reopened.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.tap()
        XCTAssertTrue(reopened.buttons["text-format-options"].waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, content)
        for value in ["Bold", "Italic", "Underline", "Strikethrough", "Monospaced", "19 points", "8 point line spacing"] {
            expectFormatContains(value, in: reopened)
        }
        XCTAssertEqual(reopened.buttons["text-format-color"].value as? String, "Pink")
        XCTAssertEqual(reopened.buttons["text-format-alignment"].value as? String, "Center")
        finishTyping(in: reopened)
        capture("Saved rich text after app restart", in: reopened)
    }

    func testSelectedRangeFormattingAndTextReplacementRemainDurable() {
        let app = launch()
        createQuickNote(in: app)
        let initial = "Select this text"
        enterText(initial, in: app, closeKeyboard: false)
        format("Select All Text", in: app)
        expectFormatContains("\(initial.utf16.count) selected", in: app)
        format("Bold", in: app)
        format("Underline", in: app)
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, initial)
        expectFormatContains("Bold", in: app)
        expectFormatContains("Underline", in: app)
        capture("A real selected range retains formatting and selection", in: app)

        let replacement = "Replacement stays styled"
        app.textViews["note-text-editor"].typeText(replacement)
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, replacement)
        expectFormatContains("Bold", in: app)
        expectFormatContains("Underline", in: app)
        finishTyping(in: app)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = restartPreservingTextDefaults(from: app)
        openSavedQuickNote(in: reopened)
        tap("editor-mode-text", in: reopened)
        let saved = reopened.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.tap()
        XCTAssertTrue(reopened.buttons["text-format-options"].waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, replacement)
        expectFormatContains("Bold", in: reopened)
        expectFormatContains("Underline", in: reopened)
        finishTyping(in: reopened)
        capture("Styled selection replacement survived restart", in: reopened)
    }

    func testListsContinueConvertAndSavedDefaultAppliesToANewBox() {
        let app = launch()
        createQuickNote(in: app)
        enterText("Milk", in: app, closeKeyboard: false)
        format("Lists", choice: "Bulleted List", in: app)
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertEqual(text.value as? String, "• Milk")
        text.typeText("\nBread")
        XCTAssertEqual(text.value as? String, "• Milk\n• Bread")
        format("Lists", choice: "Numbered List", in: app)
        XCTAssertEqual(text.value as? String, "1. Milk\n2. Bread")
        text.typeText("\nTea")
        XCTAssertEqual(text.value as? String, "1. Milk\n2. Bread\n3. Tea")
        format("Lists", choice: "No List", in: app)
        XCTAssertEqual(text.value as? String, "Milk\nBread\nTea")
        format("Font", choice: "Serif", in: app)
        format("Bold", in: app)
        format("Line Spacing", choice: "4 Points", in: app)
        finishTyping(in: app)
        capture("Converted list preserves its text and chosen default style", in: app)
        tap("editor-back", in: app)
        app.terminate()

        let reopened = restartPreservingTextDefaults(from: app)
        openSavedQuickNote(in: reopened)
        let saved = reopened.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "Milk\nBread\nTea")
        tap("editor-mode-text", in: reopened)
        let paper = reopened.images["page-surface-1"]
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.72)).tap()
        let boxes = reopened.textViews.matching(identifier: "note-text-editor")
        XCTAssertEqual(boxes.count, 2, "The paper tap must create a separate text box")
        let newText = boxes.element(boundBy: 1)
        XCTAssertTrue(newText.waitForExistence(timeout: 5))
        newText.typeText("Saved defaults")
        XCTAssertEqual(newText.value as? String, "Saved defaults")
        expectFormatContains("Serif", in: reopened)
        expectFormatContains("Bold", in: reopened)
        expectFormatContains("4 point line spacing", in: reopened)
        finishTyping(in: reopened)
        capture("A new text box inherits saved font traits and paragraph spacing", in: reopened)
    }

    func testRealWordSelectionFormatsOnlyTheSelectedSubstringAfterRestart() {
        let app = launch()
        createQuickNote(in: app)
        enterText("Alpha middle Omega", in: app, closeKeyboard: false)
        let text = app.textViews["note-text-editor"].firstMatch
        selectWord("middle", after: width("Alpha "), in: text, app: app)
        format("Bold", in: app)
        XCTAssertEqual(text.value as? String, "Alpha middle Omega")
        expectFormatContains("6 selected", in: app)
        text.typeText("CENTER")
        XCTAssertEqual(text.value as? String, "Alpha CENTER Omega")
        verifyOnlyCenterIsBold(in: text, app: app)
        capture("Native partial word selection preserves surrounding plain text", in: app)
        finishTyping(in: app)
        tap("editor-back", in: app)
        app.terminate()

        let reopened = restartPreservingTextDefaults(from: app)
        openSavedQuickNote(in: reopened)
        tap("editor-mode-text", in: reopened)
        let saved = reopened.textViews["note-text-editor"].firstMatch
        saved.tap()
        XCTAssertTrue(reopened.buttons["text-format-options"].waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "Alpha CENTER Omega")
        verifyOnlyCenterIsBold(in: saved, app: reopened)
        finishTyping(in: reopened)
        capture("Partial character styles survived process restart", in: reopened)
    }

    func testNumberedReturnInMiddleRenumbersAndEmptyReturnExitsAfterRestart() {
        let app = launch(extraArguments: ["-captureTextSelectionEvents"])
        createQuickNote(in: app)
        enterText("Milk\nBread", in: app, closeKeyboard: false)
        format("Lists", choice: "Numbered List", in: app)
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertEqual(text.value as? String, "1. Milk\n2. Bread")
        textPoint(in: text, x: width("1. Milk") + 2, line: 0, app: app).tap()
        text.typeText("\nEggs")
        XCTAssertEqual(text.value as? String, "1. Milk\n2. Eggs\n3. Bread")
        textPoint(in: text, x: width("3. Bread") + 2, line: 2, app: app).tap()
        text.typeText("\n\nPlain paragraph")
        let expected = "1. Milk\n2. Eggs\n3. Bread\nPlain paragraph"
        XCTAssertEqual(text.value as? String, expected)
        expectFormatContains("none", in: app)
        capture("Middle Return renumbers following items and an empty item exits the list", in: app)
        finishTyping(in: app)
        tap("editor-back", in: app)
        app.terminate()

        let reopened = restartPreservingTextDefaults(from: app)
        openSavedQuickNote(in: reopened)
        let saved = reopened.textViews["note-text-editor"].firstMatch
        XCTAssertEqual(saved.value as? String, expected)
        tap("editor-undo", in: reopened)
        XCTAssertEqual(saved.value as? String, "1. Milk\n2. Bread")
        tap("editor-redo", in: reopened)
        XCTAssertEqual(saved.value as? String, expected)
        capture("Exact list editing survives restart and durable undo redo", in: reopened)
    }

    func testBulletedEmptyItemReturnStartsAnUnmarkedParagraph() {
        let app = launch()
        createQuickNote(in: app)
        enterText("Milk", in: app, closeKeyboard: false)
        format("Lists", choice: "Bulleted List", in: app)
        let text = app.textViews["note-text-editor"].firstMatch
        text.typeText("\n\nPlain paragraph")
        XCTAssertEqual(text.value as? String, "• Milk\nPlain paragraph")
        expectFormatContains("none", in: app)
        finishTyping(in: app)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = restartPreservingTextDefaults(from: app)
        openSavedQuickNote(in: reopened)
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, "• Milk\nPlain paragraph")
        capture("Empty bulleted item ends the list without losing previous text", in: reopened)
    }

    func testWhiteboardListAndSavedDefaultApplyToANewBoxAfterRestart() {
        let app = launch()
        tap("library-add-button", in: app)
        tap("create-whiteboard", in: app)
        XCTAssertTrue(app.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
        tap("whiteboard-mode-text", in: app)
        app.scrollViews["whiteboard-canvas"].coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.typeText("Milk")
        format("Lists", choice: "Bulleted List", in: app)
        XCTAssertEqual(text.value as? String, "• Milk")
        tapKeyboardReturn(in: app)
        XCTAssertEqual(text.value as? String, "• Milk\n• ", "Return must create the next actual list item before further typing")
        text.typeText("Bread")
        XCTAssertEqual(text.value as? String, "• Milk\n• Bread")
        format("Font", choice: "Serif", in: app)
        format("Bold", in: app)
        format("Line Spacing", choice: "4 Points", in: app)
        finishTyping(in: app)
        tap("whiteboard-back", in: app)
        app.terminate()

        let reopened = restartPreservingTextDefaults(from: app)
        openSavedWhiteboard(in: reopened)
        tap("whiteboard-mode-text", in: reopened)
        let saved = reopened.textViews["note-text-editor"].firstMatch
        XCTAssertEqual(saved.value as? String, "• Milk\n• Bread")
        saved.tap()
        expectWhiteboardTextStyle(in: reopened)
        finishTyping(in: reopened)
        tap("whiteboard-mode-text", in: reopened)
        reopened.scrollViews["whiteboard-canvas"].coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.65)).tap()
        let boxes = reopened.textViews.matching(identifier: "note-text-editor")
        XCTAssertEqual(boxes.count, 2, "A blank canvas tap creates a separate text box")
        let added = boxes.element(boundBy: 1)
        XCTAssertTrue(added.waitForExistence(timeout: 5))
        added.typeText("Default board style")
        XCTAssertEqual(added.value as? String, "• Default board style")
        expectWhiteboardTextStyle(in: reopened)
        finishTyping(in: reopened)
        capture("New whiteboard text inherits saved list font traits and paragraph spacing", in: reopened)
        tap("whiteboard-back", in: reopened)
        reopened.terminate()

        let final = restartPreservingTextDefaults(from: reopened)
        openSavedWhiteboard(in: final)
        XCTAssertEqual(final.textViews.matching(identifier: "note-text-editor").count, 2)
        XCTAssertEqual(final.textViews.matching(identifier: "note-text-editor").element(boundBy: 0).value as? String, "• Milk\n• Bread")
        XCTAssertEqual(final.textViews.matching(identifier: "note-text-editor").element(boundBy: 1).value as? String, "• Default board style")
        tap("whiteboard-mode-text", in: final)
        final.textViews.matching(identifier: "note-text-editor").element(boundBy: 1).tap()
        expectWhiteboardTextStyle(in: final)
        finishTyping(in: final)
        capture("Both whiteboard rich text boxes survived process restart", in: final)
    }

    private func width(_ string: String, bold: Bool = false) -> CGFloat {
        (string as NSString).size(withAttributes: [.font: bold ? UIFont.boldSystemFont(ofSize: 17) : UIFont.systemFont(ofSize: 17)]).width
    }

    /// These notes use Letter paper (612 points wide). Measure its actual rendered
    /// zoom; a new note text box is 340 points wide, whereas a board box is 280.
    private func textPoint(in text: XCUIElement, x: CGFloat, line: Int = 0, app: XCUIApplication) -> XCUICoordinate {
        let paper = app.images["page-surface-1"]
        XCTAssertTrue(paper.exists)
        let scale = paper.frame.width / 612
        XCTAssertGreaterThan(scale, 0)
        XCTAssertEqual(text.frame.width / scale, 340, accuracy: 0.01,
                       "Measure the actual note text box rather than using a whiteboard box width")
        let point = CGPoint(x: text.frame.minX + x * scale,
                            y: text.frame.minY + (CGFloat(line) + 0.5) * UIFont.systemFont(ofSize: 17).lineHeight * scale)
        XCTAssertTrue(text.frame.contains(point), "The native gesture must land in the actual text editor")
        XCTAssertTrue(interactionWindow(in: app).frame.contains(point))
        if app.keyboards.firstMatch.exists {
            XCTAssertLessThan(point.y, app.keyboards.firstMatch.frame.minY,
                              "The actual selected line must be above the keyboard")
        }
        print("[Rich text gesture] paper=\(paper.frame) text=\(text.frame) zoom=\(scale) logical=(\(x),\(line)) screen=\(point)")
        return text.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x * scale,
            dy: (CGFloat(line) + 0.5) * UIFont.systemFont(ofSize: 17).lineHeight * scale))
    }

    private func tapKeyboardReturn(in app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.exists)
        let key = keyboard.buttons["Return"].firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 5))
        XCTAssertTrue(key.isHittable, "Tap the real visible native Return key")
        key.tap()
    }

    private func selectWord(_ word: String, after prefixWidth: CGFloat, bold: Bool = false,
                            in text: XCUIElement, app: XCUIApplication) {
        let paper = app.images["page-surface-1"]
        let before = paper.frame
        textPoint(in: text, x: prefixWidth + width(word, bold: bold) / 2, app: app).doubleTap()
        expectFormatContains("\(word.utf16.count) selected", in: app)
        let after = paper.frame
        XCTAssertEqual(after.width, before.width, accuracy: 0.01, "Native word selection must not trigger page zoom")
        XCTAssertEqual(after.height, before.height, accuracy: 0.01)
        XCTAssertEqual(after.minX, before.minX, accuracy: 0.01)
        XCTAssertEqual(after.minY, before.minY, accuracy: 0.01)
    }

    private func verifyOnlyCenterIsBold(in text: XCUIElement, app: XCUIApplication) {
        selectWord("Alpha", after: 0, in: text, app: app)
        XCTAssertFalse((app.buttons["text-format-options"].value as? String ?? "").contains("Bold"))
        selectWord("CENTER", after: width("Alpha "), bold: true, in: text, app: app)
        expectFormatContains("Bold", in: app)
        selectWord("Omega", after: width("Alpha ") + width("CENTER", bold: true) + width(" "), in: text, app: app)
        XCTAssertFalse((app.buttons["text-format-options"].value as? String ?? "").contains("Bold"))
    }

    private func expectWhiteboardTextStyle(in app: XCUIApplication) {
        for style in ["Serif", "Bold", "bullets", "4 point line spacing"] { expectFormatContains(style, in: app) }
    }

    private func openSavedWhiteboard(in app: XCUIApplication) {
        let board = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        board.tap()
        XCTAssertTrue(app.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
    }

    private func format(_ action: String, choice: String? = nil, in app: XCUIApplication) {
        checkControls(["text-format-options", "text-format-done"], in: app)
        let button = app.buttons["text-format-options"]
        XCTAssertGreaterThanOrEqual(button.frame.width, 44 - 0.01)
        XCTAssertGreaterThanOrEqual(button.frame.height, 44 - 0.01)
        tap("text-format-options", in: app)
        tapFormatMenuRow(action, in: app)
        if let choice { tapFormatMenuRow(choice, in: app) }
        let finalChoice = choice ?? action
        XCTAssertTrue(app.buttons[finalChoice].firstMatch.waitForNonExistence(timeout: 5), "Formatting must dismiss the menu")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Formatting must preserve keyboard focus")
    }

    private func tapFormatMenuRow(_ title: String, in app: XCUIApplication) {
        let item = app.buttons[title].firstMatch
        for _ in 0..<6 {
            var visible = interactionWindow(in: app).frame.insetBy(dx: 2, dy: 2)
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists && keyboard.isHittable && keyboard.frame.intersects(visible) {
                visible.size.height = max(0, keyboard.frame.minY - visible.minY - 4)
            }
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                item.exists && item.isHittable && item.isEnabled && !item.frame.isEmpty && visible.contains(item.frame)
            }, object: nil)
            if XCTWaiter.wait(for: [ready], timeout: 2) == .completed {
                item.tap()
                return
            }
            // Scroll only the popup containing its real menu rows. The document
            // and keyboard are separate gesture targets and must retain focus.
            let containers = app.collectionViews.allElementsBoundByIndex + app.tables.allElementsBoundByIndex
                + app.scrollViews.allElementsBoundByIndex
            let frames = containers.compactMap { container -> CGRect? in
                guard !["note-canvas", "whiteboard-canvas", "editor-mode-row", "editor-mode-actions-row"].contains(container.identifier),
                      container.buttons[title].exists else { return nil }
                let frame = container.frame.intersection(visible)
                return !frame.isNull && frame.width > 80 && frame.height > 48 ? frame : nil
            }
            guard let popup = frames.min(by: { $0.width * $0.height < $1.width * $1.height }) else {
                XCTFail("Find the actual native text-format popup before scrolling to \(title)")
                return
            }
            let region = popup.insetBy(dx: 8, dy: 6)
            let towardTop = item.exists && !item.frame.isEmpty && item.frame.minY < region.minY
            let start = CGPoint(x: region.midX, y: region.minY + region.height * (towardTop ? 0.25 : 0.75))
            let end = CGPoint(x: region.midX, y: region.minY + region.height * (towardTop ? 0.75 : 0.25))
            let window = interactionWindow(in: app)
            let origin = window.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: start.x - window.frame.minX, dy: start.y - window.frame.minY))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: end.x - window.frame.minX, dy: end.y - window.frame.minY)),
                       withVelocity: 200, thenHoldForDuration: 0.05)
        }
        XCTFail("The complete \(title) menu row must become visible and tappable through native popup scrolling")
    }

    private func expectFormatContains(_ value: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["text-format-options"]
        XCTAssertTrue(button.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue((button.value as? String ?? "").contains(value), "Actual saved style should contain \(value): \(button.value ?? "none")", file: file, line: line)
    }

    private func restartPreservingTextDefaults(from previous: XCUIApplication) -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = previous.launchArguments
        if let index = arguments.firstIndex(of: "-textStyle"), index + 1 < arguments.count { arguments.removeSubrange(index...(index + 1)) }
        arguments.append("-uiTestingKeepLibrary")
        app.launchArguments = arguments
        app.launch()
        return app
    }

    private func openSavedQuickNote(in app: XCUIApplication) {
        let note = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        XCTAssertTrue(app.scrollViews["note-canvas"].waitForExistence(timeout: 10))
    }
}
