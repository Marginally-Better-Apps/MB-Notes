#if canImport(UIKit)
import Foundation
import PencilKit
import Testing
import UIKit
@testable import NoteEngine

@MainActor @Suite struct InkContentEqualityTests {
    private func stroke(hidden: Bool = false) -> PKStroke {
        let points: [PKStrokePoint] = (0..<8).map { index in
            PKStrokePoint(location: CGPoint(x: 30.0077 + CGFloat(index) * 7.1234, y: 42.0081 + CGFloat(index % 3) * 3.3719),
                timeOffset: Double(index) * 0.02133, size: CGSize(width: 3.0081, height: 4.0077),
                opacity: 0.71331, force: 0.5001, azimuth: 0.33117, altitude: 1.27113,
                secondaryScale: 0.7001, threshold: 0.1331)
        }
        let mask = UIBezierPath(rect: hidden ? CGRect(x: -1000, y: -1000, width: 2, height: 2)
                                             : CGRect(x: 20.0077, y: 35.0081, width: 36.0001, height: 25.0001))
        mask.usesEvenOddFillRule = true
        return PKStroke(ink: PKInk(.pen, color: UIColor(red: 0.7001, green: 0.1999, blue: 0.4001, alpha: 0.91331)),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000.123456)),
            transform: CGAffineTransform(a: 0.9182731, b: 0.1234567, c: -0.1234567, d: 0.9182731, tx: 12.0077, ty: 18.0081),
            mask: mask, randomSeed: 4321)
    }

    private func copy(_ stroke: PKStroke, path: PKStrokePath? = nil, transform: CGAffineTransform? = nil,
                      ink: PKInk? = nil, mask: UIBezierPath? = nil, seed: UInt32? = nil) -> PKStroke {
        PKStroke(ink: ink ?? stroke.ink, path: path ?? stroke.path, transform: transform ?? stroke.transform,
                 mask: mask ?? stroke.mask, randomSeed: seed ?? stroke.randomSeed)
    }

    @Test func reconstructedNativeAndCachedDecodedDrawingsHaveExactUnchangedContent() throws {
        let original = PKDrawing(strokes: [stroke(), stroke(hidden: true)])
        #expect(InkContentEquality.equal(original, PKDrawing(strokes: original.strokes)))
        #expect(InkContentEquality.equal(original, PKDrawing(strokes: original.strokes.map { copy($0) })))
        let clonedMasks = original.strokes.map { source in
            copy(source, mask: source.mask?.copy() as? UIBezierPath)
        }
        #expect(InkContentEquality.equal(original, PKDrawing(strokes: clonedMasks)))
        for (a, b) in zip(original.strokes, clonedMasks) {
            #expect(InkContentEquality.key(for: a) == InkContentEquality.key(for: b))
        }
        let decoded = try InkDrawingArchive.drawing(from: InkDrawingArchive.data(for: original))
        #expect(InkContentEquality.equal(decoded, PKDrawing(strokes: decoded.strokes)))
        #expect(InkContentEquality.equal(decoded, PKDrawing(strokes: decoded.strokes.map { copy($0) })))
        #expect(InkContentEquality.equal(PKDrawing(), PKDrawing()))
    }

    @Test func tinyTransformDateAndHiddenInsertionCannotReuseSelectionIndices() throws {
        let visible = stroke(), hidden = stroke(hidden: true)
        let original = PKDrawing(strokes: [visible])
        #expect(hidden.maskedPathRanges.isEmpty)
        #expect(!InkContentEquality.equal(original, PKDrawing(strokes: [hidden, visible])))
        var shifted = visible.transform; shifted.tx += 0.000001
        #expect(!InkContentEquality.equal(visible, copy(visible, transform: shifted)))
        let later = PKStrokePath(controlPoints: Array(visible.path),
            creationDate: visible.path.creationDate.addingTimeInterval(0.000001))
        #expect(!InkContentEquality.equal(visible, copy(visible, path: later)))
        #expect(InkRecognitionFingerprint.fingerprint(of: original)
            == InkRecognitionFingerprint.fingerprint(of: PKDrawing(strokes: [copy(visible, transform: shifted)])))
        #expect(!InkContentEquality.equal(PKDrawing(strokes: [visible, hidden]), PKDrawing(strokes: [hidden, visible])))
    }

    @Test func maskGeometryFillRuleInkColorAndSeedRemainExact() throws {
        let original = stroke()
        let winding = NativeInkMaskFixture.stroke(evenOdd: false)
        let evenOdd = NativeInkMaskFixture.stroke(evenOdd: true)
        #expect(!winding.maskedPathRanges.isEmpty && !evenOdd.maskedPathRanges.isEmpty)
        #expect(winding.maskedPathRanges != evenOdd.maskedPathRanges,
                "The inner contour must actually clip the center of the straight native spline")
        #expect(!InkContentEquality.equal(winding, evenOdd))
        #expect(InkContentEquality.key(for: winding) != InkContentEquality.key(for: evenOdd))
        let moved = try #require(original.mask?.copy() as? UIBezierPath)
        moved.apply(CGAffineTransform(translationX: 0.02, y: 0))
        let shiftedMask = copy(original, mask: moved)
        #expect(original.mask?.cgPath != shiftedMask.mask?.cgPath,
                "The native fixture must retain the actual subpixel mask geometry edit")
        #expect(!InkContentEquality.equal(original, shiftedMask))
        let noMask = PKStroke(ink: original.ink, path: original.path, transform: original.transform,
                             mask: nil, randomSeed: original.randomSeed)
        #expect(!InkContentEquality.equal(original, noMask))
        #expect(!InkContentEquality.equal(original, copy(original, seed: original.randomSeed + 1)))
        #expect(!InkContentEquality.equal(original, copy(original, ink: PKInk(.pencil, color: original.ink.color))))
        #expect(!InkContentEquality.equal(original, copy(original,
            ink: PKInk(.pen, color: UIColor(red: 0.700101, green: 0.1999, blue: 0.4001, alpha: 0.91331)))))
    }

    @Test func equivalentGrayAndRGBColorRepresentationsKeepExactComponentEquality() {
        let original = stroke()
        let gray = copy(original, ink: PKInk(.pen, color: UIColor(white: 0.5, alpha: 0.75)))
        let rgb = copy(original, ink: PKInk(.pen, color: UIColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 0.75)))
        #expect(InkContentEquality.equal(gray, rgb))
        #expect(InkContentEquality.key(for: gray) == InkContentEquality.key(for: rgb))
        let tinyChange = copy(original, ink: PKInk(.pen,
            color: UIColor(red: 0.500001, green: 0.5, blue: 0.5, alpha: 0.75)))
        #expect(!InkContentEquality.equal(gray, tinyChange))
    }

    @Test func signedZeroComponentsHaveTheSameExactContentKey() {
        let original = stroke()
        let a = copy(original, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 0, ty: 0))
        let b = copy(original, transform: CGAffineTransform(a: 1, b: -0.0, c: -0.0, d: 1, tx: -0.0, ty: -0.0))
        #expect(InkContentEquality.equal(a, b))
        #expect(InkContentEquality.key(for: a) == InkContentEquality.key(for: b))
    }

    @Test(arguments: ["location", "time", "size", "opacity", "force", "azimuth", "altitude", "secondaryScale", "threshold"])
    func everyPublicPointAttributeAffectsEquality(attribute: String) {
        let original = stroke()
        var points = Array(original.path)
        let p = points[3]
        points[3] = PKStrokePoint(
            location: attribute == "location" ? CGPoint(x: p.location.x + 0.02, y: p.location.y) : p.location,
            timeOffset: p.timeOffset + (attribute == "time" ? 0.005 : 0),
            size: attribute == "size" ? CGSize(width: p.size.width + 0.2, height: p.size.height) : p.size,
            opacity: p.opacity + (attribute == "opacity" ? 0.1 : 0),
            force: p.force + (attribute == "force" ? 0.1 : 0),
            azimuth: p.azimuth + (attribute == "azimuth" ? 0.1 : 0),
            altitude: p.altitude - (attribute == "altitude" ? 0.1 : 0),
            secondaryScale: p.secondaryScale + (attribute == "secondaryScale" ? 0.1 : 0),
            threshold: p.threshold + (attribute == "threshold" ? 0.1 : 0))
        let changed = copy(original, path: PKStrokePath(controlPoints: points, creationDate: original.path.creationDate))
        #expect(!InkContentEquality.equal(original, changed))
    }
}
#endif
