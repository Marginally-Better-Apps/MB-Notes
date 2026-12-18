import Foundation

public enum ShapeType: String, Codable, CaseIterable, Sendable {
    case line, arrow, rectangle, ellipse, triangle, diamond, star

    public var isClosed: Bool { self != .line && self != .arrow }
}

public enum ShapeDash: String, Codable, CaseIterable, Sendable {
    case solid, dashed, dotted

    public func lengths(lineWidth: Double) -> [Double] {
        let width = lineWidth.isFinite ? max(0.5, lineWidth) : 2
        switch self {
        case .solid: return []
        case .dashed: return [width * 4, width * 3]
        case .dotted: return [width * 0.1, width * 2.5]
        }
    }
}

/// A connector endpoint attached to the unit-coordinate edge of another element.
public struct ShapeAttachment: Codable, Hashable, Sendable {
    public var elementID: UUID
    public var x: Double
    public var y: Double

    public init(elementID: UUID, x: Double, y: Double) {
        self.elementID = elementID
        self.x = x
        self.y = y
    }
}

/// Editable vector artwork, independent of PencilKit ink and content packs.
public struct ShapeContent: Codable, Hashable, Sendable {
    public var type: ShapeType
    public var strokeColor: String
    public var fillColor: String?
    public var lineWidth: Double
    public var dash: ShapeDash
    public var label: String
    public var labelColor: String
    public var labelSize: Double
    public var isLocked: Bool
    public var startAttachment: ShapeAttachment?
    public var endAttachment: ShapeAttachment?

    public init(type: ShapeType = .rectangle, strokeColor: String = "#4C3AD6", fillColor: String? = nil,
                lineWidth: Double = 2, dash: ShapeDash = .solid, label: String = "",
                labelColor: String = "#1C1B2E", labelSize: Double = 17, isLocked: Bool = false,
                startAttachment: ShapeAttachment? = nil, endAttachment: ShapeAttachment? = nil) {
        self.type = type
        self.strokeColor = strokeColor
        self.fillColor = fillColor
        self.lineWidth = lineWidth
        self.dash = dash
        self.label = label
        self.labelColor = labelColor
        self.labelSize = labelSize
        self.isLocked = isLocked
        self.startAttachment = startAttachment
        self.endAttachment = endAttachment
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(ShapeType.self, forKey: .type) ?? .rectangle
        strokeColor = try c.decodeIfPresent(String.self, forKey: .strokeColor) ?? "#4C3AD6"
        fillColor = try c.decodeIfPresent(String.self, forKey: .fillColor)
        lineWidth = try c.decodeIfPresent(Double.self, forKey: .lineWidth) ?? 2
        dash = try c.decodeIfPresent(ShapeDash.self, forKey: .dash) ?? .solid
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        labelColor = try c.decodeIfPresent(String.self, forKey: .labelColor) ?? "#1C1B2E"
        labelSize = try c.decodeIfPresent(Double.self, forKey: .labelSize) ?? 17
        isLocked = try c.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        startAttachment = try c.decodeIfPresent(ShapeAttachment.self, forKey: .startAttachment)
        endAttachment = try c.decodeIfPresent(ShapeAttachment.self, forKey: .endAttachment)
    }
}
