import NoteEngine
import NoteIntelligence
import PencilKit

/// Serializes package writes on the main actor and preserves derived metadata across saves.
/// Closing and backgrounding keep their synchronous durability contract.
@MainActor
final class NotePersistenceService {
    private let package: NotePackage
    private var savedInk: [UUID: Data] = [:]

    init(package: NotePackage) { self.package = package }

    func rememberInk(_ data: Data, for pageID: UUID) { savedInk[pageID] = data }

    func saveManifest(_ manifest: inout NoteManifest, catalog: PackCatalog,
                      retaining resources: EmbeddedResources? = nil) throws {
        if let latest = try? package.readManifest(), latest.id == manifest.id {
            manifest.tags = Array(Set(manifest.tags + latest.tags)).sorted()
        }
        manifest.modifiedAt = Date()
        NoteFactory.embedResources(in: &manifest, catalog: catalog)
        if let resources {
            // Resources reachable through Undo/Redo must survive a save while
            // their objects are temporarily absent from the current canvas.
            manifest.embedded.papers.merge(resources.papers) { _, retained in retained }
            manifest.embedded.covers.merge(resources.covers) { _, retained in retained }
            manifest.embedded.stickers.merge(resources.stickers) { _, retained in retained }
        }
        try package.writeManifest(manifest)
    }

    func save(_ manifest: inout NoteManifest, catalog: PackCatalog, drawings: [UUID: PKDrawing],
              orphanedPages: Set<UUID>, canUndo: Bool) throws -> Set<UUID> {
        try saveManifest(&manifest, catalog: catalog)
        for page in manifest.pages {
            let data: Data
            if let drawing = drawings[page.id], !drawing.strokes.isEmpty {
                data = try InkDrawingArchive.data(for: drawing)
            } else { data = Data() }
            if savedInk[page.id] != data {
                try package.writeInk(data, for: page.id)
                savedInk[page.id] = data
            }
        }
        guard !canUndo else { return [] }
        let removed = orphanedPages.subtracting(manifest.pages.map(\.id))
        for id in removed {
            package.removePageFiles(id)
            savedInk[id] = nil
        }
        return removed
    }

    /// The exact persisted revision includes identity, pages, title and modification time.
    /// Read and conditional write have no suspension point on the same actor as editor saves.
    func manifestRevision() throws -> Data {
        try Data(contentsOf: package.url.appendingPathComponent(NotePackage.manifestName))
    }

    @discardableResult
    func mergeInferredTags(_ topics: [String], ifUnchanged revision: Data) throws -> Bool {
        guard !topics.isEmpty, try manifestRevision() == revision else { return false }
        var latest = try package.readManifest()
        let tags = Array(Set(latest.tags + topics)).sorted()
        guard tags != latest.tags else { return true }
        latest.tags = tags
        try package.writeManifest(latest)
        return true
    }

    func inferTags(from text: String) {
        guard let revision = try? manifestRevision() else { return }
        Task { [self] in
            let topics = await Task.detached { await TextInsights.topics(for: text) }.value
            // Topics are optional derived data. Failure must not prevent the source note closing.
            _ = try? mergeInferredTags(topics, ifUnchanged: revision)
        }
    }
}
