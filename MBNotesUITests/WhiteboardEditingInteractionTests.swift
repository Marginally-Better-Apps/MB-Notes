import XCTest
import UIKit

final class WhiteboardEditingInteractionTests: CanvasSelectionInteractionCase {
    func testFreehandMixedInkObjectTransformClipboardUndoAndRestart() throws { try exerciseMixedEditing(board: true) }

    func testDuplicatedTwoStrokeSelectionMovesRecolorsAndDeletesOnlyCopiesAfterRestart() throws {
        let app = canvasApp(board: true)
        tap("whiteboard-mode-pen", in: app)
        drawLine(y: 0.3, in: app, board: true)
        drawLine(y: 0.55, in: app, board: true)
        let original = try expectDrawing(in: app, board: true) { $0.count == 2 }
        try selectVisible(in: app, board: true)
        expectSelection(strokes: 2, objects: 0, in: app)
        selectionMenu("selection-duplicate-content", in: app, board: true)
        _ = try expectDrawing(in: app, board: true) { $0.count == 4 }
        expectSelection(strokes: 2, objects: 0, in: app)
        selectionMenu("selection-move-right", in: app, board: true, submenu: "Transform")
        let moved = try expectDrawing(in: app, board: true) { drawing in
            drawing.count == 4 && abs(drawing.strokes[2].first.x - original.strokes[0].first.x - 40) < 0.01
                && abs(drawing.strokes[3].first.x - original.strokes[1].first.x - 40) < 0.01
        }
        for i in 0..<2 {
            try expectSamePath(moved.strokes[i], original.strokes[i])
            try expectTranslatedPath(moved.strokes[i + 2], original.strokes[i], x: 40, y: 20)
        }
        selectionMenu("selection-violet", in: app, board: true, submenu: "Color")
        let colored = try expectDrawing(in: app, board: true) {
            $0.count == 4 && $0.strokes[2].color == "#4C3AD6" && $0.strokes[3].color == "#4C3AD6"
        }
        for i in 0..<2 {
            try expectSamePath(colored.strokes[i], original.strokes[i])
            try expectTranslatedPath(colored.strokes[i + 2], original.strokes[i], x: 40, y: 20)
        }
        selectionMenu("selection-delete-content", in: app, board: true)
        let retained = try expectDrawing(in: app, board: true) { $0.count == 2 }
        for i in 0..<2 { try expectSamePath(retained.strokes[i], original.strokes[i]) }
        tap("whiteboard-undo", in: app)
        let restored = try expectDrawing(in: app, board: true) { $0.count == 4 }
        for i in 0..<2 {
            try expectSamePath(restored.strokes[i], original.strokes[i])
            try expectTranslatedPath(restored.strokes[i + 2], original.strokes[i], x: 40, y: 20)
            XCTAssertEqual(restored.strokes[i + 2].color, "#4C3AD6")
        }
        capture("Only the two selected copies moved and recolored; both originals remain untouched", in: app)
        tap("whiteboard-back", in: app); app.terminate()
        let reopened = canvasApp(board: true, keepLibrary: true)
        let saved = try expectDrawing(in: reopened, board: true) { $0.count == 4 }
        for i in 0..<2 {
            try expectSamePath(saved.strokes[i], original.strokes[i])
            try expectTranslatedPath(saved.strokes[i + 2], original.strokes[i], x: 40, y: 20)
            XCTAssertEqual(saved.strokes[i + 2].color, "#4C3AD6")
        }
        tap("whiteboard-redo", in: reopened)
        let remaining = try expectDrawing(in: reopened, board: true) { $0.count == 2 }
        for i in 0..<2 { try expectSamePath(remaining.strokes[i], original.strokes[i]) }
        capture("Durable Redo deletes only the actual copies after restarting", in: reopened)
    }

    private func expectTranslatedPath(_ actual: DrawingEvidence.Stroke, _ original: DrawingEvidence.Stroke,
                                      x: Double, y: Double) throws {
        let source = try XCTUnwrap(original.path), moved = try XCTUnwrap(actual.path)
        XCTAssertEqual(moved.count, source.count)
        for (a, b) in zip(moved, source) {
            XCTAssertEqual(a.x, b.x + x, accuracy: 0.01)
            XCTAssertEqual(a.y, b.y + y, accuracy: 0.01)
        }
    }

