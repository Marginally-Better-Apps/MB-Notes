#if canImport(UIKit)
import CryptoKit
import Foundation
import PencilKit
import UIKit

/// Hashes public ink content rather than PencilKit's changing archive identity.
/// Subpixel quantization ignores native float conversions below OCR's render scale.
public enum InkRecognitionFingerprint {
    public static func fingerprint(of drawing: PKDrawing) -> String {
        var digest = ContentDigest()
        digest.append(Data("MBNotesRecognizedInk/5".utf8))
        let strokes = drawing.strokes.filter { !$0.maskedPathRanges.isEmpty }
        digest.integer(UInt64(strokes.count))
        for stroke in strokes {
            let type = Data(stroke.ink.inkType.rawValue.utf8)
            digest.integer(UInt64(type.count)); digest.append(type)
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            let color = stroke.ink.color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            let hasRGB = color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            digest.integer(hasRGB ? 1 : 0)
            for component in [red, green, blue, alpha] { digest.number(Double(component)) }
            let transform = stroke.transform
            for value in [transform.a, transform.b, transform.c, transform.d] { digest.number(Double(value), precision: 16_777_216) }
            digest.coordinate(transform.tx); digest.coordinate(transform.ty)
            let bounds = stroke.renderBounds
            for value in [bounds.origin.x, bounds.origin.y, bounds.size.width, bounds.size.height] { digest.coordinate(value) }
            digest.integer(UInt64(stroke.randomSeed))
            digest.integer(UInt64(stroke.path.count))
            for point in stroke.path {
                digest.coordinate(point.location.x); digest.coordinate(point.location.y)
                digest.coordinate(point.size.width); digest.coordinate(point.size.height)
                for value in [Double(point.force), Double(point.opacity), Double(point.azimuth),
                              Double(point.altitude), Double(point.secondaryScale), Double(point.threshold), point.timeOffset] { digest.number(value) }
            }
            if let mask = stroke.mask {
                digest.integer(1); digest.integer(mask.usesEvenOddFillRule ? 1 : 0)
                mask.cgPath.applyWithBlock { pointer in
                    let element = pointer.pointee
                    digest.integer(UInt64(element.type.rawValue))
                    let count: Int
                    switch element.type {
                    case .moveToPoint, .addLineToPoint: count = 1
                    case .addQuadCurveToPoint: count = 2
                    case .addCurveToPoint: count = 3
                    case .closeSubpath: count = 0
                    @unknown default: count = 0
                    }
                    for index in 0..<count {
                        digest.coordinate(element.points[index].x); digest.coordinate(element.points[index].y)
                    }
                }
                digest.integer(UInt64.max) // End the variable-length mask path.
            } else { digest.integer(0) }
        }
        return digest.finish()
    }

    private struct ContentDigest {
        private var hash = SHA256()
        private var buffer = Data()
        private static let chunkSize = 64 * 1024

        mutating func append(_ bytes: Data) {
            if bytes.count >= Self.chunkSize { flush(); hash.update(data: bytes); return }
            buffer.append(bytes)
            if buffer.count >= Self.chunkSize { flush() }
        }

        mutating func integer(_ value: UInt64) {
            var encoded = value.bigEndian
            withUnsafeBytes(of: &encoded) { buffer.append(contentsOf: $0) }
            if buffer.count >= Self.chunkSize { flush() }
        }

        mutating func coordinate(_ value: CGFloat) { number(Double(value), precision: 64) }

        mutating func number(_ value: Double, precision: Double = 4096) {
            let scaled = value * precision
            if scaled.isFinite && abs(scaled) < Double(Int64.max) {
                integer(0); integer(UInt64(bitPattern: Int64(scaled.rounded())))
            } else {
                // Public malformed/extreme values remain distinguishable without trapping.
                integer(1); integer(value.bitPattern)
            }
        }

        private mutating func flush() {
            guard !buffer.isEmpty else { return }
            hash.update(data: buffer); buffer.removeAll(keepingCapacity: true)
        }

        mutating func finish() -> String {
            flush()
            return "ink5:" + hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }
}
#endif
