import Foundation

/// Keeps a complete recovery journal outside the normal history directory.
/// A successful write always leaves one atomic slot containing the candidate state.
private struct WhiteboardJournalStore {
    let root: URL
    private var primary: URL { root.appendingPathComponent("history/whiteboard.json") }
    private var recovery: URL { root.appendingPathComponent("whiteboard-recovery.json") }

    func read() throws -> WhiteboardUndoJournal? {
        var newest: WhiteboardUndoJournal?
        var failure: Error?
        for path in [primary, recovery] where FileManager.default.fileExists(atPath: path.path) {
            do {
                let journal = try NoteJSON.decoder.decode(WhiteboardUndoJournal.self, from: Data(contentsOf: path))
                if newest == nil || (journal.storageRevision ?? 0) > (newest?.storageRevision ?? 0) {
                    newest = journal
                }
            } catch { if failure == nil { failure = error } }
        }
        if let newest { return newest }
        if let failure { throw failure }
        return nil
    }

    func write(_ journal: WhiteboardUndoJournal) throws -> UInt64 {
        let persistedRevision = (try? read())?.storageRevision ?? 0
        let revision = max(journal.storageRevision ?? 0, persistedRevision)
        guard revision < UInt64.max else { throw CocoaError(.fileWriteUnknown) }
        var next = journal
        next.storageRevision = revision + 1
        let data = try NoteJSON.encoder.encode(next)
        do {
            try FileManager.default.createDirectory(at: primary.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: primary, options: .atomic)
        } catch {
            // Keep the candidate's immutable ink files when this slot succeeds.
            try data.write(to: recovery, options: .atomic)
            return revision + 1
        }
        // Revision ordering also handles a stale recovery file that cannot be removed.
        var directory: ObjCBool = false
        if FileManager.default.fileExists(atPath: recovery.path, isDirectory: &directory), !directory.boolValue {
            try? FileManager.default.removeItem(at: recovery)
        }
        return revision + 1
    }
}

public extension NotePackage {
    func readWhiteboardUndo() throws -> WhiteboardUndoJournal? {
        try WhiteboardJournalStore(root: url).read()
    }

    @discardableResult
    func writeWhiteboardUndo(_ journal: WhiteboardUndoJournal) throws -> UInt64 {
        try WhiteboardJournalStore(root: url).write(journal)
    }
}
