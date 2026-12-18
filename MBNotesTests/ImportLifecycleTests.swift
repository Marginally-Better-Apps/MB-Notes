import NoteEngine
import Testing
import UIKit
@testable import MBNotes

@MainActor
private final class DocumentConversionProbe {
    private var request: CheckedContinuation<URL, Error>?
    private var started: CheckedContinuation<Void, Never>?

    func convert(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            request = continuation
            started?.resume()
            started = nil
        }
    }

    func waitUntilStarted() async {
        if request != nil { return }
        await withCheckedContinuation { started = $0 }
    }

    func finish(with url: URL) {
        request?.resume(returning: url)
        request = nil
    }
}

@MainActor
@Suite struct ImportLifecycleTests {
    @Test(arguments: ["closed", "canceled", "active"])
    func delayedImportOnlyChangesAnActiveSession(state: String) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("import-lifecycle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let paper = PaperRef(template: .blankPaper)
        let package = try NotePackage.create(at: root.appendingPathComponent("note.mbnote"),
            manifest: NoteManifest(title: "Import lifecycle", kind: .note, accentColor: "#4C3AD6",
                defaultPaper: paper, pages: [PageSpec(size: .letter, paper: paper)]))
        let pdf = root.appendingPathComponent("fixture.pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
            .pdfData { $0.beginPage() }.write(to: pdf)
        let probe = DocumentConversionProbe()
        let model = try EditorModel(package: package, catalog: .empty, documentConverter: probe.convert)
        defer { model.close() }
        let request = Task { await model.appendDocument(pdf) }
        await probe.waitUntilStarted()
        if state == "closed" { model.close() }
        if state == "canceled" { request.cancel() }
        probe.finish(with: pdf)
        await request.value
        if state == "active" {
            model.save()
            #expect(model.manifest.pages.count == 2)
            let source = try #require(model.manifest.pages.last?.source)
            let sourceURL = try #require(package.fileURL(source.file))
            #expect(try Data(contentsOf: sourceURL) == Data(contentsOf: pdf))
            #expect(source.pageIndex == 0)
            #expect(try package.readManifest().pages.count == 2)
            return
        }
        #expect(model.manifest.pages.count == 1)
        #expect(model.manifest.pages[0].source == nil)
        #expect(try package.readManifest().pages.count == 1)
        let sources = package.url.appendingPathComponent("sources")
        #expect((try? FileManager.default.contentsOfDirectory(atPath: sources.path))?.isEmpty != false)
        #expect(model.errorMessage == nil)
    }

    @Test func lateImageDataCannotMutateAClosedNote() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("late-image-\(UUID().uuidString).mbnote")
        let paper = PaperRef(template: .blankPaper)
        let package = try NotePackage.create(at: url, manifest: NoteManifest(title: "Late image", kind: .note,
            accentColor: "#4C3AD6", defaultPaper: paper, pages: [PageSpec(size: .letter, paper: paper)]))
        defer { try? FileManager.default.removeItem(at: url) }
        let model = try EditorModel(package: package, catalog: .empty)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        model.close()
        model.addImage(try #require(image.pngData()))
        #expect(model.manifest.pages[0].elements.isEmpty)
        #expect(try package.readManifest().pages[0].elements.isEmpty)
        #expect((try? FileManager.default.contentsOfDirectory(atPath: url.appendingPathComponent("media").path))?.isEmpty != false)
    }
}
