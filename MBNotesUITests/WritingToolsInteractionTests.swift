import PencilKit
import XCTest
import UIKit

final class WritingToolsInteractionTests: WritingToolsInteractionCase {
    func testNativeInkLassoMovesSelectedNoteInkAndSavedUndoRestoresOriginalPath() throws {
        try exerciseNativeInkLasso(board: false)
    }

    func testNativeInkLassoMovesSelectedBoardInkAndSavedUndoRestoresOriginalPath() throws {
        try exerciseNativeInkLasso(board: true)
    }

    private func exerciseNativeInkLasso(board: Bool) throws {
        let app = canvasApp(board: board)
        let prefix = board ? "whiteboard-" : "editor-"
        configure(board ? "ballpoint" : "brush", in: app, board: board)
        drawLine(y: 0.5, in: app, board: board)
        let baseline = try expectDrawing(in: app, board: board) { $0.count == 1 }
        let original = baseline.strokes[0]
        XCTAssertEqual(original.type, (board ? PKInk.InkType.monoline : .pen).rawValue)
        configure("lasso", in: app, board: board)
        try drawPath([CGPoint(x: 0.08, y: 0.35), CGPoint(x: 0.9, y: 0.35), CGPoint(x: 0.9, y: 0.65),
                      CGPoint(x: 0.08, y: 0.65), CGPoint(x: 0.08, y: 0.35)], in: app, board: board, duration: 1)
        XCTAssertFalse(app.images["canvas-mixed-selection"].exists, "Ink Lasso must use PencilKit's native selection")
        let selected = try evidence(in: app, board: board)
        try expectSamePath(selected.strokes[0], original)
        try drawPath([CGPoint(x: 0.475, y: 0.5), CGPoint(x: 0.6, y: 0.65)], in: app, board: board, duration: 0.6)
        let moved = try expectDrawing(in: app, board: board) {
            $0.count == 1 && hypot($0.strokes[0].first.x - original.first.x, $0.strokes[0].first.y - original.first.y) > 15
        }
        let shifted = moved.strokes[0]
        let dx = shifted.first.x - original.first.x, dy = shifted.first.y - original.first.y
        let oldPath = try XCTUnwrap(original.path), newPath = try XCTUnwrap(shifted.path)
        XCTAssertEqual(newPath.count, oldPath.count)
        for (new, old) in zip(newPath, oldPath) {
            XCTAssertEqual(new.x - old.x, dx, accuracy: 0.2)
            XCTAssertEqual(new.y - old.y, dy, accuracy: 0.2)
        }
        XCTAssertEqual(shifted.type, original.type)
        XCTAssertEqual(shifted.color, original.color)
        tap(prefix + "undo", in: app)
        let restored = try expectDrawing(in: app, board: board) {
            $0.count == 1 && abs($0.strokes[0].first.x - original.first.x) < 0.1
        }
        try expectSamePath(restored.strokes[0], original)
        tap(prefix + "redo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 && abs($0.strokes[0].first.x - shifted.first.x) < 0.1 }
        capture("Native Ink Lasso translates actual saved ink without a mixed-selection overlay", in: app)
        tap(prefix + "back", in: app); app.terminate()
        let reopened = canvasApp(board: board, keepLibrary: true)
        let saved = try expectDrawing(in: reopened, board: board) { $0.count == 1 }
        try expectSamePath(saved.strokes[0], shifted)
        tap(prefix + "undo", in: reopened)
        let savedUndo = try expectDrawing(in: reopened, board: board) {
            $0.count == 1 && abs($0.strokes[0].first.x - original.first.x) < 0.1
        }
        try expectSamePath(savedUndo.strokes[0], original)
    }

    func testStabilizationSliderSmoothsActualControlPointsPreservesEndpointsAndSaves() throws {
        let app = canvasApp()
        configure("ballpoint", in: app) { self.setStabilization(0, in: app) }
        func jitter(at y: CGFloat) -> [CGPoint] {
            (0...52).map { index in
                CGPoint(x: 0.12 + CGFloat(index) / 52 * 0.72,
                        y: y + (index.isMultiple(of: 2) ? 0.028 : -0.028))
            }
        }
        try drawPath(jitter(at: 0.3), in: app, duration: 1.3)
        let raw = try expectDrawing(in: app) { $0.count == 1 }
        configure("ballpoint", in: app) { self.setStabilization(1, in: app) }
        try drawPath(jitter(at: 0.65), in: app, duration: 1.3)
        let processed = try expectDrawing(in: app) { $0.count == 2 }
        let before = try XCTUnwrap(raw.strokes.first), after = try XCTUnwrap(processed.strokes.last)
        let originalRatio = try pathLengthRatio(of: before), smoothedRatio = try pathLengthRatio(of: after)
        XCTAssertGreaterThan(originalRatio, 1.03, "The real input must contain measurable alternating jitter")
        XCTAssertLessThan(smoothedRatio, originalRatio - 0.005,
                          "Moving the slider must reduce the saved path's excess length")
        XCTAssertEqual(after.first.x, before.first.x, accuracy: 3)
        XCTAssertEqual(after.last.x, before.last.x, accuracy: 3)
        XCTAssertEqual(after.last.y - after.first.y, before.last.y - before.first.y, accuracy: 3,
                       "Stabilization must retain the input endpoint displacement")
        XCTAssertEqual(after.type, before.type)
        XCTAssertEqual(after.color, before.color)
        capture("Actual saved paths before and after stabilization", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true)
        let saved = try expectDrawing(in: reopened) { $0.count == 2 }
        for (persisted, original) in zip(saved.strokes, processed.strokes) { try expectSamePath(persisted, original) }
        openTools(in: reopened)
        let slider = reopened.sliders["writing-stabilization"]
        reveal(slider, in: reopened)
        XCTAssertEqual(slider.value as? String, "100%", "The actual slider preference must reopen at its saved value")
        tap("writing-tools-done", in: reopened)
    }

    func testIndependentPencilEraserFilterProtectsSavedPencilOnly() throws {
        try exerciseIndependentEraserFilter(protecting: "pencil", type: .pencil)
    }

    func testIndependentHighlighterEraserFilterProtectsSavedHighlighterOnly() throws {
        try exerciseIndependentEraserFilter(protecting: "highlighter", type: .marker)
    }

    private func exerciseIndependentEraserFilter(protecting tool: String, type: PKInk.InkType) throws {
        let app = canvasApp(board: true)
        for (index, tool) in ["brush", "pencil", "highlighter"].enumerated() {
            configure(tool, in: app, board: true)
            drawLine(y: CGFloat(index + 1) / 4, in: app, board: true)
            _ = try expectDrawing(in: app, board: true) { $0.count == index + 1 }
        }
        let baseline = try evidence(in: app, board: true)
        let protected = try XCTUnwrap(baseline.strokes.first { $0.type == type.rawValue })
        configure("eraser", in: app, board: true) {
            self.picker("writing-eraser-style", choice: "Whole Stroke", in: app)
            self.toggle("writing-erase-pen", enabled: true, in: app)
            self.toggle("writing-erase-pencil", enabled: tool != "pencil", in: app)
            self.toggle("writing-erase-highlighter", enabled: tool != "highlighter", in: app)
            self.toggle("writing-eraser-return", enabled: false, in: app)
        }
        try drawPath([CGPoint(x: 0.5, y: 0.1), CGPoint(x: 0.5, y: 0.9)], in: app, board: true)
        let result = try expectDrawing(in: app, board: true) { $0.count == 1 && $0.strokes[0].type == type.rawValue }
        try expectSamePath(result.strokes[0], protected)
        tap("whiteboard-undo", in: app)
        let restored = try expectDrawing(in: app, board: true) { $0.count == 3 }
        for (a, b) in zip(restored.strokes, baseline.strokes) { try expectSamePath(a, b) }
        tap("whiteboard-redo", in: app)
        _ = try expectDrawing(in: app, board: true) { $0.count == 1 && $0.strokes[0].type == type.rawValue }
        capture("Only protected \(tool) survives the real eraser gesture", in: app)
        tap("whiteboard-back", in: app); app.terminate()
        let reopened = canvasApp(board: true, keepLibrary: true)
        let saved = try expectDrawing(in: reopened, board: true) { $0.count == 1 && $0.strokes[0].type == type.rawValue }
        try expectSamePath(saved.strokes[0], protected)
        tap("whiteboard-undo", in: reopened)
        _ = try expectDrawing(in: reopened, board: true) { $0.count == 3 }
    }

    func testInvalidHexKeepsCorrectionAvailableAndValidColorReachesActualInk() throws {
        let app = canvasApp()
        openTools(in: app)
        let field = app.textFields["writing-color-hex"]
        replaceVisibleField(field, with: "#GG0000", in: app)
        XCTAssertEqual(field.value as? String, "#GG0000")
        XCTAssertTrue(field.isEnabled)
        XCTAssertFalse(app.buttons["writing-color-apply"].isEnabled)
        XCTAssertFalse(app.buttons["writing-tools-done"].isEnabled)
        replaceVisibleField(field, with: "#F76CA0", in: app)
        XCTAssertTrue(app.buttons["writing-color-apply"].isEnabled)
        XCTAssertTrue(app.buttons["writing-tools-done"].isEnabled)
        reveal(app.buttons["writing-color-apply"], in: app); tap("writing-color-apply", in: app)
        tap("writing-tools-done", in: app); drawLine(y: 0.5, in: app)
        let drawing = try expectDrawing(in: app) { $0.count == 1 }
        XCTAssertEqual(drawing.strokes[0].color.uppercased(), "#F76CA0")
    }

    func testFountainBrushBallpointColorsWidthsAndSavedToolsOnNotes() throws {
        let app = canvasApp()
        let choices: [(String, PKInk.InkType, String, Double)] = [
            ("fountain", .fountainPen, "#F76CA0", 3), ("brush", .pen, "#4C3AD6", 3), ("ballpoint", .monoline, "#FFA678", 4),
        ]
        for (index, choice) in choices.enumerated() {
            configure(choice.0, color: choice.2, width: choice.3, in: app)
            drawLine(y: CGFloat(index + 1) / 4, in: app)
            let drawing = try expectDrawing(in: app) { $0.count == index + 1 }
            let stroke = try XCTUnwrap(drawing.strokes.last)
            XCTAssertEqual(stroke.type, choice.1.rawValue)
            XCTAssertEqual(stroke.color.uppercased(), choice.2)
            XCTAssertGreaterThan(stroke.widthMax, 0)
            XCTAssertLessThanOrEqual(stroke.widthMax, choice.3 * 8)
            XCTAssertGreaterThan(stroke.last.x - stroke.first.x, 60)
        }
        capture("Actual fountain brush and ballpoint ink in their chosen colors", in: app)
        let before = try evidence(in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true)
        let saved = try expectDrawing(in: reopened) { $0.count == 3 }
        XCTAssertEqual(saved.strokes.map(\.type), before.strokes.map(\.type))
        XCTAssertEqual(saved.strokes.map(\.color), before.strokes.map(\.color))
        openTools(in: reopened)
        XCTAssertEqual(reopened.buttons["writing-tool-ballpoint"].value as? String, "Selected")
        tap("writing-tools-done", in: reopened)
    }

    func testPencilAndStraightHighlighterDrawAndPersistOnWhiteboards() throws {
        let app = canvasApp(board: true)
        configure("pencil", color: "#2E7650", width: 3, in: app, board: true)
        drawLine(y: 0.3, in: app, board: true)
        let pencil = try expectDrawing(in: app, board: true) { $0.count == 1 }
        XCTAssertEqual(pencil.strokes.first?.type, PKInk.InkType.pencil.rawValue)
        XCTAssertEqual(pencil.strokes.first?.color.uppercased(), "#2E7650")
        configure("highlighter", color: "#FFC428", width: 18, in: app, board: true) {
            self.toggle("writing-straight-highlighter", enabled: true, in: app)
        }
        try drawPath([CGPoint(x: 0.15, y: 0.55), CGPoint(x: 0.35, y: 0.62), CGPoint(x: 0.55, y: 0.5), CGPoint(x: 0.8, y: 0.57)], in: app, board: true)
        let actual = try expectDrawing(in: app, board: true) { $0.count == 2 && $0.strokes.last?.pointCount == 2 }
        let highlight = try XCTUnwrap(actual.strokes.last)
        XCTAssertEqual(highlight.type, PKInk.InkType.marker.rawValue)
        XCTAssertEqual(highlight.color.uppercased(), "#FFC428")
        XCTAssertGreaterThan(highlight.widthMax, pencil.strokes[0].widthMax)
        capture("A curved gesture becomes a straight highlighter stroke on the actual board", in: app)
        tap("whiteboard-back", in: app); app.terminate()
        let reopened = canvasApp(board: true, keepLibrary: true)
        let saved = try expectDrawing(in: reopened, board: true) { $0.count == 2 }
        XCTAssertEqual(saved.strokes.map(\.type), actual.strokes.map(\.type))
        XCTAssertEqual(saved.strokes.last?.pointCount, 2)
    }

    func testSolidDashDotPatternsProduceSavedInkGeometry() throws {
        let app = canvasApp()
        configure("ballpoint", color: "#4C3AD6", width: 3, in: app)
        drawLine(y: 0.2, in: app)
        _ = try expectDrawing(in: app) { $0.count == 1 }
        configure("ballpoint", in: app) { self.picker("writing-line-style", choice: "Dashed", in: app) }
        drawLine(y: 0.5, in: app)
        let dashed = try expectDrawing(in: app) { $0.count > 4 }
        XCTAssertTrue(dashed.strokes.dropFirst().allSatisfy { abs($0.last.x - $0.first.x) <= 12.2 })
        // A second native touch must start from the processed fragments, without
        // a settings sheet/responder change concealing stale PencilKit input.
        drawLine(y: 0.65, in: app)
        let repeated = try expectDrawing(in: app) { $0.count > dashed.count + 3 }
        for index in dashed.strokes.indices { try expectSamePath(repeated.strokes[index], dashed.strokes[index]) }
        XCTAssertTrue(repeated.strokes.dropFirst(dashed.count).allSatisfy { abs($0.last.x - $0.first.x) <= 12.2 })
        tap("editor-undo", in: app)
        let undoDash = try expectDrawing(in: app) { $0.count == dashed.count }
        for index in dashed.strokes.indices { try expectSamePath(undoDash.strokes[index], dashed.strokes[index]) }
        tap("editor-redo", in: app)
        let redoDash = try expectDrawing(in: app) { $0.count == repeated.count }
        for index in repeated.strokes.indices { try expectSamePath(redoDash.strokes[index], repeated.strokes[index]) }
        configure("ballpoint", in: app) { self.picker("writing-line-style", choice: "Dotted", in: app) }
        drawLine(y: 0.8, in: app)
        let dotted = try expectDrawing(in: app) { $0.count > repeated.count + 3 }
        XCTAssertTrue(dotted.strokes.dropFirst(repeated.count).allSatisfy { abs($0.last.x - $0.first.x) <= 1.2 })
        XCTAssertTrue(dotted.strokes.allSatisfy { $0.type == PKInk.InkType.monoline.rawValue && $0.color.uppercased() == "#4C3AD6" })
        capture("Solid dashed and dotted ink use actual saved stroke fragments", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true)
        let saved = try expectDrawing(in: reopened) { $0.count == dotted.count }
        XCTAssertEqual(saved.strokes.map(\.pointCount), dotted.strokes.map(\.pointCount))
    }

    func testPrecisionStandardAndWholeStrokeErasersCommitAndUndo() throws {
        let app = canvasApp()
        configure("brush", in: app); drawLine(y: 0.5, in: app)
        _ = try expectDrawing(in: app) { $0.count == 1 }
        for style in ["Precision", "Standard"] {
            configure("eraser", in: app) { self.picker("writing-eraser-style", choice: style, in: app) }
            try drawPath([CGPoint(x: 0.5, y: 0.35), CGPoint(x: 0.5, y: 0.65)], in: app)
            let erased = try expectDrawing(in: app) { $0.count > 0 && ($0.count != 1 || $0.strokes.contains(where: \.hasMask)) }
            XCTAssertTrue(erased.strokes.allSatisfy { $0.type == PKInk.InkType.pen.rawValue })
            capture("\(style) eraser changes visible ink without deleting the full line", in: app)
            tap("editor-undo", in: app)
            _ = try expectDrawing(in: app) { $0.count == 1 && !$0.strokes[0].hasMask }
        }
        configure("eraser", in: app) { self.picker("writing-eraser-style", choice: "Whole Stroke", in: app) }
        try drawPath([CGPoint(x: 0.5, y: 0.35), CGPoint(x: 0.5, y: 0.65)], in: app)
        _ = try expectDrawing(in: app) { $0.count == 0 }
        tap("editor-undo", in: app)
        _ = try expectDrawing(in: app) { $0.count == 1 && !$0.strokes[0].hasMask }
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true)
        _ = try expectDrawing(in: reopened) { $0.count == 1 && !$0.strokes[0].hasMask }
    }

