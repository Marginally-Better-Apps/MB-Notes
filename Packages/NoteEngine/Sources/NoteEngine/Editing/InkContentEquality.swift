import Foundation
import PencilKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Exact public ink content, independent of a PKDrawing's changing native identity.
/// Selection indices require every stroke, including fully masked ink, in order.
public enum InkContentEquality {
    /// An in-process exact-content hash. Hash matches still require `equal` verification.
    public struct Key: Hashable {
        fileprivate let digest: Int
    }

    public static func key(for stroke: PKStroke) -> Key {
        key(for: stroke, includingMask: true)
    }

    /// Native bitmap erasing changes a mask while retaining the stroke's paint slot.
    public static func keyIgnoringMask(for stroke: PKStroke) -> Key {
        key(for: stroke, includingMask: false)
    }

    private static func key(for stroke: PKStroke, includingMask: Bool) -> Key {
        var hash = Hasher()
        hash.combine(stroke.ink.inkType.rawValue)
        hashColor(stroke.ink.color, into: &hash)
        let t = stroke.transform
        for value in [t.a, t.b, t.c, t.d, t.tx, t.ty] { hash.combine(value) }
        hash.combine(stroke.randomSeed)
        hash.combine(stroke.path.creationDate.timeIntervalSinceReferenceDate)
        hash.combine(stroke.path.count)
        if includingMask, let mask = stroke.mask {
            hash.combine(true)
            #if canImport(UIKit)
            hash.combine(mask.usesEvenOddFillRule)
            #else
            hash.combine(mask.windingRule.rawValue)
            #endif
            mask.cgPath.applyWithBlock { element in
                let e = element.pointee
                hash.combine(e.type.rawValue)
                let count: Int
                switch e.type {
                case .moveToPoint, .addLineToPoint: count = 1
                case .addQuadCurveToPoint: count = 2
                case .addCurveToPoint: count = 3
                case .closeSubpath: count = 0
                @unknown default: count = 0
                }
                for index in 0..<count {
                    hash.combine(e.points[index].x); hash.combine(e.points[index].y)
                }
            }
        } else { hash.combine(false) }
        for p in stroke.path {
            for value in [p.location.x, p.location.y, p.size.width, p.size.height, p.opacity,
                          p.force, p.azimuth, p.altitude, p.secondaryScale, p.threshold] { hash.combine(value) }
            hash.combine(p.timeOffset)
        }
        return Key(digest: hash.finalize())
    }
    public static func equal(_ lhs: PKDrawing, _ rhs: PKDrawing) -> Bool {
        let a = lhs.strokes, b = rhs.strokes
        return a.count == b.count && zip(a, b).allSatisfy { equal($0.0, $0.1) }
    }

    public static func equal(_ lhs: PKStroke, _ rhs: PKStroke) -> Bool {
        equal(lhs, rhs, includingMask: true)
    }

    /// Only for locating the original paint slot after native mask erasing.
    public static func equalIgnoringMask(_ lhs: PKStroke, _ rhs: PKStroke) -> Bool {
        equal(lhs, rhs, includingMask: false)
    }

    private static func equal(_ lhs: PKStroke, _ rhs: PKStroke, includingMask: Bool) -> Bool {
        guard lhs.ink.inkType == rhs.ink.inkType,
              equalColors(lhs.ink.color, rhs.ink.color),
              lhs.transform == rhs.transform,
              lhs.randomSeed == rhs.randomSeed,
              lhs.path.creationDate == rhs.path.creationDate,
              lhs.path.count == rhs.path.count else { return false }
        if includingMask {
            switch (lhs.mask, rhs.mask) {
            case (nil, nil): break
            case let (a?, b?):
                guard a.cgPath == b.cgPath else { return false }
                #if canImport(UIKit)
                guard a.usesEvenOddFillRule == b.usesEvenOddFillRule else { return false }
                #else
                guard a.windingRule == b.windingRule else { return false }
                #endif
            default: return false
            }
        }
        return zip(lhs.path, rhs.path).allSatisfy { a, b in
            a.location == b.location && a.timeOffset == b.timeOffset && a.size == b.size
                && a.opacity == b.opacity && a.force == b.force && a.azimuth == b.azimuth
                && a.altitude == b.altitude && a.secondaryScale == b.secondaryScale && a.threshold == b.threshold
        }
    }

    #if canImport(UIKit)
    private static func equalColors(_ lhs: UIColor, _ rhs: UIColor) -> Bool {
        var lr: CGFloat = 0, lg: CGFloat = 0, lb: CGFloat = 0, la: CGFloat = 0
        var rr: CGFloat = 0, rg: CGFloat = 0, rb: CGFloat = 0, ra: CGFloat = 0
        let leftRGB = lhs.getRed(&lr, green: &lg, blue: &lb, alpha: &la)
        let rightRGB = rhs.getRed(&rr, green: &rg, blue: &rb, alpha: &ra)
        guard leftRGB == rightRGB else { return false }
        guard leftRGB else { return lhs.isEqual(rhs) }
        return lr == rr && lg == rg && lb == rb && la == ra
    }

    private static func hashColor(_ color: UIColor, into hash: inout Hasher) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        let rgb = color.getRed(&r, green: &g, blue: &b, alpha: &a)
        hash.combine(rgb)
        if rgb { for component in [r, g, b, a] { hash.combine(component) } }
        else { hash.combine(color.hash) }
    }
    #else
    private static func equalColors(_ lhs: NSColor, _ rhs: NSColor) -> Bool {
        let left = lhs.usingColorSpace(.extendedSRGB), right = rhs.usingColorSpace(.extendedSRGB)
        guard (left != nil) == (right != nil) else { return false }
        guard let a = left, let b = right else { return lhs.isEqual(rhs) }
        return a.redComponent == b.redComponent && a.greenComponent == b.greenComponent
            && a.blueComponent == b.blueComponent && a.alphaComponent == b.alphaComponent
    }

    private static func hashColor(_ color: NSColor, into hash: inout Hasher) {
        if let rgb = color.usingColorSpace(.extendedSRGB) {
            hash.combine(true)
            for component in [rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent] { hash.combine(component) }
        } else { hash.combine(false); hash.combine(color.hash) }
    }
    #endif
}
