import NoteEngine
import PencilKit
import UIKit

/// Owns each page's in-flight ink transaction, debounce, conversion and shape correction.
@MainActor
final class NoteInkCoordinator {
    private weak var controller: NoteCanvasController?
    private let model: EditorModel
    private var isApplyingDrawing = false
    private var inkNotifyTasks: [UUID: Task<Void, Never>] = [:]
    private var pendingInk: [UUID: PKDrawing] = [:]
    private var inkActionNames: [UUID: String] = [:]
    private var toolConfigurations: [UUID: WritingConfiguration] = [:]
    private(set) var toolsInUse = Set<UUID>()
    private var displayedInk: [UUID: PKDrawing] = [:]
    private var lastStrokeCounts: [UUID: Int] = [:]
    private var convertPending: [UUID: [PKStroke]] = [:]
    private var convertTasks: [UUID: Task<Void, Never>] = [:]
    private var lastBeautified: (pageID: UUID, key: StrokeKey, shape: StrokeBeautifier.Shape, date: Date)?

    init(controller: NoteCanvasController) {
        self.controller = controller
        model = controller.model
    }

    func shutDown() {
        inkNotifyTasks.values.forEach { $0.cancel() }
        inkNotifyTasks = [:]
        cancelConversion()
    }

    func cancelConversion() {
        convertTasks.values.forEach { $0.cancel() }
        convertTasks = [:]
        convertPending = [:]
    }

    func discardPage(_ id: UUID) {
        discardPendingInk(onPage: id)
        inkActionNames[id] = nil
        lastStrokeCounts[id] = nil
        displayedInk[id] = nil
        toolsInUse.remove(id)
    }

    func discardPendingInk(onPage id: UUID) {
        inkNotifyTasks.removeValue(forKey: id)?.cancel()
        pendingInk[id] = nil
        toolConfigurations[id] = nil
    }

    // MARK: Ink

    func setDrawing(_ drawing: PKDrawing, on canvas: NoteCanvas) {
        let wasApplying = isApplyingDrawing
        isApplyingDrawing = true
        defer { isApplyingDrawing = wasApplying }
        CanvasInkReplacement.apply(drawing, to: canvas, toolIsActive: toolsInUse.contains(canvas.pageID)) {
            controller?.permitsInkFocus == true
        }
        // Read back the final public canvas value: a nested replacement may
        // supersede this request, and UIKit may normalize its native wrapper.
        let displayed = canvas.drawing
        displayedInk[canvas.pageID] = displayed
        lastStrokeCounts[canvas.pageID] = displayed.strokes.count
    }

    func flushInk(notify: Bool = true) {
        guard controller?.acceptsInkUpdates == true else { return }
        for id in Array(pendingInk.keys) { flushInk(onPage: id, notify: notify) }
    }

    func flushInk(onPage pageID: UUID, notify: Bool = true) {
        guard controller?.replayCutoff == nil, let before = pendingInk[pageID], let canvas = controller?.inkCanvas(onPage: pageID) else { return }
        if notify {
            if !toolsInUse.contains(pageID), let configuration = toolConfigurations.removeValue(forKey: pageID) {
                if configuration.circleToSelect, configuration.tool.inkType != nil, !model.convertMode,
                   canvas.drawing.strokes.count == before.strokes.count + 1,
                   let stroke = canvas.drawing.strokes.last,
                   let region = EditingGestureClassifier.closedLoop(stroke.path.map { $0.location.applying(stroke.transform) }) {
                    setDrawing(before, on: canvas)
                    model.replaceInk(before, onPage: pageID)
                    discardPendingInk(onPage: pageID)
                    inkActionNames[pageID] = nil
                    controller?.circleSelected(region.polygon, onPage: pageID)
                    return
                }
                let processed = WritingStrokeProcessor.processed(original: before, drawing: canvas.drawing, configuration: configuration)
                if !InkContentEquality.equal(processed, canvas.drawing) { setDrawing(processed, on: canvas) }
            }
            inkNotifyTasks.removeValue(forKey: pageID)?.cancel()
            pendingInk[pageID] = nil
            model.commitInk(canvas.drawing, onPage: pageID, replacing: before, name: inkActionNames.removeValue(forKey: pageID) ?? "Stroke")
        } else {
            model.replaceInk(canvas.drawing, onPage: pageID)
        }
    }

    func beganUsingTool(_ canvas: NoteCanvas) {
        guard controller?.replayCutoff == nil else { return }
        flushInk()
        pendingInk[canvas.pageID] = model.drawing(for: canvas.pageID)
        toolConfigurations[canvas.pageID] = model.writingTools.configuration
        inkActionNames[canvas.pageID] = canvas.tool is PKEraserTool ? "Erase" : canvas.tool is PKLassoTool ? "Move Ink" : "Stroke"
        toolsInUse.insert(canvas.pageID)
    }

    func endedUsingTool(_ canvas: NoteCanvas) {
        toolsInUse.remove(canvas.pageID)
        model.writingTools.finishedErasing()
        // PencilKit can deliver the final pressure data after this callback.
        scheduleInkCommit(onPage: canvas.pageID)
    }

