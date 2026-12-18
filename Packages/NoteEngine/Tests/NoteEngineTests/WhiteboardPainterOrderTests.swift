import Foundation
import Testing
@testable import NoteEngine

@Suite struct WhiteboardPainterOrderTests {
    @Test func missingLegacyFieldUsesImmutableChunkAndStoredStrokeOrder() throws {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let original = WhiteboardChunk(id: id, origin: CanvasPoint(), bounds: Rect(x: 0, y: 0, width: 100, height: 20), strokeCount: 3)
        let bytes = try NoteJSON.encoder.encode(original)
        let json = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(json["painterOrders"] == nil)
        let decoded = try NoteJSON.decoder.decode(WhiteboardChunk.self, from: bytes)
        #expect(decoded.painterOrders == nil)
        #expect(decoded.painterOrder(at: 0) == WhiteboardPainterOrder(source: id, index: 0))
        #expect(decoded.painterOrder(at: 0) < decoded.painterOrder(at: 2))
    }

    @Test func replacementAndSplitFilesRetainOriginalKeysThroughManifestAndJournalEncoding() throws {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let original = WhiteboardChunk(id: id, origin: CanvasPoint(), bounds: Rect(x: 0, y: 0, width: 100, height: 20), strokeCount: 3)
        let left = WhiteboardChunk(origin: CanvasPoint(), bounds: original.bounds, strokeCount: 2,
                                  painterOrders: [original.painterOrder(at: 0), original.painterOrder(at: 1)])
        let right = WhiteboardChunk(origin: CanvasPoint(x: 2048), bounds: original.bounds, strokeCount: 1,
                                   painterOrders: [original.painterOrder(at: 2)])
        var journal = WhiteboardUndoJournal(noteID: UUID(), current: [original])
        journal.push(WhiteboardUndoEntry(before: [original], after: [left, right]))
        journal.current = [left, right]
        let decoded = try NoteJSON.decoder.decode(WhiteboardUndoJournal.self, from: NoteJSON.encoder.encode(journal))
        #expect(try NoteJSON.encoder.encode(decoded) == NoteJSON.encoder.encode(journal))
        #expect(decoded.current == [left, right])
        #expect(decoded.undo[0].before[0].painterOrder(at: 2) == decoded.undo[0].after[1].painterOrder(at: 0))
        let restored = try NoteJSON.decoder.decode(WhiteboardSpec.self, from: NoteJSON.encoder.encode(WhiteboardSpec(chunks: [left, right])))
        #expect(restored.chunks[0].painterOrder(at: 0) == original.painterOrder(at: 0))
        #expect(restored.chunks[1].painterOrder(at: 0) == original.painterOrder(at: 2))
    }

    @Test(arguments: ["extra", "missing", "negativeIndex", "duplicate", "negativeCount"])
    func malformedPresentMetadataIsRejectedBeforeAnUnusedGenerationCanPoisonTheBoard(reason: String) throws {
        let id = UUID(), first = WhiteboardPainterOrder(source: id, index: 0)
        var orders = [first, WhiteboardPainterOrder(source: id, index: 1)]
        var count = 2
        switch reason {
        case "extra": orders.append(WhiteboardPainterOrder(generation: UInt64.max, source: id, index: 2))
        case "missing": orders.removeLast()
        case "negativeIndex": orders[1] = WhiteboardPainterOrder(source: id, index: -1)
        case "duplicate": orders[1] = first
        default: count = -1
        }
        let chunk = WhiteboardChunk(id: id, origin: CanvasPoint(), bounds: Rect(x: 0, y: 0, width: 100, height: 20),
                                   strokeCount: count, painterOrders: orders)
        let bytes = try NoteJSON.encoder.encode(chunk)
        #expect(throws: DecodingError.self) { try NoteJSON.decoder.decode(WhiteboardChunk.self, from: bytes) }
    }

    @Test func generationAndOccurrenceTakePriorityOverNewFileUUID() {
        let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let last = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!
        let existing = WhiteboardPainterOrder(generation: 0, source: last, index: 20)
        let appended = WhiteboardPainterOrder(generation: 1, source: first, index: 0)
        #expect(existing < appended)
        #expect(WhiteboardPainterOrder(generation: 1, source: first, index: 0)
            < WhiteboardPainterOrder(generation: 1, source: first, index: 1))
        #expect(WhiteboardPainterOrder(generation: UInt64.max, source: last, index: Int.max) > appended)
    }
}

#if canImport(UIKit)
import PencilKit
import UIKit

