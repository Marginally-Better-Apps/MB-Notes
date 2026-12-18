import PencilKit
import UIKit
import XCTest

final class InkEditingSafetyInteractionTests: CanvasSelectionInteractionCase {
    func testAutomaticHandwritingConversionPreservesEarlierInkThroughUndoRedoAndRestart() throws {
        let app = canvasApp(extraArguments: ["-captureHandwritingRecognition"])
        tap("editor-mode-pen", in: app)
        try drawPath([CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.3, y: 0.2),
                      CGPoint(x: 0.1, y: 0.4), CGPoint(x: 0.3, y: 0.4)], in: app, duration: 1)
        let baseline = try expectDrawing(in: app) { $0.count == 1 }
        tap("editor-more", in: app); tap("editor-handwriting", in: app)
        tap("Convert Handwriting", in: app)
        XCTAssertTrue(app.buttons["Convert Handwriting"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["editor-mode-pen"].isSelected)
        tap("editor-more", in: app); tap("editor-handwriting", in: app)
        let toggle = app.buttons["Convert Handwriting"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let toggleValue = toggle.value as? String
        if toggleValue == "0" || toggleValue == "1" { XCTAssertEqual(toggleValue, "1") }
        let state = XCTAttachment(string: "Native Convert Handwriting value=\(String(describing: toggleValue)) selected=\(toggle.isSelected)")
        state.name = "Automatic conversion native toggle state"
        state.lifetime = .keepAlways
        add(state)
        let menuRows = ["Convert Page to Text…", "Convert Handwriting", "Snap Shapes", "Draw with Finger"]
            .map { app.buttons[$0].firstMatch }
        let popupBounds = menuRows.reduce(CGRect.null) { bounds, row in
            XCTAssertTrue(row.exists)
            let frame = row.frame
            XCTAssertFalse(frame.isEmpty)
            return bounds.union(frame)
        }.insetBy(dx: -12, dy: -12)
        let windowFrame = interactionWindow(in: app).frame.insetBy(dx: 20, dy: 20)
        let pen = app.buttons["editor-mode-pen"]
        let penFrame = pen.frame
        let penCenter = CGPoint(x: penFrame.midX, y: penFrame.midY)
        let canvasFrame = app.scrollViews["note-canvas"].frame
        let paperFrame = app.images["page-surface-1"].frame
        var visibleCanvas = canvasFrame.intersection(windowFrame)
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists && keyboard.isHittable && keyboard.frame.intersects(visibleCanvas) {
            visibleCanvas.size.height = max(0, keyboard.frame.minY - visibleCanvas.minY)
        }
        let marginPoint = CGPoint(x: paperFrame.minX - 8, y: visibleCanvas.midY)
        let point: CGPoint
        if windowFrame.contains(penCenter) && !popupBounds.contains(penCenter) {
            point = penCenter
        } else if visibleCanvas.contains(marginPoint), marginPoint.x < paperFrame.minX,
                  !popupBounds.contains(marginPoint) {
            point = marginPoint
        } else {
            XCTFail("The actual Handwriting popup needs a safe outside point away from screen edges: popup=\(popupBounds), pen=\(penFrame), canvas=\(visibleCanvas)")
            return
        }
        let geometry = XCTAttachment(string: "Handwriting popup=\(popupBounds) outside=\(point) pen=\(penFrame) canvas=\(visibleCanvas)")
        geometry.name = "Measured automatic conversion menu dismissal"
        geometry.lifetime = .keepAlways
        add(geometry)
        screenCoordinate(point, in: app).tap()
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 5))
        XCTAssertTrue(pen.isSelected)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5),
                      "Dismissing Handwriting must leave no keyboard covering the actual NOTE gesture")
        let keyboardOwners = [app, XCUIApplication(bundleIdentifier: "com.apple.UIKit.ColorPickerUIService"),
                              XCUIApplication(bundleIdentifier: "com.apple.springboard")]
        let noVisibleKeyboard = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !keyboardOwners.contains { owner in
                guard owner.state != .notRunning else { return false }
                let keyboard = owner.keyboards.firstMatch
                return keyboard.exists && keyboard.isHittable
            }
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [noVisibleKeyboard], timeout: 5), .completed,
                       "The real system keyboard must be absent before drawing the actual lower NOTE")
        let unchanged = try expectDrawing(in: app) { $0.count == 1 }
        try expectSamePath(unchanged.strokes[0], baseline.strokes[0])
        let rect = writingRect(in: app)
        let letters: [[CGPoint]] = [
            [CGPoint(x: 0.1, y: 0.75), CGPoint(x: 0.1, y: 0.55), CGPoint(x: 0.24, y: 0.75), CGPoint(x: 0.24, y: 0.55)],
            (0...8).map { index in
                let angle = CGFloat(index) / 8 * (.pi * 2 - 0.1)
                return CGPoint(x: 0.35 + cos(angle) * 0.06, y: 0.65 + sin(angle) * 0.1)
            },
            [CGPoint(x: 0.46, y: 0.55), CGPoint(x: 0.60, y: 0.55)],
            [CGPoint(x: 0.53, y: 0.55), CGPoint(x: 0.53, y: 0.75)],
            [CGPoint(x: 0.78, y: 0.55), CGPoint(x: 0.66, y: 0.55), CGPoint(x: 0.66, y: 0.75), CGPoint(x: 0.78, y: 0.75)],
            [CGPoint(x: 0.66, y: 0.65), CGPoint(x: 0.76, y: 0.65)],
        ]
        // Cache the actual viewport once. AX queries between strokes can exceed
        // the one-second conversion debounce and recognize isolated glyph pieces.
        for path in letters {
            try NativeDrawingGesture.draw(points: path.map {
                CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height)
            }, duration: 0.25)
        }
        // Wait for the actual automatic recognition result first. Count one by
        // itself could merely be the unchanged baseline before publication.
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 20))
        let recognized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (text.value as? String)?.uppercased().filter(\.isLetter) == "NOTE"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [recognized], timeout: 10), .completed,
                       "The real lower NOTE must automatically become recognized text")
        let value = try XCTUnwrap(text.value as? String)
        let converted = try expectDrawing(in: app) { $0.count == 1 }
        try expectSamePath(converted.strokes[0], baseline.strokes[0])
        tap("editor-undo", in: app)
        let restored = try expectDrawing(in: app) { $0.count == 7 }
        try expectSamePath(restored.strokes[0], baseline.strokes[0])
        XCTAssertGreaterThan(restored.strokes[1].bounds.y, baseline.strokes[0].bounds.y + baseline.strokes[0].bounds.height)
        XCTAssertGreaterThanOrEqual(restored.strokes[2].pointCount, 6, "The real O must be a sampled loop rather than a collapsed tap")
        XCTAssertGreaterThan(restored.strokes[2].bounds.width, 10)
        XCTAssertGreaterThan(restored.strokes[2].bounds.height, 10)
        XCTAssertTrue(text.waitForNonExistence(timeout: 5))
        tap("editor-redo", in: app)
        let redone = try expectDrawing(in: app) { $0.count == 1 }
        try expectSamePath(redone.strokes[0], baseline.strokes[0])
        XCTAssertEqual(text.value as? String, value)
        capture("Automatic Convert Handwriting recognizes only the newly drawn NOTE", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true, extraArguments: ["-captureHandwritingRecognition"])
        let saved = try expectDrawing(in: reopened) { $0.count == 1 }
        try expectSamePath(saved.strokes[0], baseline.strokes[0])
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, value)
        tap("editor-undo", in: reopened)
        let savedUndo = try expectDrawing(in: reopened) { $0.count == 7 }
        for (actual, expected) in zip(savedUndo.strokes, restored.strokes) { try expectSamePath(actual, expected) }
        XCTAssertTrue(reopened.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
        tap("editor-redo", in: reopened)
        let savedRedo = try expectDrawing(in: reopened) { $0.count == 1 }
        try expectSamePath(savedRedo.strokes[0], baseline.strokes[0])
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, value)
    }

    func testSelectedHandwritingConversionPreservesTheRealMovedDuplicateThroughHistoryAndRestart() throws {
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
        selectionMenu("selection-duplicate-content", in: app)
        let duplicated = try expectDrawing(in: app) { $0.count == 12 }
        expectSelection(strokes: 6, objects: 0, in: app)
        var bounds = CGRect.null
        for stroke in duplicated.strokes.suffix(6) {
            bounds = bounds.union(CGRect(x: stroke.bounds.x, y: stroke.bounds.y, width: stroke.bounds.width, height: stroke.bounds.height))
        }
        let paper = app.images["page-surface-1"].frame
        let start = documentPoint(CGPoint(x: bounds.midX, y: bounds.midY), paper: paper)
        let end = documentPoint(CGPoint(x: bounds.midX, y: bounds.midY + 220), paper: paper)
        let dragGeometry = XCTAttachment(string: "Current paper=\(paper) copied ink bounds=\(bounds) start=\(start) release=\(end) zoom=\(duplicated.zoom)")
        dragGeometry.name = "Actual duplicate drag geometry"
        dragGeometry.lifetime = .keepAlways
        add(dragGeometry)
        XCTAssertTrue(interactionWindow(in: app).frame.contains(start) && interactionWindow(in: app).frame.contains(end))
        screenCoordinate(start, in: app).press(forDuration: 0.05, thenDragTo: screenCoordinate(end, in: app),
            withVelocity: 150, thenHoldForDuration: 0.05)
        let moved = try expectDrawing(in: app) {
            $0.count == 12 && abs($0.strokes[6].first.y - duplicated.strokes[6].first.y - 220) < 2
        }
        for index in 0..<6 { try expectSamePath(moved.strokes[index], original.strokes[index]) }
        let untouched = Array(moved.strokes.suffix(6))
        // Select only the real original glyphs; the moved copies are below this rectangle.
        selectionMenu("lasso-rectangle", in: app)
        let selectionPaper = app.images["page-surface-1"].frame
        var sourceBounds = CGRect.null
        for stroke in original.strokes {
            sourceBounds = sourceBounds.union(CGRect(x: stroke.bounds.x, y: stroke.bounds.y, width: stroke.bounds.width, height: stroke.bounds.height))
        }
        sourceBounds = sourceBounds.insetBy(dx: -8, dy: -8)
        let a = documentPoint(sourceBounds.origin, paper: selectionPaper)
        let b = documentPoint(CGPoint(x: sourceBounds.maxX, y: sourceBounds.maxY), paper: selectionPaper)
        let selectionGeometry = XCTAttachment(string: "Current paper=\(selectionPaper) original ink bounds=\(sourceBounds) rectangleStart=\(a) rectangleEnd=\(b)")
        selectionGeometry.name = "Actual original-only selection geometry"
        selectionGeometry.lifetime = .keepAlways
        add(selectionGeometry)
        try NativeDrawingGesture.draw(points: [a, b], duration: 0.6)
        expectSelection(strokes: 6, objects: 0, in: app)
        selectionMenu("selection-convert", in: app)
        let converted = try expectDrawing(in: app) { $0.count == 6 }
        for (actual, expected) in zip(converted.strokes, untouched) { try expectSamePath(actual, expected) }
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        let value = try XCTUnwrap(text.value as? String)
        XCTAssertEqual(value.uppercased().filter(\.isLetter), "NOTE")
        tap("editor-undo", in: app)
        let undone = try expectDrawing(in: app) { $0.count == 12 }
        for (actual, expected) in zip(undone.strokes, moved.strokes) { try expectSamePath(actual, expected) }
        XCTAssertTrue(text.waitForNonExistence(timeout: 5))
        tap("editor-redo", in: app)
        _ = try expectDrawing(in: app) { $0.count == 6 }
        capture("Convert only original NOTE while its real moved duplicate remains ink", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true, extraArguments: ["-captureHandwritingRecognition"])
        let saved = try expectDrawing(in: reopened) { $0.count == 6 }
        for (actual, expected) in zip(saved.strokes, untouched) { try expectSamePath(actual, expected) }
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, value)
        tap("editor-undo", in: reopened)
        let restored = try expectDrawing(in: reopened) { $0.count == 12 }
        for (actual, expected) in zip(restored.strokes, moved.strokes) { try expectSamePath(actual, expected) }
        tap("editor-redo", in: reopened)
        let redone = try expectDrawing(in: reopened) { $0.count == 6 }
        for (actual, expected) in zip(redone.strokes, untouched) { try expectSamePath(actual, expected) }
    }

    func testFilteredNativeEraserKeepsSameDateProtectedInkBelowEditableInkAfterRestart() throws {
        let app = launch(extraArguments: ["-uiTestingInkEditingSafetyFixture", "-uiTestingResetWritingTools"])
        tap("note-tile-Tied-date eraser fixture", in: app)
        let baseline = try expectDrawing(in: app) { $0.count == 3 }
        XCTAssertEqual(baseline.strokes.map(\.color), ["#FF0000", "#0000FF", "#000000"])
        expectBlueOverlap(in: app)
        configure("eraser", in: app) {
            self.picker("writing-eraser-style", choice: "Whole Stroke", in: app)
            self.toggle("writing-erase-pen", enabled: true, in: app)
            self.toggle("writing-erase-highlighter", enabled: false, in: app)
            self.toggle("writing-eraser-return", enabled: false, in: app)
        }
        let paper = app.images["page-surface-1"].frame
        let from = documentPoint(CGPoint(x: 300, y: 525), paper: paper)
        let to = documentPoint(CGPoint(x: 300, y: 575), paper: paper)
        screenCoordinate(from, in: app).press(forDuration: 0.05, thenDragTo: screenCoordinate(to, in: app),
            withVelocity: 100, thenHoldForDuration: 0.05)
        let erased = try expectDrawing(in: app) { $0.count == 2 }
        for index in 0..<2 { try expectSamePath(erased.strokes[index], baseline.strokes[index]) }
        tap("editor-mode-view", in: app)
        expectBlueOverlap(in: app)
        tap("editor-undo", in: app)
        let undone = try expectDrawing(in: app) { $0.count == 3 }
        for (actual, expected) in zip(undone.strokes, baseline.strokes) { try expectSamePath(actual, expected) }
        tap("editor-redo", in: app)
        _ = try expectDrawing(in: app) { $0.count == 2 }
        expectBlueOverlap(in: app)
        capture("Filtered eraser preserves the visible blue-over-red painter order", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = launch(keepLibrary: true, extraArguments: ["-uiTestingInkEditingSafetyFixture"])
        tap("note-tile-Tied-date eraser fixture", in: reopened)
        let saved = try expectDrawing(in: reopened) { $0.count == 2 }
        for index in 0..<2 { try expectSamePath(saved.strokes[index], baseline.strokes[index]) }
        expectBlueOverlap(in: reopened)
        tap("editor-undo", in: reopened)
        _ = try expectDrawing(in: reopened) { $0.count == 3 }
        tap("editor-redo", in: reopened)
        _ = try expectDrawing(in: reopened) { $0.count == 2 }
        expectBlueOverlap(in: reopened)
    }

    private func documentPoint(_ point: CGPoint, paper: CGRect) -> CGPoint {
        CGPoint(x: paper.minX + point.x * paper.width / 612, y: paper.minY + point.y * paper.height / 792)
    }

    private func expectBlueOverlap(in app: XCUIApplication) {
        let paper = app.images["page-surface-1"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let image = paper.screenshot().image
            guard let source = image.cgImage,
                  let crop = source.cropping(to: CGRect(x: CGFloat(source.width) * 300 / 612,
                    y: CGFloat(source.height) * 300 / 792, width: 1, height: 1)) else { return false }
            var bytes = [UInt8](repeating: 0, count: 4)
            let drawn = bytes.withUnsafeMutableBytes { storage -> Bool in
                guard let context = CGContext(data: storage.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                    bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1)); return true
            }
            return drawn && bytes[2] > 240 && bytes[0] < 15 && bytes[1] < 15
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed,
                       "Actual overlap pixels must remain opaque blue above the protected red highlighter")
    }
}