    func drawingDidChange(_ canvas: NoteCanvas) {
        guard !isApplyingDrawing, controller?.replayCutoff == nil else { return }
        if let displayed = displayedInk[canvas.pageID], InkContentEquality.equal(displayed, canvas.drawing) { return }
        let id = canvas.pageID
        if pendingInk[id] == nil { pendingInk[id] = model.drawing(for: id) }
        let strokes = canvas.drawing.strokes
        if strokes.count == (lastStrokeCounts[id] ?? 0) + 1, let newest = strokes.last {
            lastStrokeCounts[id] = strokes.count
            if model.convertMode { queueForConversion(newest, onPage: id) }
            else if model.shapeSnapping && toolConfigurations[id]?.circleToSelect != true { beautifyIfHeld(newest, on: canvas) }
        } else { lastStrokeCounts[id] = strokes.count }
        displayedInk[id] = canvas.drawing
        scheduleInkCommit(onPage: id)
    }

    private func scheduleInkCommit(onPage pageID: UUID) {
        inkNotifyTasks[pageID]?.cancel()
        inkNotifyTasks[pageID] = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, !self.toolsInUse.contains(pageID) else { return }
            self.flushInk(onPage: pageID)
        }
    }

    // MARK: Shape snapping

    /// Replaces a stroke whose pen was held still at the end with the clean shape it was
    /// drawn as. Holding is the signal, as in Notes and Freeform, so handwriting is untouched.
    private func beautifyIfHeld(_ stroke: PKStroke, on canvas: NoteCanvas) {
        let path = stroke.path
        guard path.count > 8, let last = path.last else { return }
        var i = path.count - 1
        while i > 0, hypot(path[i - 1].location.x - last.location.x, path[i - 1].location.y - last.location.y) < 6 { i -= 1 }
        let heldFor = last.timeOffset - path[i].timeOffset
        let points = (0..<path.count).map { path[$0].location.applying(stroke.transform) }

        // A short caret drawn right after a line turns it into an arrow, held or not.
        if let previous = lastBeautified, previous.pageID == canvas.pageID, Date().timeIntervalSince(previous.date) < 2,
           let merged = StrokeBeautifier.mergeArrowhead(previous: previous.shape, caret: points),
           let previousIndex = canvas.drawing.strokes.firstIndex(where: { StrokeKey($0) == previous.key }) {
            var strokes = canvas.drawing.strokes
            let ink = strokes[previousIndex].ink
            let width = strokes[previousIndex].path.first?.size.width ?? 3
            strokes.removeLast()
            strokes.remove(at: previousIndex)
            strokes += Self.strokes(for: merged, ink: ink, width: width)
            replaceDrawing(PKDrawing(strokes: strokes), on: canvas, actionName: "Arrow")
            lastBeautified = nil
            return
        }
        guard heldFor >= 0.35, let shape = StrokeBeautifier.fit(points) else {
            lastBeautified = nil
            return
        }
        var strokes = canvas.drawing.strokes
        strokes.removeLast()
        let replacement = Self.strokes(for: shape, ink: stroke.ink, width: path.first?.size.width ?? 3)
        strokes += replacement
        replaceDrawing(PKDrawing(strokes: strokes), on: canvas, actionName: "Snap Shape")
        if case .line = shape, let key = replacement.first.map(StrokeKey.init) {
            lastBeautified = (canvas.pageID, key, shape, Date())
        } else {
            lastBeautified = nil
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Finishes the raw stroke and records snapping as a separate page-local undo step.
    private func replaceDrawing(_ drawing: PKDrawing, on canvas: NoteCanvas, actionName: String) {
        flushInk(onPage: canvas.pageID)
        setDrawing(drawing, on: canvas)
        model.commitInk(drawing, onPage: canvas.pageID, name: actionName)
    }

    /// Builds PencilKit strokes for a fitted shape with the original ink.
    static func strokes(for shape: StrokeBeautifier.Shape, ink: PKInk, width: CGFloat) -> [PKStroke] {
        func stroke(_ points: [CGPoint]) -> PKStroke {
            let controlPoints = points.enumerated().map { index, point in
                PKStrokePoint(location: point, timeOffset: Double(index) * 0.01, size: CGSize(width: width, height: width), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: ink, path: PKStrokePath(controlPoints: controlPoints, creationDate: Date()))
        }
        return [stroke(shape.outline)] + shape.arrowhead.map(stroke)
    }

    // MARK: Convert handwriting

    private func queueForConversion(_ stroke: PKStroke, onPage pageID: UUID) {
        convertPending[pageID, default: []].append(stroke)
        convertTasks[pageID]?.cancel()
        convertTasks[pageID] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self, self.model.convertMode else { return }
            let pending = self.convertPending.removeValue(forKey: pageID) ?? []
            self.flushInk()
            await self.model.convertStrokes(pending, onPage: pageID)
        }
    }

    /// The first finger of a multi-finger tap can leave a tiny stroke when finger drawing is on.
    func dropAccidentalDot(on canvas: NoteCanvas?) {
        guard model.fingerDrawing, let canvas, let last = canvas.drawing.strokes.last else { return }
        let bounds = last.renderBounds
        let age = Date().timeIntervalSince(last.path.creationDate)
        if bounds.width < 4, bounds.height < 4, age < 0.3,
           let before = pendingInk.removeValue(forKey: canvas.pageID) {
            inkNotifyTasks.removeValue(forKey: canvas.pageID)?.cancel()
            setDrawing(before, on: canvas)
            model.replaceInk(before, onPage: canvas.pageID)
        }
    }

}
