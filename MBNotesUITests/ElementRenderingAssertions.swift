import XCTest
import UIKit

extension UIInteractionTestCase {
    /// Check actual rendered pixels, not just an accessible but unresolved image object.
    func expectRenderedColors(_ colors: [(CGPoint, [UInt8])], in element: XCUIElement,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertTrue(interactionWindow(in: XCUIApplication()).frame.contains(element.frame),
                      "Rendered content must be visible within the actual window", file: file, line: line)
        guard let image = element.screenshot().image.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            XCTFail("Rendered element must have a readable screenshot", file: file, line: line); return
        }
        for (point, expected) in colors {
            let rect = CGRect(x: floor(point.x * CGFloat(image.width)), y: floor(point.y * CGFloat(image.height)), width: 1, height: 1)
            guard let pixel = image.cropping(to: rect) else {
                XCTFail("Expected color sample must lie in the rendered element", file: file, line: line); return
            }
            var bytes = [UInt8](repeating: 0, count: 4)
            let rendered = bytes.withUnsafeMutableBytes { storage -> Bool in
                guard let context = CGContext(data: storage.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                    bytesPerRow: 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
                context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1)); return true
            }
            XCTAssertTrue(rendered, file: file, line: line)
            XCTAssertEqual(bytes[3], 255, "Native screenshot must contain visible content", file: file, line: line)
            for channel in 0..<3 {
                XCTAssertLessThanOrEqual(abs(Int(bytes[channel]) - Int(expected[channel])), 4,
                    "Actual rendered color at \(point), channel \(channel)", file: file, line: line)
            }
        }
    }

    func expectFourColorImage(in element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        expectRenderedColors([(CGPoint(x: 0.25, y: 0.25), [255, 0, 0]),
            (CGPoint(x: 0.75, y: 0.25), [0, 255, 0]),
            (CGPoint(x: 0.25, y: 0.75), [0, 0, 255]),
            (CGPoint(x: 0.75, y: 0.75), [255, 255, 0])], in: element, file: file, line: line)
    }
}
