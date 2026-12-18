import CoreGraphics
import Foundation
import PencilKit

public enum InkLineStyle: String, Codable, CaseIterable, Sendable {
    case solid, dashed, dotted
}

/// Optional writing effects applied to finished strokes, before their history commit.
public enum InkStrokeStyle {
    /// Splits a stroke into visible runs. Each run retains the source mask and attributes.
    /// Dash lengths use stroke-local points; a later selection transform moves all runs together.
    public static func patterned(stroke: PKStroke, style: InkLineStyle, dashLength: CGFloat = 12, gapLength: CGFloat = 8) -> [PKStroke] {
        guard style != .solid, stroke.path.count >= 2,
              dashLength.isFinite, gapLength.isFinite, dashLength > 0, gapLength > 0 else { return [stroke] }
        let count = min(8192, max(1, (stroke.path.count - 1) * 4))
        let parameters = (0...count).map { CGFloat($0) * CGFloat(stroke.path.count - 1) / CGFloat(count) }
        let locations = parameters.map { stroke.path.interpolatedLocation(at: $0) }
        guard locations.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return [stroke] }
        var distances = [CGFloat.zero]
        for (a, b) in zip(locations, locations.dropFirst()) { distances.append(distances.last! + hypot(b.x - a.x, b.y - a.y)) }
        guard let length = distances.last, length > 0.001 else { return [stroke] }
        let run = style == .dotted ? max(0.2, min(1, (stroke.path.first?.size.width ?? 3) * 0.2)) : dashLength
        // Bound fragmentation even if a malformed preference supplies tiny lengths.
        guard length / (run + gapLength) <= 4096 else { return [stroke] }
        func point(at distance: CGFloat) -> PKStrokePoint {
            var low = 0, high = distances.count - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if distances[middle] < distance { low = middle } else { high = middle }
            }
            let span = distances[high] - distances[low]
            let fraction = span > 0 ? (distance - distances[low]) / span : 0
            return stroke.path.interpolatedPoint(at: parameters[low] + (parameters[high] - parameters[low]) * fraction)
        }
        var result: [PKStroke] = []
        var start: CGFloat = 0
        while start < length {
            let end = min(length, start + run)
            var points = [point(at: start)]
            for i in distances.indices where distances[i] > start && distances[i] < end {
                points.append(stroke.path.interpolatedPoint(at: parameters[i]))
            }
            points.append(point(at: end))
            let path = PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate.addingTimeInterval(Double(result.count) * 0.000001))
            result.append(InkEditing.copy(stroke, path: path))
            start += run + gapLength
        }
        return result
    }

    /// Smooths locations only. Endpoints and all pressure/ink attributes stay intact.
    /// Previously erased strokes are left alone, because their masks match the original path.
    public static func smoothed(stroke: PKStroke, strength: CGFloat = 0.25) -> PKStroke {
        guard stroke.mask == nil, stroke.path.count > 2,
              strength.isFinite, strength > 0 else { return stroke }
        let weight = min(strength, 0.5)
        var points = Array(stroke.path)
        for i in 1..<(points.count - 1) {
            let before = stroke.path[i - 1].location, current = stroke.path[i].location, after = stroke.path[i + 1].location
            let average = CGPoint(x: (before.x + after.x) / 2, y: (before.y + after.y) / 2)
            points[i] = InkEditing.pointCopy(stroke.path[i], location: CGPoint(x: current.x + (average.x - current.x) * weight,
                                                                           y: current.y + (average.y - current.y) * weight))
        }
        return InkEditing.copy(stroke, path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate))
    }
}
