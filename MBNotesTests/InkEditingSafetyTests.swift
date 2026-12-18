import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor private final class ConversionSafetyProbe {
    private var continuation: CheckedContinuation<[PageRecognition.Line], Error>?
    private var started: CheckedContinuation<Void, Never>?
    func recognize() async throws -> [PageRecognition.Line] {
        try await withCheckedThrowingContinuation { request in
            continuation = request; started?.resume(); started = nil
        }
    }
    func wait() async {
        if continuation != nil { return }
        await withCheckedContinuation { started = $0 }
    }
    func finish() {
        continuation?.resume(returning: [.init(text: "NOTE", confidence: 1, box: Rect(x: 20, y: 30, width: 100, height: 30))])
        continuation = nil
    }
}

@MainActor @Suite struct InkEditingSafetyTests {
    private func stroke() -> PKStroke {
        let points: [PKStrokePoint] = [20.0, 70, 120].enumerated().map { index, x in
            PKStrokePoint(location: CGPoint(x: x, y: 50), timeOffset: Double(index) * 0.1,
                size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: 1.2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)), randomSeed: 42)
    }
    private func model(_ probe: ConversionSafetyProbe) throws -> EditorModel {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("conversion-safety-\(UUID().uuidString).mbnote")
        let manifest = NoteFactory.note(title: "Conversion safety", accentColor: "#4C3AD6", paper: PaperRef(template: .blankPaper), size: .letter, catalog: .empty)
        let package = try NotePackage.create(at: url, manifest: manifest)
        return try EditorModel(package: package, catalog: .empty, textService: NoteTextService { _, _ in try await probe.recognize() })
    }

    @Test func conversionConsumesOnlyTheCapturedTransformedOccurrenceAcrossHistoryAndReopen() async throws {
        let probe = ConversionSafetyProbe(), model = try model(probe)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let page = model.manifest.pages[0].id, original = stroke()
        let duplicate = PKDrawing(strokes: [original]).transformed(using: CGAffineTransform(translationX: 0, y: 180)).strokes[0]
        #expect(StrokeKey(original) == StrokeKey(duplicate), "Exercise the old transformed-path key collision")
        model.commitInk(PKDrawing(strokes: [original, duplicate]), onPage: page)
        let conversion = Task { await model.convertStrokes([original], onPage: page) }
        await probe.wait(); probe.finish(); await conversion.value
        expectInkContent(model.drawing(for: page), equals: PKDrawing(strokes: [duplicate]))
        #expect(model.manifest.pages[0].elements.first?.text?.string == "NOTE")
        model.undo()
        expectInkContent(model.drawing(for: page), equals: PKDrawing(strokes: [original, duplicate]))
        #expect(model.manifest.pages[0].elements.isEmpty)
        model.redo(); model.save()
        let reopened = try EditorModel(package: model.package, catalog: .empty)
        defer { reopened.close() }
        expectInkContent(reopened.drawing(for: page), equals: PKDrawing(strokes: [duplicate]))
        #expect(reopened.manifest.pages[0].elements.first?.text?.string == "NOTE")
        reopened.undo()
        expectInkContent(reopened.drawing(for: page), equals: PKDrawing(strokes: [original, duplicate]))
    }

    @Test func delayedConversionRejectsAnInterveningDuplicateWithoutRemovingEitherStroke() async throws {
        let probe = ConversionSafetyProbe(), model = try model(probe)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let page = model.manifest.pages[0].id, original = stroke()
        model.commitInk(PKDrawing(strokes: [original]), onPage: page)
        let conversion = Task { await model.convertStrokes([original], onPage: page) }
        await probe.wait()
        let changed = InkEditing.duplicating(model.drawing(for: page), indices: [0], offset: CGPoint(x: 0, y: 180))
        model.commitInk(changed, onPage: page)
        probe.finish(); await conversion.value
        expectInkContent(model.drawing(for: page), equals: changed)
        #expect(model.manifest.pages[0].elements.isEmpty)
        model.save()
        let bytes = try #require(model.package.readInk(for: page))
        expectInkContent(try InkDrawingArchive.drawing(from: bytes), equals: changed)
    }
}
