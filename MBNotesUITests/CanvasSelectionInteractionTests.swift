import XCTest
import UIKit

class CanvasSelectionInteractionCase: WritingToolsInteractionCase {
    func selectionMenu(_ action: String, in app: XCUIApplication, board: Bool = false, submenu: String? = nil) {
        let prefix = board ? "whiteboard-" : "editor-"
        tap(prefix + "more", in: app); tap(prefix + "writing", in: app)
        tap(prefix + "canvas-selection", in: app)
        if let submenu {
            tapSelectionMenuRow(submenu == "Color" ? prefix + "selection-color" : submenu, prefix: prefix, in: app)
        }
        let actionID = action.hasPrefix("selection-") || action.hasPrefix("lasso-") ? prefix + action : action
        tapSelectionMenuRow(actionID, prefix: prefix, in: app)
    }

    func selectVisible(in app: XCUIApplication, board: Bool = false, freehand: Bool = false) throws {
        selectionMenu(freehand ? "lasso-freehand" : "lasso-rectangle", in: app, board: board)
        let overlay = app.images["canvas-mixed-selection"]
        XCTAssertTrue(overlay.waitForExistence(timeout: 5))
        var region = app.scrollViews[board ? "whiteboard-canvas" : "note-canvas"].frame.intersection(interactionWindow(in: app).frame)
        if !board { region = region.intersection(app.images["page-surface-1"].frame) }
        region = region.insetBy(dx: 8, dy: 8)
        let a = CGPoint(x: region.minX, y: region.minY), b = CGPoint(x: region.maxX, y: region.minY)
        let c = CGPoint(x: region.maxX, y: region.maxY), d = CGPoint(x: region.minX, y: region.maxY)
        try NativeDrawingGesture.draw(points: freehand ? [a,b,c,d,a] : [a,c], duration: freehand ? 1.2 : 0.6)
    }

