#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import PencilKit
import Testing
import UIKit
@testable import NoteEngine

@MainActor @Suite struct WhiteboardThumbnailRenderingTests {
    private let first = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let last = UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!

    private func stroke(_ color: UIColor, date: Date) -> PKDrawing {
        let points: [PKStrokePoint] = [-50.0, 0, 50].enumerated().map { index, x in
            PKStrokePoint(location: CGPoint(x: x, y: 0), timeOffset: Double(index) * 0.05,
                size: CGSize(width: 24, height: 24), opacity: 1, force: 1, azimuth: 0, altitude: 1.2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: color),
            path: PKStrokePath(controlPoints: points, creationDate: date), randomSeed: 99)])
    }

    private func package() throws -> NotePackage {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("board-thumbnail-\(UUID().uuidString).mbnote")
        return try NotePackage.create(at: url, manifest: NoteFactory.whiteboard(title: "Overview order", accentColor: "#4C3AD6"))
    }

    private func chunk(_ drawing: PKDrawing, order: WhiteboardPainterOrder, in package: NotePackage) throws -> WhiteboardChunk {
        let chunk = WhiteboardChunk(origin: CanvasPoint(), bounds: Rect(x: -70, y: -20, width: 140, height: 40),
            strokeCount: drawing.strokes.count, painterOrders: [order])
        try package.writeInk(InkDrawingArchive.data(for: drawing), for: chunk.id)
        return chunk
    }

    private func thumbnail(_ chunks: [WhiteboardChunk], elements: [PageElement] = [], in package: NotePackage,
                           width: CGFloat = 306) throws -> UIImage {
        var manifest = try package.readManifest()
        manifest.whiteboard = WhiteboardSpec(chunks: chunks, elements: elements)
        try package.writeManifest(manifest)
        return PageRenderer(package: package, manifest: try package.readManifest(), catalog: .empty).whiteboardThumbnail(width: width)
    }

    @Test(arguments: [false, true])
    func equalDateOverlappingInkKeepsDurablePainterRankAfterLowerChunkReplacement(generationPriority: Bool) throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let lowerKey = WhiteboardPainterOrder(source: generationPriority ? last : first, index: 0)
        let upperKey = WhiteboardPainterOrder(generation: generationPriority ? 1 : 0,
                                             source: generationPriority ? first : last, index: 0)
        let lower = try chunk(stroke(.red, date: date), order: lowerKey, in: package)
        let upper = try chunk(stroke(.blue, date: date), order: upperKey, in: package)
        // Metadata order is deliberately opposite to the strokes' painter order.
        let initial = try pixel(thumbnail([upper, lower], in: package), at: CGPoint(x: 153, y: 198))
        #expect(initial.2 > 240 && initial.0 < 15 && initial.1 < 15)
        let replacement = try chunk(stroke(.yellow, date: date), order: lowerKey, in: package)
        #expect(replacement.id != lower.id)
        for width: CGFloat in [306, 612] {
            let image = try thumbnail([upper, replacement], in: package, width: width)
            let color = try pixel(image, at: CGPoint(x: width / 2, y: width * 396 / 612))
            #expect(color.2 > 240 && color.0 < 15 && color.1 < 15,
                    "Replacing the lower chunk must not paint yellow above the original blue stroke")
        }
    }

    @Test func chronologyRemainsPrimaryEvenWhenOlderInkHasALargerGeneration() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let older = try chunk(stroke(.red, date: date),
            order: WhiteboardPainterOrder(generation: 9, source: last, index: 0), in: package)
        let newer = try chunk(stroke(.blue, date: date.addingTimeInterval(1)),
            order: WhiteboardPainterOrder(source: first, index: 0), in: package)
        let color = try pixel(thumbnail([newer, older], in: package), at: CGPoint(x: 153, y: 198))
        #expect(color.2 > 240 && color.0 < 15 && color.1 < 15)
    }

    @Test(arguments: [false, true])
    func opaqueTapeCoversActualThumbnailInkAndRevealingExposesTheSameSavedStroke(fallback: Bool) throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let drawing = stroke(.black, date: Date(timeIntervalSince1970: 1_700_000_000))
        let ink = try chunk(drawing, order: WhiteboardPainterOrder(source: first, index: 0), in: package)
        var tape = PageElement(kind: .tape, frame: Rect(x: -70, y: -20, width: 140, height: 40),
            tape: TapeContent(color: "#FF000000"))
        let obstruction = package.url.appendingPathComponent("history")
        let marker = Data("retain blocked primary history".utf8)
        if fallback { try marker.write(to: obstruction) }
        var journal = WhiteboardUndoJournal(noteID: try package.readManifest().id, current: [ink])
        journal.currentElements = [tape]
        journal.storageRevision = try package.writeWhiteboardUndo(journal)
        let coveredState = try #require(try package.readWhiteboardUndo())
        #expect(coveredState.current == [ink] && coveredState.currentElements == [tape])
        let covered = try pixel(thumbnail(coveredState.current, elements: coveredState.currentElements ?? [], in: package),
                                at: CGPoint(x: 153, y: 198))
        #expect(covered.0 > 245 && covered.1 < 10 && covered.2 < 10)
        tape.tape?.isRevealed = true
        journal.currentElements = [tape]
        journal.storageRevision = try package.writeWhiteboardUndo(journal)
        let revealedState = try #require(try package.readWhiteboardUndo())
        #expect(revealedState.storageRevision == 2 && revealedState.currentElements == [tape])
        let exposed = try pixel(thumbnail(revealedState.current, elements: revealedState.currentElements ?? [], in: package),
                                at: CGPoint(x: 153, y: 198))
        #expect(exposed.0 < 30 && exposed.1 < 30 && exposed.2 < 30)
        let retained = try #require(package.readInk(for: ink.id))
        let restored = try InkDrawingArchive.drawing(from: retained, requiringIntegrity: true)
        #expect(restored.strokes.count == 1 && restored.strokes[0].path.count == drawing.strokes[0].path.count)
        if fallback { #expect(try Data(contentsOf: obstruction) == marker) }
    }

    @Test(arguments: [false, true])
    func invalidStoredChunkIsOmittedWithoutHidingHealthyInkOrRewritingBytes(corruptArchive: Bool) throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let healthy = try chunk(stroke(.blue, date: date), order: WhiteboardPainterOrder(source: first, index: 0), in: package)
        var rejected = try chunk(stroke(.red, date: date.addingTimeInterval(1)),
            order: WhiteboardPainterOrder(source: last, index: 0), in: package)
        if corruptArchive {
            try package.writeInk(Data("rejected archive bytes".utf8), for: rejected.id)
        } else {
            rejected.strokeCount = 2
            rejected.painterOrders = [WhiteboardPainterOrder(source: last, index: 0),
                                      WhiteboardPainterOrder(source: last, index: 1)]
        }
        let original = try #require(package.readInk(for: rejected.id))
        let color = try pixel(thumbnail([healthy, rejected], in: package), at: CGPoint(x: 153, y: 198))
        #expect(color.2 > 240 && color.0 < 15 && color.1 < 15,
                "An invalid newer red chunk must be omitted while the older valid blue chunk remains visible")
        #expect(package.readInk(for: rejected.id) == original)
        #expect(try package.readManifest().whiteboard?.chunks == [healthy, rejected])
    }

    private func pixel(_ image: UIImage, at point: CGPoint) throws -> (UInt8, UInt8, UInt8) {
        let crop = try #require(image.cgImage?.cropping(to: CGRect(x: point.x, y: point.y, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try #require(CGContext(data: storage.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return (bytes[0], bytes[1], bytes[2])
    }
}
#endif
