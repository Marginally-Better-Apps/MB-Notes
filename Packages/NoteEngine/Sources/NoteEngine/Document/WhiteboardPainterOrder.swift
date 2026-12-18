import Foundation

/// Chronology remains primary; this durable key orders strokes whose dates tie.
public struct WhiteboardPainterOrder: Codable, Hashable, Sendable, Comparable {
    public let generation: UInt64
    public let source: UUID
    public let index: Int

    public init(generation: UInt64 = 0, source: UUID, index: Int) {
        self.generation = generation; self.source = source; self.index = index
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.generation != rhs.generation { return lhs.generation < rhs.generation }
        if lhs.source != rhs.source { return lhs.source.uuidString < rhs.source.uuidString }
        return lhs.index < rhs.index
    }
}

public extension WhiteboardChunk {
    /// Old packages establish their tie order from immutable chunk ID/local order.
    /// Replacement chunks carry these keys rather than deriving them from a new ID.
    func painterOrder(at index: Int) -> WhiteboardPainterOrder {
        if let painterOrders, painterOrders.indices.contains(index) { return painterOrders[index] }
        return WhiteboardPainterOrder(source: id, index: index)
    }
}

#if canImport(PencilKit)
import PencilKit

public struct WhiteboardOrderedStroke: Sendable {
    public let stroke: PKStroke
    public let order: WhiteboardPainterOrder
    public init(stroke: PKStroke, order: WhiteboardPainterOrder) { self.stroke = stroke; self.order = order }
}

/// Carries paint identity through in-place ink edits and assigns append order to new ink.
public enum WhiteboardPainterOrdering {
    private struct Identity: Hashable {
        let date: Date
        let seed: UInt32
        let count: Int
        init(_ stroke: PKStroke) { date = stroke.path.creationDate; seed = stroke.randomSeed; count = stroke.path.count }
    }

    public static func assigned(to drawing: PKDrawing, originals: [WhiteboardOrderedStroke],
                                nextGeneration: UInt64?, source: UUID) throws -> [WhiteboardPainterOrder] {
        let ordered = originals.sorted {
            $0.stroke.path.creationDate == $1.stroke.path.creationDate ? $0.order < $1.order
                : $0.stroke.path.creationDate < $1.stroke.path.creationDate
        }
        let proposed = drawing.strokes
        var occurrences: [Identity: [Int]] = [:]
        var exact: [InkContentEquality.Key: [Int]] = [:]
        for (index, original) in ordered.enumerated() {
            occurrences[Identity(original.stroke), default: []].append(index)
            exact[InkContentEquality.key(for: original.stroke), default: []].append(index)
        }
        var consumed = [Bool](repeating: false, count: ordered.count)
        var exactOffsets: [InkContentEquality.Key: Int] = [:]
        var occurrenceOffsets: [Identity: Int] = [:]
        var result = [WhiteboardPainterOrder?](repeating: nil, count: proposed.count)
        // Reserve unchanged occurrences first. Index exact public content once,
        // then verify candidates so a hash collision can never assign an identity.
        for (index, stroke) in proposed.enumerated() {
            let key = InkContentEquality.key(for: stroke)
            guard let candidates = exact[key] else { continue }
            var start = exactOffsets[key, default: 0]
            while start < candidates.count && consumed[candidates[start]] { start += 1 }
            exactOffsets[key] = start
            for position in start..<candidates.count where !consumed[candidates[position]] {
                let original = candidates[position]
                guard InkContentEquality.equal(ordered[original].stroke, stroke) else { continue }
                consumed[original] = true
                result[index] = ordered[original].order
                if position == start { exactOffsets[key] = start + 1 }
                break
            }
        }
        // In-place edits preserve path identity. Forward cursors consume remaining
        // prior occurrences without repeatedly shifting a large pasted array.
        for (index, stroke) in proposed.enumerated() where result[index] == nil {
            let key = Identity(stroke)
            let candidates = occurrences[key] ?? []
            var offset = occurrenceOffsets[key, default: 0]
            while offset < candidates.count && consumed[candidates[offset]] { offset += 1 }
            if offset < candidates.count {
                let original = candidates[offset]
                consumed[original] = true
                occurrenceOffsets[key] = offset + 1
                result[index] = ordered[original].order
            } else {
                occurrenceOffsets[key] = offset
                guard let nextGeneration else { throw OrderingError.generationExhausted }
                result[index] = WhiteboardPainterOrder(generation: nextGeneration, source: source, index: index)
            }
        }
        return result.map { $0! }
    }

    public enum OrderingError: LocalizedError {
        case generationExhausted
        public var errorDescription: String? { "This board's ink order metadata cannot accept another stroke." }
    }
}
#endif
