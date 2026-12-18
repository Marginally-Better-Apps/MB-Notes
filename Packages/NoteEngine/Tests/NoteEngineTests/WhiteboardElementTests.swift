import Foundation
import Testing
@testable import NoteEngine

@Suite struct WhiteboardElementTests {
    @Test func oldBoardsDecodeWithoutElements() throws {
        let data = Data(#"{"chunks":[],"center":{"x":-1000,"y":4000},"zoom":1.5}"#.utf8)
        let spec = try NoteJSON.decoder.decode(WhiteboardSpec.self, from: data)
        #expect(spec.elements.isEmpty)
        #expect(spec.center == CanvasPoint(x: -1000, y: 4000))
        #expect(spec.zoom == 1.5)
    }
    @Test func elementGeometryAndHistoryRoundTripAtDistantCoordinates() throws {
        let text = PageElement.text("Persistent text", frame: Rect(x: 10_000_000, y: -10_000_000, width: 150, height: 100))
        let spec = WhiteboardSpec(elements: [text])
        let decoded = try NoteJSON.decoder.decode(WhiteboardSpec.self, from: NoteJSON.encoder.encode(spec))
        #expect(decoded == spec)
        var journal = WhiteboardUndoJournal(noteID: UUID(), current: [])
        journal.currentElements = [text]
        journal.push(WhiteboardUndoEntry(before: [], after: [], beforeElements: [], afterElements: [text]))
        let restored = try NoteJSON.decoder.decode(WhiteboardUndoJournal.self, from: NoteJSON.encoder.encode(journal))
        #expect(restored.currentElements == [text])
        #expect(restored.undo.first?.beforeElements == [])
        #expect(restored.undo.first?.afterElements == [text])
    }
}
