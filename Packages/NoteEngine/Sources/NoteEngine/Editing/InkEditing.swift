import CoreGraphics
import Foundation
import PencilKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Value-only ink edits. Indices belong to a particular drawing snapshot, never a view.
public enum InkEditing {
    public static func selectedIndices(in drawing: PKDrawing, region: SelectionRegion) -> Set<Int> {
        Set(drawing.strokes.indices.filter { index in
            let stroke = drawing.strokes[index]
            guard stroke.renderBounds.intersects(region.bounds.insetBy(dx: -1, dy: -1)) else { return false }
            // Use only visible spline ranges. Fully erased strokes must not be selected.
            for range in stroke.maskedPathRanges {
                let start = CGFloat(range.lowerBound), end = CGFloat(range.upperBound)
                guard start.isFinite, end.isFinite, end >= start else { continue }
                let count = max(1, min(8192, Int(ceil((end - start) * 4))))
                let samples = (0...count).map { i in
                    stroke.path.interpolatedPoint(at: start + (end - start) * CGFloat(i) / CGFloat(count))
                }
                let points = samples.map { $0.location.applying(stroke.transform) }
                let transformScale = max(hypot(stroke.transform.a, stroke.transform.b), hypot(stroke.transform.c, stroke.transform.d))
                let halfWidth = (samples.map { max($0.size.width, $0.size.height) }.max() ?? 0) * transformScale / 2
                if region.intersects(polyline: points, tolerance: halfWidth) { return true }
            }
            return false
        })
    }

    public static func selectedBounds(in drawing: PKDrawing, indices: Set<Int>) -> CGRect {
        indices.reduce(CGRect.null) { bounds, index in
            drawing.strokes.indices.contains(index) ? bounds.union(drawing.strokes[index].renderBounds) : bounds
        }
    }

    public static func removing(_ drawing: PKDrawing, indices: Set<Int>) -> PKDrawing {
        guard drawing.strokes.indices.contains(where: indices.contains) else { return drawing }
        return PKDrawing(strokes: drawing.strokes.enumerated().compactMap { indices.contains($0.offset) ? nil : $0.element })
    }

    /// Clears only the requested area, retaining parts of a crossing stroke outside it.
    public static func clearing(_ drawing: PKDrawing, in rectangle: CGRect) -> PKDrawing {
        guard let region = SelectionRegion(rectangle: rectangle) else { return drawing }
        let candidates = selectedIndices(in: drawing, region: region)
        guard !candidates.isEmpty else { return drawing }
        let strokes = drawing.strokes.enumerated().compactMap { index, stroke -> PKStroke? in
            guard candidates.contains(index) else { return stroke }
            let determinant = stroke.transform.a * stroke.transform.d - stroke.transform.b * stroke.transform.c
            guard determinant.isFinite, abs(determinant) > 0.000000001 else { return stroke }
            let inverse = stroke.transform.inverted()
            let clearing = CGMutablePath()
            clearing.addLines(between: region.polygon.map { $0.applying(inverse) }); clearing.closeSubpath()
            let original = stroke.mask?.cgPath ?? CGPath(rect: stroke.renderBounds.applying(inverse).insetBy(dx: -1, dy: -1), transform: nil)
            #if canImport(UIKit)
            let rule: CGPathFillRule = stroke.mask?.usesEvenOddFillRule == true ? .evenOdd : .winding
            #else
            let rule: CGPathFillRule = stroke.mask?.windingRule == .evenOdd ? .evenOdd : .winding
            #endif
            let remainder = original.subtracting(clearing, using: rule)
            if remainder.isEmpty { return nil }
            #if canImport(UIKit)
            let mask = UIBezierPath(cgPath: remainder)
            #else
            let mask = NSBezierPath(cgPath: remainder)
            #endif
            let changed = PKStroke(ink: stroke.ink, path: stroke.path, transform: stroke.transform, mask: mask, randomSeed: stroke.randomSeed)
            return changed.maskedPathRanges.isEmpty ? nil : changed
        }
        return PKDrawing(strokes: strokes)
    }

