import PencilKit
import XCTest
import UIKit

struct DrawingEvidence: Decodable {
    struct Point: Decodable { let x: Double; let y: Double }
    struct Bounds: Decodable { let x: Double; let y: Double; let width: Double; let height: Double }
    struct Stroke: Decodable {
        let type: String; let color: String; let pointCount: Int; let widthMin: Double; let widthMax: Double
        let first: Point; let last: Point; let bounds: Bounds; let hasMask: Bool
        let path: [Point]?
    }
    let count: Int; let strokes: [Stroke]; let zoom: Double; let offset: Point
}

class WritingToolsInteractionCase: UIInteractionTestCase {
    func canvasApp(board: Bool = false, keepLibrary: Bool = false, extraArguments: [String] = []) -> XCUIApplication {
        let arguments = (keepLibrary ? [] : ["-uiTestingResetWritingTools"]) + extraArguments
        let app = launch(keepLibrary: keepLibrary, extraArguments: arguments)
        if keepLibrary {
            let prefix = board ? "note-tile-Whiteboard " : "note-tile-Note "
            let saved = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
            XCTAssertTrue(saved.waitForExistence(timeout: 10)); saved.tap()
        } else if board {
            tap("library-add-button", in: app); tap("create-whiteboard", in: app)
        } else { createQuickNote(in: app) }
        XCTAssertTrue(app.scrollViews[board ? "whiteboard-canvas" : "note-canvas"].waitForExistence(timeout: 10))
        return app
    }

    func writingMenu(_ action: String, in app: XCUIApplication, board: Bool = false) {
        let prefix = board ? "whiteboard-" : "editor-"
        tap(prefix + "more", in: app); tap(prefix + "writing", in: app)
        let child = app.buttons[prefix + action].firstMatch
        if !child.waitForExistence(timeout: 3) {
            // A live picker update can replace the menu during its first tap.
            // Retry only the actual visible parent entry, then require its child.
            let writing = app.buttons[prefix + "writing"].firstMatch
            XCTAssertTrue(writing.exists && writing.isHittable, "The Writing submenu must remain visible before retrying its real tap")
            writing.tap()
        }
        tap(prefix + action, in: app)
    }

    func openTools(in app: XCUIApplication, board: Bool = false) {
        writingMenu("writing-tools", in: app, board: board)
        XCTAssertTrue(app.buttons["writing-tools-done"].waitForExistence(timeout: 5))
    }

