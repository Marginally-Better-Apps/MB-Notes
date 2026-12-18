import Foundation

public extension WhiteboardUndoJournal {
    /// Definitions belong to current content and both retained history stacks.
    /// Discarded edits do not keep otherwise unreachable resources indefinitely.
    func retainedResources(in manifest: NoteManifest, catalog: PackCatalog) -> EmbeddedResources {
        var source = manifest
        if let embedded = currentEmbedded {
            source.embedded.papers.merge(embedded.papers) { current, _ in current }
            source.embedded.covers.merge(embedded.covers) { current, _ in current }
            source.embedded.stickers.merge(embedded.stickers) { current, _ in current }
        }
        var references = Set<ContentRef>()
        func retain(_ elements: [PageElement]?) {
            for element in elements ?? [] {
                if let ref = element.sticker { references.insert(ref) }
            }
        }
        retain(currentElements)
        for entry in undo {
            retain(entry.beforeElements)
            retain(entry.afterElements)
        }
        for entry in redo {
            retain(entry.beforeElements)
            retain(entry.afterElements)
        }
        NoteFactory.embedResources(in: &source, catalog: catalog, retainingStickerReferences: references)
        return source.embedded
    }
}
