#if canImport(UIKit)
import Foundation
import PencilKit
import UIKit

/// The spline itself crosses the inner contour; rendering width and transforms
/// cannot move the fixture away from the hole being tested.
enum NativeInkMaskFixture {
    static func stroke(evenOdd: Bool) -> PKStroke {
        let points: [PKStrokePoint] = (0...10).map { index in
            PKStrokePoint(location: CGPoint(x: 10 + CGFloat(index) * 10, y: 50),
                timeOffset: Double(index) * 0.05, size: CGSize(width: 8, height: 8),
                opacity: 1, force: 1, azimuth: 0, altitude: 1.2)
        }
        let mask = UIBezierPath(rect: CGRect(x: 0, y: 30, width: 120, height: 40))
        mask.append(UIBezierPath(rect: CGRect(x: 40, y: 40, width: 40, height: 20)))
        mask.usesEvenOddFillRule = evenOdd
        return PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)),
            transform: .identity, mask: mask, randomSeed: 4321)
    }
}
#endif
