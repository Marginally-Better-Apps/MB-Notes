import Testing
@testable import NoteEngine

@Suite struct WhiteboardHistoryResourcesTests {
    @Test func retainsCurrentUndoAndRedoDefinitionsButDropsUnreachableResources() {
        var manifest = NoteFactory.whiteboard(title: "Ownership", accentColor: "#8056F6")
        let refs = ["current", "undo", "redo", "discarded"].map { ContentRef(packID: "external", itemID: $0) }
        let elements = refs.map { PageElement(kind: .sticker, frame: Rect(x: 0, y: 0, width: 80, height: 80), sticker: $0) }
        let definitions = Dictionary(uniqueKeysWithValues: refs.map { ($0.rawValue,
            StickerDefinition(id: $0.itemID, name: $0.itemID, emoji: "✦")) })
        manifest.whiteboard?.elements = [elements[0]]
        var journal = WhiteboardUndoJournal(noteID: manifest.id, current: [])
        journal.currentElements = [elements[0]]
        journal.currentEmbedded = EmbeddedResources(stickers: definitions)
        journal.undo = [WhiteboardUndoEntry(before: [], after: [], beforeElements: [elements[1]], afterElements: [])]
        journal.redo = [WhiteboardUndoEntry(before: [], after: [], beforeElements: [], afterElements: [elements[2]])]
        let retained = journal.retainedResources(in: manifest, catalog: .empty)
        #expect(Set(retained.stickers.keys) == Set(refs.prefix(3).map(\.rawValue)))
        for ref in refs.prefix(3) { #expect(retained.stickers[ref.rawValue] == definitions[ref.rawValue]) }
        journal.undo = []; journal.redo = []
        let trimmed = journal.retainedResources(in: manifest, catalog: .empty)
        #expect(Set(trimmed.stickers.keys) == Set([refs[0].rawValue]))
    }
}