@MainActor @Suite struct WhiteboardNativePainterOrderTests {
    private func source(_ color: UIColor) -> PKStroke {
        let points = (0...4).map { index in
            PKStrokePoint(location: CGPoint(x: 20 + index * 10, y: 40), timeOffset: Double(index) * 0.01,
                size: CGSize(width: 6, height: 6), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        }
        return PKStroke(ink: PKInk(.pen, color: color),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)), randomSeed: 99)
    }

    @Test func unchangedTwinIsReservedBeforeEditedIdentityAndBothEditedOccurrencesKeepPriorOrder() throws {
        let red = source(.red), blue = source(.blue)
        let id = UUID(), keys = [WhiteboardPainterOrder(source: id, index: 0), WhiteboardPainterOrder(source: id, index: 1)]
        let originals = [WhiteboardOrderedStroke(stroke: red, order: keys[0]), WhiteboardOrderedStroke(stroke: blue, order: keys[1])]
        let drawing = PKDrawing(strokes: [red, blue])
        let one = InkEditing.recoloring(drawing, indices: [0], colorHex: "#FFFF00")
        #expect(try WhiteboardPainterOrdering.assigned(to: one, originals: originals, nextGeneration: 1, source: UUID()) == keys)
        let both = InkEditing.recoloring(drawing, indices: [0, 1], colorHex: "#00FF00")
        #expect(try WhiteboardPainterOrdering.assigned(to: both, originals: originals, nextGeneration: 1, source: UUID()) == keys)
        let pasted = PKDrawing(strokes: drawing.strokes + drawing.transformed(using: CGAffineTransform(translationX: 20, y: 0)).strokes)
        let assigned = try WhiteboardPainterOrdering.assigned(to: pasted, originals: originals, nextGeneration: 1, source: UUID())
        #expect(Array(assigned.prefix(2)) == keys)
        #expect(assigned[2].generation == 1 && assigned[3].generation == 1 && assigned[2] < assigned[3])
        #expect(keys[1] < assigned[2])
    }

    @Test func largeRepeatedNativeIdentityKeepsEveryLayerDuringReorderingAndWholeGroupRecolor() throws {
        let count = 8192, id = UUID(), shared = source(.red)
        let strokes = (0..<count).map { index -> PKStroke in
            var stroke = shared
            stroke.ink = PKInk(.pen, color: UIColor(red: CGFloat(index % 256) / 255,
                green: CGFloat(index / 256) / 255, blue: 0.5, alpha: 1))
            return stroke
        }
        let keys = (0..<count).map { WhiteboardPainterOrder(source: id, index: $0) }
        let originals = zip(strokes, keys).map { WhiteboardOrderedStroke(stroke: $0.0, order: $0.1) }
        let started = ContinuousClock.now
        var reversed = Array(strokes.reversed())
        reversed[count - 1].ink = PKInk(.pen, color: .yellow)
        let reordered = try WhiteboardPainterOrdering.assigned(to: PKDrawing(strokes: reversed), originals: originals,
                                                               nextGeneration: 1, source: UUID())
        #expect(reordered == Array(keys.reversed()), "Editing one layer must reserve all 8191 unchanged native peers first")
        let edited = strokes.map { stroke -> PKStroke in
            var changed = stroke; changed.ink = PKInk(.pen, color: .yellow); return changed
        }
        let recolored = try WhiteboardPainterOrdering.assigned(to: PKDrawing(strokes: edited), originals: originals,
                                                              nextGeneration: 1, source: UUID())
        #expect(recolored == keys, "A whole-group recolor must keep all 8192 prior occurrence layers")
        #expect(started.duration(to: .now) < .seconds(10), "Viewport-sized repeated identities must remain responsive")
    }

    @Test func exhaustedGenerationRejectsNewInkWithoutBlockingAnExistingStrokeEdit() throws {
        let stroke = source(.red), key = WhiteboardPainterOrder(generation: UInt64.max, source: UUID(), index: 0)
        let original = [WhiteboardOrderedStroke(stroke: stroke, order: key)]
        let changed = InkEditing.recoloring(PKDrawing(strokes: [stroke]), indices: [0], colorHex: "#FFFF00")
        #expect(try WhiteboardPainterOrdering.assigned(to: changed, originals: original, nextGeneration: nil, source: UUID()) == [key])
        let added = PKDrawing(strokes: [stroke, source(.blue)])
        #expect(throws: WhiteboardPainterOrdering.OrderingError.self) {
            try WhiteboardPainterOrdering.assigned(to: added, originals: original, nextGeneration: nil, source: UUID())
        }
    }
}
#endif