    func configure(_ tool: String, color: String? = nil, width: Double? = nil,
                   in app: XCUIApplication, board: Bool = false, extra: (() -> Void)? = nil) {
        openTools(in: app, board: board)
        reveal(app.buttons["writing-tool-" + tool], in: app, identifier: "writing-tool-" + tool)
        tap("writing-tool-" + tool, in: app)
        if let color { setInkColor(color, in: app) }
        if let width { setInkWidth(width, in: app) }
        extra?()
        tap("writing-tools-done", in: app)
        XCTAssertTrue(app.buttons["writing-tools-done"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons[(board ? "whiteboard-" : "editor-") + "mode-pen"].isSelected)
    }

    func setInkColor(_ hex: String, in app: XCUIApplication) {
        let field = app.textFields["writing-color-hex"]
        replaceVisibleField(field, with: hex, in: app)
        field.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5),
                      "Submitting the color must dismiss the actual keyboard while keeping Drawing Tools open")
        XCTAssertTrue(app.buttons["writing-tools-done"].exists)
        reveal(app.buttons["writing-color-apply"], in: app); tap("writing-color-apply", in: app)
        XCTAssertEqual(field.value as? String, hex)
    }

    func replaceVisibleField(_ field: XCUIElement, with text: String, in app: XCUIApplication) {
        reveal(field, in: app)
        // LabeledContent can expose its entire row as the field's AX frame.
        // Its trailing text is the actual editable area; the row center is a label.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) {
            reveal(field, in: app)
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        }
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5),
                      "Tapping the visible trailing field must open its actual keyboard")
        // Keyboard presentation can move the Form. Place the native caret after
        // the visible trailing glyph; tapping the field's center may select its start.
        reveal(field, in: app)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        let previous = field.value as? String ?? ""
        if !previous.isEmpty { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previous.count)) }
        let emptiedValue = field.value as? String ?? ""
        XCTAssertTrue(emptiedValue.isEmpty || emptiedValue == field.placeholderValue,
                      "Native deletion must remove the previous text; an empty field exposes its placeholder in accessibility")
        field.typeText(text)
        XCTAssertEqual(field.value as? String, text, "The visible field must contain only the replacement text")
    }

    func setInkWidth(_ width: Double, in app: XCUIApplication) {
        let stepper = app.steppers["writing-width"]
        reveal(stepper, in: app)
        guard let current = displayedWidth(of: stepper) else {
            XCTFail("Read the actual width from the native stepper: value=\(String(describing: stepper.value)), label=\(stepper.label)")
            return
        }
        let steps = Int((abs(current - width) / 0.5).rounded())
        XCTAssertLessThanOrEqual(steps, 120)
        if steps > 0 {
            let label = current < width ? "Increment" : "Decrement"
            let named = stepper.buttons[label]
            let button = named.exists ? named : stepper.buttons.element(boundBy: current < width ? 1 : 0)
            XCTAssertTrue(button.exists && button.isHittable)
            for _ in 0..<min(120, steps) { button.tap() }
        }
        guard let actual = displayedWidth(of: stepper) else {
            XCTFail("The native stepper must expose its resulting width")
            return
        }
        XCTAssertEqual(actual, width, accuracy: 0.001, "The actual settings control must reach the requested width")
    }

    func setStabilization(_ strength: Double, in app: XCUIApplication) {
        let slider = app.sliders["writing-stabilization"]
        reveal(slider, in: app)
        XCTAssertTrue(slider.exists && slider.isHittable && slider.isEnabled)
        XCTAssertTrue(strength == 0 || strength == 1, "This helper gestures only to the actual slider endpoints")
        let window = interactionWindow(in: app)
        let frame = slider.frame
        let value = slider.value as? String ?? ""
        let screenshot = XCUIScreen.main.screenshot()
        do {
            let thumb = try NativeSliderThumbEvidence.center(in: screenshot.image, screenFrame: window.frame,
                                                            sliderFrame: frame)
            guard slider.frame == frame else {
                throw NativeSliderThumbEvidence.Failure.invalid("The native slider moved after its screenshot measurement")
            }
            let target = CGPoint(x: strength == 0 ? frame.minX + 1 : frame.maxX - 1, y: thumb.y)
            let details = XCTAttachment(string: "Native stabilization endpoint: frame=\(frame), value=\(value), thumb=\(thumb), target=\(target)")
            details.name = "Actual stabilization slider contact geometry"; details.lifetime = .keepAlways; add(details)
            let image = XCTAttachment(screenshot: screenshot)
            image.name = "Actual stabilization slider before one endpoint drag"; image.lifetime = .keepAlways; add(image)
            let origin = window.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: thumb.x - window.frame.minX, dy: thumb.y - window.frame.minY))
            let end = origin.withOffset(CGVector(dx: target.x - window.frame.minX, dy: target.y - window.frame.minY))
            // Grab the observed thumb center, then clamp at the control's inside edge.
            // One ordinary public native gesture; no adjust, corrective action or retry.
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 150, thenHoldForDuration: 0.05)
        } catch {
            XCTFail("Measure the actual visible stabilization thumb before one endpoint drag: \(error)")
            return
        }
        XCTAssertEqual(slider.value as? String, strength == 0 ? "0%" : "100%",
                       "The actual stabilization slider must reach its requested endpoint")
    }

    func pathLengthRatio(of stroke: DrawingEvidence.Stroke) throws -> Double {
        let path = try XCTUnwrap(stroke.path)
        XCTAssertEqual(path.count, stroke.pointCount, "Acceptance gestures must expose every saved control point")
        XCTAssertGreaterThan(path.count, 2)
        let length = zip(path, path.dropFirst()).reduce(0.0) { result, pair in
            result + hypot(pair.1.x - pair.0.x, pair.1.y - pair.0.y)
        }
        let chord = hypot(stroke.last.x - stroke.first.x, stroke.last.y - stroke.first.y)
        XCTAssertGreaterThan(chord, 20)
        return length / max(chord, 0.001)
    }

    func writingRegionWidth(_ overview: XCUIElement) throws -> Double {
        let value = try XCTUnwrap(overview.value as? String)
        let expression = try NSRegularExpression(pattern: "width ([0-9]+)")
        let match = try XCTUnwrap(expression.firstMatch(in: value, range: NSRange(location: 0, length: value.utf16.count)))
        return try XCTUnwrap(Double((value as NSString).substring(with: match.range(at: 1))))
    }

    func expectSamePath(_ saved: DrawingEvidence.Stroke, _ original: DrawingEvidence.Stroke) throws {
        let expected = try XCTUnwrap(original.path), actual = try XCTUnwrap(saved.path)
        XCTAssertEqual(actual.count, expected.count)
        for (a, b) in zip(actual, expected) {
            XCTAssertEqual(a.x, b.x, accuracy: 0.01)
            XCTAssertEqual(a.y, b.y, accuracy: 0.01)
        }
        XCTAssertEqual(saved.type, original.type)
        XCTAssertEqual(saved.color, original.color)
        XCTAssertEqual(saved.widthMin, original.widthMin, accuracy: 0.001)
        XCTAssertEqual(saved.widthMax, original.widthMax, accuracy: 0.001)
    }

    private func displayedWidth(of stepper: XCUIElement) -> Double? {
        let regex = try! NSRegularExpression(pattern: "[0-9]+(?:[.,][0-9]+)?")
        for text in [stepper.value as? String, stepper.label].compactMap({ $0 }) {
            guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) else { continue }
            let number = (text as NSString).substring(with: match.range).replacingOccurrences(of: ",", with: ".")
            if let width = Double(number) { return width }
        }
        return nil
    }

    func picker(_ id: String, choice: String, in app: XCUIApplication) {
        let control = app.buttons[id]
        reveal(control, in: app); tap(id, in: app)
        let item = app.buttons[choice].firstMatch
        // A clipped native menu can omit offscreen rows from AX until scrolled.
        _ = item.waitForExistence(timeout: 2)
        for _ in 0..<6 {
            var visible = interactionWindow(in: app).frame.insetBy(dx: 2, dy: 2)
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists && keyboard.isHittable && keyboard.frame.intersects(visible) {
                visible.size.height = max(0, keyboard.frame.minY - visible.minY - 4)
            }
            if item.exists && item.isHittable && !item.frame.isEmpty && visible.contains(item.frame) {
                item.tap()
                XCTAssertTrue(item.waitForNonExistence(timeout: 5), "Choosing the native menu item must dismiss its popup")
                XCTAssertTrue(control.label.contains(choice), "The real settings picker must display the chosen value")
                return
            }
            // Native popup menus can scroll independently of the Form. Prefer
            // their actual scroll container and keep the drag above the keyboard.
            let containers = app.scrollViews.allElementsBoundByIndex + app.collectionViews.allElementsBoundByIndex
                + app.tables.allElementsBoundByIndex
            let frames = containers.compactMap { container -> CGRect? in
                guard container.identifier != "writing-tools-form",
                      container.buttons[choice].exists else { return nil }
                let frame = container.frame.intersection(visible)
                return !frame.isNull && frame.width > 40 && frame.height > 24 ? frame : nil
            }
            let popupFrame: CGRect
            if let frame = frames.min(by: { $0.width * $0.height < $1.width * $1.height }) { popupFrame = frame }
            else {
                let labels = id == "writing-eraser-style" ? ["Precision", "Standard", "Whole Stroke"] : ["Solid", "Dashed", "Dotted"]
                popupFrame = labels.reduce(CGRect.null) { bounds, label in
                    let button = app.buttons[label].firstMatch
                    return button.exists ? bounds.union(button.frame) : bounds
                }.intersection(visible)
            }
            guard !popupFrame.isNull, popupFrame.width > 30, popupFrame.height > 24 else {
                XCTFail("The native picker popup needs visible space above the keyboard for \(choice)")
                return
            }
            let towardTop = item.exists && !item.frame.isEmpty && item.frame.minY < visible.minY
            let start = CGPoint(x: popupFrame.midX, y: popupFrame.minY + popupFrame.height * (towardTop ? 0.25 : 0.75))
            let end = CGPoint(x: popupFrame.midX, y: popupFrame.minY + popupFrame.height * (towardTop ? 0.75 : 0.25))
            let window = interactionWindow(in: app), origin = window.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: start.x - window.frame.minX, dy: start.y - window.frame.minY))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: end.x - window.frame.minX, dy: end.y - window.frame.minY)),
                       withVelocity: 200, thenHoldForDuration: 0.05)
        }
        XCTFail("Scroll the actual native picker popup until the complete \(choice) row is visible and tappable")
    }

    func toggle(_ id: String, enabled: Bool, in app: XCUIApplication) {
        let control = app.switches[id].firstMatch
        reveal(control, in: app)
        let value = control.value as? String ?? ""
        if (value == "1" || value == "On") != enabled {
            // SwiftUI exposes the whole labeled row as a Switch. XCTest's center
            // tap can land on its inert label; use the actual trailing switch track.
            let width = control.frame.width
            control.coordinate(withNormalizedOffset: CGVector(dx: max(0.5, 1 - 26 / max(width, 1)), dy: 0.5)).tap()
        }
        XCTAssertEqual(control.value as? String, enabled ? "1" : "0")
    }

    func reveal(_ control: XCUIElement, in app: XCUIApplication, identifier requestedIdentifier: String? = nil) {
        for _ in 0..<16 {
            let inSettings = app.buttons["writing-tools-done"].exists || app.buttons["selection-options-done"].exists
            let region = inSettings ? settingsScrollRegion(in: app) : interactionWindow(in: app).frame.insetBy(dx: 2, dy: 2)
            let exists = control.exists
            let frame = exists ? control.frame : .zero
            // Native AX can report clipped rows as hittable. Require the whole control
            // within the real Form viewport before accepting its tap or keyboard focus.
            if exists, control.isHittable, !frame.isEmpty, region.contains(frame) { return }
            guard inSettings else {
                XCTFail("The actual control must fit within its visible window: \(requestedIdentifier ?? control.identifier)")
                return
            }
            let identifier = exists ? control.identifier : requestedIdentifier ?? ""
            let towardTop = frame.isEmpty ? identifier.hasPrefix("writing-tool-") : frame.minY < region.minY
            let from = CGPoint(x: region.midX, y: region.minY + region.height * (towardTop ? 0.25 : 0.75))
            let to = CGPoint(x: region.midX, y: region.minY + region.height * (towardTop ? 0.75 : 0.25))
            let window = interactionWindow(in: app)
            let origin = window.coordinate(withNormalizedOffset: .zero)
            origin.withOffset(CGVector(dx: from.x - window.frame.minX, dy: from.y - window.frame.minY))
                .press(forDuration: 0.05,
                       thenDragTo: origin.withOffset(CGVector(dx: to.x - window.frame.minX, dy: to.y - window.frame.minY)),
                       withVelocity: 350, thenHoldForDuration: 0.05)
        }
        XCTFail("Scroll the real Form until its complete settings control fits above the keyboard: \(requestedIdentifier ?? "requested row")")
    }

    private func settingsScrollRegion(in app: XCUIApplication) -> CGRect {
        let window = interactionWindow(in: app).frame
        let done = app.buttons["writing-tools-done"]
        var region: CGRect
        if done.exists {
            let form = app.descendants(matching: .any).matching(identifier: "writing-tools-form").firstMatch
            XCTAssertTrue(form.waitForExistence(timeout: 5), "Scroll the identified Drawing Tools Form rather than the native picker")
            region = form.frame.intersection(window)
            let top = max(region.minY, done.frame.maxY + 8)
            region = CGRect(x: region.minX, y: top, width: region.width, height: max(0, region.maxY - top))
        } else {
            // The native Form container need not itself be a touch target. Find
            // the container owning these actual controls, excluding canvas and
            // palette containers, and keep requiring the target row to be hittable.
            let candidates = app.collectionViews.allElementsBoundByIndex + app.tables.allElementsBoundByIndex
                + app.scrollViews.allElementsBoundByIndex.filter { !["note-canvas", "whiteboard-canvas"].contains($0.identifier) }
            let frames = candidates.compactMap { candidate -> CGRect? in
                guard candidate.exists,
                      candidate.descendants(matching: .any).matching(NSPredicate(format:
                        "identifier BEGINSWITH %@ OR identifier == %@", "selection-filter-", "selection-color-hex")).firstMatch.exists else { return nil }
                let frame = candidate.frame.intersection(window)
                return frame.width > 100 && frame.height > 100 ? frame : nil
            }
            guard let frame = frames.min(by: { $0.width * $0.height < $1.width * $1.height }) else {
                XCTFail("Find the actual settings Form scroll container")
                return .zero
            }
            let selectionDone = app.buttons["selection-options-done"]
            let top = max(frame.minY, selectionDone.exists ? selectionDone.frame.maxY + 8 : frame.minY)
            region = CGRect(x: frame.minX, y: top, width: frame.width, height: max(0, frame.maxY - top))
        }
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists && keyboard.isHittable {
            let visibleKeyboard = keyboard.frame.intersection(window)
            let coveredForm = visibleKeyboard.intersection(region)
            if !coveredForm.isNull && coveredForm.height > 0 {
                region.size.height = max(0, min(region.maxY, visibleKeyboard.minY - 8) - region.minY)
            }
        }
        region = region.insetBy(dx: 12, dy: 12)
        XCTAssertGreaterThan(region.height, 30, "The actual Form must provide a scrollable area above the keyboard")
        return region
    }

    func evidence(in app: XCUIApplication, board: Bool = false) throws -> DrawingEvidence {
        let element = drawingMetadata(in: app, board: board)
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        let value = try XCTUnwrap(element.value as? String)
        return try JSONDecoder().decode(DrawingEvidence.self, from: Data(value.utf8))
    }

    private func drawingMetadata(in app: XCUIApplication, board: Bool) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: board ? "whiteboard-ink-metadata" : "note-ink-metadata").firstMatch
    }

    private func currentDrawing(in app: XCUIApplication, board: Bool) -> DrawingEvidence? {
        let element = drawingMetadata(in: app, board: board)
        guard element.exists, let value = element.value as? String else { return nil }
        return try? JSONDecoder().decode(DrawingEvidence.self, from: Data(value.utf8))
    }

    func expectDrawing(in app: XCUIApplication, board: Bool = false,
                       _ matches: @escaping (DrawingEvidence) -> Bool) throws -> DrawingEvidence {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard let value = self.currentDrawing(in: app, board: board) else { return false }
            return matches(value)
        }, object: nil)
        let result = XCTWaiter.wait(for: [expectation], timeout: 10)
        if result != .completed {
            let metadata = drawingMetadata(in: app, board: board).value as? String ?? "Drawing metadata is unavailable"
            XCTContext.runActivity(named: "Actual ink at failed content expectation") { activity in
                let attachment = XCTAttachment(string: metadata)
                attachment.name = "Actual stroke geometry and attributes"
                attachment.lifetime = .keepAlways
                activity.add(attachment)
            }
        }
        XCTAssertEqual(result, .completed, "Check the actual processed drawing")
        let final = try evidence(in: app, board: board)
        XCTAssertTrue(matches(final), "The final actual drawing must still match after the layout settles")
        return final
    }

    func writingRect(in app: XCUIApplication, board: Bool = false) -> CGRect {
        let canvas = app.scrollViews[board ? "whiteboard-canvas" : "note-canvas"].frame
        let window = interactionWindow(in: app).frame
        var frame = canvas.intersection(window)
        if !board, !app.otherElements["zoom-writing-overview"].exists {
            frame = frame.intersection(app.images["page-surface-1"].frame)
        }
        let overview = app.descendants(matching: .any)["zoom-writing-overview"].firstMatch
        let top = overview.exists ? max(frame.minY, overview.frame.maxY + 8) : frame.minY + 8
        let bottom = min(frame.maxY - 8, canvas.maxY - 140)
        return CGRect(x: frame.minX + 16, y: top, width: max(30, frame.width - 32), height: max(24, bottom - top))
    }

    func drawLine(y: CGFloat, in app: XCUIApplication, board: Bool = false) {
        let rect = writingRect(in: app, board: board)
        let window = interactionWindow(in: app)
        let origin = window.coordinate(withNormalizedOffset: .zero)
        let from = origin.withOffset(CGVector(dx: rect.minX + rect.width * 0.15 - window.frame.minX, dy: rect.minY + rect.height * y - window.frame.minY))
        let to = origin.withOffset(CGVector(dx: rect.minX + rect.width * 0.8 - window.frame.minX, dy: rect.minY + rect.height * y - window.frame.minY))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 150, thenHoldForDuration: 0.05)
    }

    func drawPath(_ normalized: [CGPoint], in app: XCUIApplication, board: Bool = false, duration: TimeInterval = 1) throws {
        let rect = writingRect(in: app, board: board)
        try NativeDrawingGesture.draw(points: normalized.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }, duration: duration)
    }

    func restoreStandardTools(in app: XCUIApplication, board: Bool = false) {
        openTools(in: app, board: board)
        reveal(app.buttons["writing-tool-eraser"], in: app, identifier: "writing-tool-eraser"); tap("writing-tool-eraser", in: app)
        picker("writing-eraser-style", choice: "Precision", in: app)
        setInkWidth(18, in: app)
        for id in ["writing-erase-pen", "writing-erase-pencil", "writing-erase-highlighter"] { toggle(id, enabled: true, in: app) }
        toggle("writing-eraser-return", enabled: false, in: app)
        reveal(app.buttons["writing-tool-highlighter"], in: app, identifier: "writing-tool-highlighter"); tap("writing-tool-highlighter", in: app)
        toggle("writing-straight-highlighter", enabled: false, in: app)
        reveal(app.buttons["writing-tool-brush"], in: app, identifier: "writing-tool-brush"); tap("writing-tool-brush", in: app)
        setInkColor("#1C1C1E", in: app); setInkWidth(3, in: app)
        picker("writing-line-style", choice: "Solid", in: app)
        let stabilization = app.sliders["writing-stabilization"]
        reveal(stabilization, in: app); stabilization.adjust(toNormalizedSliderPosition: 0)
        for id in ["writing-ruler", "writing-scratch-erase", "writing-circle-select"] { toggle(id, enabled: false, in: app) }
        tap("writing-tools-done", in: app)
        XCTAssertTrue(app.buttons["writing-tools-done"].waitForNonExistence(timeout: 5))
    }
}
