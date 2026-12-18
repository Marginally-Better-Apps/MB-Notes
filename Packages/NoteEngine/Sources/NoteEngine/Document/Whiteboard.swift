import CoreGraphics
import Foundation

public struct CanvasPoint: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double = 0, y: Double = 0) { self.x = x; self.y = y }
    public var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

/// A small immutable ink file, with its own local origin and world-space bounds.
public struct WhiteboardChunk: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var origin: CanvasPoint
    public var bounds: Rect
    public var strokeCount: Int
    public var painterOrders: [WhiteboardPainterOrder]?
    public init(id: UUID = UUID(), origin: CanvasPoint, bounds: Rect, strokeCount: Int,
                painterOrders: [WhiteboardPainterOrder]? = nil) {
        self.id = id; self.origin = origin; self.bounds = bounds; self.strokeCount = strokeCount
        self.painterOrders = painterOrders
    }
    private enum CodingKeys: String, CodingKey { case id, origin, bounds, strokeCount, painterOrders }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        origin = try values.decode(CanvasPoint.self, forKey: .origin)
        bounds = try values.decode(Rect.self, forKey: .bounds)
        strokeCount = try values.decode(Int.self, forKey: .strokeCount)
        guard strokeCount >= 0 else {
            throw DecodingError.dataCorruptedError(forKey: .strokeCount, in: values,
                debugDescription: "A whiteboard chunk cannot have a negative stroke count.")
        }
        painterOrders = try values.decodeIfPresent([WhiteboardPainterOrder].self, forKey: .painterOrders)
        if let painterOrders {
            guard painterOrders.count == strokeCount, painterOrders.allSatisfy({ $0.index >= 0 }),
                  Set(painterOrders).count == painterOrders.count else {
                throw DecodingError.dataCorruptedError(forKey: .painterOrders, in: values,
                    debugDescription: "Ink order metadata must contain one unique nonnegative key for each stored stroke.")
            }
        }
    }
    public var worldBounds: CGRect { CGRect(x: bounds.x, y: bounds.y, width: bounds.width, height: bounds.height) }
}

public struct WhiteboardSpec: Codable, Hashable, Sendable {
    public var chunks: [WhiteboardChunk]
    public var elements: [PageElement]
    public var center: CanvasPoint
    public var zoom: Double
    public init(chunks: [WhiteboardChunk] = [], elements: [PageElement] = [], center: CanvasPoint = CanvasPoint(), zoom: Double = 1) {
        self.chunks = chunks; self.elements = elements; self.center = center; self.zoom = zoom
    }
    private enum CodingKeys: String, CodingKey { case chunks, elements, center, zoom }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        chunks = try values.decode([WhiteboardChunk].self, forKey: .chunks)
        elements = try values.decodeIfPresent([PageElement].self, forKey: .elements) ?? []
        center = try values.decode(CanvasPoint.self, forKey: .center)
        zoom = try values.decode(Double.self, forKey: .zoom)
    }
}

public struct CanvasCell: Hashable, Sendable {
    public static let side: Double = 2048
    public var x: Int
    public var y: Int
    public init(x: Int, y: Int) { self.x = x; self.y = y }
    public init(point: CGPoint) {
        // World coordinates stay doubles; PencilKit receives only small local coordinates.
        x = Self.coordinate(point.x); y = Self.coordinate(point.y)
    }
    private static func coordinate(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(max(-9e12, min(9e12, floor(value / side))))
    }
    public var origin: CanvasPoint { CanvasPoint(x: Double(x) * Self.side, y: Double(y) * Self.side) }
}

/// Queries depend on nearby cells, rather than the total number of strokes in the board.
/// Very long strokes use a separate overflow set instead of allocating millions of cells.
public struct WhiteboardSpatialIndex: Sendable {
    private var chunks: [UUID: WhiteboardChunk] = [:]
    private var cells: [CanvasCell: Set<UUID>] = [:]
    private var memberships: [UUID: [CanvasCell]] = [:]
    private var overflow = Set<UUID>()

