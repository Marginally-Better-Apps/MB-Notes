#if canImport(UIKit)
import Foundation
import PencilKit
import Testing
import UIKit
@testable import NoteEngine

@MainActor @Suite struct InkRecognitionFingerprintTests {
    private func drawing(type: PKInk.InkType = .pen) -> PKDrawing {
        let points: [PKStrokePoint] = (0..<9).map { index in
            PKStrokePoint(location: CGPoint(x: 30.0077 + CGFloat(index) * 7.1234, y: 42.0081 + CGFloat(index % 3) * 3.3719),
                timeOffset: Double(index) * 0.02133, size: CGSize(width: 3.0081, height: 4.0077),
                opacity: 0.71331, force: 0.5001, azimuth: 0.33117, altitude: 1.27113)
        }
        let color = UIColor(red: 0.7001, green: 0.1999, blue: 0.4001, alpha: 0.91331)
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000))
        let mask = UIBezierPath()
        mask.move(to: CGPoint(x: 20.0077, y: 30.0081))
        mask.addLine(to: CGPoint(x: 110.0077, y: 30.0081))
        mask.addQuadCurve(to: CGPoint(x: 110.0077, y: 85.0081), controlPoint: CGPoint(x: 125.0099, y: 55.0011))
        mask.addLine(to: CGPoint(x: 20.0077, y: 85.0081)); mask.close()
        mask.usesEvenOddFillRule = true
        let transform = CGAffineTransform(a: 0.9182731, b: 0.1234567, c: -0.1234567, d: 0.9182731,
                                          tx: 12.0077, ty: 18.0081)
        return PKDrawing(strokes: [PKStroke(ink: PKInk(type, color: color), path: path,
                                           transform: transform, mask: mask, randomSeed: 4321)])
    }

    @Test func nativeDrawingIdentityAndRepeatedDecodingDoNotInvalidateUnchangedInk() throws {
        let original = drawing()
        let expected = InkRecognitionFingerprint.fingerprint(of: original)
        #expect(expected.hasPrefix("ink5:"))
        #expect(InkRecognitionFingerprint.fingerprint(of: PKDrawing(strokes: original.strokes)) == expected)
        var saved = original
        for _ in 0..<3 {
            saved = try PKDrawing(data: saved.dataRepresentation())
            #expect(InkRecognitionFingerprint.fingerprint(of: saved) == expected)
        }
        #expect(InkRecognitionFingerprint.fingerprint(of: PKDrawing()) == InkRecognitionFingerprint.fingerprint(of: PKDrawing()))
    }

    @Test(arguments: ["fountainPen", "monoline", "pen", "pencil", "marker"])
    func integrityArchiveSavesRetainVisibleInkFingerprint(typeName: String) throws {
        let types: [String: PKInk.InkType] = ["fountainPen": .fountainPen, "monoline": .monoline,
                                            "pen": .pen, "pencil": .pencil, "marker": .marker]
        var saved = drawing(type: try #require(types[typeName]))
        let expected = InkRecognitionFingerprint.fingerprint(of: saved)
        for _ in 0..<3 {
            saved = try InkDrawingArchive.drawing(from: InkDrawingArchive.data(for: saved))
            #expect(InkRecognitionFingerprint.fingerprint(of: saved) == expected)
        }
    }

    @Test func meaningfulLocationColorWidthMaskAndOrderEditsChangeRecognitionFingerprint() throws {
        let original = drawing(), baseline = InkRecognitionFingerprint.fingerprint(of: drawing())
        let source = try #require(original.strokes.first)
        let moved = original.transformed(using: CGAffineTransform(translationX: 1, y: 0))
        let colored = InkEditing.recoloring(original, indices: [0], colorHex: "#00AA33")
        let erased = InkEditing.clearing(original, in: CGRect(x: 40, y: 45, width: 25, height: 25))
        let thickerPoints = source.path.map { point in
            PKStrokePoint(location: point.location, timeOffset: point.timeOffset,
                size: CGSize(width: point.size.width + 1, height: point.size.height + 1),
                opacity: point.opacity, force: point.force, azimuth: point.azimuth, altitude: point.altitude)
        }
        let thicker = PKDrawing(strokes: [InkEditing.copy(source,
            path: PKStrokePath(controlPoints: thickerPoints, creationDate: source.path.creationDate))])
        let smallerMask = UIBezierPath(rect: CGRect(x: 20, y: 30, width: 40, height: 55))
        let masked = PKDrawing(strokes: [PKStroke(ink: source.ink, path: source.path, transform: source.transform,
                                                 mask: smallerMask, randomSeed: source.randomSeed)])
        #expect(masked.strokes[0].maskedPathRanges != source.maskedPathRanges,
                "The mask fixture must actually change the visible native stroke ranges")
        #expect(!InkContentEquality.equal(erased, original), "The clear fixture must actually remove ink")
        let cases: [(String, PKDrawing)] = [("moved", moved), ("colored", colored), ("erased", erased),
                                           ("thicker", thicker), ("smaller mask", masked), ("empty", PKDrawing())]
        for (name, changed) in cases {
            #expect(InkRecognitionFingerprint.fingerprint(of: changed) != baseline,
                    "Actual native edit must invalidate recognition: \(name)")
        }
        let second = try #require(colored.strokes.first)
        let forward = PKDrawing(strokes: [source, second]), reverse = PKDrawing(strokes: [second, source])
        #expect(InkRecognitionFingerprint.fingerprint(of: forward) != InkRecognitionFingerprint.fingerprint(of: reverse))
    }


    @Test func maskFillRuleUsesTheActualPublicNativeMaskRatherThanItsInputWrapper() throws {
        let winding = NativeInkMaskFixture.stroke(evenOdd: false)
        let evenOdd = NativeInkMaskFixture.stroke(evenOdd: true)
        let a = InkRecognitionFingerprint.fingerprint(of: PKDrawing(strokes: [winding]))
        let b = InkRecognitionFingerprint.fingerprint(of: PKDrawing(strokes: [evenOdd]))
        let actualWinding = try #require(winding.mask), actualEvenOdd = try #require(evenOdd.mask)
        #expect(actualWinding.cgPath != actualEvenOdd.cgPath
                || actualWinding.usesEvenOddFillRule != actualEvenOdd.usesEvenOddFillRule,
                "Native normalization may bake the input fill rule into mask geometry")
        #expect(!winding.maskedPathRanges.isEmpty && !evenOdd.maskedPathRanges.isEmpty,
                "Both masks must retain the real spline outside the inner contour")
        #expect(winding.maskedPathRanges != evenOdd.maskedPathRanges,
                "The inner contour must actually remove visible native ink under the even-odd input rule")
        #expect(!InkContentEquality.equal(winding, evenOdd))
        #expect(a != b, "Recognized content must include actual normalized mask geometry and any retained public fill rule")
        let rect = CGRect(x: 0, y: 0, width: 150, height: 150)
        let pixelsA = try #require(PKDrawing(strokes: [winding]).image(from: rect, scale: 1).cgImage?.dataProvider?.data)
        let pixelsB = try #require(PKDrawing(strokes: [evenOdd]).image(from: rect, scale: 1).cgImage?.dataProvider?.data)
        #expect((pixelsA as Data) != (pixelsB as Data), "The fixture must produce a real changed handwriting image")
    }

    @Test func FineTransformEditsAtLargePathCoordinatesRemainDetectable() {
        let point = PKStrokePoint(location: CGPoint(x: 100_000, y: 100_000), timeOffset: 0,
                                  size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        let end = PKStrokePoint(location: CGPoint(x: 100_030, y: 100_030), timeOffset: 0.1,
                                size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: 1)
        let source = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: [point, end], creationDate: Date()))
        let changed = InkEditing.copy(source, transform: CGAffineTransform(scaleX: 1.00001, y: 1))
        #expect(InkRecognitionFingerprint.fingerprint(of: PKDrawing(strokes: [source]))
                != InkRecognitionFingerprint.fingerprint(of: PKDrawing(strokes: [changed])))
    }
}
#endif
