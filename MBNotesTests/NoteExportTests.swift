import NoteEngine
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor
@Suite struct NoteExportTests {
    private func model(title: String) throws -> EditorModel {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)")
        let paper = PaperRef(template: .blankPaper)
        var manifest = NoteManifest(title: title, kind: .note, accentColor: "#4C3AD6", defaultPaper: paper)
        manifest.pages = [PageSpec(size: .letter, paper: paper)]
        let package = try LibraryStore(root: root).createNote(manifest, in: root)
        return try EditorModel(package: package, catalog: .empty)
    }

    private func ink() -> PKDrawing {
        let points = (0..<20).map { i in
            PKStrokePoint(location: CGPoint(x: 100 + CGFloat(i) * 8, y: 200), timeOffset: Double(i) * 0.01,
                          size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))])
    }

    @Test func PDFPreparationExportsLatestTextAndInkBeforeAutosave() async throws {
        let model = try model(title: "PDF preparation fixture")
        let page = model.manifest.pages[0]
        model.addElement(.text("Latest unsaved PDF text", frame: Rect(x: 72, y: 72, width: 300, height: 40)), toPage: 0)
        model.commitInk(ink(), onPage: page.id)
        #expect(try model.package.readManifest().pages[0].elements.isEmpty)
        var prepared = false
        let export = NotePDFExport(package: model.package, catalog: .empty, prepare: {
            try await EditorSharePreparation.note(model)
            prepared = true
        })
        let url = try await export.exportedFile()
        #expect(prepared)
        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount == 1)
        #expect(pdf.string?.contains("Latest unsaved PDF text") == true)
        let savedInk = try #require(model.package.readInk(for: page.id))
        #expect(try InkDrawingArchive.drawing(from: savedInk).strokes.count == 1)
        let renderedInk = try #require(pdf.page(at: 0)).thumbnail(of: CGSize(width: 612, height: 792), for: .mediaBox).pngData()
        let noInkURL = try PDFExporter(renderer: model.renderer).export(inkOverrides: [page.id: PKDrawing()])
        let noInkPDF = try #require(PDFDocument(url: noInkURL))
        let renderedWithoutInk = try #require(noInkPDF.page(at: 0)).thumbnail(of: CGSize(width: 612, height: 792), for: .mediaBox).pngData()
        #expect(renderedInk != renderedWithoutInk, "The exported page must contain the new stroke")
        model.close()
    }

    @Test func archivePreparationIncludesUnsavedContent() async throws {
        let model = try model(title: "Archive preparation fixture")
        let page = model.manifest.pages[0]
        model.addElement(.text("Latest archive text", frame: Rect(x: 72, y: 72, width: 300, height: 40)), toPage: 0)
        model.commitInk(ink(), onPage: page.id)
        let export = NoteArchiveExport(package: model.package, includeRecordings: false, prepare: {
            try await EditorSharePreparation.note(model)
        })
        let archive = try await export.exportedFile()
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("share-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let imported = try NotePackage.importArchive(archive, into: destination)
        #expect(try imported.readManifest().pages[0].elements.first?.text?.string == "Latest archive text")
        #expect(try InkDrawingArchive.drawing(from: #require(imported.readInk(for: page.id))).strokes.count == 1)
        model.close()
    }

    @Test func failedPreparationStopsPDFAndArchiveExport() async throws {
        enum Refused: Error { case save }
        let model = try model(title: "Refused share fixture")
        let pdf = NotePDFExport(package: model.package, catalog: .empty, prepare: { throw Refused.save })
        let archive = NoteArchiveExport(package: model.package, prepare: { throw Refused.save })
        for attempt in [pdf.exportedFile, archive.exportedFile] {
            do {
                _ = try await attempt()
                Issue.record("Export must stop when preparation fails")
            } catch Refused.save {
            }
        }
        model.close()
    }
}
