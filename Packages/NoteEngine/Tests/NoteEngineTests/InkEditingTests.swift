#if canImport(UIKit)
import CoreGraphics
import Foundation
import PencilKit
import Testing
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
@testable import NoteEngine

@Suite struct InkEditingTests {
    private func stroke(masked: Bool = false, transformed: Bool = false, y: CGFloat = 0) -> PKStroke {
        let points: [PKStrokePoint] = (0...10).map { i -> PKStrokePoint in
            let index = CGFloat(i)
            let location = CGPoint(x: index * 10, y: y)
            let size = CGSize(width: 2 + index / 5, height: 3 + index / 5)
            let force = 0.2 + index / 20
            return PKStrokePoint(location: location, timeOffset: Double(i) * 0.05,
                size: size, opacity: 0.85, force: force, azimuth: 0.3, altitude: 1.1, secondaryScale: 0.7, threshold: 0.1)
        }
        #if canImport(UIKit)
        let color = UIColor.black
        let mask = masked ? UIBezierPath(rect: CGRect(x: 0, y: -20, width: 40, height: 40)) : nil
        #else
        let color = NSColor.black
        let mask = masked ? NSBezierPath(rect: CGRect(x: 0, y: -20, width: 40, height: 40)) : nil
        #endif
        return PKStroke(ink: PKInk(.pen, color: color),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)),
            transform: transformed ? CGAffineTransform(rotationAngle: .pi / 2).translatedBy(x: 20, y: -30) : .identity,
            mask: mask, randomSeed: 314159)
    }

    private func expectAttributes(_ actual: PKStroke, match expected: PKStroke, sizes: Bool = true) {
        #expect(actual.path.count == expected.path.count)
        #expect(actual.randomSeed == expected.randomSeed)
        #expect(actual.mask?.cgPath == expected.mask?.cgPath)
        for (a, b) in zip(actual.path, expected.path) {
            #expect(abs(a.force - b.force) < 0.005)
            #expect(abs(a.opacity - b.opacity) < 0.005)
            #expect(abs(a.azimuth - b.azimuth) < 0.005)
            #expect(abs(a.altitude - b.altitude) < 0.005)
            #expect(abs(a.secondaryScale - b.secondaryScale) < 0.005)
            #expect(abs(a.threshold - b.threshold) < 0.005)
            #expect(abs(a.timeOffset - b.timeOffset) < 0.0001)
            // PencilKit compresses point dimensions again when constructing a new path.
            if sizes {
                #expect(abs(a.size.width - b.size.width) < 0.01)
                #expect(abs(a.size.height - b.size.height) < 0.01)
            }
        }
    }

    private func expectSameStroke(_ actual: PKStroke, _ expected: PKStroke) {
        expectAttributes(actual, match: expected)
        #expect(actual.ink.inkType == expected.ink.inkType)
        expectSameColor(actual.ink.color, expected.ink.color)
        #expect(actual.path.creationDate == expected.path.creationDate)
        for (a, b) in zip(actual.path, expected.path) {
            let av = a.location.applying(actual.transform), bv = b.location.applying(expected.transform)
            #expect(hypot(av.x - bv.x, av.y - bv.y) < 0.001)
        }
    }

    private func expectSameColor(_ actual: UIColor, _ expected: UIColor) {
        var ar: CGFloat = 0, ag: CGFloat = 0, ab: CGFloat = 0, aa: CGFloat = 0
        var er: CGFloat = 0, eg: CGFloat = 0, eb: CGFloat = 0, ea: CGFloat = 0
        #expect(actual.getRed(&ar, green: &ag, blue: &ab, alpha: &aa))
        #expect(expected.getRed(&er, green: &eg, blue: &eb, alpha: &ea))
        // PencilKit serializes RGBA components as floats, then reconstructs UIColor.
        for (a, e) in zip([ar, ag, ab, aa], [er, eg, eb, ea]) { #expect(abs(a - e) < 0.00001) }
    }

    private func expectSameDrawing(_ actual: PKDrawing, _ expected: PKDrawing) {
        #expect(actual.strokes.count == expected.strokes.count)
        for (a, b) in zip(actual.strokes, expected.strokes) { expectSameStroke(a, b) }
    }

    @Test func selectionUsesRenderedCoordinatesAndSkipsMaskedAwayInk() throws {
        let drawing = PKDrawing(strokes: [stroke(masked: true), stroke(y: 100), stroke(transformed: true)])
        let erased = try #require(SelectionRegion(rectangle: CGRect(x: 70, y: -10, width: 20, height: 20)))
        #expect(InkEditing.selectedIndices(in: drawing, region: erased).isEmpty)
        let visible = try #require(SelectionRegion(rectangle: CGRect(x: 5, y: -10, width: 15, height: 20)))
        #expect(InkEditing.selectedIndices(in: drawing, region: visible) == [0])
        let transformedPoint = drawing.strokes[2].path[5].location.applying(drawing.strokes[2].transform)
        let transformedRegion = try #require(SelectionRegion(rectangle: CGRect(x: transformedPoint.x - 4, y: transformedPoint.y - 4, width: 8, height: 8)))
        #expect(InkEditing.selectedIndices(in: drawing, region: transformedRegion).contains(2))
        let bounds = InkEditing.selectedBounds(in: drawing, indices: [0, 2, 99])
        #expect(bounds == drawing.strokes[0].renderBounds.union(drawing.strokes[2].renderBounds))
    }

    @Test func recoloringAndWidthChangesRetainPressureErasuresAndUnselectedInk() throws {
        let original = stroke(masked: true, transformed: true)
        let other = stroke(y: 100)
        let drawing = PKDrawing(strokes: [original, other])
        let colored = InkEditing.recoloring(drawing, indices: [0], colorHex: "#F76CA0")
        let selected = try #require(colored.strokes.first)
        expectAttributes(selected, match: original)
        #expect(selected.transform == original.transform)
        #expect(selected.path.creationDate == original.path.creationDate)
        #expect(selected.ink.color != original.ink.color)
        expectSameColor(selected.ink.color, UIColor(cgColor: try #require(ColorSpec.hex("#F76CA0"))))
        expectSameStroke(colored.strokes[1], other)
        let widened = InkEditing.resizingWidths(colored, indices: [0], factor: 2)
        expectAttributes(widened.strokes[0], match: selected, sizes: false)
        for (a, b) in zip(widened.strokes[0].path, selected.path) {
            #expect(abs(a.size.width - b.size.width * 2) < 0.02)
            #expect(abs(a.size.height - b.size.height * 2) < 0.02)
        }
        // The actual package representation retains the edit, not only an in-memory preview.
        let decoded = try PKDrawing(data: widened.dataRepresentation())
        expectAttributes(decoded.strokes[0], match: widened.strokes[0])
        expectSameStroke(decoded.strokes[0], widened.strokes[0])
    }

    @Test func transformedDuplicatesHaveFreshIdentitiesAndLeaveOriginalsIntact() {
        let original = stroke(masked: true, transformed: true)
        let drawing = PKDrawing(strokes: [original, stroke(y: 100)])
        let copies = InkEditing.duplicating(drawing, indices: [0, 99], offset: CGPoint(x: -40, y: 60))
        #expect(copies.strokes.count == 3)
        expectSameDrawing(PKDrawing(strokes: Array(copies.strokes.prefix(2))), drawing)
        let copy = copies.strokes[2]
        expectAttributes(copy, match: original)
        #expect(copy.path.creationDate != original.path.creationDate)
        for (a, b) in zip(copy.path, original.path) {
            let moved = a.location.applying(copy.transform), start = b.location.applying(original.transform)
            #expect(abs(moved.x - start.x + 40) < 0.0001)
            #expect(abs(moved.y - start.y - 60) < 0.0001)
        }
        let again = InkEditing.duplicating(copies, indices: [0], offset: .zero)
        #expect(Set(again.strokes.map(\.path.creationDate)).count == 3,
                "two fixture originals share a timestamp, but both copies must have distinct identities")
        let removed = InkEditing.removing(copies, indices: [2])
        expectSameDrawing(removed, drawing)
    }

    @Test func affineTransformComposesInRenderedSpaceWithoutChangingPointData() {
        let original = stroke(masked: true, transformed: true)
        let drawing = PKDrawing(strokes: [original])
        let edit = CGAffineTransform(translationX: 100, y: -40).rotated(by: 0.3).scaledBy(x: 2, y: 0.5)
        let changed = InkEditing.transforming(drawing, indices: [0], by: edit).strokes[0]
        expectAttributes(changed, match: original)
        for (a, b) in zip(changed.path, original.path) {
            let expected = b.location.applying(original.transform).applying(edit), actual = a.location.applying(changed.transform)
            #expect(hypot(actual.x - expected.x, actual.y - expected.y) < 0.0001)
        }
    }

    @Test func dashGapsAndDotsAreRealSeparatePathsAndRetainMasksAndInk() throws {
        let source = stroke(masked: true, transformed: true)
        let dashed = InkStrokeStyle.patterned(stroke: source, style: .dashed, dashLength: 10, gapLength: 10)
        #expect(dashed.count >= 4 && dashed.count <= 6)
        for dash in dashed {
            #expect(dash.mask?.cgPath == source.mask?.cgPath && dash.randomSeed == source.randomSeed)
            #expect(dash.transform == source.transform)
            #expect(dash.ink.inkType == source.ink.inkType && dash.ink.color == source.ink.color)
            #expect(dash.path.last!.location.x - dash.path.first!.location.x <= 10.1)
            #expect(dash.path.first!.force > 0)
        }
        for (a, b) in zip(dashed, dashed.dropFirst()) {
            #expect(b.path.first!.location.x - a.path.last!.location.x >= 9.8)
        }
        let dotted = InkStrokeStyle.patterned(stroke: source, style: .dotted, gapLength: 10)
        #expect(dotted.count > dashed.count)
        #expect(dotted.allSatisfy { $0.path.last!.location.x - $0.path.first!.location.x <= 1.1 })
        let decoded = try PKDrawing(data: PKDrawing(strokes: dashed).dataRepresentation())
        #expect(decoded.strokes.count == dashed.count)
    }

    @Test func smoothingPreservesEndpointsAttributesAndLeavesErasedPathsUntouched() {
        let original = stroke()
        var points = Array(original.path)
        points[5] = InkEditing.pointCopy(points[5], location: CGPoint(x: 50, y: 10))
        let noisy = InkEditing.copy(original, path: PKStrokePath(controlPoints: points, creationDate: original.path.creationDate))
        let smooth = InkStrokeStyle.smoothed(stroke: noisy, strength: 0.5)
        expectAttributes(smooth, match: noisy)
        #expect(smooth.path.first!.location == noisy.path.first!.location)
        #expect(smooth.path.last!.location == noisy.path.last!.location)
        #expect(smooth.path[5].location.y < noisy.path[5].location.y)
        let erased = stroke(masked: true)
        expectSameStroke(InkStrokeStyle.smoothed(stroke: erased), erased)
    }

    @Test func invalidPreferencesAndIndicesCannotCorruptADrawing() {
        let drawing = PKDrawing(strokes: [stroke()])
        #expect(InkEditing.transforming(drawing, indices: [0], by: CGAffineTransform(a: .nan, b: 0, c: 0, d: 1, tx: 0, ty: 0)) == drawing)
        #expect(InkEditing.recoloring(drawing, indices: [0], colorHex: "not a color") == drawing)
        #expect(InkEditing.resizingWidths(drawing, indices: [0], factor: -.infinity) == drawing)
        #expect(InkEditing.resizingWidths(drawing, indices: [99], factor: 2) == drawing)
        #expect(InkEditing.removing(drawing, indices: [-1, 99]) == drawing)
        #expect(InkEditing.selectedBounds(in: drawing, indices: [-1, 99]).isNull)
        #expect(InkStrokeStyle.patterned(stroke: drawing.strokes[0], style: .dashed, gapLength: 0).count == 1)
    }

    @Test func clearAreaKeepsCrossingInkAndPreviouslyErasedPartsOutsideIt() {
        let source = stroke(masked: true)
        let drawing = PKDrawing(strokes: [source, stroke(y: 100)])
        let cleared = InkEditing.clearing(drawing, in: CGRect(x: 15, y: -10, width: 15, height: 20))
        #expect(cleared.strokes.count == 2)
        let changed = cleared.strokes[0]
        #expect(changed.randomSeed == source.randomSeed && changed.path.creationDate == source.path.creationDate)
        #expect(changed.path.count == source.path.count)
        let visibleLeft = SelectionRegion(rectangle: CGRect(x: 2, y: -5, width: 5, height: 10))!
        let clearedMiddle = SelectionRegion(rectangle: CGRect(x: 21, y: -5, width: 2, height: 10))!
        let visibleRight = SelectionRegion(rectangle: CGRect(x: 34, y: -5, width: 2, height: 10))!
        let previouslyErased = SelectionRegion(rectangle: CGRect(x: 70, y: -5, width: 5, height: 10))!
        #expect(InkEditing.selectedIndices(in: cleared, region: visibleLeft) == [0])
        #expect(InkEditing.selectedIndices(in: cleared, region: visibleRight) == [0])
        #expect(InkEditing.selectedIndices(in: cleared, region: clearedMiddle).isEmpty)
        #expect(InkEditing.selectedIndices(in: cleared, region: previouslyErased).isEmpty)
        expectSameStroke(cleared.strokes[1], drawing.strokes[1])
        let allCleared = InkEditing.clearing(drawing, in: CGRect(x: -10, y: -20, width: 120, height: 40))
        #expect(allCleared.strokes.count == 1)
        expectSameStroke(allCleared.strokes[0], drawing.strokes[1])
    }
}
#endif
