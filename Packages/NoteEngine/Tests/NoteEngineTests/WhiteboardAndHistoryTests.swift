import CoreGraphics
import Foundation
import Testing
@testable import NoteEngine

@Suite struct WhiteboardAndHistoryTests {
    private func chunk(x: Double, y: Double, width: Double = 50) -> WhiteboardChunk {
        WhiteboardChunk(origin: CanvasPoint(x: x, y: y), bounds: Rect(x: x, y: y, width: width, height: 40), strokeCount: 1)
    }

    @Test func spatialQueriesFindCrossCellInkAndUpdates() {
        let crossing = chunk(x: -10, y: -20, width: 4100)
        var index = WhiteboardSpatialIndex(chunks: [crossing, chunk(x: 1_000_000, y: 0)])
        #expect(index.intersecting(CGRect(x: 2050, y: 0, width: 100, height: 100)) == [crossing.id])
        #expect(index.intersecting(CGRect(x: -100, y: -100, width: 100, height: 100)) == [crossing.id])
        index.remove(crossing.id)
        #expect(index.intersecting(CGRect(x: -100, y: -100, width: 4200, height: 200)).isEmpty)
        #expect(index.count == 1)
    }

    @Test func largeBoardsQueryNearbyChunksWithoutLoadingInk() {
        let chunks = (0..<100_000).map { chunk(x: Double($0) * 4096, y: 0) }
        let index = WhiteboardSpatialIndex(chunks: chunks)
        #expect(index.count == 100_000)
        #expect(index.intersecting(CGRect(x: 40_960, y: 0, width: 100, height: 100)) == [chunks[10].id])
        #expect(index.intersecting(.null).isEmpty)
        #expect(index.intersecting(.infinite).isEmpty)
    }

    @Test func veryLongStrokesUseOverflowAndNegativeCellsAreStable() {
        let long = chunk(x: -1e9, y: 0, width: 2e9)
        let index = WhiteboardSpatialIndex(chunks: [long])
        #expect(index.intersecting(CGRect(x: 500_000, y: 0, width: 100, height: 100)) == [long.id])
        #expect(CanvasCell(point: CGPoint(x: -1, y: -2049)) == CanvasCell(x: -1, y: -2))
        #expect(CanvasCell(point: CGPoint(x: 1e12, y: -1e12)).origin.x <= 1e12)
    }

    @Test func journalPreservesRedoAndDeduplicatesFilesAcrossRestart() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let paper = PaperRef(template: .blankPaper)
        let manifest = NoteManifest(title: "History", kind: .note, accentColor: "#8056F6", defaultPaper: paper, pages: [PageSpec(size: .letter, paper: paper, createdAt: Date(timeIntervalSince1970: 0))])
        let package = try NotePackage.create(at: root, manifest: manifest)
        let path = try package.writeUndoInk(Data([1, 2, 3]))
        #expect(try package.writeUndoInk(Data([1, 2, 3])) == path)
        let initial = NoteUndoSnapshot(pages: manifest.pages, defaultPaper: paper, pageIndex: 0, ink: [:])
        var after = initial; after.ink[manifest.pages[0].id] = path
        var journal = NoteUndoJournal(noteID: manifest.id, initial: initial)
        journal.push(NoteUndoEntry(name: "Stroke", before: initial, after: after))
        #expect(journal.undo() == initial)
        try package.writeUndoJournal(journal)
        var reopened = try #require(try package.readUndoJournal())
        #expect(!reopened.canUndo && reopened.canRedo)
        #expect(reopened.redo() == after)
        #expect(reopened.referencedInk == [path])
        reopened.push(NoteUndoEntry(name: "Erase", before: after, after: initial))
        #expect(!reopened.canRedo)

        // Import assigns a new note ID. History and immutable ink must travel with it.
        let archive = try package.exportArchive()
        defer { try? FileManager.default.removeItem(at: archive) }
        let imported = try NotePackage.importArchive(archive, into: root.deletingLastPathComponent())
        defer { try? FileManager.default.removeItem(at: imported.url) }
        let importedID = try imported.readManifest().id
        #expect(importedID != manifest.id)
        var importedHistory = try #require(try imported.readUndoJournal())
        #expect(importedHistory.noteID == importedID)
        #expect(importedHistory.canRedo)
        #expect(importedHistory.redo() == after)
        #expect(try Data(contentsOf: #require(imported.fileURL(path))) == Data([1, 2, 3]))
    }

    @Test func checkpointRecoversAnInterruptedEditOnce() {
        let paper = PaperRef(template: .blankPaper)
        let initial = NoteUndoSnapshot(pages: [PageSpec(size: .letter, paper: paper)], defaultPaper: paper, pageIndex: 0, ink: [:])
        var checkpoint = initial
        checkpoint.pages[0].elements = [.text("Still here", frame: Rect(x: 0, y: 0, width: 100, height: 40))]
        var journal = NoteUndoJournal(noteID: UUID(), initial: initial)
        journal.checkpoint(checkpoint)
        journal.recoverPendingEdit()
        journal.recoverPendingEdit()
        #expect(journal.entries.count == 1)
        #expect(journal.undo() == initial)
        #expect(journal.redo() == checkpoint)
    }

    @Test func sidewaysSwipesAdvanceOnePageAndCentersIncludeEdges() {
        let layout = PageLayout(sizes: Array(repeating: .letter, count: 5), axis: .horizontal)
        let zoom = 0.5
        #expect(layout.snapPage(from: 0, proposedOffset: 2000, velocity: 3, viewportLength: 430, zoom: zoom) == 1)
        #expect(layout.snapPage(from: 3, proposedOffset: 0, velocity: -3, viewportLength: 430, zoom: zoom) == 2)
        #expect(layout.snapPage(from: 0, proposedOffset: -500, velocity: -3, viewportLength: 430, zoom: zoom) == 0)
        let center = layout.centeredOffset(for: 2, viewportLength: 430, zoom: zoom)
        #expect(layout.snapPage(from: 2, proposedOffset: center + 117, velocity: 0, viewportLength: 430, zoom: zoom) == 3)
        #expect(layout.snapPage(from: 2, proposedOffset: center - 117, velocity: 0, viewportLength: 430, zoom: zoom) == 1)
        #expect(layout.snapPage(from: 2, proposedOffset: center + 10, velocity: 0, viewportLength: 430, zoom: zoom) == 2)
        let offset = layout.centeredOffset(for: 4, viewportLength: 430, zoom: zoom)
        #expect(abs((offset + 215) / zoom - layout.frames[4].midX) < 0.001)
    }

    @Test func missingStickersHaveVisibleArtwork() {
        let catalog = PackCatalog.empty
        let ref = ContentRef(packID: "old.pack", itemID: "removed-sticker")
        #expect(catalog.resolveSticker(ref)?.emoji != nil)
    }
}
