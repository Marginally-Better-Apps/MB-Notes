import Foundation
import Testing
@testable import NoteEngine

@Suite struct WhiteboardJournalRecoveryTests {
    private func package() throws -> NotePackage {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("journal-recovery-\(UUID().uuidString).mbnote")
        return try NotePackage.create(at: url, manifest: NoteFactory.whiteboard(title: "Recovery", accentColor: "#8056F6"))
    }

    private func journal(for package: NotePackage) throws -> WhiteboardUndoJournal {
        let chunk = WhiteboardChunk(origin: CanvasPoint(x: -2048, y: 4096),
            bounds: Rect(x: -2000, y: 4200, width: 100, height: 40), strokeCount: 1)
        try package.writeInk(Data([1, 2, 3]), for: chunk.id)
        var journal = WhiteboardUndoJournal(noteID: try package.readManifest().id, current: [chunk])
        journal.currentElements = [.text("Recovery annotation", frame: Rect(x: -1900, y: 4200, width: 220, height: 50))]
        var resources = EmbeddedResources()
        resources.stickers["clipboard/recovery"] = StickerDefinition(id: "recovery", name: "Recovery star", emoji: "✦")
        journal.currentEmbedded = resources
        journal.center = CanvasPoint(x: -1850, y: 4250)
        journal.zoom = 0.75
        journal.push(WhiteboardUndoEntry(before: [], after: [chunk]))
        return journal
    }

    @Test func blockedHistoryDirectoryUsesACompleteAtomicRecoveryJournal() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let obstruction = package.url.appendingPathComponent("history")
        let marker = Data("blocked directory".utf8)
        try marker.write(to: obstruction)
        var current = try journal(for: package)
        current.storageRevision = try package.writeWhiteboardUndo(current)
        let recovered = try #require(try package.readWhiteboardUndo())
        #expect(recovered.storageRevision == 1)
        #expect(recovered.current == current.current)
        #expect(recovered.currentElements == current.currentElements)
        #expect(recovered.currentEmbedded == current.currentEmbedded)
        #expect(recovered.center == current.center)
        #expect(recovered.zoom == current.zoom)
        #expect(recovered.undo.count == 1)
        #expect(recovered.referencedIDs == current.referencedIDs)
        #expect(package.readInk(for: current.current[0].id) == Data([1, 2, 3]))
        #expect(try Data(contentsOf: obstruction) == marker)
        let popped = current.undo.popLast()
        let entry = try #require(popped)
        current.current = []
        current.redo.append(entry)
        current.storageRevision = try package.writeWhiteboardUndo(current)
        let undone = try #require(try package.readWhiteboardUndo())
        #expect(undone.storageRevision == 2)
        #expect(undone.current.isEmpty && undone.undo.isEmpty)
        #expect(undone.redo.count == 1)
        #expect(undone.currentEmbedded == current.currentEmbedded,
                "definitions must remain available to objects retained by redo")
        #expect(undone.referencedIDs == [entry.after[0].id])
    }

    @Test func revisionOrderingRejectsBothStalePrimaryAndStaleRecoveryFiles() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        var current = try journal(for: package)
        current.storageRevision = try package.writeWhiteboardUndo(current)
        let primary = package.url.appendingPathComponent("history/whiteboard.json")
        let recovery = package.url.appendingPathComponent("whiteboard-recovery.json")
        let oldPrimary = try Data(contentsOf: primary)
        #expect(try package.readWhiteboardUndo()?.currentEmbedded == current.currentEmbedded)
        try FileManager.default.removeItem(at: primary)
        try FileManager.default.createDirectory(at: primary, withIntermediateDirectories: true)
        current.center = CanvasPoint(x: 8000, y: -12000)
        current.currentEmbedded?.stickers["clipboard/recovery"]?.name = "Updated recovery star"
        current.storageRevision = try package.writeWhiteboardUndo(current)
        let recoveredBytes = try Data(contentsOf: recovery)
        #expect(current.storageRevision == 2)
        try FileManager.default.removeItem(at: primary)
        try oldPrimary.write(to: primary, options: .atomic)
        #expect(try package.readWhiteboardUndo()?.center == current.center,
                "an externally restored older primary must not replace the durable recovery")
        #expect(try package.readWhiteboardUndo()?.currentEmbedded == current.currentEmbedded)
        current.center = CanvasPoint(x: 40, y: -80)
        current.storageRevision = try package.writeWhiteboardUndo(current)
        #expect(current.storageRevision == 3)
        try recoveredBytes.write(to: recovery, options: .atomic)
        #expect(try package.readWhiteboardUndo()?.center == current.center,
                "a stale recovery that survived cleanup must not replace the newer primary")
        try Data("malformed primary".utf8).write(to: primary, options: .atomic)
        #expect(try package.readWhiteboardUndo()?.storageRevision == 2,
                "one invalid slot must not hide the other valid recovery")
    }

    @Test func bothBlockedSlotsReportFailureWithoutRemovingTheirContentsOrInk() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let current = try journal(for: package)
        let primary = package.url.appendingPathComponent("history/whiteboard.json")
        let recovery = package.url.appendingPathComponent("whiteboard-recovery.json")
        for path in [primary, recovery] {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
            try Data("keep".utf8).write(to: path.appendingPathComponent("marker"))
        }
        #expect(throws: (any Error).self) { try package.writeWhiteboardUndo(current) }
        for path in [primary, recovery] {
            #expect(try Data(contentsOf: path.appendingPathComponent("marker")) == Data("keep".utf8))
        }
        #expect(package.readInk(for: current.current[0].id) == Data([1, 2, 3]))
        #expect(throws: (any Error).self) { try package.readWhiteboardUndo() }
    }

    @Test func legacyJournalsWithoutStorageRevisionStillOpenAndAdvance() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        var legacy = try journal(for: package)
        legacy.currentEmbedded = nil
        let data = try NoteJSON.encoder.encode(legacy)
        let fields = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields["storageRevision"] == nil)
        #expect(fields["currentEmbedded"] == nil)
        let directory = package.url.appendingPathComponent("history")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("whiteboard.json"))
        let restored = try #require(try package.readWhiteboardUndo())
        #expect(restored.storageRevision == nil)
        #expect(restored.currentEmbedded == nil)
        #expect(restored.current == legacy.current)
        #expect(try package.writeWhiteboardUndo(restored) == 1)
        #expect(try package.readWhiteboardUndo()?.storageRevision == 1)
    }
}