    func testTapeAboveActualInkRevealsAndClearVisibleAreaUndoesAfterRestart() throws {
        let app = canvasApp(board: true)
        // A real opaque monoline has interior-color pixels after thumbnail downsampling.
        configure("ballpoint", width: 10, in: app, board: true)
        tap("whiteboard-insert", in: app); tap("whiteboard-insert-tape", in: app); tap("tape-picker-add", in: app)
        let tape = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tape-")).firstMatch
        XCTAssertTrue(tape.waitForExistence(timeout: 5))
        XCTAssertEqual(tape.value as? String, "Covered")
        let tapeFrame = tape.frame
        tap("whiteboard-mode-pen", in: app)
        try NativeDrawingGesture.draw(points: [CGPoint(x: tapeFrame.minX + 8, y: tapeFrame.midY),
            CGPoint(x: tapeFrame.maxX - 8, y: tapeFrame.midY)], duration: 0.7)
        let original = try expectDrawing(in: app, board: true) { $0.count == 1 }
        XCTAssertEqual(original.strokes[0].color, "#1C1C1E")
        let tapeID = tape.identifier
        XCTAssertEqual(original.strokes[0].color.count, 7)
        let hex = try XCTUnwrap(UInt32(original.strokes[0].color.dropFirst(), radix: 16))
        let inkColor = [UInt8((hex >> 16) & 255), UInt8((hex >> 8) & 255), UInt8(hex & 255)]
        tap("whiteboard-mode-view", in: app)
        capture("Board study tape covers the actual stroke beneath it", in: app)
        tap("whiteboard-back", in: app)
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        expectBoardTapeThumbnail(tile, covered: true, inkColor: inkColor, in: app)
        capture("The saved library thumbnail covers the actual ink with opaque peach tape", in: app)
        tile.tap()
        XCTAssertTrue(app.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons[tapeID].waitForExistence(timeout: 5))
        tape.tap()
        expectTape("Revealed", element: tape)
        tap("whiteboard-undo", in: app); expectTape("Covered", element: tape)
        tape.tap(); expectTape("Revealed", element: tape)
        capture("Board tape reveals actual ink above the drawing layer", in: app)
        tap("whiteboard-back", in: app)
        expectBoardTapeThumbnail(tile, covered: false, inkColor: inkColor, in: app)
        capture("Revealing tape exposes the actual saved ink in the library thumbnail", in: app)
        tile.tap()
        XCTAssertTrue(app.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
        expectTape("Revealed", element: app.buttons[tapeID])
        let revealedSavedInk = try expectDrawing(in: app, board: true) { $0.count == 1 }
        try expectSamePath(revealedSavedInk.strokes[0], original.strokes[0])
        openTools(in: app, board: true)
        reveal(app.buttons["writing-clear-page"], in: app); tap("writing-clear-page", in: app)
        tap("writing-clear-confirm", in: app)
        _ = try expectDrawing(in: app, board: true) { $0.count == 0 }
        XCTAssertTrue(tape.waitForNonExistence(timeout: 5))
        tap("whiteboard-undo", in: app)
        let restored = try expectDrawing(in: app, board: true) { $0.count == 1 }
        try expectSamePath(restored.strokes[0], original.strokes[0])
        XCTAssertTrue(tape.waitForExistence(timeout: 5)); expectTape("Revealed", element: tape)
        tap("whiteboard-redo", in: app)
        _ = try expectDrawing(in: app, board: true) { $0.count == 0 }
        tap("whiteboard-back", in: app); app.terminate()
        let reopened = canvasApp(board: true, keepLibrary: true)
        _ = try expectDrawing(in: reopened, board: true) { $0.count == 0 }
        tap("whiteboard-undo", in: reopened)
        let saved = try expectDrawing(in: reopened, board: true) { $0.count == 1 }
        try expectSamePath(saved.strokes[0], original.strokes[0])
        let savedTape = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tape-")).firstMatch
        XCTAssertTrue(savedTape.waitForExistence(timeout: 5)); expectTape("Revealed", element: savedTape)
        capture("Clear Visible Area retains its combined durable Undo after restart", in: reopened)
    }

    private func expectTape(_ value: String, element: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed)
    }