    func expectSelection(strokes: Int, objects: Int, in app: XCUIApplication) {
        let overlay = app.images["canvas-mixed-selection"]
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "\(strokes) strokes, \(objects) objects"), object: overlay)
        XCTAssertEqual(XCTWaiter.wait(for: [expected], timeout: 8), .completed, "Selection must contain actual intersecting ink and unlocked objects")
    }

    func insertText(_ value: String, in app: XCUIApplication, board: Bool) {
        if !board { enterText(value, in: app); return }
        tap("whiteboard-mode-text", in: app)
        let region = writingRect(in: app, board: true)
        let point = CGPoint(x: region.midX, y: region.minY + region.height * 0.6)
        screenCoordinate(point, in: app).tap()
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5)); text.typeText(value); finishTyping(in: app)
        XCTAssertEqual(text.value as? String, value)
    }

    func screenCoordinate(_ point: CGPoint, in app: XCUIApplication) -> XCUICoordinate {
        let window = interactionWindow(in: app)
        return window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x - window.frame.minX, dy: point.y - window.frame.minY))
    }

    func exerciseMixedEditing(board: Bool) throws {
        let app = canvasApp(board: board)
        let prefix = board ? "whiteboard-" : "editor-"
        insertText("Ink and object stay together", in: app, board: board)
        tap(prefix + "mode-pen", in: app)
        drawLine(y: 0.3, in: app, board: board)
        let initial = try expectDrawing(in: app, board: board) { $0.count == 1 }
        try selectVisible(in: app, board: board, freehand: board)
        expectSelection(strokes: 1, objects: 1, in: app)
        selectionMenu("selection-copy", in: app, board: board)
        selectionMenu("selection-violet", in: app, board: board, submenu: "Color")
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 && $0.strokes[0].color == "#4C3AD6" }
        selectionMenu("selection-move-right", in: app, board: board, submenu: "Transform")
        let shifted = try expectDrawing(in: app, board: board) { $0.count == 1 && $0.strokes[0].first.x > initial.strokes[0].first.x + 15 }
        XCTAssertEqual(shifted.strokes[0].first.x - initial.strokes[0].first.x, 20, accuracy: 1)
        let text = app.textViews["note-text-editor"].firstMatch
        let beforeText = text.frame
        let dragPoint = CGPoint(x: beforeText.midX, y: beforeText.midY)
        screenCoordinate(dragPoint, in: app).press(forDuration: 0.05,
            thenDragTo: screenCoordinate(CGPoint(x: dragPoint.x + 25, y: dragPoint.y + 18), in: app))
        let moved = try expectDrawing(in: app, board: board) { $0.count == 1 && $0.strokes[0].first.x > shifted.strokes[0].first.x + 5 }
        XCTAssertGreaterThan(text.frame.midX - beforeText.midX, 10, "The same real gesture must move the selected object")
        tap(prefix + "undo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 && abs($0.strokes[0].first.x - shifted.strokes[0].first.x) < 1 }
        XCTAssertEqual(text.frame.midX, beforeText.midX, accuracy: 2, "A single Undo restores ink and object")
        tap(prefix + "redo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 && abs($0.strokes[0].first.x - moved.strokes[0].first.x) < 1 }
        try selectVisible(in: app, board: board)
        expectSelection(strokes: 1, objects: 1, in: app)
        let textBeforeResize = text.frame
        selectionMenu("selection-larger", in: app, board: board, submenu: "Transform")
        let larger = try expectDrawing(in: app, board: board) { $0.count == 1 && $0.strokes[0].bounds.width > moved.strokes[0].bounds.width * 1.15 }
        let resizedTextFrame = text.frame
        XCTAssertEqual(resizedTextFrame.width, textBeforeResize.width * 1.25, accuracy: 2)
        XCTAssertEqual(resizedTextFrame.height, textBeforeResize.height * 1.25, accuracy: 2,
                       "A mixed resize must preserve both actual text dimensions")
        tap(prefix + "undo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 && abs($0.strokes[0].bounds.width - moved.strokes[0].bounds.width) < 1 }
        XCTAssertEqual(text.frame.width, textBeforeResize.width, accuracy: 2)
        XCTAssertEqual(text.frame.height, textBeforeResize.height, accuracy: 2)
        tap(prefix + "redo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 && abs($0.strokes[0].bounds.width - larger.strokes[0].bounds.width) < 1 }
        XCTAssertEqual(text.frame.width, resizedTextFrame.width, accuracy: 2)
        XCTAssertEqual(text.frame.height, resizedTextFrame.height, accuracy: 2)
        try selectVisible(in: app, board: board)
        expectSelection(strokes: 1, objects: 1, in: app)
        selectionMenu("selection-rotate", in: app, board: board, submenu: "Transform")
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 && $0.strokes[0].bounds.height > larger.strokes[0].bounds.width * 0.9 }
        XCTAssertEqual(text.frame.width, resizedTextFrame.height, accuracy: 2)
        XCTAssertEqual(text.frame.height, resizedTextFrame.width, accuracy: 2)
        selectionMenu("selection-duplicate-content", in: app, board: board)
        _ = try expectDrawing(in: app, board: board) { $0.count == 2 }
        expectSelection(strokes: 1, objects: 1, in: app)
        selectionMenu("selection-delete-content", in: app, board: board)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 }
        tap(prefix + "undo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 2 }
        tap(prefix + "redo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 }
        try selectVisible(in: app, board: board)
        expectSelection(strokes: 1, objects: 1, in: app)
        selectionMenu("selection-cut", in: app, board: board)
        _ = try expectDrawing(in: app, board: board) { $0.count == 0 }
        XCTAssertTrue(text.waitForNonExistence(timeout: 5))
        selectionMenu("selection-paste", in: app, board: board)
        let pasted = try expectDrawing(in: app, board: board) { $0.count == 1 && $0.strokes[0].color == "#4C3AD6" }
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Ink and object stay together")
        let pastedTextFrame = app.textViews["note-text-editor"].firstMatch.frame
        XCTAssertEqual(pastedTextFrame.width, resizedTextFrame.height, accuracy: 2)
        XCTAssertEqual(pastedTextFrame.height, resizedTextFrame.width, accuracy: 2)
        tap(prefix + "undo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 0 }
        XCTAssertTrue(app.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
        tap(prefix + "redo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 }
        capture(board ? "Board mixed ink-object transform and clipboard" : "Note mixed ink-object transform and clipboard", in: app)
        tap(prefix + "back", in: app); app.terminate()
        let reopened = canvasApp(board: board, keepLibrary: true)
        let saved = try expectDrawing(in: reopened, board: board) { $0.count == 1 && $0.strokes[0].color == "#4C3AD6" }
        XCTAssertEqual(saved.strokes[0].bounds.width, pasted.strokes[0].bounds.width, accuracy: 1)
        XCTAssertEqual(saved.strokes[0].bounds.height, pasted.strokes[0].bounds.height, accuracy: 1)
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, "Ink and object stay together")
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.frame.width, pastedTextFrame.width, accuracy: 2)
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.frame.height, pastedTextFrame.height, accuracy: 2,
                       "The actual uniformly resized text frame must survive saving and reopening")
        tap(prefix + "undo", in: reopened)
        _ = try expectDrawing(in: reopened, board: board) { $0.count == 0 }
        XCTAssertTrue(reopened.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
        capture("Saved mixed paste has one durable Undo", in: reopened)
        try exerciseToolExitAndNavigation(in: reopened, board: board)
    }

    func exerciseToolExitAndNavigation(in app: XCUIApplication, board: Bool) throws {
        let prefix = board ? "whiteboard-" : "editor-"
        if !board {
            tap("editor-insert", in: app); tap("Page After This One", in: app)
            expectPaperCentered(in: app, page: 2)
        }
        selectionMenu("lasso-rectangle", in: app, board: board)
        let title = app.staticTexts[prefix + "mode-active-tool"]
        let done = app.buttons[prefix + "mode-finish-tool"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Ink and Object Selection")
        XCTAssertTrue(done.exists && done.isHittable)
        XCTAssertGreaterThanOrEqual(done.frame.width, 44)
        XCTAssertGreaterThanOrEqual(done.frame.height, 44)
        XCTAssertFalse(app.buttons[prefix + "mode-view"].isSelected, "Special selection must not falsely highlight View")
        capture("Active selection has a visible name and reachable Done", in: app)
        done.tap()
        XCTAssertTrue(app.images["canvas-mixed-selection"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons[prefix + "mode-view"].isSelected)
        selectionMenu("lasso-freehand", in: app, board: board)
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        tap(prefix + "mode-view", in: app)
        XCTAssertTrue(app.images["canvas-mixed-selection"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons[prefix + "mode-view"].isSelected)
        let canvas = app.scrollViews[board ? "whiteboard-canvas" : "note-canvas"]
        if board {
            let before = try evidence(in: app, board: true)
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)).press(forDuration: 0.05,
                thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5)), withVelocity: 200,
                thenHoldForDuration: 0.05)
            _ = try expectDrawing(in: app, board: true) { abs($0.offset.x - before.offset.x) > 20 }
        } else {
            canvas.swipeRight()
            expectPaperCentered(in: app, page: 1)
        }
        XCTAssertFalse(app.images["canvas-mixed-selection"].exists)
        capture("View exits the active tool and restores real one-finger navigation", in: app)
    }
}

final class CanvasSelectionInteractionTests: CanvasSelectionInteractionCase {
    func testViewRestoresOneFingerPageNavigationAfterBothLassoExitActions() throws {
        try exerciseToolExitAndNavigation(in: canvasApp(), board: false)
    }

    func testTextFilterProtectsTypedTextWhileDeletingInkAndSavedUndoRestoresOnlyInk() throws {
        let app = canvasApp()
        insertText("Text excluded from lasso", in: app, board: false)
        tap("editor-mode-pen", in: app); drawLine(y: 0.25, in: app)
        let original = try expectDrawing(in: app) { $0.count == 1 }
        selectionMenu("selection-options", in: app)
        toggle("selection-filter-text", enabled: false, in: app)
        tap("selection-options-done", in: app)
        try selectVisible(in: app)
        expectSelection(strokes: 1, objects: 0, in: app)
        selectionMenu("selection-delete-content", in: app)
        _ = try expectDrawing(in: app) { $0.count == 0 }
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Text excluded from lasso")
        capture("Text filter protects real typed content from ink deletion", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true)
        _ = try expectDrawing(in: reopened) { $0.count == 0 }
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, "Text excluded from lasso")
        tap("editor-undo", in: reopened)
        let restored = try expectDrawing(in: reopened) { $0.count == 1 }
        try expectSamePath(restored.strokes[0], original.strokes[0])
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, "Text excluded from lasso")
    }

    func testImagesFilterProtectsActualPhotoWhileDeletingTextAndUndoSurvivesRestart() throws {
        let app = launch(extraArguments: ["-uiTestingImageFixture", "-uiTestingResetWritingTools"])
        tap("note-tile-Image editing fixture", in: app)
        insertText("Delete text but keep the photo", in: app, board: false)
        let image = selectionObject("image-", in: app), identifier = image.identifier
        XCTAssertTrue(image.waitForExistence(timeout: 5))
        selectionMenu("selection-options", in: app)
        toggle("selection-filter-images", enabled: false, in: app)
        tap("selection-options-done", in: app)
        try selectVisible(in: app)
        expectSelection(strokes: 0, objects: 1, in: app)
        selectionMenu("selection-delete-content", in: app)
        XCTAssertTrue(app.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(image.exists)
        tap("editor-mode-view", in: app)
        try expectRenderedColor(on: image, in: app, rgb: (255, 0, 0))
        try expectRenderedColor(on: image, in: app, rgb: (0, 255, 0))
        capture("Image filter keeps the actual four-color photo", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = launch(keepLibrary: true, extraArguments: ["-uiTestingImageFixture"])
        tap("note-tile-Image editing fixture", in: reopened)
        let saved = selectionObject("image-", in: reopened)
        XCTAssertEqual(saved.identifier, identifier)
        XCTAssertFalse(reopened.textViews["note-text-editor"].firstMatch.exists)
        try expectRenderedColor(on: saved, in: reopened, rgb: (0, 0, 255))
        tap("editor-undo", in: reopened)
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, "Delete text but keep the photo")
        XCTAssertEqual(selectionObject("image-", in: reopened).identifier, identifier)
    }

    func testShapesAndTapeFilterProtectsBothThenRecolorsTheirActualSavedRendering() throws {
        let app = canvasApp()
        insertText("Text remains separate from shapes and tape", in: app, board: false)
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app); tap("shape-picker-add", in: app)
        let shape = selectionObject("shape-", in: app)
        XCTAssertTrue(shape.waitForExistence(timeout: 5))
        tap("editor-insert", in: app); tap("editor-insert-tape", in: app); tap("tape-picker-add", in: app)
        let tape = selectionObject("tape-", in: app)
        XCTAssertTrue(tape.waitForExistence(timeout: 5))
        selectionMenu("selection-options", in: app)
        toggle("selection-filter-shapes", enabled: false, in: app)
        tap("selection-options-done", in: app)
        try selectVisible(in: app)
        expectSelection(strokes: 0, objects: 1, in: app)
        selectionMenu("selection-delete-content", in: app)
        XCTAssertTrue(app.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(shape.exists && tape.exists, "The Shapes and Tape filter must protect both layer types")
        tap("editor-undo", in: app)
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Text remains separate from shapes and tape")
        selectionMenu("selection-options", in: app)
        toggle("selection-filter-text", enabled: false, in: app)
        toggle("selection-filter-shapes", enabled: true, in: app)
        tap("selection-options-done", in: app)
        try selectVisible(in: app)
        expectSelection(strokes: 0, objects: 2, in: app)
        selectionMenu("Pink", in: app, submenu: "Color")
        tap("editor-mode-view", in: app)
        try expectRenderedColor(on: shape, in: app, rgb: (247, 108, 160), topEdgeOnly: true)
        try expectRenderedColor(on: tape, in: app, rgb: (247, 108, 160))
        tap("editor-undo", in: app)
        try expectRenderedColor(on: shape, in: app, rgb: (76, 58, 214), topEdgeOnly: true)
        try expectRenderedColor(on: tape, in: app, rgb: (255, 166, 120))
        tap("editor-redo", in: app)
        try expectRenderedColor(on: shape, in: app, rgb: (247, 108, 160), topEdgeOnly: true)
        try expectRenderedColor(on: tape, in: app, rgb: (247, 108, 160))
        capture("Selection recolor changes the actual shape border and opaque tape", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true)
        try expectRenderedColor(on: selectionObject("shape-", in: reopened), in: reopened, rgb: (247, 108, 160), topEdgeOnly: true)
        try expectRenderedColor(on: selectionObject("tape-", in: reopened), in: reopened, rgb: (247, 108, 160))
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, "Text remains separate from shapes and tape")
    }

    private func selectionObject(_ prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    private func expectRenderedColor(on element: XCUIElement, in app: XCUIApplication,
                                     rgb: (Int, Int, Int), topEdgeOnly: Bool = false) throws {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "The actual saved object must exist")
        let frame = element.frame
        let window = interactionWindow(in: app).frame
        let canvas = app.scrollViews["note-canvas"].frame
        let paper = app.images["page-surface-1"].frame
        for rect in [frame, window, canvas, paper] {
            guard [rect.minX, rect.minY, rect.width, rect.height].allSatisfy({ $0.isFinite }),
                  rect.width > 0, rect.height > 0 else {
                XCTFail("Inspect finite, positive object and visible paper geometry")
                return
            }
        }
        let visiblePaper = window.intersection(canvas).intersection(paper)
        XCTAssertTrue(visiblePaper.contains(frame), "The whole saved object must be inside the visible paper")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            XCTAssertFalse(keyboard.frame.intersects(window), "Dismiss the visible keyboard before inspecting rendered content")
        }
        for menu in app.menus.allElementsBoundByIndex {
            XCTAssertFalse(menu.frame.intersects(window), "Dismiss the visible menu before inspecting rendered content")
        }
        // UIKit can expose these native popup commands without a Menu container.
        for identifier in ["editor-writing", "editor-canvas-selection", "editor-selection-copy",
                           "editor-selection-options", "editor-selection-delete-content", "editor-selection-violet"] {
            XCTAssertFalse(app.buttons[identifier].exists, "Dismiss the native popup before inspecting rendered content")
        }
        XCTAssertFalse(app.alerts.firstMatch.exists, "Dismiss alerts before inspecting rendered content")

        // View mode intentionally disables editing touches. Sample the composited
        // screen so invisible or occluded objects cannot pass through view rendering.
        let screen = try XCTUnwrap(app.screenshot().image.cgImage)
        let scaleX = CGFloat(screen.width) / window.width, scaleY = CGFloat(screen.height) / window.height
        let pixelsFrame = CGRect(x: (frame.minX - window.minX) * scaleX,
                                 y: (frame.minY - window.minY) * scaleY,
                                 width: frame.width * scaleX, height: frame.height * scaleY).integral
        XCTAssertTrue(CGRect(x: 0, y: 0, width: screen.width, height: screen.height).contains(pixelsFrame),
                      "Inspect the whole actual object within the captured screen")
        let image = try XCTUnwrap(screen.cropping(to: pixelsFrame))
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let matched: Int = try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: colorSpace,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let data = bytes.bindMemory(to: UInt8.self)
            var count = 0
            for y in 0..<image.height where !topEdgeOnly || y < image.height / 5 || y > image.height * 4 / 5 {
                for x in 0..<image.width {
                    let offset = (y * image.width + x) * 4
                    if abs(Int(data[offset]) - rgb.0) <= 8, abs(Int(data[offset + 1]) - rgb.1) <= 8,
                       abs(Int(data[offset + 2]) - rgb.2) <= 8, data[offset + 3] > 240 { count += 1 }
                }
            }
            return count
        }
        XCTAssertGreaterThan(matched, 3, "The real object screenshot must contain its expected rendered color \(rgb)")
    }

    func testRectangleMixedInkObjectTransformClipboardUndoAndRestart() throws { try exerciseMixedEditing(board: false) }

    func testSelectedRealHandwritingConvertsToSavedTextWithOneUndo() throws {
        let app = canvasApp(extraArguments: ["-captureHandwritingRecognition"])
        tap("editor-mode-pen", in: app)
        let letters: [[CGPoint]] = [
            [CGPoint(x: 0.1, y: 0.4), CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.24, y: 0.4), CGPoint(x: 0.24, y: 0.2)],
            (0...8).map { index in
                let angle = CGFloat(index) / 8 * (.pi * 2 - 0.1)
                return CGPoint(x: 0.35 + cos(angle) * 0.06, y: 0.3 + sin(angle) * 0.1)
            },
            [CGPoint(x: 0.46, y: 0.2), CGPoint(x: 0.60, y: 0.2)],
            [CGPoint(x: 0.53, y: 0.2), CGPoint(x: 0.53, y: 0.4)],
            [CGPoint(x: 0.78, y: 0.2), CGPoint(x: 0.66, y: 0.2), CGPoint(x: 0.66, y: 0.4), CGPoint(x: 0.78, y: 0.4)],
            [CGPoint(x: 0.66, y: 0.3), CGPoint(x: 0.76, y: 0.3)],
        ]
        for (index, path) in letters.enumerated() {
            try drawPath(path, in: app, duration: index == 1 ? 1.2 : 0.5)
            _ = try expectDrawing(in: app) { $0.count == index + 1 }
        }
        let original = try evidence(in: app)
        XCTAssertGreaterThanOrEqual(original.strokes[1].pointCount, 6, "Draw an actual O loop before testing recognition")
        XCTAssertGreaterThan(original.strokes[1].bounds.width, 10)
        XCTAssertGreaterThan(original.strokes[1].bounds.height, 10)
        try selectVisible(in: app)
        expectSelection(strokes: letters.count, objects: 0, in: app)
        selectionMenu("selection-convert", in: app)
        _ = try expectDrawing(in: app) { $0.count == 0 }
        let converted = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(converted.waitForExistence(timeout: 10))
        let savedValue = try XCTUnwrap(converted.value as? String)
        XCTAssertEqual(savedValue.uppercased().filter { $0.isLetter }, "NOTE", "Recognize the actual drawn glyphs")
        tap("editor-undo", in: app)
        _ = try expectDrawing(in: app) { $0.count == letters.count }
        XCTAssertTrue(converted.waitForNonExistence(timeout: 5))
        tap("editor-redo", in: app)
        _ = try expectDrawing(in: app) { $0.count == 0 }
        capture("Selected drawn NOTE converted through real handwriting recognition", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true, extraArguments: ["-captureHandwritingRecognition"])
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, savedValue)
        tap("editor-undo", in: reopened)
        _ = try expectDrawing(in: reopened) { $0.count == letters.count }
        XCTAssertTrue(reopened.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
    }

    func testCircleToSelectDiscardsOnlyTheLoopAndSelectsActualExistingInk() throws {
        let app = canvasApp(extraArguments: ["-captureLibraryCreation"])
        tap("editor-mode-pen", in: app); drawLine(y: 0.4, in: app)
        let original = try expectDrawing(in: app) { $0.count == 1 }
        openTools(in: app)
        toggle("writing-circle-select", enabled: true, in: app)
        tap("writing-tools-done", in: app)
        let loop: [CGPoint] = (0...64).map { index in
            let angle = CGFloat(index) / 64 * .pi * 2
            return CGPoint(x: 0.475 + cos(angle) * 0.38, y: 0.4 + sin(angle) * 0.24)
        }
        try drawPath(loop, in: app, duration: 1.4)
        expectSelection(strokes: 1, objects: 0, in: app)
        let retained = try expectDrawing(in: app) { $0.count == 1 }
        XCTAssertEqual(retained.strokes[0].first.x, original.strokes[0].first.x, accuracy: 0.5)
        XCTAssertEqual(retained.strokes[0].bounds.width, original.strokes[0].bounds.width, accuracy: 0.5)
        selectionMenu("selection-violet", in: app, submenu: "Color")
        _ = try expectDrawing(in: app) { $0.count == 1 && $0.strokes[0].color == "#4C3AD6" }
        tap("editor-undo", in: app)
        _ = try expectDrawing(in: app) { $0.count == 1 && $0.strokes[0].color == original.strokes[0].color }
        capture("Circle becomes real ink selection without a persisted loop", in: app)
    }

    func testBlockedNoteJournalRejectsShapeClearAndUndoWithoutPhantomSavedContent() throws {
        let app = launch(extraArguments: ["-uiTestingBlockNoteHistory", "-uiTestingResetWritingTools", "-captureWriteErrorOKEvents"])
        createQuickNote(in: app)
        _ = try expectDrawing(in: app) { $0.count == 1 }
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Saved before write failure")
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app); tap("shape-picker-add", in: app)
        dismissWriteError(in: app)
        XCTAssertEqual(app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).count, 0)
        openTools(in: app); reveal(app.buttons["writing-clear-page"], in: app)
        tap("writing-clear-page", in: app); tap("writing-clear-confirm", in: app)
        dismissWriteError(in: app)
        _ = try expectDrawing(in: app) { $0.count == 1 }
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Saved before write failure")
        tap("editor-undo", in: app); dismissWriteError(in: app)
        _ = try expectDrawing(in: app) { $0.count == 1 }
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Saved before write failure")
        XCTAssertTrue(app.buttons["editor-undo"].isEnabled)
        capture("Blocked journal keeps actual original ink and text", in: app)
        // Killing the app also tests the durable journal rather than a graceful-close checkpoint.
        app.terminate()
        let reopened = launch(keepLibrary: true, extraArguments: ["-uiTestingRestoreNoteHistory"])
        let saved = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10)); saved.tap()
        _ = try expectDrawing(in: reopened) { $0.count == 1 }
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, "Saved before write failure")
        XCTAssertEqual(reopened.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).count, 0)
        tap("editor-undo", in: reopened)
        _ = try expectDrawing(in: reopened) { $0.count == 0 }
        XCTAssertTrue(reopened.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertFalse(reopened.buttons["editor-undo"].isEnabled, "Failed edits must not add hidden undo entries")
        capture("Restored write access has one real saved baseline Undo", in: reopened)
    }

    private func dismissWriteError(in app: XCUIApplication) {
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        let ok = alert.buttons["OK"]
        XCTAssertTrue(ok.exists); ok.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
    }

    func testFreehandLassoInkFilterProtectsExistingInk() throws {
        let app = canvasApp()
        insertText("Filter retains the ink", in: app, board: false)
        tap("editor-mode-pen", in: app); drawLine(y: 0.3, in: app)
        let original = try expectDrawing(in: app) { $0.count == 1 }
        selectionMenu("selection-options", in: app)
        toggle("selection-filter-ink", enabled: false, in: app)
        tap("selection-options-done", in: app)
        try selectVisible(in: app, freehand: true)
        expectSelection(strokes: 0, objects: 1, in: app)
        selectionMenu("selection-delete-content", in: app)
        let retained = try expectDrawing(in: app) { $0.count == 1 }
        XCTAssertEqual(retained.strokes[0].first.x, original.strokes[0].first.x, accuracy: 0.5)
        XCTAssertTrue(app.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
        tap("editor-undo", in: app)
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Filter retains the ink")
        capture("Freehand lasso respects the ink filter and Undo", in: app)
    }
}