    public init(chunks: [WhiteboardChunk] = []) { for chunk in chunks { insert(chunk) } }
    public var count: Int { chunks.count }
    public func chunk(for id: UUID) -> WhiteboardChunk? { chunks[id] }

    public mutating func insert(_ chunk: WhiteboardChunk) {
        remove(chunk.id)
        guard valid(chunk.worldBounds) else { return }
        chunks[chunk.id] = chunk
        guard let occupied = cellRange(chunk.worldBounds, limit: 256) else { overflow.insert(chunk.id); return }
        memberships[chunk.id] = occupied
        for cell in occupied { cells[cell, default: []].insert(chunk.id) }
    }

    public mutating func remove(_ id: UUID) {
        chunks[id] = nil
        overflow.remove(id)
        for cell in memberships.removeValue(forKey: id) ?? [] {
            cells[cell]?.remove(id)
            if cells[cell]?.isEmpty == true { cells[cell] = nil }
        }
    }

    public func intersecting(_ viewport: CGRect) -> Set<UUID> {
        guard valid(viewport) else { return [] }
        guard let nearby = cellRange(viewport, limit: 4096) else {
            return Set(chunks.values.filter { $0.worldBounds.intersects(viewport) }.map(\.id))
        }
        var candidates = overflow
        for cell in nearby { candidates.formUnion(cells[cell] ?? []) }
        return Set(candidates.filter { chunks[$0]?.worldBounds.intersects(viewport) == true })
    }

    private func valid(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && rect.width > 0 && rect.height > 0 && rect.minX.isFinite && rect.minY.isFinite
    }

    private func cellRange(_ rect: CGRect, limit: Int) -> [CanvasCell]? {
        let first = CanvasCell(point: rect.origin)
        let last = CanvasCell(point: CGPoint(x: rect.maxX, y: rect.maxY))
        let width = last.x - first.x + 1
        let height = last.y - first.y + 1
        guard width > 0, height > 0, width <= limit, height <= limit, width <= limit / height else { return nil }
        return (first.y...last.y).flatMap { y in (first.x...last.x).map { CanvasCell(x: $0, y: y) } }
    }
}

public struct WhiteboardUndoEntry: Codable, Sendable {
    public var before: [WhiteboardChunk]
    public var after: [WhiteboardChunk]
    public var beforeElements: [PageElement]?
    public var afterElements: [PageElement]?
    public init(before: [WhiteboardChunk], after: [WhiteboardChunk], beforeElements: [PageElement]? = nil, afterElements: [PageElement]? = nil) {
        self.before = before; self.after = after
        self.beforeElements = beforeElements; self.afterElements = afterElements
    }
}

public struct WhiteboardUndoJournal: Codable, Sendable {
    public var noteID: UUID
    public var current: [WhiteboardChunk]
    public var currentElements: [PageElement]?
    /// Additive resource definitions also cover objects retained by undo and redo.
    /// Missing in legacy journals, which continue using the manifest's resources.
    public var currentEmbedded: EmbeddedResources?
    public var undo: [WhiteboardUndoEntry]
    public var redo: [WhiteboardUndoEntry]
    public var center: CanvasPoint?
    public var zoom: Double?
    /// Missing in legacy journals. Package storage advances this after each durable write.
    public var storageRevision: UInt64?
    public init(noteID: UUID, current: [WhiteboardChunk]) { self.noteID = noteID; self.current = current; undo = []; redo = [] }
    public var referencedIDs: Set<UUID> {
        Set(current.map(\.id) + (undo + redo).flatMap { $0.before.map(\.id) + $0.after.map(\.id) })
    }
    public mutating func push(_ entry: WhiteboardUndoEntry) {
        undo.append(entry)
        undo = Array(undo.suffix(100))
        redo = []
    }
}
