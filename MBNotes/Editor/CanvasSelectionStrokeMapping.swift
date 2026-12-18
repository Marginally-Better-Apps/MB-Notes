import Foundation
import NoteEngine
import PencilKit

/// Selection indices refer to the proposed drawing; board publication may reorder
/// chunks chronologically. Match exact public native strokes before reusing indices.
enum CanvasSelectionStrokeMapping {
    /// Durable Board painter keys identify which proposed stroke was published,
    /// even when native serialization normalizes public RGBA scalar precision.
    struct Publication {
        private let proposed: PKDrawing
        private let published: PKDrawing
        private let proposedOrders: [WhiteboardPainterOrder]
        private let publishedIndices: [WhiteboardPainterOrder: Int]
        private let storageRevision: UInt64
        private let origin: CGPoint

        init?(proposed: PKDrawing, proposedOrders: [WhiteboardPainterOrder], published: PKDrawing, publishedOrders: [WhiteboardPainterOrder],
              storageRevision: UInt64, origin: CGPoint) {
            guard proposed.strokes.count == proposedOrders.count, published.strokes.count == publishedOrders.count,
                  Set(proposedOrders).count == proposedOrders.count, Set(publishedOrders).count == publishedOrders.count else { return nil }
            self.proposed = proposed; self.published = published; self.proposedOrders = proposedOrders
            self.storageRevision = storageRevision; self.origin = origin
            publishedIndices = Dictionary(uniqueKeysWithValues: publishedOrders.enumerated().map { ($0.element, $0.offset) })
        }

        func indices(from proposed: PKDrawing, to published: PKDrawing, selected: Set<Int>, storageRevision: UInt64?, origin: CGPoint) -> Set<Int>? {
            guard self.storageRevision == storageRevision, self.origin == origin,
                  InkContentEquality.equal(self.proposed, proposed), InkContentEquality.equal(self.published, published),
                  selected.allSatisfy({ proposedOrders.indices.contains($0) }) else { return nil }
            var result = Set<Int>()
            for index in selected {
                guard let publishedIndex = publishedIndices[proposedOrders[index]] else { return nil }
                result.insert(publishedIndex)
            }
            return result
        }
    }

    private final class Occurrences {
        let representative: PKStroke
        var proposedCount = 0
        var selectedCount = 0
        var published: [Int] = []
        var cursor = 0
        init(_ stroke: PKStroke) { representative = stroke }
    }

    static func indices(from proposed: PKDrawing, to published: PKDrawing, selected: Set<Int>) -> Set<Int>? {
        let proposedStrokes = proposed.strokes, publishedStrokes = published.strokes
        guard selected.allSatisfy({ proposedStrokes.indices.contains($0) }) else { return nil }
        guard !selected.isEmpty else { return [] }
        if InkContentEquality.equal(proposed, published) { return selected }
        var buckets: [InkContentEquality.Key: [Occurrences]] = [:]
        func occurrences(for stroke: PKStroke) -> Occurrences {
            let key = InkContentEquality.key(for: stroke)
            // Normally one representative per exact-content hash. Distinct
            // contents sharing a hash remain separate after exact verification.
            if let existing = buckets[key]?.first(where: { InkContentEquality.equal($0.representative, stroke) }) {
                return existing
            }
            let group = Occurrences(stroke)
            buckets[key, default: []].append(group)
            return group
        }
        var selectedGroups: [Int: Occurrences] = [:]
        for (index, stroke) in proposedStrokes.enumerated() {
            let group = occurrences(for: stroke)
            group.proposedCount += 1
            if selected.contains(index) { group.selectedCount += 1; selectedGroups[index] = group }
        }
        for (index, stroke) in publishedStrokes.enumerated() { occurrences(for: stroke).published.append(index) }
        var mapped = Set<Int>()
        for index in selected.sorted() {
            guard let group = selectedGroups[index], group.cursor < group.published.count else { return nil }
            // Whole groups of twins are consumable once each. A partially
            // selected indistinguishable group cannot prove original identity.
            guard group.selectedCount == group.proposedCount else { return nil }
            let match = group.published[group.cursor]
            group.cursor += 1
            mapped.insert(match)
        }
        return mapped
    }
}