    func testIndependentEraserFiltersAndAutomaticReturnProtectActualInk() throws {
        let app = canvasApp(board: true)
        for (index, tool) in ["brush", "pencil", "highlighter"].enumerated() {
            configure(tool, in: app, board: true)
            drawLine(y: CGFloat(index + 1) / 4, in: app, board: true)
            _ = try expectDrawing(in: app, board: true) { $0.count == index + 1 }
        }
        let pen = try evidence(in: app, board: true).strokes[0]
        configure("brush", in: app, board: true)
        configure("eraser", in: app, board: true) {
            self.picker("writing-eraser-style", choice: "Whole Stroke", in: app)
            self.toggle("writing-erase-pen", enabled: false, in: app)
            self.toggle("writing-erase-pencil", enabled: true, in: app)
            self.toggle("writing-erase-highlighter", enabled: true, in: app)
            self.toggle("writing-eraser-return", enabled: true, in: app)
        }
        try drawPath([CGPoint(x: 0.5, y: 0.1), CGPoint(x: 0.5, y: 0.9)], in: app, board: true)
        let preserved = try expectDrawing(in: app, board: true) { $0.count == 1 && $0.strokes[0].type == PKInk.InkType.pen.rawValue }
        XCTAssertEqual(preserved.strokes[0].first.x, pen.first.x, accuracy: 0.1)
        XCTAssertEqual(preserved.strokes[0].last.y, pen.last.y, accuracy: 0.1)
        drawLine(y: 0.6, in: app, board: true)
        let returned = try expectDrawing(in: app, board: true) { $0.count == 2 }
        XCTAssertTrue(returned.strokes.allSatisfy { $0.type == PKInk.InkType.pen.rawValue })
        capture("Protected pen survives erasing pencil and highlighter; the next stroke uses the previous brush", in: app)
    }