    private func expectBoardTapeThumbnail(_ tile: XCUIElement, covered: Bool, inkColor: [UInt8], in app: XCUIApplication) {
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertTrue(interactionWindow(in: app).frame.contains(tile.frame))
        var latestDiagnostic = "No usable thumbnail sample"
        var latestTileImage: UIImage?
        var latestCropImage: UIImage?
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let captured = tile.screenshot().image
            latestTileImage = captured
            guard let screenshot = captured.cgImage,
                  let space = CGColorSpace(name: CGColorSpace.sRGB) else { return false }
            // NoteThumbnail is the real top image of the tile, with its public
            // 0.75 aspect ratio. Exclude its border and the title/date below it.
            let inset = 6 * captured.scale
            let height = min(CGFloat(screenshot.height), CGFloat(screenshot.width) / 0.75)
            guard let image = screenshot.cropping(to: CGRect(x: inset, y: inset,
                width: CGFloat(screenshot.width) - inset * 2, height: height - inset * 2)) else { return false }
            latestCropImage = UIImage(cgImage: image)
            let width = image.width, rows = image.height
            var bytes = [UInt8](repeating: 0, count: width * rows * 4)
            let drawn = bytes.withUnsafeMutableBytes { storage -> Bool in
                guard let context = CGContext(data: storage.baseAddress, width: width, height: rows,
                    bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: rows)); return true
            }
            guard drawn else { return false }
            var tapePixels = 0, inkPixels = 0
            var minimumInkDistance = 255, inkWithin24 = 0, inkWithin48 = 0
            var alphaMinimum = 255, alphaMaximum = 0, nonWhitePixels = 0
            for offset in stride(from: 0, to: bytes.count, by: 4) {
                let distance = zip(bytes[offset..<offset + 3], inkColor).map { abs(Int($0.0) - Int($0.1)) }.max() ?? 255
                minimumInkDistance = min(minimumInkDistance, distance)
                if distance <= 24 { inkWithin24 += 1 }
                if distance <= 48 { inkWithin48 += 1 }
                alphaMinimum = min(alphaMinimum, Int(bytes[offset + 3]))
                alphaMaximum = max(alphaMaximum, Int(bytes[offset + 3]))
                if bytes[offset..<offset + 3].contains(where: { $0 < 245 }) { nonWhitePixels += 1 }
                if zip(bytes[offset..<offset + 3], [255, 166, 120]).allSatisfy({ abs(Int($0.0) - $0.1) <= 6 }) { tapePixels += 1 }
                if zip(bytes[offset..<offset + 3], inkColor).allSatisfy({ abs(Int($0.0) - Int($0.1)) <= 12 }) { inkPixels += 1 }
            }
            latestDiagnostic = "covered=\(covered) expectedInkRGB=\(inkColor) tileFrame=\(tile.frame) screenshotPixels=\(screenshot.width)x\(screenshot.height) screenshotScale=\(captured.scale) cropInset=\(inset) cropPixels=\(width)x\(rows) tapePixels=\(tapePixels) inkPixels=\(inkPixels) minimumInkRGBDistance=\(minimumInkDistance) inkWithin24=\(inkWithin24) inkWithin48=\(inkWithin48) alphaRange=\(alphaMinimum)...\(alphaMaximum) nonWhitePixels=\(nonWhitePixels)"
            return covered ? tapePixels > 25 && inkPixels == 0 : tapePixels == 0 && inkPixels > 4
        }, object: nil)
        let outcome = XCTWaiter.wait(for: [ready], timeout: 10)
        if outcome != .completed {
            let counts = XCTAttachment(string: latestDiagnostic)
            counts.name = "Actual saved tape thumbnail pixel counts"; counts.lifetime = .keepAlways; add(counts)
            if let image = latestTileImage {
                let attachment = XCTAttachment(image: image)
                attachment.name = "Actual saved tape tile last predicate sample"; attachment.lifetime = .keepAlways; add(attachment)
            }
            if let image = latestCropImage {
                let attachment = XCTAttachment(image: image)
                attachment.name = "Actual saved tape thumbnail exact predicate crop"; attachment.lifetime = .keepAlways; add(attachment)
            }
        }
        XCTAssertEqual(outcome, .completed,
                       "The actual saved thumbnail must show covered tape without ink, or revealed original ink without tape")
    }
}
