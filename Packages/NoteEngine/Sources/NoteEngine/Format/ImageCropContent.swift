import Foundation

public struct ImageCropPoint: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// A nondestructive image crop in normalized source-image coordinates.
public struct ImageCropContent: Codable, Hashable, Sendable {
    public var rect: Rect
    public var polygon: [ImageCropPoint]

    public init(rect: Rect = Rect(x: 0, y: 0, width: 1, height: 1), polygon: [ImageCropPoint] = []) {
        self.rect = rect
        self.polygon = polygon
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rect = try c.decodeIfPresent(Rect.self, forKey: .rect) ?? Rect(x: 0, y: 0, width: 1, height: 1)
        polygon = try c.decodeIfPresent([ImageCropPoint].self, forKey: .polygon) ?? []
    }

    public var normalizedPolygon: [ImageCropPoint] {
        polygon.filter { $0.x.isFinite && $0.y.isFinite }.prefix(2000).map {
            ImageCropPoint(x: min(1, max(0, $0.x)), y: min(1, max(0, $0.y)))
        }
    }

    public var hasValidPolygon: Bool {
        let points = normalizedPolygon
        guard points.count >= 3 else { return false }
        var twiceArea = 0.0
        for index in points.indices {
            let next = points[(index + 1) % points.count]
            twiceArea += points[index].x * next.y - next.x * points[index].y
        }
        return abs(twiceArea) > 0.0004
    }

    public var normalizedRect: Rect {
        if hasValidPolygon {
            let points = normalizedPolygon
            let x = points.map(\.x).min()!, y = points.map(\.y).min()!
            return Rect(x: x, y: y, width: points.map(\.x).max()! - x, height: points.map(\.y).max()! - y)
        }
        guard rect.x.isFinite, rect.y.isFinite, rect.width.isFinite, rect.height.isFinite,
              rect.width > 0, rect.height > 0 else { return Rect(x: 0, y: 0, width: 1, height: 1) }
        let x = min(0.999, max(0, rect.x)), y = min(0.999, max(0, rect.y))
        return Rect(x: x, y: y, width: min(1 - x, max(0.001, rect.width)), height: min(1 - y, max(0.001, rect.height)))
    }
}
