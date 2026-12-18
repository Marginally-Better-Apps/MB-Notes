import PencilKit
import Testing
import UIKit

/// Compare the public stroke content; native drawing identity is not durable.
@MainActor
func expectInkContent(_ actual: PKDrawing, equals expected: PKDrawing) {
    func components(_ color: UIColor) -> [CGFloat] {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        #expect(color.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        return [red, green, blue, alpha]
    }
    #expect(actual.strokes.count == expected.strokes.count)
    for (stroke, reference) in zip(actual.strokes, expected.strokes) {
        #expect(stroke.ink.inkType == reference.ink.inkType)
        let actualRGBA = components(stroke.ink.color), expectedRGBA = components(reference.ink.color)
        for (component, other) in zip(actualRGBA, expectedRGBA) { #expect(abs(component - other) < 0.005) }
        #expect(stroke.transform == reference.transform)
        #expect(stroke.mask?.cgPath == reference.mask?.cgPath)
        #expect(stroke.mask?.usesEvenOddFillRule == reference.mask?.usesEvenOddFillRule)
        #expect(stroke.randomSeed == reference.randomSeed)
        #expect(stroke.path.creationDate == reference.path.creationDate)
        #expect(stroke.path.count == reference.path.count)
        for (point, other) in zip(stroke.path, reference.path) {
            #expect(hypot(point.location.x - other.location.x, point.location.y - other.location.y) < 0.001)
            #expect(abs(point.size.width - other.size.width) < 0.01)
            #expect(abs(point.size.height - other.size.height) < 0.01)
            #expect(abs(point.timeOffset - other.timeOffset) < 0.0001)
            #expect(abs(point.opacity - other.opacity) < 0.005)
            #expect(abs(point.force - other.force) < 0.005)
            #expect(abs(point.azimuth - other.azimuth) < 0.005)
            #expect(abs(point.altitude - other.altitude) < 0.005)
            #expect(abs(point.secondaryScale - other.secondaryScale) < 0.005)
            #expect(abs(point.threshold - other.threshold) < 0.005)
        }
    }
}
