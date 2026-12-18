import NoteEngine
import PencilKit

/// Owns durable note history and the immutable ink files referenced by each snapshot.
@MainActor
final class NoteHistoryStore {
    private let package: NotePackage
    private var journal: NoteUndoJournal?
    private var ink: [UUID: (drawing: PKDrawing, path: String?)] = [:]

    init(package: NotePackage) { self.package = package }

    func snapshot(manifest: NoteManifest, catalog: PackCatalog, pageIndex: Int,
                  drawings: [UUID: PKDrawing], inkOverride: (UUID, PKDrawing)? = nil) throws -> NoteUndoSnapshot {
        var files: [UUID: String] = [:]
        for page in manifest.pages {
            let drawing = inkOverride?.0 == page.id ? inkOverride!.1 : drawings[page.id] ?? PKDrawing()
            if ink[page.id]?.drawing != drawing {
                let path = drawing.strokes.isEmpty ? nil : try package.writeUndoInk(InkDrawingArchive.data(for: drawing))
                ink[page.id] = (drawing, path)
            }
            if let path = ink[page.id]?.path { files[page.id] = path }
        }
        var embedded = manifest
        NoteFactory.embedResources(in: &embedded, catalog: catalog)
        return NoteUndoSnapshot(pages: manifest.pages, defaultPaper: manifest.defaultPaper,
                                pageIndex: pageIndex, ink: files, embedded: embedded.embedded)
    }

    func initialize(noteID: UUID, snapshot: NoteUndoSnapshot) throws {
        let candidate = NoteUndoJournal(noteID: noteID, initial: snapshot)
        try package.writeUndoJournal(candidate)
        journal = candidate
    }

    func restore(noteID: UUID) throws -> NoteUndoJournal? {
        guard var restored = try package.readUndoJournal(), restored.noteID == noteID else { return nil }
        restored.recoverPendingEdit()
        _ = try readDrawings(for: restored.current)
        try package.writeUndoJournal(restored)
        journal = restored
        return restored
    }

    func record(_ name: String, noteID: UUID, before: NoteUndoSnapshot, after: NoteUndoSnapshot) throws -> NoteUndoEntry? {
        guard !before.hasSameContent(as: after) else { return nil }
        var candidate = journal ?? NoteUndoJournal(noteID: noteID, initial: before)
        let entry = NoteUndoEntry(name: name, before: before, after: after)
        candidate.push(entry)
        try package.writeUndoJournal(candidate)
        journal = candidate
        return entry
    }

    struct Move {
        let snapshot: NoteUndoSnapshot
        let drawings: [UUID: PKDrawing]
    }

    /// Read and validate the candidate before either the durable or native cursor advances.
    func move(undoing: Bool) throws -> Move? {
        guard var candidate = journal,
              let snapshot = undoing ? candidate.undo() : candidate.redo() else { return nil }
        let drawings = try readDrawings(for: snapshot)
        try package.writeUndoJournal(candidate)
        journal = candidate
        remember(drawings, for: snapshot)
        return Move(snapshot: snapshot, drawings: drawings)
    }

    var currentJournal: NoteUndoJournal? { journal }

    func checkpoint(_ snapshot: NoteUndoSnapshot) throws {
        guard var candidate = journal else { return }
        candidate.checkpoint(snapshot)
        try package.writeUndoJournal(candidate)
        journal = candidate
    }

    func persist() throws {
        if let journal { try package.writeUndoJournal(journal) }
    }

    /// Read everything before changing the live note, so corrupt ink cannot half-apply undo.
    func drawings(for snapshot: NoteUndoSnapshot) throws -> [UUID: PKDrawing] {
        let restored = try readDrawings(for: snapshot)
        remember(restored, for: snapshot)
        return restored
    }

    private func readDrawings(for snapshot: NoteUndoSnapshot) throws -> [UUID: PKDrawing] {
        guard !snapshot.pages.isEmpty, Set(snapshot.pages.map(\.id)).count == snapshot.pages.count,
              Set(snapshot.ink.keys).isSubset(of: Set(snapshot.pages.map(\.id))) else { throw CocoaError(.fileReadCorruptFile) }
        var restored: [UUID: PKDrawing] = [:]
        for (id, path) in snapshot.ink {
            guard let url = package.fileURL(path) else { throw CocoaError(.fileReadCorruptFile) }
            restored[id] = try InkDrawingArchive.drawing(from: Data(contentsOf: url))
        }
        return restored
    }

    private func remember(_ restored: [UUID: PKDrawing], for snapshot: NoteUndoSnapshot) {
        ink = Dictionary(uniqueKeysWithValues: snapshot.pages.map { page in
            (page.id, (drawing: restored[page.id] ?? PKDrawing(), path: snapshot.ink[page.id]))
        })
    }

    func pruneUnusedInk() {
        if let journal { package.pruneUndoInk(keeping: journal.referencedInk) }
    }
}
