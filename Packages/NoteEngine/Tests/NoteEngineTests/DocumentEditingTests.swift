import Foundation
import CoreGraphics
import Testing
@testable import NoteEngine
#if canImport(PencilKit)
import PencilKit
#endif

@Suite struct DocumentEditingTests {
    private func page() -> PageSpec {
        PageSpec(size: .letter, paper: PaperRef(template: .blankPaper),
                 source: PageSource(file: "sources/source.pdf", pageIndex: 2),
                 elements: [.text("Rotate me", frame: Rect(x: 40, y: 60, width: 240, height: 40))],
                 createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                 navigation: PageNavigation(isBookmarked: true, outlineTitle: "Introduction", outlineDepth: 0))
    }

    @Test func pageWithoutNewFieldsDecodesAsUnrotatedAndUnmarked() throws {
        let original = page()
        var json = try #require(JSONSerialization.jsonObject(with: NoteJSON.encoder.encode(original)) as? [String: Any])
        json.removeValue(forKey: "navigation")
        json.removeValue(forKey: "backgroundRotation")
        let decoded = try NoteJSON.decoder.decode(PageSpec.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.id == original.id && decoded.size == .letter)
        #expect(decoded.navigation == PageNavigation() && decoded.backgroundRotation == 0)
        #expect(decoded.source == original.source && decoded.elements == original.elements)
    }

    @Test func clockwiseRotationPreservesIdentityAndTransformsElementCenter() throws {
        let original = page()
        let rotated = PageRotation.rotateClockwise(original)
        #expect(rotated.size == PageSize(width: 792, height: 612))
        #expect(rotated.id == original.id && rotated.navigation == original.navigation)
        #expect(rotated.source == original.source && rotated.backgroundRotation == 1)
        let text = try #require(rotated.elements.first)
        #expect(text.frame == Rect(x: 592, y: 140, width: 240, height: 40))
        #expect(text.rotation == .pi / 2 && text.text?.string == "Rotate me")
        #expect(PageRotation.backgroundSize(for: rotated) == .letter)
        #expect(CGPoint(x: 0, y: 0).applying(PageRotation.backgroundTransform(for: rotated)) == CGPoint(x: 792, y: 0))
    }

    @Test func fourRotationsRestoreAllPageGeometryAndSavedBackground() throws {
        let original = page()
        var restored = original
        for _ in 0..<4 { restored = PageRotation.rotateClockwise(restored) }
        #expect(restored.size == original.size && restored.backgroundRotation == 0)
        #expect(restored.elements.first?.frame == original.elements.first?.frame)
        #expect(restored.elements.first?.rotation == 0)
        #expect(try NoteJSON.decoder.decode(PageSpec.self, from: NoteJSON.encoder.encode(restored)) == original)
    }

    @Test func outlinesHaveThreeLevelsAndCollapseOrphansAfterDeletion() {
        var pages = (0..<5).map { index in PageSpec(size: .letter, paper: PaperRef(template: .blankPaper),
            navigation: PageNavigation(outlineTitle: "Heading \(index)", outlineDepth: index)) }
        pages[4].navigation.outlineTitle = "  "
        #expect(NoteDocumentNavigation.outline(in: pages).map(\.depth) == [0, 1, 2, 2])
        pages.removeFirst(2)
        #expect(NoteDocumentNavigation.outline(in: pages).map(\.depth) == [0, 1])
        #expect(NoteDocumentNavigation.outline(in: pages).map(\.pageIndex) == [0, 1])
    }

#if canImport(UIKit) && canImport(PencilKit)
    @Test func inkRotationPreservesStrokeAttributesAndMatchesPageCoordinates() throws {
        let points = [CGPoint(x: 100, y: 120), CGPoint(x: 180, y: 120)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.marker, color: .systemPink), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)))
        let rotated = PageRotation.rotateClockwise(PKDrawing(strokes: [stroke]), pageSize: .letter)
        let result = try #require(rotated.strokes.first)
        #expect(result.ink.inkType == stroke.ink.inkType && result.ink.color == stroke.ink.color)
        #expect(result.path.creationDate == stroke.path.creationDate)
        #expect(result.path[0].location.applying(result.transform) == CGPoint(x: 672, y: 100))
        #expect(result.path[1].location.applying(result.transform) == CGPoint(x: 672, y: 180))
    }
#endif
}
