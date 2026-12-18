import PencilKit
import XCTest

/// Drives Apple's real color sheet; callers supply their containing Form's reveal behavior.
enum NativeColorPickerInteraction {
    static func choose(_ id: String, set hex: String? = nil, expect expected: String? = nil,
                       formTitle: String, formAction: String, in app: XCUIApplication,
                       reveal: (XCUIElement) -> Void) -> Bool {
        let picker = app.buttons[id]
        reveal(picker)
        guard picker.exists && picker.isHittable else { XCTFail("Reach the actual native color picker"); return false }
        picker.tap()
        // UIColorPicker's native fields and keyboard can belong to this running
        // remote UIKit service, rather than the app presenting its controller.
        // These are observation proxies only: never launch or activate them.
        let colorService = XCUIApplication(bundleIdentifier: "com.apple.UIKit.ColorPickerUIService")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let keyboardOwners = [("app", app), ("ColorPickerUIService", colorService), ("SpringBoard", springboard)]
        func visibleKeyboard() -> (String, XCUIElement)? {
            let viewport = app.windows.firstMatch.frame
            for (name, owner) in keyboardOwners where owner.state != .notRunning {
                let keyboard = owner.keyboards.firstMatch
                guard keyboard.exists else { continue }
                let frame = keyboard.frame
                if !frame.isEmpty, !frame.isNull, !frame.isInfinite,
                   frame.intersects(viewport), keyboard.isHittable {
                    return (name, keyboard)
                }
            }
            return nil
        }
        func waitForKeyboard(_ timeout: TimeInterval) -> Bool {
            let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                visibleKeyboard() != nil
            }, object: nil)
            return XCTWaiter.wait(for: [visible], timeout: timeout) == .completed
        }
        let sliders = app.buttons["Sliders"].firstMatch
        guard sliders.waitForExistence(timeout: 5), sliders.isHittable else {
            XCTFail("The native color picker must expose Sliders: " + app.debugDescription); return false
        }
        sliders.tap()
        let fields = app.textFields.allElementsBoundByIndex.filter {
            $0.isHittable && !["writing-color-hex", "selection-color-hex"].contains($0.identifier)
        }
        let named = fields.first { ($0.label + " " + ($0.placeholderValue ?? "")).localizedCaseInsensitiveContains("hex") }
        let field = named ?? fields.first {
            let value = ($0.value as? String ?? "").replacingOccurrences(of: "#", with: "")
            return value.range(of: #"^[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil
        }
        guard let field, field.isHittable else {
            XCTFail("Read the actual native HEX field: " + app.debugDescription); return false
        }
        if let hex {
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
            if !waitForKeyboard(2) {
                // This is Apple's actual UITextField, not the surrounding
                // LabeledContent row. Its trailing border can miss the input.
                field.tap()
            }
            if !waitForKeyboard(3) {
                // Apple's remote color panel can retain a focused HEX field
                // after its previous input session closes. Change focus through
                // a real RGB field, then require a fresh keyboard for HEX.
                let focus = XCTAttachment(string: app.debugDescription)
                focus.name = "Native color picker focus before bounded recovery"
                focus.lifetime = .keepAlways
                XCTContext.runActivity(named: "Restore native color field keyboard through RGB focus") { activity in
                    activity.add(focus)
                    if let rgb = fields.first(where: {
                        ($0.value as? String ?? "").range(of: #"^[0-9]{1,3}$"#, options: .regularExpression) != nil
                    }), rgb.isHittable {
                        rgb.tap()
                    }
                    field.tap()
                }
            }
            guard waitForKeyboard(5), let (owner, _) = visibleKeyboard() else {
                XCTContext.runActivity(named: "Native color keyboard ownership") { activity in
                    for (name, proxy) in keyboardOwners where proxy.state != .notRunning {
                        let diagnostic = XCTAttachment(string: proxy.debugDescription)
                        diagnostic.name = "Native color keyboard owner " + name
                        diagnostic.lifetime = .keepAlways
                        activity.add(diagnostic)
                    }
                }
                XCTFail("The native HEX field must own the keyboard"); return false
            }
            XCTContext.runActivity(named: "Actual native color keyboard is owned by " + owner) { activity in
                let evidence = XCTAttachment(screenshot: app.screenshot())
                evidence.name = "Visible native HEX keyboard before exact color entry"
                evidence.lifetime = .keepAlways
                activity.add(evidence)
            }
            // Place the caret at the trailing glyph before deleting the previous value.
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
            let previous = field.value as? String ?? ""
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count) + hex + "\n")
        }
        if let expected = expected ?? hex {
            XCTAssertEqual((field.value as? String ?? "").replacingOccurrences(of: "#", with: "").uppercased(), expected)
        }
        // The current Apple panel labels its dismiss button "close". Match its
        // actual visible control without falling through to the underlying Form.
        let close = app.buttons.matching(NSPredicate(format:
            "identifier != %@ AND (label ==[c] %@ OR label ==[c] %@)", formAction, "Close", "Dismiss")).firstMatch
        let done = app.buttons.matching(NSPredicate(format:
            "label ==[c] %@ AND identifier != %@", "Done", formAction)).firstMatch
        var dismissal: XCUIElement?
        let reachable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            if close.exists && close.isHittable { dismissal = close; return true }
            if done.exists && done.isHittable { dismissal = done; return true }
            return false
        }, object: nil)
        guard XCTWaiter.wait(for: [reachable], timeout: 5) == .completed, let dismissal else {
            XCTFail("The native color picker above \(formTitle) must expose its own reachable dismissal button: " + app.debugDescription)
            return false
        }
        dismissal.tap()
        XCTAssertTrue(sliders.waitForNonExistence(timeout: 5), "Dismiss the color popup before using its containing Form")
        XCTAssertTrue(app.buttons[formAction].exists, "The surrounding Form must remain open")
        return !sliders.exists
    }
}

