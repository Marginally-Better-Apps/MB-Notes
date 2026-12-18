import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor
@Suite struct EditorPersistenceTests {
    private func package() throws -> NotePackage {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("persistence-\(UUID().uuidString).mbnote")
        let paper = PaperRef(template: .blankPaper)
        return try NotePackage.create(at: url, manifest: NoteManifest(title: "Original", kind: .note,
            accentColor: "#4C3AD6", defaultPaper: paper, pages: [PageSpec(size: .letter, paper: paper), PageSpec(size: .letter, paper: paper)]))
    }

    @Test func inferredTagsRejectAChangedManifestAndPreserveTheNewContent() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let persistence = NotePersistenceService(package: package)
        let revision = try persistence.manifestRevision()
        var changed = try package.readManifest()
        changed.title = "Renamed while topics were inferred"
        changed.pages[0].elements = [.text("New content", frame: Rect(x: 40, y: 40, width: 240, height: 50))]
        try package.writeManifest(changed)
        #expect(try !persistence.mergeInferredTags(["Science"], ifUnchanged: revision))
        let stored = try package.readManifest()
        #expect(stored.title == changed.title)
        #expect(stored.pages[0].elements == changed.pages[0].elements)
        #expect(stored.tags.isEmpty)
    }

    @Test func savingAnAlreadyOpenModelKeepsNewlyInferredTags() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let open = try EditorModel(package: package, catalog: .empty)
        defer { open.close() }
        let closedPersistence = NotePersistenceService(package: package)
        let revision = try closedPersistence.manifestRevision()
        #expect(try closedPersistence.mergeInferredTags(["Science", "Science"], ifUnchanged: revision))
        let pageID = open.manifest.pages[0].id
        open.addElement(.text("Edited in the open window", frame: Rect(x: 30, y: 30, width: 260, height: 50)), toPage: 0)
        open.save()
        let stored = try package.readManifest()
        #expect(stored.tags == ["Science"])
        #expect(stored.pages.first { $0.id == pageID }?.elements.first?.text?.string == "Edited in the open window")
    }

    @Test func inferredTagsRejectAReplacedNoteAtTheSameURL() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let persistence = NotePersistenceService(package: package)
        let revision = try persistence.manifestRevision()
        var replaced = try package.readManifest()
        replaced.id = UUID()
        try package.writeManifest(replaced)
        #expect(try !persistence.mergeInferredTags(["Stale"], ifUnchanged: revision))
        #expect(try package.readManifest().id == replaced.id)
        #expect(try package.readManifest().tags.isEmpty)
    }
}

/// Pauses an actual recognition request so edits can occur during its suspension.
@MainActor
private final class RecognitionProbe {
    private var request: CheckedContinuation<[PageRecognition.Line], Error>?
    private var started: CheckedContinuation<Void, Never>?

    func recognize(_ drawing: PKDrawing, size: PageSize) async throws -> [PageRecognition.Line] {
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

    func finish() {
        request?.resume(returning: [.init(text: "Recognized", confidence: 1, box: Rect(x: 10, y: 10, width: 100, height: 30))])
        request = nil
    }
}

@MainActor
@Suite struct RecognitionLifecycleTests {
    private func model(probe: RecognitionProbe) throws -> EditorModel {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("recognition-\(UUID().uuidString).mbnote")
        let paper = PaperRef(template: .blankPaper)
        let package = try NotePackage.create(at: url, manifest: NoteManifest(title: "Recognition", kind: .note,
            accentColor: "#4C3AD6", defaultPaper: paper, pages: [PageSpec(size: .letter, paper: paper), PageSpec(size: .letter, paper: paper)]))
        let service = NoteTextService { drawing, size in try await probe.recognize(drawing, size: size) }
        return try EditorModel(package: package, catalog: .empty, textService: service)
    }

    private func ink() -> PKDrawing {
        let points = (0..<12).map { index in
            PKStrokePoint(location: CGPoint(x: CGFloat(20 + index * 8), y: 30), timeOffset: Double(index) * 0.01,
                size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))])
    }

    @Test func recognitionCannotReplaceResultsForInkEditedWhileItWasRunning() async throws {
        let probe = RecognitionProbe()
        let model = try model(probe: probe)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let pageID = model.manifest.pages[0].id
        let request = Task { await model.recognize(pageID) }
        await probe.waitUntilStarted()
        model.replaceInk(ink(), onPage: pageID)
        probe.finish()
        await request.value
        #expect(model.recognitionByPage[pageID] == nil)
        #expect(model.package.readRecognition(for: pageID) == nil)
    }

    @Test func recognitionCannotRecreateDataForADeletedPage() async throws {
        let probe = RecognitionProbe()
        let model = try model(probe: probe)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let pageID = model.manifest.pages[0].id
        let request = Task { await model.recognize(pageID) }
        await probe.waitUntilStarted()
        model.deletePage(0)
        probe.finish()
        await request.value
        #expect(model.recognitionByPage[pageID] == nil)
        #expect(model.package.readRecognition(for: pageID) == nil)
    }

    @Test func recognitionCannotWriteAfterTheSessionCloses() async throws {
        let probe = RecognitionProbe()
        let model = try model(probe: probe)
        defer { try? FileManager.default.removeItem(at: model.package.url) }
        let pageID = model.manifest.pages[0].id
        let request = Task { await model.recognize(pageID) }
        await probe.waitUntilStarted()
        model.close()
        probe.finish()
        await request.value
        #expect(model.recognitionByPage[pageID] == nil)
        #expect(model.package.readRecognition(for: pageID) == nil)
    }

    @Test(arguments: [false, true])
    func recognitionForUnchangedInkIsSaved(hasInk: Bool) async throws {
        let probe = RecognitionProbe()
        let model = try model(probe: probe)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let pageID = model.manifest.pages[0].id
        if hasInk { model.replaceInk(ink(), onPage: pageID) }
        let request = Task { await model.recognize(pageID) }
        await probe.waitUntilStarted()
        probe.finish()
        await request.value
        #expect(model.recognitionByPage[pageID]?.text == "Recognized")
        #expect(model.package.readRecognition(for: pageID)?.text == "Recognized")
    }

    @Test func recognitionCannotPublishInkRemovedByConversion() async throws {
        let probe = RecognitionProbe()
        let model = try model(probe: probe)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let pageID = model.manifest.pages[0].id
        model.replaceInk(ink(), onPage: pageID)
        let request = Task { await model.recognize(pageID) }
        await probe.waitUntilStarted()
        model.replaceInkWithText("Converted content", onPage: pageID)
        probe.finish()
        await request.value
        #expect(model.recognitionByPage[pageID] == nil)
        #expect(model.package.readRecognition(for: pageID) == nil)
        #expect(model.manifest.pages[0].elements.first?.text?.string == "Converted content")
    }

    @Test func canceledConversionCannotRemoveInkWhenTheRecognizerReturns() async throws {
        let probe = RecognitionProbe()
        let model = try model(probe: probe)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let pageID = model.manifest.pages[0].id
        let drawing = ink()
        model.replaceInk(drawing, onPage: pageID)
        let request = Task { await model.convertStrokes(drawing.strokes, onPage: pageID) }
        await probe.waitUntilStarted()
        request.cancel()
        probe.finish()
        await request.value
        #expect(model.drawing(for: pageID).strokes.count == 1)
        #expect(model.manifest.pages[0].elements.isEmpty)
        model.save()
        #expect(try InkDrawingArchive.drawing(from: #require(model.package.readInk(for: pageID))).strokes.count == 1)
        #expect(try model.package.readManifest().pages[0].elements.isEmpty)
    }
}
