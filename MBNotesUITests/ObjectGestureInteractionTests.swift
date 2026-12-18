import XCTest
import UIKit

/// Short native drags must commit their final geometry even without a changed event.
final class ObjectGestureInteractionTests: CanvasSelectionInteractionCase {
    func testFastMixedSelectionCornerResizePreservesInkObjectsAndHistoryOnNotes() throws {
        try exerciseFastMixedResize(board: false)
    }

    func testFastMixedSelectionCornerResizePreservesInkObjectsAndHistoryOnWhiteboards() throws {
        try exerciseFastMixedResize(board: true)
    }

    func testFastShapeMoveAndCornerResizePersistWithUndoOnNotes() throws {
        try exerciseFastObjectGestures(board: false)
    }

    func testFastShapeMoveAndCornerResizePersistWithUndoOnWhiteboards() throws {
        try exerciseFastObjectGestures(board: true)
    }

    func testTextCornerRewrapAndWidthPinchPreserveFontAndDurableGeometryOnNotes() throws {
        try exerciseTextWidthGestures(board: false)
    }

    func testTextCornerRewrapAndWidthPinchPreserveFontAndDurableGeometryOnWhiteboards() throws {
        try exerciseTextWidthGestures(board: true)
    }

    private func exerciseTextWidthGestures(board: Bool) throws {
        let app = canvasApp(board: board)
        let prefix = board ? "whiteboard-" : "editor-"
        let content = "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty. Drawing keeps its original font. Narrow boxes wrap every sentence without hiding the final words."
        insertText(content, in: app, board: board)
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        let font = try readNativeTextFont(in: app, board: board)
        XCTAssertEqual(font, "System,17 points")
        let baseline = try textCanvasFrame(text, in: app, board: board)
        let before = text.frame
        let initialZoom = try expectDrawing(in: app, board: board) { $0.count == 0 }.zoom

        // Shrinking the bottom-right corner keeps the opposite top-left fixed.
        let handle = app.otherElements["resize-handle-2"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05,
                    thenDragTo: start.withOffset(CGVector(dx: -before.width * 0.4, dy: 0)),
                    withVelocity: 150, thenHoldForDuration: 0.1)
        try expectRewrappedText(text, content: content, narrowerThan: before,
                                gesture: "corner", zoomBefore: initialZoom, in: app, board: board)
        XCTAssertEqual(text.frame.minX, before.minX, accuracy: 2,
                       "Text corner reflow must preserve the opposite corner")
        XCTAssertEqual(text.frame.minY, before.minY, accuracy: 2)
        let corner = try textCanvasFrame(text, in: app, board: board)
        try expectUnclippedText(content, frame: corner)
        XCTAssertEqual(try readNativeTextFont(in: app, board: board), font,
                       "Changing the text box width must retain the actual native font")
        try expectTextCanvasFrame(text, corner, in: app, board: board)
        capture("Corner width narrowing grows the complete text without scaling its font", in: app)
        tap(prefix + "undo", in: app)
        try expectTextCanvasFrame(text, baseline, in: app, board: board)
        XCTAssertEqual(text.value as? String, content)
        tap(prefix + "redo", in: app)
        try expectTextCanvasFrame(text, corner, in: app, board: board)

        // Whiteboard history clears its selection. Explicitly reselect once so
        // both canvases exercise a real pinch with the corner handles visible.
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertTrue(handle.isHittable)
        // Pinch the selected text itself, rather than the canvas or its paper.
        let beforePinch = text.frame
        text.pinch(withScale: 0.5, velocity: -0.5)
        try expectRewrappedText(text, content: content, narrowerThan: beforePinch,
                                gesture: "pinch", zoomBefore: initialZoom, in: app, board: board)
        let pinched = try textCanvasFrame(text, in: app, board: board)
        XCTAssertEqual(pinched.midX, corner.midX, accuracy: 2)
        XCTAssertEqual(pinched.midY, corner.midY, accuracy: 2)
        XCTAssertEqual(try expectDrawing(in: app, board: board) { $0.count == 0 }.zoom,
                       initialZoom, accuracy: 0.001,
                       "The object pinch must resize text, not zoom the document")
        try expectUnclippedText(content, frame: pinched)
        XCTAssertEqual(try readNativeTextFont(in: app, board: board), font)
        try expectTextCanvasFrame(text, pinched, in: app, board: board)
        capture("Text width pinch rewraps all sentences at the same native font size", in: app)
        tap(prefix + "undo", in: app)
        try expectTextCanvasFrame(text, corner, in: app, board: board)
        tap(prefix + "redo", in: app)
        try expectTextCanvasFrame(text, pinched, in: app, board: board)
        XCTAssertEqual(text.value as? String, content)
        tap(prefix + "back", in: app)
        app.terminate()

        let reopened = canvasApp(board: board, keepLibrary: true)
        let saved = reopened.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, content)
        try expectTextCanvasFrame(saved, pinched, in: reopened, board: board)
        try expectUnclippedText(content, frame: textCanvasFrame(saved, in: reopened, board: board))
        tap(prefix + "undo", in: reopened)
        try expectTextCanvasFrame(saved, corner, in: reopened, board: board)
        tap(prefix + "undo", in: reopened)
        try expectTextCanvasFrame(saved, baseline, in: reopened, board: board)
        tap(prefix + "redo", in: reopened)
        try expectTextCanvasFrame(saved, corner, in: reopened, board: board)
        tap(prefix + "redo", in: reopened)
        try expectTextCanvasFrame(saved, pinched, in: reopened, board: board)
        XCTAssertEqual(try readNativeTextFont(in: reopened, board: board), font)
        try expectTextCanvasFrame(saved, pinched, in: reopened, board: board)
        XCTAssertEqual(saved.value as? String, content)
        capture("Restart retains text corner and pinch geometry with two distinct history steps", in: reopened)
    }

    private func readNativeTextFont(in app: XCUIApplication, board: Bool) throws -> String {
        let prefix = board ? "whiteboard-" : "editor-"
        tap(prefix + "mode-text", in: app)
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        // Center-preserving reflow can put the first line behind the header.
        // Focus one real visible part of the text, within the canvas and window.
        let canvas = app.scrollViews[board ? "whiteboard-canvas" : "note-canvas"]
        let visible = text.frame.intersection(canvas.frame)
            .intersection(interactionWindow(in: app).frame).insetBy(dx: 2, dy: 2)
        XCTAssertFalse(visible.isNull)
        XCTAssertGreaterThan(visible.width, 0)
        XCTAssertGreaterThan(visible.height, 0)
        let frame = text.frame
        text.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: visible.minX + min(8, visible.width / 2) - frame.minX,
            dy: visible.minY + min(8, visible.height / 2) - frame.minY)).tap()
        completeKeyboardIntroduction(in: app, from: text)
        let options = app.buttons["text-format-options"]
        XCTAssertTrue(options.waitForExistence(timeout: 5))
        let value = try XCTUnwrap(options.value as? String)
        let fields = value.split(separator: ",").prefix(2).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        XCTAssertEqual(fields.count, 2)
        XCTAssertEqual(app.buttons["text-format-smaller"].value as? String, "17 points")
        finishTyping(in: app)
        tap(prefix + "mode-select", in: app)
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.otherElements["resize-handle-2"].firstMatch.waitForExistence(timeout: 5))
        return fields.joined(separator: ",")
    }

    private func expectRewrappedText(_ text: XCUIElement, content: String, narrowerThan before: CGRect,
                                    gesture: String, zoomBefore: Double,
                                    in app: XCUIApplication, board: Bool) throws {
        let rewrapped = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = text.frame
            return frame.width < before.width * 0.8 && frame.height > before.height
        }, object: nil)
        let result = XCTWaiter.wait(for: [rewrapped], timeout: 5)
        let after = text.frame
        let actualZoom = try expectDrawing(in: app, board: board) { $0.count == 0 }.zoom
        let detail = "canvas=\(board ? "whiteboard" : "note") gesture=\(gesture) before=\(before) after=\(after) zoomBefore=\(zoomBefore) zoomAfter=\(actualZoom)"
        XCTContext.runActivity(named: "Actual native text gesture geometry") { activity in
            let attachment = XCTAttachment(string: detail)
            attachment.name = "Text width gesture frames and canvas zoom"
            attachment.lifetime = .keepAlways
            activity.add(attachment)
        }
        XCTAssertEqual(result, .completed,
                       "Narrowing text must grow its native view to expose every wrapped line: \(detail)")
        XCTAssertEqual(text.value as? String, content)
    }

    private func expectUnclippedText(_ content: String, frame: CGRect) throws {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        let required = (content as NSString).boundingRect(
            with: CGSize(width: frame.width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: UIFont.systemFont(ofSize: 17), .paragraphStyle: paragraph], context: nil)
        XCTAssertGreaterThan(required.height, UIFont.systemFont(ofSize: 17).lineHeight)
        XCTAssertGreaterThanOrEqual(frame.height, ceil(required.height),
                                    "The actual box must contain the full native-font paragraph, including its final words")
    }

    private func textCanvasFrame(_ text: XCUIElement, in app: XCUIApplication, board: Bool) throws -> CGRect {
        let metadata = app.descendants(matching: .any)[board ? "whiteboard-ink-metadata" : "note-ink-metadata"].firstMatch
        XCTAssertTrue(metadata.waitForExistence(timeout: 5))
        let data = Data(try XCTUnwrap(metadata.value as? String).utf8)
        let evidence = try JSONDecoder().decode(DrawingEvidence.self, from: data)
        XCTAssertGreaterThan(evidence.zoom, 0)
        let origin = try JSONDecoder().decode(SelectionCanvasGeometry.self, from: data).origin
        let reference = board ? app.scrollViews["whiteboard-canvas"].frame : app.images["page-surface-1"].frame
        let frame = text.frame
        return CGRect(x: (frame.minX - reference.minX + (board ? evidence.offset.x : 0)) / evidence.zoom + (board ? origin.x : 0),
                      y: (frame.minY - reference.minY + (board ? evidence.offset.y : 0)) / evidence.zoom + (board ? origin.y : 0),
                      width: frame.width / evidence.zoom, height: frame.height / evidence.zoom)
    }

    private func expectTextCanvasFrame(_ text: XCUIElement, _ expected: CGRect,
                                       in app: XCUIApplication, board: Bool) throws {
        let actual = try textCanvasFrame(text, in: app, board: board)
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 2)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 2)
        XCTAssertEqual(actual.width, expected.width, accuracy: 2)
        XCTAssertEqual(actual.height, expected.height, accuracy: 2)
    }

    private func exerciseFastMixedResize(board: Bool) throws {
        let app = canvasApp(board: board)
        let prefix = board ? "whiteboard-" : "editor-"
        tap(prefix + "insert", in: app)
        tap(prefix + "insert-shape", in: app)
        tap("shape-picker-add", in: app)
        XCTAssertTrue(app.buttons["shape-picker-add"].waitForNonExistence(timeout: 5))
        let object = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).firstMatch
        XCTAssertTrue(object.waitForExistence(timeout: 5))
        let objectID = object.identifier
        tap(prefix + "mode-pen", in: app)
        drawLine(y: 0.3, in: app, board: board)
        let original = try expectDrawing(in: app, board: board) { $0.count == 1 }
        try selectVisible(in: app, board: board)
        expectSelection(strokes: 1, objects: 1, in: app)
        // Entering selection hides the palette and can refit/reposition a note.
        // Read all screen geometry from that completed current viewport.
        let selected = try expectDrawing(in: app, board: board) { $0.count == 1 }
        try expectSamePath(selected.strokes[0], original.strokes[0])
        let originalFrame = object.frame
        let metadata = app.descendants(matching: .any)[board ? "whiteboard-ink-metadata" : "note-ink-metadata"].firstMatch
        let geometry = try JSONDecoder().decode(SelectionCanvasGeometry.self,
            from: Data(try XCTUnwrap(metadata.value as? String).utf8))
        let origin = board ? app.scrollViews["whiteboard-canvas"].frame.origin : app.images["page-surface-1"].frame.origin
        let stroke = selected.strokes[0]
        let localX = board ? stroke.bounds.x - geometry.origin.x : stroke.bounds.x
        let localY = board ? stroke.bounds.y - geometry.origin.y : stroke.bounds.y
        let inkFrame = CGRect(x: origin.x + localX * selected.zoom - (board ? selected.offset.x : 0),
                              y: origin.y + localY * selected.zoom - (board ? selected.offset.y : 0),
                              width: stroke.bounds.width * selected.zoom, height: stroke.bounds.height * selected.zoom)
        // Measure the actual selected content's rendered bounds, rather than
        // guessing where a collapsed accessibility handle might be displayed.
        let bounds = inkFrame.union(originalFrame)
        let start = CGPoint(x: bounds.maxX, y: bounds.maxY)
        let end = CGPoint(x: start.x + 15, y: start.y + 12)
        XCTAssertTrue(interactionWindow(in: app).frame.insetBy(dx: 2, dy: 2).contains(end))
        if app.keyboards.firstMatch.exists { XCTAssertFalse(app.keyboards.firstMatch.frame.contains(end)) }
        let scale = max((bounds.width + 15) / bounds.width, (bounds.height + 12) / bounds.height)
        let anchorX = stroke.bounds.x - (inkFrame.minX - bounds.minX) / selected.zoom
        let anchorY = stroke.bounds.y - (inkFrame.minY - bounds.minY) / selected.zoom
        XCTContext.runActivity(named: "Measured selected viewport and requested resize") { activity in
            let attachment = XCTAttachment(string: """
                canvas=\(board ? "whiteboard" : "note")
                zoom=\(selected.zoom) offset=(\(selected.offset.x),\(selected.offset.y))
                canvasScreenOrigin=\(origin) inkWorldOrigin=(\(geometry.origin.x),\(geometry.origin.y))
                objectFrame=\(originalFrame) inkFrame=\(inkFrame) groupFrame=\(bounds)
                requestedStart=\(start) requestedEnd=\(end) screenDelta=(15,12)
                expectedLocalDelta=(\(15 / selected.zoom),\(12 / selected.zoom))
                expectedScale=\(scale) expectedAnchor=(\(anchorX),\(anchorY))
                """)
            attachment.name = "Selected resize geometry"
            attachment.lifetime = .keepAlways
            activity.add(attachment)
        }
        try NativeDrawingGesture.draw(points: [start, end], duration: 0.03)
        let resized = try expectDrawing(in: app, board: board) {
            $0.count == 1 && $0.strokes[0].bounds.width > stroke.bounds.width * 1.03
        }
        XCTAssertEqual(resized.strokes[0].first.x, anchorX + (stroke.first.x - anchorX) * scale, accuracy: 0.1)
        XCTAssertEqual(resized.strokes[0].first.y, anchorY + (stroke.first.y - anchorY) * scale, accuracy: 0.1)
        XCTAssertEqual(resized.strokes[0].last.x, anchorX + (stroke.last.x - anchorX) * scale, accuracy: 0.1)
        let expectedObject = CGRect(x: bounds.minX + (originalFrame.minX - bounds.minX) * scale,
                                  y: bounds.minY + (originalFrame.minY - bounds.minY) * scale,
                                  width: originalFrame.width * scale, height: originalFrame.height * scale)
        expectFrame(object, expectedObject)
        expectSelection(strokes: 1, objects: 1, in: app)
        if !board { XCTAssertEqual(app.buttons[prefix + "undo"].label, "Undo Resize Selection") }
        tap(prefix + "undo", in: app)
        let undone = try expectDrawing(in: app, board: board) { $0.count == 1 && abs($0.strokes[0].last.x - stroke.last.x) < 0.1 }
        try expectSamePath(undone.strokes[0], stroke)
        expectFrame(object, originalFrame)
        tap(prefix + "redo", in: app)
        let redone = try expectDrawing(in: app, board: board) { $0.count == 1 && abs($0.strokes[0].last.x - resized.strokes[0].last.x) < 0.1 }
        try expectSamePath(redone.strokes[0], resized.strokes[0])
        expectFrame(object, expectedObject)
        let savedFrame = relativeFrame(object, in: app, board: board)
        let baselineFrame = relativeFrame(originalFrame, in: app, board: board)
        capture("A quick real selection handle resizes ink and its object together", in: app)
        tap(prefix + "back", in: app); app.terminate()
        let reopened = canvasApp(board: board, keepLibrary: true)
        let saved = try expectDrawing(in: reopened, board: board) { $0.count == 1 }
        try expectSamePath(saved.strokes[0], resized.strokes[0])
        let savedObject = reopened.images[objectID]
        XCTAssertTrue(savedObject.waitForExistence(timeout: 5))
        expectRelativeFrame(savedObject, savedFrame, in: reopened, board: board)
        tap(prefix + "undo", in: reopened)
        let reopenedUndo = try expectDrawing(in: reopened, board: board) { $0.count == 1 && abs($0.strokes[0].last.x - stroke.last.x) < 0.1 }
        try expectSamePath(reopenedUndo.strokes[0], stroke)
        expectRelativeFrame(savedObject, baselineFrame, in: reopened, board: board)
    }

    private struct SelectionCanvasGeometry: Decodable {
        struct Point: Decodable { let x: Double; let y: Double }
        let origin: Point
    }

    private func exerciseFastObjectGestures(board: Bool) throws {
        let app = canvasApp(board: board)
        let prefix = board ? "whiteboard-" : "editor-"
        tap(prefix + "insert", in: app)
        tap(prefix + "insert-shape", in: app)
        tap("shape-picker-add", in: app)
        XCTAssertTrue(app.buttons["shape-picker-add"].waitForNonExistence(timeout: 5))
        tap(prefix + "mode-select", in: app)
        let shape = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).firstMatch
        XCTAssertTrue(shape.waitForExistence(timeout: 5))
        let identifier = shape.identifier
        shape.tap()
        XCTAssertTrue(shape.isSelected)
        let original = shape.frame
        let start = CGPoint(x: original.midX, y: original.midY)
        let movement = CGVector(dx: 15, dy: 12)
        try NativeDrawingGesture.draw(points: [start,
            CGPoint(x: start.x + movement.dx, y: start.y + movement.dy)], duration: 0.03)
        expectFrame(shape, CGRect(x: original.minX + movement.dx, y: original.minY + movement.dy,
                                 width: original.width, height: original.height))
        if !board { XCTAssertEqual(app.buttons[prefix + "undo"].label, "Undo Move") }
        let moved = shape.frame
        tap(prefix + "undo", in: app)
        expectFrame(shape, original)
        tap(prefix + "redo", in: app)
        expectFrame(shape, moved)

        shape.tap()
        XCTAssertTrue(shape.isSelected)
        // The visible bottom-right corner is the center of its 44pt resize handle.
        // Use actual screen coordinates so the gesture hits the handle itself.
        let beforeResize = shape.frame
        let corner = CGPoint(x: beforeResize.maxX, y: beforeResize.maxY)
        let growth = CGVector(dx: 15, dy: 12)
        let endpoint = CGPoint(x: corner.x + growth.dx, y: corner.y + growth.dy)
        XCTAssertTrue(interactionWindow(in: app).frame.insetBy(dx: 2, dy: 2).contains(endpoint))
        try NativeDrawingGesture.draw(points: [corner, endpoint], duration: 0.03)
        expectFrame(shape, CGRect(x: beforeResize.minX, y: beforeResize.minY,
                                 width: beforeResize.width + growth.dx, height: beforeResize.height + growth.dy))
        if !board { XCTAssertEqual(app.buttons[prefix + "undo"].label, "Undo Resize") }
        let resized = shape.frame
        tap(prefix + "undo", in: app)
        expectFrame(shape, moved)
        tap(prefix + "redo", in: app)
        expectFrame(shape, resized)
        let savedGeometry = relativeFrame(shape, in: app, board: board)
        let movedGeometry = relativeFrame(moved, in: app, board: board)
        let originalGeometry = relativeFrame(original, in: app, board: board)
        capture("Fast shape drag and corner resize commit final geometry", in: app)
        tap(prefix + "back", in: app)
        app.terminate()

        let reopened = canvasApp(board: board, keepLibrary: true)
        let saved = reopened.images[identifier]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        expectRelativeFrame(saved, savedGeometry, in: reopened, board: board)
        tap(prefix + "undo", in: reopened)
        expectRelativeFrame(saved, movedGeometry, in: reopened, board: board)
        tap(prefix + "undo", in: reopened)
        expectRelativeFrame(saved, originalGeometry, in: reopened, board: board)
        tap(prefix + "redo", in: reopened)
        expectRelativeFrame(saved, movedGeometry, in: reopened, board: board)
        tap(prefix + "redo", in: reopened)
        expectRelativeFrame(saved, savedGeometry, in: reopened, board: board)
        capture("Saved short object gestures retain separate durable undo steps", in: reopened)
    }

    private func expectFrame(_ element: XCUIElement, _ expected: CGRect) {
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = element.frame
            return abs(frame.minX - expected.minX) <= 2 && abs(frame.minY - expected.minY) <= 2
                && abs(frame.width - expected.width) <= 2 && abs(frame.height - expected.height) <= 2
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed,
                       "The actual object must move or resize by the final native pointer delta")
    }

    private func relativeFrame(_ element: XCUIElement, in app: XCUIApplication, board: Bool) -> CGRect {
        relativeFrame(element.frame, in: app, board: board)
    }

    private func relativeFrame(_ frame: CGRect, in app: XCUIApplication, board: Bool) -> CGRect {
        let reference = board ? app.scrollViews["whiteboard-canvas"].frame : app.images["page-surface-1"].frame
        XCTAssertGreaterThan(reference.width, 0)
        XCTAssertGreaterThan(reference.height, 0)
        return CGRect(x: (frame.minX - reference.minX) / reference.width,
                      y: (frame.minY - reference.minY) / reference.height,
                      width: frame.width / reference.width, height: frame.height / reference.height)
    }

    private func expectRelativeFrame(_ element: XCUIElement, _ expected: CGRect,
                                     in app: XCUIApplication, board: Bool) {
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = self.relativeFrame(element, in: app, board: board)
            return abs(frame.minX - expected.minX) <= 0.004 && abs(frame.minY - expected.minY) <= 0.004
                && abs(frame.width - expected.width) <= 0.004 && abs(frame.height - expected.height) <= 0.004
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed,
                       "Reopening and durable Undo/Redo must preserve the actual object geometry")
    }
}
