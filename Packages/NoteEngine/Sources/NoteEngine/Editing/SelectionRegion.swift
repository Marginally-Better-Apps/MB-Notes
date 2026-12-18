import CoreGraphics
import Foundation

/// A page/world-coordinate selection. Touching the boundary counts as selected.
public struct SelectionRegion: Sendable {
    public let polygon: [CGPoint]
    public let bounds: CGRect

    public init?(polygon: [CGPoint]) {
        guard polygon.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        var points = polygon.reduce(into: [CGPoint]()) { result, point in
            if result.last != point { result.append(point) }
        }
        if points.count > 1, points.first == points.last { points.removeLast() }
        guard points.count >= 3 else { return nil }
        let box = Self.boundingRect(points)
        let origin = points[0]
        let area = abs(zip(points, points.dropFirst() + [points[0]]).reduce(CGFloat.zero) {
            $0 + ($1.0.x - origin.x) * ($1.1.y - origin.y) - ($1.1.x - origin.x) * ($1.0.y - origin.y)
        }) / 2
        guard box.width.isFinite, box.height.isFinite, area.isFinite,
              box.width > 0, box.height > 0, area > 0.0001 else { return nil }
        self.polygon = points
        bounds = box
    }

    public init?(rectangle: CGRect) {
        guard !rectangle.isNull, !rectangle.isInfinite,
              rectangle.origin.x.isFinite, rectangle.origin.y.isFinite,
              rectangle.width.isFinite, rectangle.height.isFinite,
              rectangle.size.width > 0, rectangle.size.height > 0 else { return nil }
        self.init(polygon: [CGPoint(x: rectangle.minX, y: rectangle.minY),
                            CGPoint(x: rectangle.maxX, y: rectangle.minY),
                            CGPoint(x: rectangle.maxX, y: rectangle.maxY),
                            CGPoint(x: rectangle.minX, y: rectangle.maxY)])
    }

    public func contains(_ point: CGPoint) -> Bool {
        guard point.x.isFinite, point.y.isFinite,
              bounds.insetBy(dx: -0.0001, dy: -0.0001).contains(point) else { return false }
        var inside = false
        for (a, b) in edges {
            if Self.distance(point, to: a, b) <= 0.0001 { return true }
            if (a.y > point.y) != (b.y > point.y),
               point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
        }
        return inside
    }

    /// Includes segments crossing the region even if neither endpoint is inside.
    public func intersects(polyline: [CGPoint], tolerance: CGFloat = 0) -> Bool {
        guard !polyline.isEmpty, polyline.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              tolerance.isFinite, tolerance >= 0 else { return false }
        if polyline.contains(where: contains) { return true }
        for point in polyline where edges.contains(where: { Self.distance(point, to: $0.0, $0.1) <= tolerance }) { return true }
        for (a, b) in zip(polyline, polyline.dropFirst()) {
            for (c, d) in edges {
                if Self.segmentsIntersect(a, b, c, d) { return true }
                if tolerance > 0, min(Self.distance(a, to: c, d), Self.distance(b, to: c, d),
                                      Self.distance(c, to: a, b), Self.distance(d, to: a, b)) <= tolerance { return true }
            }
        }
        return false
    }

    public func intersects(_ element: PageElement) -> Bool {
        let corners = Self.corners(of: element)
        guard corners.count == 4, let shape = SelectionRegion(polygon: corners) else { return false }
        return intersects(polyline: corners + [corners[0]]) || polygon.contains(where: shape.contains)
    }

    public static func corners(of element: PageElement) -> [CGPoint] {
        let frame = element.frame
        guard [frame.x, frame.y, frame.width, frame.height, element.rotation].allSatisfy(\.isFinite),
              frame.width > 0, frame.height > 0 else { return [] }
        let center = CGPoint(x: frame.x + frame.width / 2, y: frame.y + frame.height / 2)
        let c = cos(element.rotation), s = sin(element.rotation)
        return [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)].map { x, y in
            let dx = x * frame.width, dy = y * frame.height
            return CGPoint(x: center.x + dx * c - dy * s, y: center.y + dx * s + dy * c)
        }
    }

    public static func bounds(of element: PageElement) -> CGRect { boundingRect(corners(of: element)) }

    private var edges: [(CGPoint, CGPoint)] { Array(zip(polygon, polygon.dropFirst() + [polygon[0]])) }

    private static func boundingRect(_ points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .null }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func distance(_ p: CGPoint, to a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = dx * dx + dy * dy
        let t = length > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length)) : 0
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    private static func segmentsIntersect(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Bool {
        func cross(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat {
            (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
        }
        let ac = cross(a, b, c), ad = cross(a, b, d), ca = cross(c, d, a), cb = cross(c, d, b)
        if ((ac > 0 && ad < 0) || (ac < 0 && ad > 0)) && ((ca > 0 && cb < 0) || (ca < 0 && cb > 0)) { return true }
        return (abs(ac) <= 0.0001 && distance(c, to: a, b) <= 0.0001)
            || (abs(ad) <= 0.0001 && distance(d, to: a, b) <= 0.0001)
            || (abs(ca) <= 0.0001 && distance(a, to: c, d) <= 0.0001)
            || (abs(cb) <= 0.0001 && distance(b, to: c, d) <= 0.0001)
    }
}
