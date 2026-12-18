import CoreGraphics
import Foundation
import Testing
@testable import NoteEngine

@Suite struct ShapeAndTapeTests {
    @Test func shapesAndStudyCoversSurviveDocumentRoundTrip() throws {
        let targetID = UUID()
        let shape = ShapeContent(type: .arrow, strokeColor: "#F76CA0", fillColor: "#FFC428",
            lineWidth: 3.5, dash: .dashed, label: "A → B", labelColor: "#4C3AD6", labelSize: 22,
            isLocked: true, startAttachment: ShapeAttachment(elementID: targetID, x: 1, y: 0.5))
        let elements = [PageElement(kind: .shape, frame: Rect(x: 40, y: 50, width: 180, height: 80), rotation: 0.3, shape: shape),
                        PageElement(kind: .tape, frame: Rect(x: 50, y: 200, width: 160, height: 30), tape: TapeContent(color: "#FFA678", isRevealed: true))]
        var manifest = NoteManifest(title: "Diagram", kind: .note, accentColor: "#F76CA0", defaultPaper: PaperRef(template: .blankPaper))
        manifest.pages = [PageSpec(size: .letter, paper: manifest.defaultPaper, elements: elements)]
        let decoded = try JSONDecoder().decode(NoteManifest.self, from: JSONEncoder().encode(manifest))
        #expect(decoded == manifest)
        #expect(decoded.pages[0].elements[1].tape?.isRevealed == true)
        #expect(decoded.pages[0].elements[0].shape?.startAttachment?.elementID == targetID)
    }

    @Test func missingOptionalStyleFieldsHaveSafeDefaults() throws {
        let shape = try JSONDecoder().decode(ShapeContent.self, from: Data("{\"type\":\"ellipse\"}".utf8))
        #expect(shape.type == .ellipse)
        #expect(shape.lineWidth == 2)
        #expect(shape.dash == .solid)
        #expect(!shape.isLocked)
        #expect(shape.fillColor == nil)
        #expect(shape.startAttachment == nil)
        let tape = try JSONDecoder().decode(TapeContent.self, from: Data("{}".utf8))
        #expect(!tape.isRevealed)
        #expect(tape.color == "#FFA678")
        let old = "{\"id\":\"\(UUID().uuidString)\",\"kind\":\"image\",\"frame\":{\"x\":0,\"y\":0,\"width\":40,\"height\":40},\"rotation\":0,\"image\":\"media/photo.png\"}"
        let element = try JSONDecoder().decode(PageElement.self, from: Data(old.utf8))
        #expect(element.kind == .image)
        #expect(element.shape == nil && element.tape == nil)
    }

    @Test(arguments: ShapeType.allCases)
    func vectorGeometryStaysInsideItsFrame(type: ShapeType) {
        let rect = CGRect(x: 20, y: 30, width: 180, height: 100)
        let path = ShapeGeometry.path(for: type, in: rect)
        #expect(!path.isEmpty)
        #expect(rect.insetBy(dx: -0.0001, dy: -0.0001).contains(path.boundingBoxOfPath))
        if type == .rectangle || type == .ellipse || type == .diamond {
            #expect(path.boundingBoxOfPath == rect)
        }
    }

    @Test func malformedFramesDoNotCreateInvalidPaths() {
        #expect(ShapeGeometry.path(for: .star, in: .zero).isEmpty)
        #expect(ShapeGeometry.path(for: .rectangle, in: CGRect(x: CGFloat.infinity, y: 0, width: 10, height: 10)).isEmpty)
        #expect(ShapeGeometry.path(for: .triangle, in: CGRect(x: 0, y: 0, width: -10, height: 10)).isEmpty)
    }

    @Test func connectorsFollowMovementResizeAndRotation() throws {
        var target = PageElement(kind: .shape, frame: Rect(x: 20, y: 40, width: 100, height: 60), shape: ShapeContent())
        let edge = ShapeAttachment(elementID: target.id, x: 1, y: 0.5)
        #expect(ShapeGeometry.attachmentPoint(edge, elements: [target]) == CGPoint(x: 120, y: 70))
        target.frame.x = 50
        target.frame.width = 200
        #expect(ShapeGeometry.attachmentPoint(edge, elements: [target]) == CGPoint(x: 250, y: 70))
        target.rotation = .pi / 2
        let rotated = try #require(ShapeGeometry.attachmentPoint(edge, elements: [target]))
        #expect(abs(rotated.x - 150) < 0.001)
        #expect(abs(rotated.y - 170) < 0.001)
        #expect(ShapeGeometry.attachmentPoint(edge, elements: []) == nil)
    }

    @Test func dashSpacingScalesWithTheStroke() {
        #expect(ShapeDash.solid.lengths(lineWidth: 3).isEmpty)
        #expect(ShapeDash.dashed.lengths(lineWidth: 3) == [12, 9])
        #expect(ShapeDash.dotted.lengths(lineWidth: 3)[1] == 7.5)
        #expect(ShapeDash.dashed.lengths(lineWidth: .nan).allSatisfy { $0.isFinite })
    }
}
