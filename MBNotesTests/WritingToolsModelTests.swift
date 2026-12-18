import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor
@Suite struct WritingToolsModelTests {
    private func settings() -> (WritingToolSettings, UserDefaults, String) {
        let name = "WritingToolsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (WritingToolSettings(defaults: defaults), defaults, name)
    }

    private func stroke(_ type: PKInk.InkType = .pen, points: [CGPoint] = [CGPoint(x: 20, y: 100), CGPoint(x: 200, y: 100)],
                        color: UIColor = .black, width: CGFloat = 3, time: TimeInterval = 1_700_000_000) -> PKStroke {
        let controls = points.enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.02, size: CGSize(width: width, height: width), opacity: 1,
                          force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(type, color: color), path: PKStrokePath(controlPoints: controls, creationDate: Date(timeIntervalSince1970: time)))
    }

    @Test(arguments: [WritingTool.fountain, .ballpoint, .brush, .pencil, .highlighter])
    func actualDrawingSerializationPreservesEveryNativeInkTypeColorAndPath(tool: WritingTool) throws {
        let type = try #require(tool.inkType)
        let color = UIColor(red: 0.24, green: 0.52, blue: 0.81, alpha: 1)
        let points = [CGPoint(x: 20, y: 100), CGPoint(x: 60, y: 125), CGPoint(x: 100, y: 88), CGPoint(x: 160, y: 110)]
        let source = stroke(type, points: points, color: color, width: 4.5)
        let original = PKDrawing(strokes: [source])
        let constructed = try #require(original.strokes.first)
        let bytes = try InkDrawingArchive.data(for: original)
        let restored = try InkDrawingArchive.drawing(from: bytes)
        let restoredStroke = try #require(restored.strokes.first)
        print("Ink archive requested=\(type.rawValue) constructed=\(constructed.ink.inkType.rawValue) restored=\(restoredStroke.ink.inkType.rawValue) bytes=\(bytes.count)")
        #expect(constructed.ink.inkType == type, "The requested ink type must survive native drawing construction")
        #expect(restored.strokes.count == 1)
        #expect(restoredStroke.ink.inkType == type, "The app's archive must preserve the chosen ink type")
        expectSameColor(restoredStroke.ink.color, color)
        #expect(restoredStroke.transform == source.transform)
        #expect(restoredStroke.path.count == source.path.count)
        #expect(restoredStroke.path.creationDate == source.path.creationDate)
        for index in 0..<min(restoredStroke.path.count, source.path.count) {
            let before = source.path[index], after = restoredStroke.path[index]
            #expect(after.location == before.location)
            #expect(after.size == before.size)
            #expect(abs(after.timeOffset - before.timeOffset) < 0.00001)
            #expect(abs(after.force - before.force) < 0.00001)
            #expect(abs(after.opacity - before.opacity) < 0.00001)
        }
    }

    @Test(arguments: [WritingTool.fountain, .ballpoint, .brush, .pencil, .highlighter])
    func savedToolProducesItsActualInkColorAndWidth(tool: WritingTool) throws {
        let (settings, defaults, name) = settings()
        defer { defaults.removePersistentDomain(forName: name) }
        settings.select(tool)
        settings.selectedColor = "#F76CA0"
        settings.selectedWidth = tool == .highlighter ? 19.5 : 4.5
        let native = try #require(settings.tool as? PKInkingTool)
        #expect(native.inkType == tool.inkType)
        #expect(abs(native.width - settings.selectedWidth) < 0.001)
        expectSameColor(native.color, UIColor(cgColor: try #require(ColorSpec.hex("#F76CA0"))))
        let restored = WritingToolSettings(defaults: defaults)
        #expect(restored.configuration == settings.configuration)
        #expect(restored.configuration.tool == tool)
        #expect(restored.selectedWidth == settings.selectedWidth)
        #expect(restored.selectedColor == "#F76CA0")
    }

    @Test(arguments: ["precision", "standard", "stroke"])
    func eraserStyleAndIndependentWidthsMapToNativeTool(style: String) throws {
        let (settings, defaults, name) = settings()
        defer { defaults.removePersistentDomain(forName: name) }
        settings.select(.fountain); settings.selectedWidth = 2.5
        settings.select(.highlighter); settings.selectedWidth = 20
        settings.select(.eraser); settings.selectedWidth = 25
        settings.configuration.eraserStyle = style
        let eraser = try #require(settings.tool as? PKEraserTool)
        let expected: PKEraserTool.EraserType = style == "precision" ? .fixedWidthBitmap : style == "standard" ? .bitmap : .vector
        #expect(eraser.eraserType == expected)
        let expectedWidth = style == "precision" ? 25.0 : PKEraserTool(expected).width
        #expect(abs(eraser.width - expectedWidth) < 0.001,
            "Only fixed-width precision erasing uses the app's configured width; other modes keep Apple's native semantics")
        settings.select(.fountain); #expect(settings.selectedWidth == 2.5)
        settings.select(.highlighter); #expect(settings.selectedWidth == 20)
    }

    @Test(arguments: [WritingTool.eraser, .lasso])
    func sampledColorLeavesNonInkingToolsAndPersistsAnActualPen(tool: WritingTool) throws {
        let (settings, defaults, name) = settings()
        defer { defaults.removePersistentDomain(forName: name) }
        settings.select(.ballpoint)
        settings.select(.eraser)
        settings.select(tool)
        let before = settings.configuration
        settings.applySampledColor("invalid")
        #expect(settings.configuration == before)
        settings.applySampledColor("#FF0000")
        let native = try #require(settings.tool as? PKInkingTool)
        #expect(native.inkType == .monoline)
        expectSameColor(native.color, .red)
        #expect(WritingToolSettings(defaults: defaults).configuration == settings.configuration)
        settings.configuration.previousTool = .lasso
        settings.select(.lasso)
        settings.applySampledColor("#00FF00")
        #expect((settings.tool as? PKInkingTool)?.inkType == .pen)
        #expect(settings.selectedColor == "#00FF00")
    }

    @Test func invalidColorsAndWidthsDoNotCorruptSavedConfiguration() {
        let (settings, defaults, name) = settings()
        defer { defaults.removePersistentDomain(forName: name) }
        let original = settings.selectedColor
        settings.selectedColor = "not a color"
        #expect(settings.selectedColor == original)
        settings.selectedWidth = .nan; #expect(settings.selectedWidth == 3)
        settings.selectedWidth = -100; #expect(settings.selectedWidth == 0.5)
        settings.selectedWidth = 1000; #expect(settings.selectedWidth == 60)
        let revision = settings.revision
        settings.selectedWidth = 60
        #expect(settings.revision == revision)
    }

    @Test func nativePickerAdoptionAndAutoReturnRetainThePreviousPen() throws {
        let (settings, defaults, name) = settings()
        defer { defaults.removePersistentDomain(forName: name) }
        settings.adopt(PKInkingTool(.fountainPen, color: .systemPink, width: 4))
        #expect(settings.configuration.tool == .fountain && settings.selectedWidth == 4)
        let penColor = settings.selectedColor
        settings.adopt(PKEraserTool(.vector, width: 24))
        #expect(settings.configuration.previousTool == .fountain)
        #expect(settings.configuration.eraserStyle == "stroke")
        settings.configuration.autoDeselectEraser = true
        settings.finishedErasing()
        #expect(settings.configuration.tool == .fountain)
        #expect(settings.selectedColor == penColor && settings.selectedWidth == 4)
        settings.select(.eraser); settings.configuration.autoDeselectEraser = false
        settings.finishedErasing()
        #expect(settings.configuration.tool == .eraser)
        settings.adopt(PKLassoTool())
        #expect(settings.tool is PKLassoTool)
    }

    @Test func favoritesSaveReorderDeleteAndRestoreExactOrder() {
        let (settings, defaults, name) = settings()
        defer { defaults.removePersistentDomain(forName: name) }
        settings.select(.ballpoint); settings.selectedColor = "#FFA678"; settings.selectedWidth = 5
        settings.savePreset()
        let saved = settings.configuration.presets.last!
        #expect(saved.tool == .ballpoint && saved.color == "#FFA678" && saved.width == 5)
        let moved = settings.configuration.presets.removeLast()
        settings.configuration.presets.insert(moved, at: 0)
        settings.configuration.presets.remove(at: 2)
        let restored = WritingToolSettings(defaults: defaults)
        #expect(restored.configuration.presets == settings.configuration.presets)
        #expect(restored.configuration.presets.first?.id == saved.id)
        restored.use(saved)
        #expect(restored.configuration.tool == .ballpoint && restored.selectedColor == "#FFA678" && restored.selectedWidth == 5)
        for _ in 0..<20 { restored.savePreset() }
        #expect(restored.configuration.presets.count == 12)
        restored.select(.eraser); restored.savePreset()
        #expect(restored.configuration.presets.count == 12)
    }

    @Test(arguments: [InkLineStyle.solid, .dashed, .dotted])
    func finishedStrokePatternsPreserveNativeInkAndEndpoints(style: InkLineStyle) throws {
        let source = stroke(.monoline, color: .systemPink, width: 4)
        var configuration = WritingConfiguration()
        configuration.tool = .ballpoint; configuration.lineStyle = style.rawValue
        let processed = WritingStrokeProcessor.processed(original: PKDrawing(), drawing: PKDrawing(strokes: [source]), configuration: configuration)
        #expect(!processed.strokes.isEmpty)
        #expect(processed.strokes.allSatisfy { $0.ink.inkType == .monoline && $0.ink.color == source.ink.color })
        if style == .solid { #expect(processed.strokes.count == 1 && processed.strokes.first?.path.count == source.path.count) }
        else {
            #expect(processed.strokes.count > 3)
            let first = try #require(processed.strokes.first)
            #expect(first.path.first?.location == source.path.first?.location)
            let maximumRun = style == .dashed ? 12.1 : 1.1
            #expect(processed.strokes.allSatisfy { stroke in
                guard let first = stroke.path.first, let last = stroke.path.last else { return false }
                return hypot(last.location.x - first.location.x, last.location.y - first.location.y) <= maximumRun
            })
        }
    }

    @Test func straightHighlighterAndStabilizationRetainPressureColorAndEndpoints() throws {
        let points = [CGPoint(x: 20, y: 100), CGPoint(x: 60, y: 125), CGPoint(x: 100, y: 88), CGPoint(x: 160, y: 110)]
        let source = stroke(.marker, points: points, color: .systemYellow, width: 18)
        var configuration = WritingConfiguration()
        configuration.tool = .highlighter; configuration.straightHighlighter = true
        let result = WritingStrokeProcessor.processed(original: PKDrawing(), drawing: PKDrawing(strokes: [source]), configuration: configuration)
        let straight = try #require(result.strokes.first)
        #expect(straight.path.count == 2)
        #expect(straight.path.first?.location == points.first && straight.path.last?.location == points.last)
        #expect(straight.ink.inkType == .marker && straight.ink.color == source.ink.color)
        #expect(straight.path.first?.size == source.path.first?.size)
        configuration.tool = .brush; configuration.straightHighlighter = false; configuration.stabilization = 1
        let pen = stroke(.pen, points: points)
        let smooth = try #require(WritingStrokeProcessor.processed(original: PKDrawing(), drawing: PKDrawing(strokes: [pen]), configuration: configuration).strokes.first)
        #expect(smooth.path.first?.location == pen.path.first?.location && smooth.path.last?.location == pen.path.last?.location)
        #expect(smooth.path[1].location != pen.path[1].location)
        #expect(smooth.path[1].force == pen.path[1].force && smooth.path[1].size == pen.path[1].size)
    }

    @Test func eraserFiltersRestoreEveryProtectedInkCategoryIndependently() {
        let pen = stroke(.monoline, time: 1_700_000_000)
        let pencil = stroke(.pencil, time: 1_700_000_001)
        let marker = stroke(.marker, time: 1_700_000_002)
        let original = PKDrawing(strokes: [pen, pencil, marker])
        var configuration = WritingConfiguration(); configuration.tool = .eraser
        for allowed in 0..<3 {
            configuration.erasePen = allowed == 0
            configuration.erasePencil = allowed == 1
            configuration.eraseHighlighter = allowed == 2
            let protected = WritingStrokeProcessor.processed(original: original, drawing: PKDrawing(), configuration: configuration)
            #expect(protected.strokes.count == 2)
            let erasedType = [PKInk.InkType.monoline, .pencil, .marker][allowed]
            #expect(!protected.strokes.contains { $0.ink.inkType == erasedType })
        }
        configuration.erasePen = false; configuration.erasePencil = false; configuration.eraseHighlighter = false
        #expect(WritingStrokeProcessor.processed(original: original, drawing: PKDrawing(), configuration: configuration) == original)
    }

    @Test func denseScratchErasesPenWhileNormalWritingAndProtectedInkRemain() {
        let zigzag = (0..<16).map { index in CGPoint(x: index.isMultiple(of: 2) ? 20 : 200, y: CGFloat(90 + index * 2)) }
        let scratch = stroke(.pen, points: zigzag, time: 1_700_000_004)
        #expect(EditingGestureClassifier.isScratchOut(zigzag))
        let original = PKDrawing(strokes: [stroke(.pen), stroke(.pencil, time: 1_700_000_001), stroke(.marker, time: 1_700_000_002)])
        var configuration = WritingConfiguration(); configuration.scratchToErase = true
        let erased = WritingStrokeProcessor.processed(original: original, drawing: PKDrawing(strokes: original.strokes + [scratch]), configuration: configuration)
        #expect(erased.strokes.count == 2)
        #expect(!erased.strokes.contains { $0.ink.inkType == .pen })
        #expect(erased.strokes.contains { $0.ink.inkType == .pencil } && erased.strokes.contains { $0.ink.inkType == .marker })
        let handwriting = stroke(.pen, points: [CGPoint(x: 30, y: 80), CGPoint(x: 50, y: 60), CGPoint(x: 70, y: 90)], time: 1_700_000_005)
        let preserved = WritingStrokeProcessor.processed(original: original, drawing: PKDrawing(strokes: original.strokes + [handwriting]), configuration: configuration)
        #expect(preserved.strokes.count == 4)
    }

    private func expectSameColor(_ actual: UIColor, _ expected: UIColor) {
        var actualRed: CGFloat = 0, actualGreen: CGFloat = 0, actualBlue: CGFloat = 0, actualAlpha: CGFloat = 0
        var expectedRed: CGFloat = 0, expectedGreen: CGFloat = 0, expectedBlue: CGFloat = 0, expectedAlpha: CGFloat = 0
        #expect(actual.getRed(&actualRed, green: &actualGreen, blue: &actualBlue, alpha: &actualAlpha))
        #expect(expected.getRed(&expectedRed, green: &expectedGreen, blue: &expectedBlue, alpha: &expectedAlpha))
        #expect(abs(actualRed - expectedRed) < 0.00001)
        #expect(abs(actualGreen - expectedGreen) < 0.00001)
        #expect(abs(actualBlue - expectedBlue) < 0.00001)
        #expect(abs(actualAlpha - expectedAlpha) < 0.00001)
    }

    private func expectNativeTool(_ actual: any PKTool, matches expected: any PKTool) throws {
        if let expected = expected as? PKInkingTool {
            let ink = try #require(actual as? PKInkingTool)
            #expect(ink.inkType == expected.inkType)
            expectSameColor(ink.color, expected.color)
            #expect(abs(ink.width - expected.width) < 0.001)
        } else if let expected = expected as? PKEraserTool {
            let eraser = try #require(actual as? PKEraserTool)
            #expect(eraser.eraserType == expected.eraserType)
            #expect(abs(eraser.width - expected.width) < 0.001)
        } else {
            #expect(actual is PKLassoTool)
        }
    }

    private func allowPickerCallbacks() async {
        await Task.yield()
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        await Task.yield()
    }

    @Test func actualNativePickerAppliesEverySavedToolAndEraserStyleWithoutChangingSavedConfiguration() async throws {
        let (settings, defaults, name) = settings()
        defer { defaults.removePersistentDomain(forName: name) }
        settings.select(.ballpoint); settings.selectedColor = "#F76CA0"; settings.selectedWidth = 4.5
        let coordinator = WritingToolCoordinator(settings: settings)
        let canvas = PKCanvasView(frame: CGRect(x: 0, y: 0, width: 430, height: 800))
        coordinator.picker.addObserver(canvas)
        defer { coordinator.picker.removeObserver(canvas) }
        for (index, kind) in WritingTool.allCases.enumerated() {
            settings.select(kind)
            settings.selectedColor = kind == .highlighter ? "#FFC428" : "#8056F6"
            settings.selectedWidth = kind == .highlighter ? 19.5 : kind == .eraser ? 24 : 4.5
            settings.configuration.ruler = index.isMultiple(of: 2)
            let expected = settings.configuration
            let expectedTool = settings.tool
            coordinator.apply(to: [canvas])
            let selected = try #require(coordinator.picker.selectedToolItem.tool)
            try expectNativeTool(selected, matches: expectedTool)
            try expectNativeTool(canvas.tool, matches: expectedTool)
            #expect(canvas.isRulerActive == expected.ruler)
            #expect(coordinator.picker.isRulerActive == expected.ruler)
            await allowPickerCallbacks()
            #expect(settings.configuration == expected,
                "Deferred picker callbacks must not overwrite the saved tool, color, width or ruler")
            try expectNativeTool(try #require(coordinator.picker.selectedToolItem.tool), matches: expectedTool)
            try expectNativeTool(canvas.tool, matches: expectedTool)
            #expect(WritingToolSettings(defaults: defaults).configuration == expected)
        }
        for style in ["precision", "standard", "stroke"] {
            settings.select(.eraser); settings.selectedWidth = 25
            settings.configuration.eraserStyle = style
            let expected = settings.configuration
            let expectedTool = settings.tool
            coordinator.apply(to: [canvas])
            try expectNativeTool(try #require(coordinator.picker.selectedToolItem.tool), matches: expectedTool)
            try expectNativeTool(canvas.tool, matches: expectedTool)
            await allowPickerCallbacks()
            #expect(settings.configuration == expected)
            #expect(WritingToolSettings(defaults: defaults).configuration == expected)
        }
    }
}
