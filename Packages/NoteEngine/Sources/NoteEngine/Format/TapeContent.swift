import Foundation

/// A removable study cover. Revealing it changes presentation, never the covered content.
public struct TapeContent: Codable, Hashable, Sendable {
    public var color: String
    public var isRevealed: Bool

    public init(color: String = "#FFA678", isRevealed: Bool = false) {
        self.color = color
        self.isRevealed = isRevealed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#FFA678"
        isRevealed = try c.decodeIfPresent(Bool.self, forKey: .isRevealed) ?? false
    }
}
