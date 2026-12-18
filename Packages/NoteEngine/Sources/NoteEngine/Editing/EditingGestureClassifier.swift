import CoreGraphics
import Foundation

/// Conservative, explicit-opt-in gestures. A classifier never edits a document itself.
public enum EditingGestureClassifier {
    /// Requires repeated full-width reversals. Cursive letters have local turns and fail this test.
    public static func isScratchOut(_ raw: [CGPoint]) -> Bool {
        guard let points = cleaned(raw), points.count >= 14 else { return false }
        let box = bounds(points)
        let horizontal = box.width >= box.height
        let span = max(box.width, box.height), minor = min(box.width, box.height)
        let length = pathLength(points)
        guard span.isFinite, minor.isFinite, length.isFinite,
              span >= 70, minor <= span * 0.65,
              length >= max(400, span * 6) else { return false }
        let coordinates = points.map { horizontal ? $0.x : $0.y }
        let low = coordinates.min()!, high = coordinates.max()!
        let nearLow = low + span * 0.2, nearHigh = high - span * 0.2
        var side = 0, crossings = 0
        for value in coordinates {
            let next = value <= nearLow ? -1 : value >= nearHigh ? 1 : 0
            if next != 0 {
                if side != 0 && side != next { crossings += 1 }
                side = next
            }
        }
        return crossings >= 6
    }

    /// Deliberate selection loops must be larger than a typical handwritten letter.
    public static func closedLoop(_ raw: [CGPoint]) -> SelectionRegion? {
        guard let points = cleaned(raw), points.count >= 12,
              let first = points.first, let last = points.last else { return nil }
        let box = bounds(points)
        let diagonal = hypot(box.width, box.height)
        let length = pathLength(points)
        guard diagonal.isFinite, length.isFinite,
              min(box.width, box.height) >= 40, max(box.width, box.height) >= 80,
              box.width * box.height >= 4000, length >= 220,
              hypot(first.x - last.x, first.y - last.y) <= min(20, diagonal * 0.12),
              let region = SelectionRegion(polygon: points) else { return nil }
        let area = abs(zip(region.polygon, region.polygon.dropFirst() + [region.polygon[0]]).reduce(CGFloat.zero) {
            $0 + ($1.0.x - first.x) * ($1.1.y - first.y) - ($1.1.x - first.x) * ($1.0.y - first.y)
        }) / 2
        guard area >= box.width * box.height * 0.35 else { return nil }
        return region
    }

    private static func cleaned(_ raw: [CGPoint]) -> [CGPoint]? {
        guard raw.count <= 65_536, raw.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        return raw.reduce(into: [CGPoint]()) { result, point in
            if let previous = result.last, hypot(point.x - previous.x, point.y - previous.y) < 2 { return }
            result.append(point)
        }
    }

    private static func bounds(_ points: [CGPoint]) -> CGRect {
        let xs = points.map(\.x), ys = points.map(\.y)
        return CGRect(x: xs.min()!, y: ys.min()!, width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    }

    private static func pathLength(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }
}
