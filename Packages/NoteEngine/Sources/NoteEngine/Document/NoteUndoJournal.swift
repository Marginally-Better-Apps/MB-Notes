import CryptoKit
import Foundation

/// Codable editor state. Ink refers to immutable, content-addressed files in the package.
public struct NoteUndoSnapshot: Codable, Equatable, Sendable {
    public var pages: [PageSpec]
    public var defaultPaper: PaperRef
    public var pageIndex: Int
    public var ink: [UUID: String]
    public var embedded: EmbeddedResources?
    public init(pages: [PageSpec], defaultPaper: PaperRef, pageIndex: Int, ink: [UUID: String], embedded: EmbeddedResources? = nil) {
        self.pages = pages; self.defaultPaper = defaultPaper; self.pageIndex = pageIndex; self.ink = ink; self.embedded = embedded
    }
    public func hasSameContent(as other: Self) -> Bool { pages == other.pages && defaultPaper == other.defaultPaper && ink == other.ink }
}

public struct NoteUndoEntry: Codable, Equatable, Sendable {
    public var name: String
    public var before: NoteUndoSnapshot
    public var after: NoteUndoSnapshot
    public init(name: String, before: NoteUndoSnapshot, after: NoteUndoSnapshot) { self.name = name; self.before = before; self.after = after }
}

/// The cursor preserves both stacks. New edits discard redo; navigation alone never does.
public struct NoteUndoJournal: Codable, Sendable {
    public var noteID: UUID
    public private(set) var initial: NoteUndoSnapshot
    public private(set) var current: NoteUndoSnapshot
    public private(set) var entries: [NoteUndoEntry]
    public private(set) var cursor: Int
    public init(noteID: UUID, initial: NoteUndoSnapshot) {
        self.noteID = noteID; self.initial = initial; current = initial; entries = []; cursor = 0
    }
    public var canUndo: Bool { cursor > 0 }
    public var canRedo: Bool { cursor < entries.count }
    public mutating func push(_ entry: NoteUndoEntry, limit: Int = 100) {
        entries = Array(entries.prefix(cursor))
        entries.append(entry)
        if entries.count > max(1, limit) {
            let removed = entries.count - max(1, limit)
            initial = entries[removed - 1].after
            entries.removeFirst(removed)
        }
        cursor = entries.count
        current = entry.after
    }
    public mutating func undo() -> NoteUndoSnapshot? {
        guard canUndo else { return nil }
        cursor -= 1; current = entries[cursor].before
        return current
    }
    public mutating func redo() -> NoteUndoSnapshot? {
        guard canRedo else { return nil }
        current = entries[cursor].after; cursor += 1
        return current
    }
    public mutating func checkpoint(_ snapshot: NoteUndoSnapshot) { current = snapshot }
    /// A checkpoint made during typing or a stroke becomes one recoverable edit after a crash.
    public mutating func recoverPendingEdit() {
        // Undo restores the next redo entry's before snapshot. That snapshot can
        // differ from the preceding after/initial state, so it owns this cursor.
        let committed = canRedo ? entries[cursor].before : (cursor == 0 ? initial : entries[cursor - 1].after)
        if !committed.hasSameContent(as: current) { push(NoteUndoEntry(name: "Recovered Edit", before: committed, after: current)) }
    }
    public var referencedInk: Set<String> {
        var files = Set(initial.ink.values).union(current.ink.values)
        for entry in entries { files.formUnion(entry.before.ink.values); files.formUnion(entry.after.ink.values) }
        return files
    }
    public var isValid: Bool { cursor >= 0 && cursor <= entries.count && entries.count <= 100 }
}

public extension NotePackage {
    /// A copied package gets a new document ID while retaining its edit history.
    func reidentifyHistory(as id: UUID) throws {
        if var journal = try readUndoJournal() {
            journal.noteID = id
            try writeUndoJournal(journal)
        }
        if var journal = try readWhiteboardUndo() {
            journal.noteID = id
            try writeWhiteboardUndo(journal)
        }
    }
    func writeUndoInk(_ data: Data) throws -> String {
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let path = "history/ink/\(hash).drawing"
        let target = fileURL(path)!
        if !FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
        }
        return path
    }
    func readUndoJournal() throws -> NoteUndoJournal? {
        let target = url.appendingPathComponent("history/state.json")
        guard FileManager.default.fileExists(atPath: target.path) else { return nil }
        let journal = try NoteJSON.decoder.decode(NoteUndoJournal.self, from: Data(contentsOf: target))
        guard journal.isValid else { throw CocoaError(.fileReadCorruptFile) }
        return journal
    }
    func writeUndoJournal(_ journal: NoteUndoJournal) throws {
        let directory = url.appendingPathComponent("history", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try NoteJSON.encoder.encode(journal).write(to: directory.appendingPathComponent("state.json"), options: .atomic)
    }
    func pruneUndoInk(keeping paths: Set<String>) {
        let directory = url.appendingPathComponent("history/ink", isDirectory: true)
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            if !paths.contains("history/ink/" + file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
        }
    }
}
