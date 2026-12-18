import Foundation
import Testing
@testable import NoteEngine

@Suite struct NoteUndoRecoveryTests {
    private struct Fixture {
        let package: NotePackage
        var journal: NoteUndoJournal
        let before: [NoteUndoSnapshot]
        let after: [NoteUndoSnapshot]
    }

    private func fixture(at cursor: Int) throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("undo-recovery-\(UUID().uuidString).mbnote")
        let paper = PaperRef(template: .blankPaper)
        // Persisted JSON uses millisecond ISO8601 dates. Keep the fixture exact
        // at that precision so the test measures history rather than rounding.
        let page = PageSpec(size: .letter, paper: paper, createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        let manifest = NoteManifest(title: "Cursor recovery", kind: .note, accentColor: "#8056F6", defaultPaper: paper, pages: [page])
        let package = try NotePackage.create(at: root, manifest: manifest)
        let initial = NoteUndoSnapshot(pages: [page], defaultPaper: paper, pageIndex: 0, ink: [:])
        var snapshots: [NoteUndoSnapshot] = []
        for (index, content) in ["Existing first content", "First committed edit", "Existing second content", "Second committed edit"].enumerated() {
            var snapshot = initial
            snapshot.pages[0].elements = [.text(content, frame: Rect(x: 30, y: 40, width: 240, height: 50))]
            snapshot.ink[page.id] = try package.writeUndoInk(Data([UInt8(index), 10, 20]))
            snapshots.append(snapshot)
        }
        var journal = NoteUndoJournal(noteID: manifest.id, initial: initial)
        journal.push(NoteUndoEntry(name: "First edit", before: snapshots[0], after: snapshots[1]))
        journal.push(NoteUndoEntry(name: "Second edit", before: snapshots[2], after: snapshots[3]))
        for _ in cursor..<2 { _ = journal.undo() }
        return Fixture(package: package, journal: journal,
                       before: [snapshots[0], snapshots[2]], after: [snapshots[1], snapshots[3]])
    }

    private func expectStoredInk(_ snapshot: NoteUndoSnapshot, in package: NotePackage, index: UInt8) throws {
        let path = try #require(snapshot.ink.values.first)
        let file = try #require(package.fileURL(path))
        #expect(try Data(contentsOf: file) == Data([index, 10, 20]))
    }

    @Test(arguments: [0, 1])
    func reopeningAnUndoneCursorPreservesExactContentAndRedo(cursor: Int) throws {
        let fixture = try fixture(at: cursor)
        let package = fixture.package
        defer { try? FileManager.default.removeItem(at: package.url) }
        let expected = fixture.before[cursor]
        let entries = fixture.journal.entries
        let references = fixture.journal.referencedInk
        var current = fixture.journal
        #expect(current.current == expected)
        // This is the real journal encoding/reopen path, repeated as an editor
        // close/reopen cycle. The redo baseline differs from prior after/initial.
        for _ in 0..<3 {
            try package.writeUndoJournal(current)
            current = try #require(try package.readUndoJournal())
            current.recoverPendingEdit()
            current.recoverPendingEdit()
            #expect(current.cursor == cursor)
            #expect(current.current == expected)
            #expect(current.entries == entries)
            #expect(current.referencedInk == references)
            #expect(current.canRedo)
            #expect(current.canUndo == (cursor > 0))
            try expectStoredInk(current.current, in: package, index: UInt8(cursor * 2))
        }
        for next in cursor..<2 {
            #expect(current.redo() == fixture.after[next])
            try expectStoredInk(current.current, in: package, index: UInt8(next * 2 + 1))
        }
        #expect(!current.canRedo)
        try package.writeUndoJournal(current)
        let redone = try #require(try package.readUndoJournal())
        #expect(redone.current == fixture.after[1])
        #expect(redone.cursor == 2 && !redone.canRedo)
    }

    @Test(arguments: [0, 1])
    func changedCheckpointAfterUndoRecoversOnceAndDiscardsOldRedo(cursor: Int) throws {
        let fixture = try fixture(at: cursor)
        let package = fixture.package
        defer { try? FileManager.default.removeItem(at: package.url) }
        let committed = fixture.before[cursor]
        var changed = committed
        changed.pages[0].elements[0].text?.string = "Typing interrupted after undo"
        let pageID = changed.pages[0].id
        changed.ink[pageID] = try package.writeUndoInk(Data([99, 10, 20]))
        var journal = fixture.journal
        journal.checkpoint(changed)
        try package.writeUndoJournal(journal)
        journal = try #require(try package.readUndoJournal())
        journal.recoverPendingEdit()
        #expect(journal.cursor == cursor + 1)
        #expect(journal.entries.count == cursor + 1)
        #expect(journal.entries.last == NoteUndoEntry(name: "Recovered Edit", before: committed, after: changed))
        #expect(journal.current == changed && !journal.canRedo)
        #expect(Array(journal.entries.dropLast()) == Array(fixture.journal.entries.prefix(cursor)))
        try expectStoredInk(journal.current, in: package, index: 99)
        try package.writeUndoJournal(journal)
        journal = try #require(try package.readUndoJournal())
        journal.recoverPendingEdit()
        #expect(journal.entries.count == cursor + 1, "reopening must not create another recovered edit")
        #expect(journal.undo() == committed)
        #expect(journal.redo() == changed)
    }
}
