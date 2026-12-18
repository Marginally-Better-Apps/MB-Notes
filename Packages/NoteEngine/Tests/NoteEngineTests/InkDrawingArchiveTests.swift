#if canImport(UIKit)
import Foundation
import PencilKit
import Testing
@testable import NoteEngine
import UIKit

// The bare macOS SwiftPM helper has no bundle identity, which PencilKit's
// replica preferences require. These real drawing checks use the iOS test host.
@MainActor @Suite struct InkDrawingArchiveTests {
    private func drawing() -> PKDrawing {
        let color = UIColor(red: 0.7, green: 0.2, blue: 0.4, alpha: 1)
        let mask = UIBezierPath(rect: CGRect(x: 0, y: 0, width: 55, height: 80))
        let points: [PKStrokePoint] = (0..<4).map { (index: Int) -> PKStrokePoint in
            let x: CGFloat = 15 + CGFloat(index) * 20
            let y: CGFloat = 30 + CGFloat(index) * 5
            return PKStrokePoint(location: CGPoint(x: x, y: y),
                          timeOffset: Double(index) * 0.02, size: CGSize(width: 4, height: 4),
                          opacity: 0.8, force: 0.5, azimuth: 0.4, altitude: 1.2)
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000))
        let monoline = PKStroke(ink: PKInk(.monoline, color: color), path: path,
            transform: CGAffineTransform(translationX: 12, y: 18), mask: mask, randomSeed: 1234)
        let pen = PKStroke(ink: PKInk(.pen, color: color), path: path)
        return PKDrawing(strokes: [monoline, pen])
    }

    @Test func archiveRetainsMixedInkTypesPressureMaskTransformAndRepeatedSaves() throws {
        let original = drawing()
        var saved = original
        for _ in 0..<3 { saved = try InkDrawingArchive.drawing(from: InkDrawingArchive.data(for: saved)) }
        #expect(saved.strokes.map(\.ink.inkType) == [.monoline, .pen])
        for (actual, expected) in zip(saved.strokes, original.strokes) {
            #expect(actual.transform == expected.transform)
            #expect(actual.randomSeed == expected.randomSeed)
            #expect(actual.path.creationDate == expected.path.creationDate)
            #expect(actual.path.count == expected.path.count)
            #expect(actual.mask?.bounds == expected.mask?.bounds)
            for (a, e) in zip(actual.path, expected.path) {
                #expect(hypot(a.location.x - e.location.x, a.location.y - e.location.y) < 0.001)
                #expect(abs(a.force - e.force) < 0.005)
                #expect(abs(a.opacity - e.opacity) < 0.005)
                #expect(abs(a.azimuth - e.azimuth) < 0.005)
                #expect(abs(a.altitude - e.altitude) < 0.005)
                #expect(abs(a.timeOffset - e.timeOffset) < 0.0001)
                #expect(abs(a.size.width - e.size.width) < 0.01)
            }
        }
    }

    @Test func legacyNativeInkAndClearedPagesRemainReadable() throws {
        let legacy = PKDrawing(strokes: [drawing().strokes[1]])
        let bytes = legacy.dataRepresentation()
        #expect(try InkDrawingArchive.drawing(from: bytes).strokes.count == 1)
        #expect(try InkDrawingArchive.drawing(from: PKDrawing().dataRepresentation()).strokes.isEmpty)
        let empty = try InkDrawingArchive.data(for: PKDrawing())
        #expect(try InkDrawingArchive.drawing(from: empty, requiringIntegrity: true).strokes.isEmpty)
        #expect(throws: (any Error).self) { try InkDrawingArchive.drawing(from: Data()) }
    }

    @Test(arguments: ["version", "negative", "outOfRange", "duplicate", "strokeCount", "wrongInk", "drawing", "checksum", "missingChecksum", "validIndexChange", "lowerStrokeCount"])
    func invalidArchiveMetadataFailsBeforePublishingContent(reason: String) throws {
        let bytes = try InkDrawingArchive.data(for: drawing())
        let prefix = Data("MBNotesInk\0".utf8)
        var envelope = try #require(PropertyListSerialization.propertyList(from: bytes.dropFirst(prefix.count), format: nil) as? [String: Any])
        switch reason {
        case "version": envelope["version"] = 99
        case "negative": envelope["monolineIndices"] = [-1]
        case "outOfRange": envelope["monolineIndices"] = [2]
        case "duplicate": envelope["monolineIndices"] = [0, 0]
        case "strokeCount": envelope["strokeCount"] = 3
        case "lowerStrokeCount": envelope["strokeCount"] = 1
        case "validIndexChange": envelope["monolineIndices"] = [1]
        case "wrongInk":
            let source = drawing().strokes[1]
            let pencil = PKStroke(ink: PKInk(.pencil, color: source.ink.color), path: source.path)
            envelope["drawing"] = PKDrawing(strokes: [pencil, source]).dataRepresentation()
        case "checksum": envelope["checksum"] = Data(repeating: 0, count: 32)
        case "missingChecksum": envelope.removeValue(forKey: "checksum")
        default: envelope["drawing"] = Data("damaged drawing".utf8)
        }
        let malformed = prefix + (try PropertyListSerialization.data(fromPropertyList: envelope, format: .binary, options: 0))
        #expect(throws: (any Error).self) { try InkDrawingArchive.drawing(from: malformed) }
        #expect(throws: (any Error).self) { try InkDrawingArchive.drawing(from: malformed, requiringIntegrity: true) }
    }

    @Test(arguments: ["fountain", "ballpoint", "brush", "pencil", "highlighter"])
    func integrityArchiveRetainsEveryInkTypeAndActualMaskedPath(name: String) throws {
        let types: [String: PKInk.InkType] = ["fountain": .fountainPen, "ballpoint": .monoline,
                                            "brush": .pen, "pencil": .pencil, "highlighter": .marker]
        let type = try #require(types[name])
        let template = drawing().strokes[0]
        let original = PKDrawing(strokes: [InkEditing.copy(template, ink: PKInk(type, color: template.ink.color))])
        let saved = try InkDrawingArchive.drawing(from: InkDrawingArchive.data(for: original), requiringIntegrity: true)
        let actual = try #require(saved.strokes.first)
        #expect(saved.strokes.count == 1)
        #expect(actual.ink.inkType == type)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        var expectedRed: CGFloat = 0, expectedGreen: CGFloat = 0, expectedBlue: CGFloat = 0, expectedAlpha: CGFloat = 0
        #expect(actual.ink.color.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        #expect(template.ink.color.getRed(&expectedRed, green: &expectedGreen, blue: &expectedBlue, alpha: &expectedAlpha))
        #expect(abs(red - expectedRed) < 0.005)
        #expect(abs(green - expectedGreen) < 0.005)
        #expect(abs(blue - expectedBlue) < 0.005)
        #expect(abs(alpha - expectedAlpha) < 0.005)
        #expect(actual.transform == template.transform)
        #expect(actual.randomSeed == template.randomSeed)
        #expect(actual.mask?.bounds == template.mask?.bounds)
        #expect(actual.path.creationDate == template.path.creationDate)
        #expect(actual.path.count == template.path.count)
        for (point, expected) in zip(actual.path, template.path) {
            #expect(hypot(point.location.x - expected.location.x, point.location.y - expected.location.y) < 0.001)
            #expect(abs(point.force - expected.force) < 0.005)
            #expect(abs(point.opacity - expected.opacity) < 0.005)
            #expect(abs(point.timeOffset - expected.timeOffset) < 0.0001)
        }
    }

    @Test func legacyVersionOneMonolineArchiveRemainsReadableOnlyInDocumentMode() throws {
        let source = drawing()
        let prefix = Data("MBNotesInk\0".utf8)
        let payload: [String: Any] = ["version": 1, "strokeCount": source.strokes.count,
            "monolineIndices": [0], "drawing": source.dataRepresentation()]
        let legacy = prefix + (try PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0))
        let decoded = try InkDrawingArchive.drawing(from: legacy)
        #expect(decoded.strokes.map(\.ink.inkType) == [.monoline, .pen])
        #expect(decoded.strokes[0].randomSeed == source.strokes[0].randomSeed)
        #expect(decoded.strokes[0].mask?.bounds == source.strokes[0].mask?.bounds)
        #expect(throws: (any Error).self) { try InkDrawingArchive.drawing(from: legacy, requiringIntegrity: true) }
    }

    @Test func integrityModeRejectsRawEmptyNonemptyAndGarbageWithoutRestrictingLegacyDocuments() throws {
        let empty = PKDrawing().dataRepresentation()
        let nonempty = PKDrawing(strokes: [drawing().strokes[1]]).dataRepresentation()
        #expect(try InkDrawingArchive.drawing(from: empty).strokes.isEmpty)
        #expect(try InkDrawingArchive.drawing(from: nonempty).strokes.count == 1)
        for bytes in [empty, nonempty, Data("damaged ink".utf8)] {
            #expect(throws: (any Error).self) { try InkDrawingArchive.drawing(from: bytes, requiringIntegrity: true) }
        }
    }
}
#endif