    func testDenseScratchErasesWhileOrdinaryWritingIsSaved() throws {
        try exerciseDenseScratch(board: false)
    }

    func testDenseScratchOnBoardErasesWhileOrdinaryWritingIsSaved() throws {
        try exerciseDenseScratch(board: true)
    }

    private func exerciseDenseScratch(board: Bool) throws {
        let app = canvasApp(board: board)
        let prefix = board ? "whiteboard-" : "editor-"
        configure("brush", in: app, board: board) { self.toggle("writing-scratch-erase", enabled: true, in: app) }
        drawLine(y: 0.5, in: app, board: board)
        let original = try expectDrawing(in: app, board: board) { $0.count == 1 }
        let scratch = (0..<16).map { index in CGPoint(x: index.isMultiple(of: 2) ? 0.15 : 0.8, y: 0.44 + CGFloat(index) * 0.008) }
        try drawPath(scratch, in: app, board: board, duration: 2)
        _ = try expectDrawing(in: app, board: board) { $0.count == 0 }
        tap(prefix + "undo", in: app)
        let restored = try expectDrawing(in: app, board: board) { $0.count == 1 }
        try expectSamePath(restored.strokes[0], original.strokes[0])
        try drawPath([CGPoint(x: 0.2, y: 0.7), CGPoint(x: 0.35, y: 0.63), CGPoint(x: 0.45, y: 0.77), CGPoint(x: 0.6, y: 0.67)], in: app, board: board)
        let ordinary = try expectDrawing(in: app, board: board) { $0.count == 2 }
        try expectSamePath(ordinary.strokes[0], original.strokes[0])
        XCTAssertGreaterThan(ordinary.strokes[1].bounds.height, 20)
        XCTAssertGreaterThan(ordinary.strokes[1].first.y, original.strokes[0].first.y + 30)
        tap(prefix + "undo", in: app)
        let undone = try expectDrawing(in: app, board: board) { $0.count == 1 }
        try expectSamePath(undone.strokes[0], original.strokes[0])
        tap(prefix + "redo", in: app)
        let redone = try expectDrawing(in: app, board: board) { $0.count == 2 }
        for index in 0..<2 { try expectSamePath(redone.strokes[index], ordinary.strokes[index]) }
        capture("Ordinary curved writing remains ink while deliberate dense scribble erases", in: app)
        tap(prefix + "back", in: app); app.terminate()
        let reopened = canvasApp(board: board, keepLibrary: true)
        let saved = try expectDrawing(in: reopened, board: board) { $0.count == 2 }
        for index in 0..<2 { try expectSamePath(saved.strokes[index], ordinary.strokes[index]) }
    }

