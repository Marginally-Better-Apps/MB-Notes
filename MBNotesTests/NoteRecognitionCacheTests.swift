import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct NoteRecognitionCacheTests {
    private func ink() -> PKDrawing {
        let points = (0..<12).map { index in
            PKStrokePoint(location: CGPoint(x: 100.0077 + CGFloat(index) * 8.1234, y: 400.0081),
                timeOffset: Double(index) * 0.02133, size: CGSize(width: 3.0081, height: 4.0077),
                opacity: 0.71331, force: 0.5001, azimuth: 0.33117, altitude: 1.27113)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: UIColor(red: 0.7001, green: 0.1999, blue: 0.4001, alpha: 0.91331)),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)),
            transform: CGAffineTransform(translationX: 12.0077, y: 18.0081), randomSeed: 4321)])
    }

    private func package() throws -> NotePackage {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("recognition-cache-\(UUID().uuidString).mbnote")
        let paper = PaperRef(template: .blankPaper)
        return try NotePackage.create(at: root, manifest: NoteManifest(title: "Saved handwriting cache", kind: .note,
            accentColor: "#4C3AD6", defaultPaper: paper, pages: [PageSpec(size: .letter, paper: paper)]))
    }

    @Test func nativeLegacyLoadAndThreeArchiveSavesKeepRecognitionCacheUntilActualInkChanges() async throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let pageID = try #require(try package.readManifest().pages.first?.id)
        let original = ink()
        // Genuine old document bytes remain supported independently of private clipboard integrity.
        try package.writeInk(original.dataRepresentation(), for: pageID)
        let cached = PageRecognition(inkFingerprint: NoteTextService.fingerprint(of: original), lines: [
            .init(text: "Handwritten chemistry index", confidence: 1, box: Rect(x: 110, y: 410, width: 180, height: 30))
        ], recognizedAt: Date(timeIntervalSince1970: 1_700_000_000))
        try package.writeRecognition(cached, for: pageID)
        var calls = 0
        let service = NoteTextService { _, _ in
            calls += 1
            return [.init(text: "Changed visible ink", confidence: 1, box: Rect(x: 130, y: 410, width: 180, height: 30))]
        }
        for _ in 0..<3 {
            let model = try EditorModel(package: package, catalog: .empty, textService: service)
            await model.recognizeAll()
            #expect(calls == 0, "Unchanged actual native ink must reuse its persisted recognition")
            #expect(model.recognitionByPage[pageID] == cached)
            let matches = await model.findMatches(query: "chemistry")
            #expect(matches.count == 1)
            #expect(matches.first?.source == .handwriting)
            #expect(matches.first?.pageID == pageID)
            model.save(); model.close()
            #expect(package.readRecognition(for: pageID) == cached)
        }
        let changed = try EditorModel(package: package, catalog: .empty, textService: service)
        defer { changed.close() }
        changed.replaceInk(changed.drawing(for: pageID).transformed(using: CGAffineTransform(translationX: 20, y: 0)), onPage: pageID)
        await changed.recognizeAll()
        #expect(calls == 1, "Moving actual ink invalidates the cached recognition boxes")
        #expect(changed.recognitionByPage[pageID]?.text == "Changed visible ink")
        #expect(changed.recognitionByPage[pageID]?.inkFingerprint != cached.inkFingerprint)
        #expect(package.readRecognition(for: pageID)?.text == "Changed visible ink")
    }

    @Test(arguments: [0, 1, 2, 3, 4])
    func retiredRecognitionFingerprintRefreshesOnceThenNewContentFingerprintHitsCache(retiredVersion: Int) async throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let pageID = try #require(try package.readManifest().pages.first?.id)
        let original = ink()
        try package.writeInk(original.dataRepresentation(), for: pageID)
        let retiredFingerprint = retiredVersion == 0
            ? HandwritingRecognizer.fingerprint(of: original.dataRepresentation())
            : "ink\(retiredVersion):" + String(NoteTextService.fingerprint(of: original).dropFirst(5))
        try package.writeRecognition(PageRecognition(inkFingerprint: retiredFingerprint,
            lines: [.init(text: "Retired recognition", confidence: 1, box: Rect(x: 100, y: 400, width: 100, height: 30))]), for: pageID)
        var calls = 0
        let service = NoteTextService { _, _ in
            calls += 1
            return [.init(text: "Refreshed chemistry index", confidence: 1, box: Rect(x: 100, y: 400, width: 100, height: 30))]
        }
        let first = try EditorModel(package: package, catalog: .empty, textService: service)
        let loadedInk = first.drawing(for: pageID)
        await first.recognizeAll()
        #expect(calls == 1)
        #expect(first.recognitionByPage[pageID]?.inkFingerprint.hasPrefix("ink5:") == true)
        expectInkContent(first.drawing(for: pageID), equals: loadedInk)
        first.save(); first.close()
        let reopened = try EditorModel(package: package, catalog: .empty, textService: service)
        defer { reopened.close() }
        await reopened.recognizeAll()
        #expect(calls == 1, "Migrated cache must survive another archive decode without repeated OCR")
        #expect(reopened.recognitionByPage[pageID]?.text == "Refreshed chemistry index")
    }
}