final class WritingColorInteractionTests: WritingToolsInteractionCase {
    func testNativeWritingColorPickerChangesActualNoteInkAndPersists() throws {
        try exerciseNativeWritingColor(board: false)
    }

    func testNativeWritingColorPickerChangesActualBoardInkAndPersists() throws {
        try exerciseNativeWritingColor(board: true)
    }

    private func exerciseNativeWritingColor(board: Bool) throws {
        let app = canvasApp(board: board)
        let prefix = board ? "whiteboard-" : "editor-"
        openTools(in: app, board: board)
        reveal(app.buttons["writing-tool-ballpoint"], in: app)
        tap("writing-tool-ballpoint", in: app)
        guard NativeColorPickerInteraction.choose("writing-color-picker", set: "00AA33",
                formTitle: "Drawing Tools", formAction: "writing-tools-done", in: app,
                reveal: { self.reveal($0, in: app) }) else { return }
        tap("writing-tools-done", in: app)
        XCTAssertTrue(app.buttons["writing-tools-done"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons[prefix + "mode-pen"].isSelected)
        drawLine(y: 0.45, in: app, board: board)
        let original = try expectDrawing(in: app, board: board) {
            $0.count == 1 && $0.strokes[0].color == "#00AA33" && $0.strokes[0].type == PKInk.InkType.monoline.rawValue
        }
        XCTAssertGreaterThan(original.strokes[0].bounds.width, 30)
        capture("Native writing ColorPicker produces actual green ballpoint ink", in: app)
        tap(prefix + "back", in: app); app.terminate()
        let reopened = canvasApp(board: board, keepLibrary: true)
        let saved = try expectDrawing(in: reopened, board: board) { $0.count == 1 && $0.strokes[0].color == "#00AA33" }
        try expectSamePath(saved.strokes[0], original.strokes[0])
        openTools(in: reopened, board: board)
        guard NativeColorPickerInteraction.choose("writing-color-picker", expect: "00AA33",
                formTitle: "Drawing Tools", formAction: "writing-tools-done", in: reopened,
                reveal: { self.reveal($0, in: reopened) }) else { return }
        tap("writing-tools-done", in: reopened)
        drawLine(y: 0.7, in: reopened, board: board)
        _ = try expectDrawing(in: reopened, board: board) {
            $0.count == 2 && $0.strokes.allSatisfy { $0.color == "#00AA33" && $0.type == PKInk.InkType.monoline.rawValue }
        }
        capture("Reopened native ColorPicker and a second real stroke retain the chosen color", in: reopened)
    }
}