    func testNativeRulerConstrainsAnActualNearEdgeCurve() throws {
        try exerciseNativeRuler(board: false)
    }

    func testNativeWhiteboardRulerConstrainsAnActualNearEdgeCurve() throws {
        try exerciseNativeRuler(board: true)
    }

    private func exerciseNativeRuler(board: Bool) throws {
        let app = canvasApp(board: board, extraArguments: ["-captureTextDoneEvents"])
        let prefix = board ? "whiteboard-" : "editor-"
        configure("ballpoint", in: app, board: board) { self.toggle("writing-ruler", enabled: false, in: app) }
        let window = interactionWindow(in: app)
        let region = writingRect(in: app, board: board)
        let before = window.screenshot()
        configure("ballpoint", in: app, board: board) { self.toggle("writing-ruler", enabled: true, in: app) }
        XCTAssertEqual(writingRect(in: app, board: board), region, "Measure the ruler in the same completed canvas viewport")
        let after = window.screenshot()
        let rulerScreenFrame = window.frame
        XCTContext.runActivity(named: "Capture the actual visible native ruler") { activity in
            let geometry = XCTAttachment(string: "Native ruler screenshot window \(rulerScreenFrame); actual writing region \(region)")
            geometry.name = "Exact native ruler window and writing region"
            geometry.lifetime = .keepAlways
            activity.add(geometry)
            for (name, screenshot) in [("Same native canvas with ruler off", before), ("Same native canvas with ruler on", after)] {
                let attachment = XCTAttachment(screenshot: screenshot)
                attachment.name = name; attachment.lifetime = .keepAlways; activity.add(attachment)
            }
        }
        let ruler = try NativeRulerPixelEvidence.measure(before: before.image, after: after.image, screenFrame: rulerScreenFrame, region: region)
        XCTContext.runActivity(named: "Measure the actual visible native ruler") { activity in
            let geometry = XCTAttachment(string: ruler.description)
            geometry.name = "Measured native ruler edge and curved input"; geometry.lifetime = .keepAlways; activity.add(geometry)
        }
        configure("ballpoint", in: app, board: board) { self.toggle("writing-ruler", enabled: false, in: app) }
        XCTAssertEqual(writingRect(in: app, board: board), region)
        try NativeDrawingGesture.draw(points: ruler.points, duration: 1)
        let unconstrained = try expectDrawing(in: app, board: board) { $0.count == 1 }
        let offDeviation = try NativeRulerPixelEvidence.maximumDeviation(of: unconstrained.strokes[0])
        XCTAssertGreaterThan(offDeviation, 3, "The real ruler-off input must remain curved rather than already being a straight line")
        capture("Measured near-edge input remains curved with the native ruler off", in: app)
        tap(prefix + "undo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 0 }
        configure("ballpoint", in: app, board: board) { self.toggle("writing-ruler", enabled: true, in: app) }
        XCTAssertEqual(writingRect(in: app, board: board), region)
        let reactivated = try NativeRulerPixelEvidence.measure(before: before.image, after: window.screenshot().image,
                                                               screenFrame: window.frame, region: region, edge: ruler.edge)
        XCTContext.runActivity(named: "Compare the same observed ruler edge after reactivation") { activity in
            let comparison = XCTAttachment(string: "Initial: \(ruler.description)\nReactivated: \(reactivated.description)")
            comparison.name = "Same native ruler edge and angle after reactivation"
            comparison.lifetime = .keepAlways; activity.add(comparison)
        }
        for (original, current) in zip(ruler.points, reactivated.points) {
            XCTAssertEqual(current.x, original.x, accuracy: 2, "The same input must still lie beside the actual ruler edge")
            XCTAssertEqual(current.y, original.y, accuracy: 2)
        }
        try NativeDrawingGesture.draw(points: ruler.points, duration: 1)
        let drawing = try expectDrawing(in: app, board: board) { $0.count == 1 }
        let stroke = try XCTUnwrap(drawing.strokes.first)
        let onDeviation = try NativeRulerPixelEvidence.maximumDeviation(of: stroke)
        XCTContext.runActivity(named: "Compare actual ruler-off and ruler-on stroke geometry") { activity in
            let comparison = XCTAttachment(string: "Maximum orthogonal saved-point deviation: ruler off \(offDeviation) pt; ruler on \(onDeviation) pt")
            comparison.name = "Actual paired ruler stroke measurements"; comparison.lifetime = .keepAlways; activity.add(comparison)
        }
        XCTAssertLessThan(onDeviation, 1.5, "The identical curved input must become straight beside the observed ruler, regardless of its angle")
        XCTAssertLessThan(onDeviation, offDeviation / 2, "The native ruler must materially constrain the actual saved points")
        capture("Native ruler constrains actual ink geometry", in: app)
        tap(prefix + "back", in: app)
        app.terminate()
        let reopened = canvasApp(board: board, keepLibrary: true)
        let saved = try expectDrawing(in: reopened, board: board) { $0.count == 1 }
        try expectSamePath(saved.strokes[0], stroke)
        openTools(in: reopened, board: board)
        let rulerSwitch = reopened.switches["writing-ruler"]
        reveal(rulerSwitch, in: reopened)
        XCTAssertEqual(rulerSwitch.value as? String, "1", "The real ruler setting must remain enabled after process restart")
        tap("writing-tools-done", in: reopened)
        XCTAssertTrue(reopened.buttons["writing-tools-done"].waitForNonExistence(timeout: 5))
        capture("Restart preserves the exact ruled stroke and enabled native ruler", in: reopened)
    }

    func testFavoritesSaveReorderDeleteAndReopenTheirRealPreset() throws {
        let app = canvasApp()
        configure("ballpoint", color: "#FFA678", width: 4, in: app)
        openTools(in: app)
        reveal(app.buttons["writing-preset-save"], in: app)
        let presets = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", "writing-preset-", "writing-preset-save"))
        let original = presets.allElementsBoundByIndex.map(\.identifier)
        XCTAssertFalse(original.isEmpty, "Read the actual existing favorite rows before adding one")
        reveal(app.buttons["writing-preset-save"], in: app); tap("writing-preset-save", in: app)
        XCTAssertEqual(presets.count, original.count + 1)
        let addedID = try XCTUnwrap(presets.allElementsBoundByIndex.map(\.identifier).first { !original.contains($0) })
        tap("writing-presets-edit", in: app)
        let added = app.buttons[addedID]
        let first = app.buttons[original[0]]
        reveal(added, in: app)
        let cell = app.cells.containing(.button, identifier: addedID).firstMatch
        let reorder = cell.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder")).firstMatch
        XCTAssertTrue(reorder.exists && reorder.isHittable)
        reorder.press(forDuration: 0.2, thenDragTo: first, withVelocity: 100, thenHoldForDuration: 0.2)
        XCTAssertEqual(presets.element(boundBy: 0).identifier, addedID)
        tap("writing-presets-edit", in: app)
        tap("writing-tools-done", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = canvasApp(keepLibrary: true)
        openTools(in: reopened)
        reveal(reopened.buttons["writing-preset-save"], in: reopened)
        let savedPresets = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", "writing-preset-", "writing-preset-save"))
        XCTAssertEqual(Set(savedPresets.allElementsBoundByIndex.map(\.identifier)), Set(original + [addedID]))
        XCTAssertEqual(savedPresets.element(boundBy: 0).identifier, addedID)
        reveal(reopened.buttons[addedID], in: reopened); tap(addedID, in: reopened)
        reveal(reopened.buttons["writing-tool-ballpoint"], in: reopened, identifier: "writing-tool-ballpoint")
        XCTAssertEqual(reopened.buttons["writing-tool-ballpoint"].value as? String, "Selected")
        tap("writing-tools-done", in: reopened); drawLine(y: 0.5, in: reopened)
        let actual = try expectDrawing(in: reopened) { $0.count == 1 }
        XCTAssertEqual(actual.strokes[0].type, PKInk.InkType.monoline.rawValue)
        XCTAssertEqual(actual.strokes[0].color.uppercased(), "#FFA678")
        openTools(in: reopened); reveal(reopened.buttons[addedID], in: reopened)
        reopened.buttons[addedID].swipeLeft(); tap("Delete", in: reopened)
        XCTAssertTrue(reopened.buttons[addedID].waitForNonExistence(timeout: 5))
        tap("writing-tools-done", in: reopened)
        tap("editor-back", in: reopened); reopened.terminate()
        let afterDelete = canvasApp(keepLibrary: true)
        openTools(in: afterDelete)
        reveal(afterDelete.buttons["writing-preset-save"], in: afterDelete)
        let remaining = afterDelete.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND identifier != %@", "writing-preset-", "writing-preset-save"))
        XCTAssertEqual(Set(remaining.allElementsBoundByIndex.map(\.identifier)), Set(original))
        XCTAssertFalse(afterDelete.buttons[addedID].exists)
        tap("writing-tools-done", in: afterDelete)
    }

    func testLaserAndZoomWritingUseExistingNoteInkAndSavedCoordinates() throws { try presentationAndZoom(board: false) }
    func testLaserAndZoomWritingUseExistingBoardInkAndSavedCoordinates() throws { try presentationAndZoom(board: true) }

    func testClearNotePageConfirmsCancelsUndoesAndSavesActualContent() throws { try clearContent(board: false) }
    func testClearVisibleWhiteboardConfirmsCancelsUndoesAndSavesActualContent() throws { try clearContent(board: true) }

    func testFailedWhiteboardObjectSaveShowsErrorWithoutPhantomContentOrUndoAfterRestart() throws {
        let app = canvasApp(board: true, extraArguments: ["-uiTestingBlockWhiteboardObjects"])
        let baseline = try evidence(in: app, board: true)
        XCTAssertEqual(baseline.count, 0)
        XCTAssertFalse(app.buttons["whiteboard-undo"].isEnabled)
        tap("whiteboard-insert", in: app); tap("whiteboard-insert-tape", in: app); tap("tape-picker-add", in: app)
        let alert = app.alerts["Couldn't Save Whiteboard"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "The real blocked journal write must be surfaced")
        capture("Failed actual tape insertion reports storage error", in: app)
        alert.buttons["OK"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tape-")).firstMatch.exists)
        XCTAssertFalse(app.buttons["whiteboard-undo"].isEnabled)
        XCTAssertFalse(app.buttons["whiteboard-redo"].isEnabled)
        XCTAssertEqual(try evidence(in: app, board: true).count, baseline.count)
        tap("whiteboard-back", in: app); app.terminate()
        let reopened = canvasApp(board: true, keepLibrary: true)
        XCTAssertEqual(try evidence(in: reopened, board: true).count, 0)
        XCTAssertFalse(reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tape-")).firstMatch.exists)
        XCTAssertFalse(reopened.buttons["whiteboard-undo"].isEnabled)
        XCTAssertFalse(reopened.buttons["whiteboard-redo"].isEnabled)
    }

    private func clearContent(board: Bool) throws {
        let app = canvasApp(board: board)
        let prefix = board ? "whiteboard-" : "editor-"
        let value = "Clear must preserve undo for this text"
        if board {
            tap("whiteboard-mode-text", in: app)
            let rect = writingRect(in: app, board: true)
            let window = interactionWindow(in: app)
            window.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: rect.midX - window.frame.minX,
                                     dy: rect.minY + rect.height * 0.65 - window.frame.minY)).tap()
            let text = app.textViews["note-text-editor"].firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 5)); text.typeText(value); finishTyping(in: app)
        } else { enterText(value, in: app) }
        configure("brush", in: app, board: board); drawLine(y: 0.3, in: app, board: board)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 }
        openTools(in: app, board: board)
        reveal(app.buttons["writing-clear-page"], in: app); tap("writing-clear-page", in: app)
        tap("Cancel", in: app)
        XCTAssertTrue(app.buttons["writing-tools-done"].exists)
        tap("writing-tools-done", in: app)
        XCTAssertEqual(try evidence(in: app, board: board).count, 1)
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, value)
        openTools(in: app, board: board)
        reveal(app.buttons["writing-clear-page"], in: app); tap("writing-clear-page", in: app)
        tap("writing-clear-confirm", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 0 }
        XCTAssertTrue(app.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
        tap(prefix + "undo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 1 }
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, value)
        tap(prefix + "redo", in: app)
        _ = try expectDrawing(in: app, board: board) { $0.count == 0 }
        XCTAssertTrue(app.textViews["note-text-editor"].firstMatch.waitForNonExistence(timeout: 5))
        tap(prefix + "back", in: app); app.terminate()
        let reopened = canvasApp(board: board, keepLibrary: true)
        _ = try expectDrawing(in: reopened, board: board) { $0.count == 0 }
        XCTAssertFalse(reopened.textViews["note-text-editor"].firstMatch.exists)
        tap(prefix + "undo", in: reopened)
        _ = try expectDrawing(in: reopened, board: board) { $0.count == 1 }
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, value)
        capture("Saved clear has one undo that restores actual ink and typed text", in: reopened)
    }

    private func presentationAndZoom(board: Bool) throws {
        let app = canvasApp(board: board)
        let prefix = board ? "whiteboard-" : "editor-"
        configure("brush", in: app, board: board); drawLine(y: 0.45, in: app, board: board)
        let baseline = try expectDrawing(in: app, board: board) { $0.count == 1 }
        let undoEnabled = app.buttons[prefix + "undo"].isEnabled
        writingMenu("laser", in: app, board: board)
        let laser = app.descendants(matching: .any)["canvas-laser-pointer"].firstMatch
        XCTAssertTrue(laser.waitForExistence(timeout: 5))
        let activeTitle = app.staticTexts[prefix + "mode-active-tool"]
        XCTAssertTrue(activeTitle.waitForExistence(timeout: 5)); XCTAssertEqual(activeTitle.label, "Laser Pointer")
        XCTAssertFalse(app.buttons[prefix + "mode-view"].isSelected)
        checkControls([prefix + "mode-finish-tool"], in: app)
        try drawPath([CGPoint(x: 0.2, y: 0.4), CGPoint(x: 0.4, y: 0.6), CGPoint(x: 0.7, y: 0.35)], in: app, board: board)
        let generatedPattern = try NSRegularExpression(pattern: "([0-9]+) generated points")
        let generatedValue = laser.value as? String ?? ""
        let generatedMatch = generatedPattern.firstMatch(in: generatedValue, range: NSRange(location: 0, length: generatedValue.utf16.count))
        let generatedCount = generatedMatch.flatMap { Int((generatedValue as NSString).substring(with: $0.range(at: 1))) } ?? 0
        XCTAssertGreaterThan(generatedCount, 0, "The real drag must reach the transient pointer")
        let afterLaser = try evidence(in: app, board: board)
        XCTAssertEqual(afterLaser.count, baseline.count)
        XCTAssertEqual(afterLaser.strokes[0].first.x, baseline.strokes[0].first.x, accuracy: 0.01)
        XCTAssertEqual(app.buttons[prefix + "undo"].isEnabled, undoEnabled)
        tap(prefix + "mode-finish-tool", in: app)
        XCTAssertTrue(laser.waitForNonExistence(timeout: 5))
        XCTAssertTrue(activeTitle.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons[prefix + "mode-view"].isSelected)

        writingMenu("zoom-writing", in: app, board: board)
        let overview = app.descendants(matching: .any)["zoom-writing-overview"].firstMatch
        XCTAssertTrue(overview.waitForExistence(timeout: 5))
        XCTAssertTrue(activeTitle.waitForExistence(timeout: 5)); XCTAssertEqual(activeTitle.label, "Zoom Writing")
        XCTAssertFalse(app.buttons[prefix + "mode-pen"].isSelected)
        checkControls([prefix + "mode-finish-tool"], in: app)
        let zoomed = try evidence(in: app, board: board)
        XCTAssertGreaterThan(zoomed.zoom, baseline.zoom)
        let originalWidth = try writingRegionWidth(overview)
        XCTAssertTrue(interactionWindow(in: app).frame.contains(overview.frame), "The real overview must stay inside the visible panel")
        overview.pinch(withScale: 1.4, velocity: 1)
        let resized = try expectDrawing(in: app, board: board) { $0.count == baseline.count && $0.zoom > zoomed.zoom * 1.1 }
        XCTAssertLessThan(try writingRegionWidth(overview), originalWidth * 0.9,
                          "Pinching the actual overview must narrow the document region and magnify the original canvas")
        try expectSamePath(resized.strokes[0], baseline.strokes[0])
        let region = overview.value as? String ?? ""
        toggle("zoom-writing-auto-advance", enabled: false, in: app)
        drawLine(y: 0.45, in: app, board: board)
        _ = try expectDrawing(in: app, board: board) { $0.count == 2 }
        XCTAssertEqual(overview.value as? String, region, "Drawing must not advance when Auto is disabled")
        tap("zoom-writing-line-height", in: app); tap("32 pt", in: app)
        XCTAssertEqual(app.buttons["zoom-writing-line-height"].label, "Line 32 pt")
        tap("zoom-writing-next-line", in: app)
        let nextLine = overview.value as? String ?? ""
        XCTAssertNotEqual(nextLine, region)
        XCTAssertEqual(try writingRegionY(overview) - writingRegionY(region), 32)
        overview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.1,
            thenDragTo: overview.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.62)), withVelocity: 100, thenHoldForDuration: 0.1)
        XCTAssertNotEqual(overview.value as? String, nextLine, "Dragging the overview must move the writing region")
        toggle("zoom-writing-auto-advance", enabled: true, in: app)
        let beforeAdvance = overview.value as? String ?? ""
        try drawPath([CGPoint(x: 0.15, y: 0.55), CGPoint(x: 0.95, y: 0.55)], in: app, board: board)
        _ = try expectDrawing(in: app, board: board) { $0.count == 3 }
        XCTAssertNotEqual(overview.value as? String, beforeAdvance, "A stroke at the right edge must advance the same canvas")
        toggle("zoom-writing-auto-advance", enabled: false, in: app)
        capture("Zoom writing uses the original ink canvas and movable writing region", in: app)
        tap(prefix + "mode-finish-tool", in: app)
        XCTAssertTrue(overview.waitForNonExistence(timeout: 5))
        XCTAssertTrue(activeTitle.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons[prefix + "mode-view"].isSelected)
        let closed = try evidence(in: app, board: board)
        XCTAssertEqual(closed.zoom, baseline.zoom, accuracy: 0.01)
        XCTAssertEqual(closed.count, 3)
        tap(prefix + "back", in: app); app.terminate()
        let reopened = canvasApp(board: board, keepLibrary: true)
        let persisted = try expectDrawing(in: reopened, board: board) { $0.count == 3 }
        for (saved, original) in zip(persisted.strokes, closed.strokes) { try expectSamePath(saved, original) }
        writingMenu("zoom-writing", in: reopened, board: board)
        XCTAssertEqual(reopened.buttons["zoom-writing-line-height"].label, "Line 32 pt")
        let restoredOverview = reopened.descendants(matching: .any)["zoom-writing-overview"].firstMatch
        let restoredY = try writingRegionY(restoredOverview)
        tap("zoom-writing-next-line", in: reopened)
        XCTAssertEqual(try writingRegionY(restoredOverview) - restoredY, 32)
        XCTAssertEqual(reopened.switches["zoom-writing-auto-advance"].value as? String, "0")
        toggle("zoom-writing-auto-advance", enabled: true, in: reopened)
        tap("zoom-writing-close", in: reopened)
    }

    private func writingRegionY(_ overview: XCUIElement) throws -> Int {
        try writingRegionY(overview.value as? String ?? "")
    }

    private func writingRegionY(_ value: String) throws -> Int {
        let expression = try NSRegularExpression(pattern: "y ([0-9]+)")
        let match = try XCTUnwrap(expression.firstMatch(in: value, range: NSRange(location: 0, length: value.utf16.count)))
        return try XCTUnwrap(Int((value as NSString).substring(with: match.range(at: 1))))
    }
}
