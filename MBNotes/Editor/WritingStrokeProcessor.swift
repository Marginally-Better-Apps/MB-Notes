import NoteEngine
import PencilKit
import UIKit

/// Optional effects belong to the same history transaction as the user's stroke.
enum WritingStrokeProcessor {
    static func processed(original: PKDrawing, drawing: PKDrawing, configuration: WritingConfiguration) -> PKDrawing {
        if configuration.tool == .eraser {
            func allowed(_ stroke: PKStroke) -> Bool {
                switch stroke.ink.inkType {
                case .marker: configuration.eraseHighlighter
                case .pencil, .crayon: configuration.erasePencil
                default: configuration.erasePen
                }
            }
            let protected = original.strokes.filter { !allowed($0) }
            guard !protected.isEmpty else { return drawing }
            if protected.count == original.strokes.count, drawing.strokes.filter(allowed).isEmpty { return original }
            return InkEraserMerge.restoringProtected(in: original, edited: drawing, canErase: allowed)
        }
        guard configuration.tool.inkType != nil, drawing.strokes.count == original.strokes.count + 1,
              let newest = drawing.strokes.last else { return drawing }
        let points = newest.path.map { $0.location.applying(newest.transform) }
        if configuration.scratchToErase, configuration.tool != .highlighter,
           EditingGestureClassifier.isScratchOut(points),
           let region = SelectionRegion(rectangle: newest.renderBounds) {
            let candidates = InkEditing.selectedIndices(in: original, region: region).filter {
                original.strokes[$0].ink.inkType != .marker && original.strokes[$0].ink.inkType != .pencil
            }
            if !candidates.isEmpty { return InkEditing.removing(original, indices: Set(candidates)) }
        }
        let pattern = InkLineStyle(rawValue: configuration.lineStyle) ?? .solid
        guard configuration.straightHighlighter && configuration.tool == .highlighter
                || configuration.stabilization > 0 || pattern != .solid else { return drawing }
        var stroke = newest
        if configuration.tool == .highlighter, configuration.straightHighlighter,
           let first = newest.path.first, let last = newest.path.last {
            let path = PKStrokePath(controlPoints: [first, last], creationDate: newest.path.creationDate)
            stroke = PKStroke(ink: newest.ink, path: path, transform: newest.transform, mask: newest.mask, randomSeed: newest.randomSeed)
        } else if configuration.stabilization > 0 {
            stroke = InkStrokeStyle.smoothed(stroke: stroke, strength: configuration.stabilization * 0.5)
        }
        return PKDrawing(strokes: Array(drawing.strokes.dropLast()) + InkStrokeStyle.patterned(stroke: stroke, style: pattern))
    }
}
