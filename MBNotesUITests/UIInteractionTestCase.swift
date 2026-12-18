import XCTest
import UIKit

/// Shared launch, gesture and screenshot helpers for native interaction tests.
class UIInteractionTestCase: XCTestCase {
    private var capturedFailure = false
    private var capturedSystemIssue = false

    override func setUp() {
        super.setUp()
        capturedFailure = false
        capturedSystemIssue = false
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    override func record(_ issue: XCTIssue) {
        // A UIKit runtime warning must not consume the screenshot reserved for
        // a later assertion failure in the same interaction.
        let captureIssue = issue.type == .system ? !capturedSystemIssue : !capturedFailure
        if captureIssue {
            if issue.type == .system { capturedSystemIssue = true }
            else { capturedFailure = true }
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "Failure: " + issue.compactDescription
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        super.record(issue)
    }

    func launch(layout: String = "gallery", selection: String = "library", keepLibrary: Bool = false,
                        extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-ApplePersistenceIgnoreState", "YES",
            "-libraryLayout", layout, "-sidebarSelection", selection, "-folderPath", "",
            "-showSettings", "NO", "-showTheme", "NO", "-fingerDrawing", "YES",
            "-tapUndoGestures", "YES", "-appearance", "dark", "-pageScrollAxis", "horizontal",
            "-pageSize", "letter", "-shapeSnapping", "NO",
            "-textStyle", "",
        ]
        if keepLibrary { app.launchArguments.append("-uiTestingKeepLibrary") }
        app.launchArguments += extraArguments
        app.launch()
        return app
    }

    func tap(_ identifier: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), identifier, file: file, line: line)
        XCTAssertTrue(button.isHittable, identifier, file: file, line: line)
        XCTAssertTrue(button.isEnabled, identifier, file: file, line: line)
        // One ordinary finger contact. Keep down/up distinct on the constrained
        // simulator without retrying an action or bypassing its resulting state.
        button.press(forDuration: 0.1)
    }

    func scrollToAndTap(_ identifier: String, in app: XCUIApplication,
                        file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[identifier].firstMatch
        for _ in 0..<8 {
            if button.exists && button.isHittable { break }
            app.swipeUp()
        }
        tap(identifier, in: app, file: file, line: line)
    }

    func chooseModeAtEdge(_ identifier: String, in app: XCUIApplication) {
        let button = app.buttons[identifier]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isHittable)
        XCTAssertGreaterThanOrEqual(button.frame.width, 44)
        XCTAssertGreaterThanOrEqual(button.frame.height, 44)
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.1)).tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed,
                       "Tapping the padding must select the mode, not require hitting its glyph")
    }

    func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func checkControls(_ identifiers: [String], in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for identifier in identifiers {
            let control = app.buttons[identifier].firstMatch
            XCTAssertTrue(control.waitForExistence(timeout: 5), identifier, file: file, line: line)
            XCTAssertTrue(control.isHittable, identifier, file: file, line: line)
            XCTAssertTrue(interactionWindow(in: app).frame.contains(control.frame), "\(identifier) extends outside the window: \(control.frame)", file: file, line: line)
        }
    }

    func createQuickNote(in app: XCUIApplication) {
        tap("new-note-button", in: app)
        XCTAssertTrue(app.scrollViews["note-canvas"].waitForExistence(timeout: 15))
    }

    func enterText(_ content: String, in app: XCUIApplication, closeKeyboard: Bool = true) {
        tap("editor-mode-text", in: app)
        let paper = app.images["page-surface-1"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)).tap()
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        completeKeyboardIntroduction(in: app, from: text)
        text.typeText(content)
        if closeKeyboard { finishTyping(in: app) }
        XCTAssertEqual(text.value as? String, content)
    }

    func finishTyping(in app: XCUIApplication) {
        checkControls(["text-format-color", "text-format-smaller", "text-format-larger", "text-format-alignment", "text-format-done"], in: app)
        // UIKit's primary action uses one standard native tap, as do the
        // editor's other native Done controls. Verify the resulting dismissal.
        app.buttons["text-format-done"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Done must dismiss the keyboard after the actual tap")
        let owners = [app, XCUIApplication(bundleIdentifier: "com.apple.UIKit.ColorPickerUIService"),
                      XCUIApplication(bundleIdentifier: "com.apple.springboard")]
        let dismissed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !owners.contains { owner in
                guard owner.state != .notRunning else { return false }
                let keyboard = owner.keyboards.firstMatch
                return keyboard.exists && keyboard.isHittable
            }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [dismissed], timeout: 5), .completed,
                       "Done must dismiss the visible keyboard in its actual process")
        XCTAssertTrue(app.buttons["text-format-done"].waitForNonExistence(timeout: 5))
        let evidence = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        evidence.name = "Text Done dismisses the actual keyboard and format strip"
        evidence.lifetime = .keepAlways
        add(evidence)
    }

    func replaceText(in field: XCUIElement, with text: String) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let app = XCUIApplication()
        focusForTyping(field, in: app)
        // Select through the visible native edit menu. A tapped caret and a
        // keyboard shortcut can both leave part of an alert's title selected.
        field.press(forDuration: 1.1)
        let selectAll = app.menuItems["Select All"].firstMatch.exists
            ? app.menuItems["Select All"].firstMatch : app.buttons["Select All"].firstMatch
        XCTAssertTrue(selectAll.waitForExistence(timeout: 5))
        XCTAssertTrue(selectAll.isHittable)
        let selectionFrame = selectAll.frame
        XCTAssertGreaterThan(selectionFrame.width, 0)
        XCTAssertGreaterThan(selectionFrame.height, 0)
        XCTAssertTrue(interactionWindow(in: app).frame.contains(selectionFrame))
        // Keep the expected alert as the event's owner. Resolving its popup as
        // an unrelated target lets XCTest cancel the alert as an interruption.
        let fieldFrame = field.frame
        field.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: selectionFrame.midX - fieldFrame.minX,
            dy: selectionFrame.midY - fieldFrame.minY)).tap()
        XCTAssertTrue(selectAll.waitForNonExistence(timeout: 5))
        field.typeText(XCUIKeyboardKey.delete.rawValue + text)
        XCTAssertEqual(field.value as? String, text,
                       "Replacing a title must not preserve text beyond the caret")
    }

    func focusForTyping(_ field: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(field.isHittable)
        field.tap()
        // Search presentation and an alert can animate their field after the first tap.
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { field.tap() }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5),
                      "The visible field must open its keyboard before text is sent")
        completeKeyboardIntroduction(in: app, from: field)
    }

    func completeKeyboardIntroduction(in app: XCUIApplication, from input: XCUIElement) {
        let introduction = app.staticTexts.matching(NSPredicate(
            format: "label BEGINSWITH %@", "Speed up your typing by sliding your finger")).firstMatch
        guard introduction.waitForExistence(timeout: 1) else {
            XCTAssertTrue(app.keyboards.firstMatch.keys.firstMatch.waitForExistence(timeout: 5),
                          "Typing requires the actual keyboard keys, not its introduction")
            return
        }
        let button = app.buttons["Continue"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isHittable)
        XCTAssertTrue(button.isEnabled)
        let target = button.frame, origin = input.frame
        XCTAssertTrue(interactionWindow(in: app).frame.contains(target))
        capture("Native keyboard introduction before Continue", in: app)
        // An alert's text field remains the owner when its keyboard presents
        // system onboarding, so XCTest must not cancel the expected alert.
        input.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: target.midX - origin.minX, dy: target.midY - origin.minY)).tap()
        XCTAssertTrue(introduction.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.keys.firstMatch.waitForExistence(timeout: 5))
        capture("Native keyboard keys after Continue", in: app)
    }

    func expectPaperCentered(in app: XCUIApplication, page: Int = 1) {
        let paper = app.images["page-surface-\(page)"]
        let canvas = app.scrollViews["note-canvas"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        let centered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(paper.frame.midX - canvas.frame.midX) <= 2 && abs(paper.frame.midY - canvas.frame.midY) <= 2
        }, object: nil)
        let result = XCTWaiter.wait(for: [centered], timeout: 5)
        if result != .completed {
            let geometry = XCTAttachment(string: "Requested page=\(page) paper=\(paper.frame) canvas=\(canvas.frame) window=\(interactionWindow(in: app).frame)")
            geometry.name = "Rendered page centering geometry"
            geometry.lifetime = .keepAlways
            add(geometry)
        }
        XCTAssertEqual(result, .completed, "Check the rendered paper, not only its page counter")
    }

    func expectUsableLandscapeTyping(in app: XCUIApplication, whiteboard: Bool = false) {
        let prefix = whiteboard ? "whiteboard" : "editor"
        let canvas = app.scrollViews[whiteboard ? "whiteboard-canvas" : "note-canvas"]
        let text = app.textViews["note-text-editor"].firstMatch
        let done = app.buttons["text-format-done"]
        let minimumHeight: CGFloat = UIDevice.current.userInterfaceIdiom == .pad ? 120 : 60
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(text.waitForExistence(timeout: 5))

        // Take each native frame once. Repeated serial accessibility queries inside
        // a short polling predicate can exhaust its deadline before it evaluates.
        let windowFrame = interactionWindow(in: app).frame
        let canvasFrame = canvas.frame
        let toolIdentifiers = [prefix + "-mode-view", prefix + "-mode-pen", prefix + "-mode-text", prefix + "-mode-select"]
            + (whiteboard ? ["whiteboard-stickers", "whiteboard-origin"] : ["editor-pages", "editor-stickers", "editor-insert"])
        let toolsBottom = toolIdentifiers.compactMap { identifier -> CGFloat? in
            let control = app.buttons[identifier]
            return control.exists ? control.frame.maxY : nil
        }.max() ?? canvasFrame.minY
        let keyboard = app.keyboards.firstMatch
        let keyboardTop = keyboard.exists ? keyboard.frame.minY : canvasFrame.maxY
        let doneFrame = done.frame
        let textFrame = text.frame
        let frame = canvasFrame.intersection(windowFrame)
        let top = max(frame.minY, toolsBottom)
        let bottom = min(frame.maxY, doneFrame.minY, keyboardTop)
        let available = CGRect(x: frame.minX, y: top, width: frame.width, height: max(0, bottom - top))
        XCTAssertGreaterThan(canvasFrame.width, canvasFrame.height,
                             "The actual document canvas must use the landscape layout")
        XCTAssertGreaterThanOrEqual(available.height, minimumHeight,
                                    "Visible canvas above the keyboard and controls: \(available)")
        let visibleText = textFrame.intersection(available)
        XCTAssertFalse(visibleText.isNull, "The actual text must be visible: \(textFrame), viewport: \(available)")
        XCTAssertGreaterThan(visibleText.width, 1)
        XCTAssertGreaterThan(visibleText.height, 1)
        if !whiteboard {
            let visiblePaper = app.images["page-surface-1"].frame.intersection(available)
            XCTAssertFalse(visiblePaper.isNull)
            XCTAssertGreaterThanOrEqual(visiblePaper.height, minimumHeight)
        }
        XCTAssertTrue(done.isHittable)
        XCTAssertTrue(windowFrame.contains(doneFrame))
    }

    func expectInkCount(_ count: Int, element: XCUIElement) {
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "\(count) strokes"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 10), .completed, "The actual canvas drawing must contain \(count) strokes")
    }

}
