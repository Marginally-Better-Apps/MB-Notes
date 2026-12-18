import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor
@Suite struct EditorInkRecoveryTests {
    private func package(kind: NoteKind = .note) throws -> NotePackage {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ink-recovery-\(UUID().uuidString).mbnote")
        let paper = PaperRef(template: .blankPaper)
        return try NotePackage.create(at: url, manifest: NoteManifest(title: "Ink recovery", kind: kind,
            accentColor: "#4C3AD6", defaultPaper: paper, pages: kind == .note ? [PageSpec(size: .letter, paper: paper)] : []))
    }

    private func ink() -> PKDrawing {
        let points: [PKStrokePoint] = (0..<8).map { index -> PKStrokePoint in
            let location = CGPoint(x: CGFloat(20 + index * 8), y: CGFloat(40 + index))
            return PKStrokePoint(location: location, timeOffset: Double(index) * 0.02,
                size: CGSize(width: 4, height: 3), opacity: 0.8, force: 0.6, azimuth: 0.4, altitude: 1.2)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000))
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.monoline, color: UIColor(red: 0.97, green: 0.42, blue: 0.63, alpha: 0.9)), path: path,
            transform: CGAffineTransform(translationX: 8, y: 12),
            mask: UIBezierPath(rect: CGRect(x: 10, y: 30, width: 90, height: 30)), randomSeed: 1234)])
    }

    private func rejectedArchive() throws -> Data {
        let original = try InkDrawingArchive.data(for: ink())
        let prefix = Data("MBNotesInk\0".utf8)
        var fields = try #require(PropertyListSerialization.propertyList(from: original.dropFirst(prefix.count), format: nil) as? [String: Any])
        fields["checksum"] = Data(repeating: 0, count: 32)
        return prefix + (try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0))
    }

    @Test func rejectedPageInkWithoutJournalCannotCreateABlankBaselineOrEraseSourceBytes() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let pageID = try #require(try package.readManifest().pages.first?.id)
        let damaged = try rejectedArchive()
        try package.writeInk(damaged, for: pageID)
        let manifest = try Data(contentsOf: package.url.appendingPathComponent(NotePackage.manifestName))
        #expect(throws: (any Error).self) { try EditorModel(package: package, catalog: .empty) }
        #expect(try Data(contentsOf: package.inkURL(for: pageID)) == damaged)
        #expect(try Data(contentsOf: package.url.appendingPathComponent(NotePackage.manifestName)) == manifest)
        #expect(try package.readUndoJournal() == nil)
        #expect(!FileManager.default.fileExists(atPath: package.url.appendingPathComponent("history").path))
    }

    @Test func aValidJournalRecoversExactInkInsteadOfTheRejectedDocumentDrawing() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let original = try EditorModel(package: package, catalog: .empty)
        let pageID = try #require(original.manifest.pages.first?.id)
        let drawing = ink()
        original.commitInk(drawing, onPage: pageID)
        original.close()
        try package.writeInk(rejectedArchive(), for: pageID)
        let recovered = try EditorModel(package: package, catalog: .empty)
        defer { recovered.close() }
        expectInkContent(recovered.drawing(for: pageID), equals: drawing)
        let saved = try #require(package.readInk(for: pageID))
        expectInkContent(try InkDrawingArchive.drawing(from: saved, requiringIntegrity: true), equals: drawing)
        #expect(recovered.canUndo)
        recovered.undo()
        #expect(recovered.drawing(for: pageID).strokes.isEmpty)
        recovered.redo()
        expectInkContent(recovered.drawing(for: pageID), equals: drawing)
    }

    @Test func damagedJournalInkCannotPublishRecoveredEmptyContentOrChangeOriginalFiles() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let original = try EditorModel(package: package, catalog: .empty)
        let pageID = try #require(original.manifest.pages.first?.id)
        original.commitInk(ink(), onPage: pageID)
        original.close()
        let journal = try #require(try package.readUndoJournal())
        let journalURL = package.url.appendingPathComponent("history/state.json")
        let originalJournalBytes = try Data(contentsOf: journalURL)
        let path = try #require(journal.current.ink[pageID])
        let url = try #require(package.fileURL(path))
        let damaged = try rejectedArchive()
        try damaged.write(to: url, options: .atomic)
        try package.writeInk(damaged, for: pageID)
        #expect(throws: (any Error).self) { try EditorModel(package: package, catalog: .empty) }
        #expect(try Data(contentsOf: journalURL) == originalJournalBytes)
        #expect(try Data(contentsOf: url) == damaged)
        #expect(try Data(contentsOf: package.inkURL(for: pageID)) == damaged)
    }

    @Test func genuineLegacyEmptyInkStillOpensWithoutARecoveryJournal() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let pageID = try #require(try package.readManifest().pages.first?.id)
        try package.writeInk(PKDrawing().dataRepresentation(), for: pageID)
        let model = try EditorModel(package: package, catalog: .empty)
        defer { model.close() }
        #expect(model.drawing(for: pageID).strokes.isEmpty)
        #expect(try package.readUndoJournal() != nil)
    }

    @Test func rejectedWhiteboardChunkMaterializationAndCloseRetainSourceAndChunkMetadata() throws {
        let package = try package(kind: .whiteboard)
        defer { try? FileManager.default.removeItem(at: package.url) }
        let damaged = try rejectedArchive()
        let chunk = WhiteboardChunk(origin: CanvasPoint(x: 0, y: 0), bounds: Rect(x: 20, y: 40, width: 100, height: 20), strokeCount: 1)
        var manifest = try package.readManifest()
        manifest.whiteboard = WhiteboardSpec(chunks: [chunk])
        try package.writeManifest(manifest)
        try package.writeInk(damaged, for: chunk.id)
        let model = try WhiteboardModel(package: package)
        #expect(throws: (any Error).self) { try model.drawing(for: [chunk.id], relativeTo: .zero) }
        let controller = WhiteboardCanvasController(model: model)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 430, height: 800)
        controller.view.setNeedsLayout(); controller.view.layoutIfNeeded()
        #expect(model.errorMessage != nil)
        #expect(controller.loadedIDs.isEmpty)
        model.close()
        #expect(try Data(contentsOf: package.inkURL(for: chunk.id)) == damaged)
        #expect(try package.readManifest().whiteboard?.chunks == [chunk])
    }
}
