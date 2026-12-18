import CoreGraphics
import Foundation
#if canImport(PencilKit)
import PencilKit
#endif

/// One clockwise rotation changes page geometry as a single operation. Background
/// content keeps its original coordinate space; ink and element centers rotate.
public enum PageRotation {
    public static func clockwiseTransform(size: PageSize) -> CGAffineTransform {
        CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: size.height, ty: 0)
    }

    public static func rotateClockwise(_ page: PageSpec) -> PageSpec {
        var rotated = page
        let transform = clockwiseTransform(size: page.size)
        rotated.size = PageSize(width: page.size.height, height: page.size.width)
        rotated.backgroundRotation = (page.backgroundRotation + 1) % 4
        rotated.elements = page.elements.map { element in
            var copy = element
            let center = CGPoint(x: element.frame.x + element.frame.width / 2, y: element.frame.y + element.frame.height / 2).applying(transform)
            copy.frame.x = center.x - element.frame.width / 2
            copy.frame.y = center.y - element.frame.height / 2
            copy.rotation = (element.rotation + .pi / 2).truncatingRemainder(dividingBy: 2 * .pi)
            return copy
        }
        return rotated
    }

    public static func backgroundSize(for page: PageSpec) -> PageSize {
        page.backgroundRotation % 2 == 0 ? page.size : PageSize(width: page.size.height, height: page.size.width)
    }

    public static func backgroundTransform(for page: PageSpec) -> CGAffineTransform {
        let size = backgroundSize(for: page)
        switch ((page.backgroundRotation % 4) + 4) % 4 {
        case 1: return clockwiseTransform(size: size)
        case 2: return CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: size.width, ty: size.height)
        case 3: return CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: size.width)
        default: return .identity
        }
    }

#if canImport(PencilKit)
    public static func rotateClockwise(_ drawing: PKDrawing, pageSize: PageSize) -> PKDrawing {
        drawing.transformed(using: clockwiseTransform(size: pageSize))
    }
#endif
}
