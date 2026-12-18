#if canImport(UIKit) && canImport(PencilKit)
import PencilKit
import Testing
import UIKit
@testable import NoteEngine

@MainActor @Suite struct InkStrokeOccurrencesTests {
    private func stroke(_ type: PKInk.InkType = .pen, color: UIColor = .blue, y: CGFloat = 50) -> PKStroke {
        let points: [PKStrokePoint] = [10.0, 50, 110].enumerated().map { index, x in
            PKStrokePoint(location: CGPoint(x: x, y: y), timeOffset: Double(index) * 0.1,
                size: CGSize(width: 20, height: 20), opacity: 1, force: 1, azimuth: 0, altitude: 1.2)
        }
        return PKStroke(ink: PKInk(type, color: color),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)), randomSeed: 42)
    }

    @Test func transformedTwinsAreDistinctAndExactMultiplicityIsRequired() {
        let original = stroke()
        let shifted = PKDrawing(strokes: [original]).transformed(using: CGAffineTransform(translationX: 0, y: 50)).strokes[0]
        #expect(InkStrokeOccurrences.indices(of: [original], in: [shifted, original]) == [1])
        #expect(InkStrokeOccurrences.indices(of: [original], in: [original, original]) == nil)
        #expect(InkStrokeOccurrences.indices(of: [original, original], in: [original]) == nil)
        #expect(InkStrokeOccurrences.indices(of: [original, original], in: [shifted, original, original]) == [1, 2])
        #expect(InkStrokeOccurrences.indices(of: [original, shifted], in: [shifted, original]) == [0, 1])
    }

    @Test(arguments: [false, true])
    func protectedSameDateInkKeepsItsPainterPositionIncludingNativeMaskChanges(masked: Bool) throws {
        let protected = stroke(.marker, color: .red)
        let editable = stroke()
        let erased = stroke(.pen, color: .black, y: 95)
        let mask = UIBezierPath(rect: CGRect(x: 0, y: 0, width: 80, height: 100))
        let remaining = masked ? PKStroke(ink: editable.ink, path: editable.path, transform: editable.transform,
            mask: mask, randomSeed: editable.randomSeed) : editable
        if masked {
            #expect(!remaining.maskedPathRanges.isEmpty)
            #expect(!InkContentEquality.equal(editable, remaining))
            #expect(InkContentEquality.equalIgnoringMask(editable, remaining))
        }
        let original = PKDrawing(strokes: [protected, editable, erased])
        // Native erasing also touched the protected marker; its original must return below blue.
        let result = InkEraserMerge.restoringProtected(in: original, edited: PKDrawing(strokes: [remaining])) {
            $0.ink.inkType != .marker
        }
        #expect(InkContentEquality.equal(result, PKDrawing(strokes: [protected, remaining])))
        let image = result.image(from: CGRect(x: 0, y: 0, width: 120, height: 120), scale: 1)
        let pixel = try #require(image.cgImage?.cropping(to: CGRect(x: 50, y: 50, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try #require(CGContext(data: storage.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        #expect(bytes[2] > 240 && bytes[0] < 15 && bytes[1] < 15,
                "The opaque editable blue stroke must still paint above the restored protected marker")
    }
}
#endif