    public static func transforming(_ drawing: PKDrawing, indices: Set<Int>, by transform: CGAffineTransform) -> PKDrawing {
        guard finite(transform), transform != .identity else { return drawing }
        return editing(drawing, indices: indices) { stroke in
            copy(stroke, transform: stroke.transform.concatenating(transform))
        }
    }

    public static func recoloring(_ drawing: PKDrawing, indices: Set<Int>, colorHex: String) -> PKDrawing {
        guard let cgColor = ColorSpec.hex(colorHex) else { return drawing }
        #if canImport(UIKit)
        let color = UIColor(cgColor: cgColor)
        #else
        guard let color = NSColor(cgColor: cgColor) else { return drawing }
        #endif
        return editing(drawing, indices: indices) { copy($0, ink: PKInk($0.ink.inkType, color: color)) }
    }

    /// Scales each pressure-dependent point size; it does not flatten a variable-width stroke.
    public static func resizingWidths(_ drawing: PKDrawing, indices: Set<Int>, factor: CGFloat) -> PKDrawing {
        guard factor.isFinite, factor > 0, factor <= 32, factor != 1 else { return drawing }
        return editing(drawing, indices: indices) { stroke in
            let points = stroke.path.map { point in
                pointCopy(point, size: CGSize(width: point.size.width * factor, height: point.size.height * factor))
            }
            return copy(stroke, path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate))
        }
    }

    /// Returns a drawing with originals followed by copies, in source order.
    /// Fresh path timestamps avoid collisions with existing handwriting-conversion identities.
    public static func duplicating(_ drawing: PKDrawing, indices: Set<Int>, offset: CGPoint = CGPoint(x: 20, y: 20)) -> PKDrawing {
        guard offset.x.isFinite, offset.y.isFinite else { return drawing }
        let dates = drawing.strokes.map(\.path.creationDate)
        let baseline = max(Date(), dates.max() ?? .distantPast)
        let copies = drawing.strokes.enumerated().compactMap { index, stroke -> PKStroke? in
            guard indices.contains(index) else { return nil }
            let path = PKStrokePath(controlPoints: Array(stroke.path), creationDate: baseline.addingTimeInterval(Double(index + 1) * 0.001))
            let transform = stroke.transform.concatenating(CGAffineTransform(translationX: offset.x, y: offset.y))
            return copy(stroke, path: path, transform: transform)
        }
        return copies.isEmpty ? drawing : PKDrawing(strokes: drawing.strokes + copies)
    }

    private static func editing(_ drawing: PKDrawing, indices: Set<Int>, change: (PKStroke) -> PKStroke) -> PKDrawing {
        guard drawing.strokes.indices.contains(where: indices.contains) else { return drawing }
        return PKDrawing(strokes: drawing.strokes.enumerated().map { indices.contains($0.offset) ? change($0.element) : $0.element })
    }

    static func copy(_ stroke: PKStroke, ink: PKInk? = nil, path: PKStrokePath? = nil, transform: CGAffineTransform? = nil) -> PKStroke {
        PKStroke(ink: ink ?? stroke.ink, path: path ?? stroke.path, transform: transform ?? stroke.transform,
                 mask: stroke.mask, randomSeed: stroke.randomSeed)
    }

    static func pointCopy(_ point: PKStrokePoint, location: CGPoint? = nil, size: CGSize? = nil) -> PKStrokePoint {
        PKStrokePoint(location: location ?? point.location, timeOffset: point.timeOffset, size: size ?? point.size,
                      opacity: point.opacity, force: point.force, azimuth: point.azimuth, altitude: point.altitude,
                      secondaryScale: point.secondaryScale, threshold: point.threshold)
    }

    private static func finite(_ transform: CGAffineTransform) -> Bool {
        [transform.a, transform.b, transform.c, transform.d, transform.tx, transform.ty].allSatisfy(\.isFinite)
    }
}
