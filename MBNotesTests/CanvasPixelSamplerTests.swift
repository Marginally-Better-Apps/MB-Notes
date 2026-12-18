import UIKit
import XCTest
@testable import MBNotes

final class CanvasPixelSamplerTests: XCTestCase {
    func testActualQuadrantPixelsRespectPointCoordinatesAndImageScale() {
        let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40), format: format).image { c in
            UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
            UIColor.green.setFill(); c.fill(CGRect(x: 20, y: 0, width: 20, height: 20))
            UIColor.blue.setFill(); c.fill(CGRect(x: 0, y: 20, width: 20, height: 20))
            UIColor.yellow.setFill(); c.fill(CGRect(x: 20, y: 20, width: 20, height: 20))
        }
        XCTAssertEqual(CanvasPixelSampler.hex(in: image, at: CGPoint(x: 10, y: 10)), "#FF0000")
        XCTAssertEqual(CanvasPixelSampler.hex(in: image, at: CGPoint(x: 30, y: 10)), "#00FF00")
        XCTAssertEqual(CanvasPixelSampler.hex(in: image, at: CGPoint(x: 10, y: 30)), "#0000FF")
        XCTAssertEqual(CanvasPixelSampler.hex(in: image, at: CGPoint(x: 30, y: 30)), "#FFFF00")
    }

    func testInvalidAndTransparentSamplesHaveNoInventedColor() {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in }
        for point in [CGPoint(x: -1, y: 2), CGPoint(x: 10, y: 2), CGPoint(x: 2, y: 10),
                      CGPoint(x: CGFloat.infinity, y: 2), CGPoint(x: 2, y: 2)] {
            XCTAssertNil(CanvasPixelSampler.hex(in: image, at: point))
        }
    }
}
