import UIKit
import XCTest

/// Measures the visible native ruler without inspecting PencilKit's private views.
/// Both screenshots must have the same completed canvas viewport and tool.
struct NativeRulerPixelEvidence {
    enum Failure: Error { case invalid(String) }
    enum Edge: String { case lower, upper }
    let points: [CGPoint]
    let edge: Edge
    let description: String

    static func measure(before: UIImage, after: UIImage, screenFrame: CGRect, region: CGRect, edge requiredEdge: Edge? = nil) throws -> Self {
        let first = try pixels(before, screenFrame: screenFrame, region: region)
        let second = try pixels(after, screenFrame: screenFrame, region: region)
        guard first.width == second.width, first.height == second.height else {
            throw Failure.invalid("Native ruler screenshots must have identical geometry")
        }
        var changed: [CGPoint] = []
        for y in 0..<first.height {
            for x in 0..<first.width {
                let index = (y * first.width + x) * 4
                let difference = (0..<3).reduce(0) { $0 + abs(Int(first.bytes[index + $1]) - Int(second.bytes[index + $1])) }
                if difference > 24 { changed.append(CGPoint(x: region.minX + CGFloat(x) + 0.5, y: region.minY + CGFloat(y) + 0.5)) }
            }
        }
        guard changed.count > 150, Double(changed.count) < Double(first.width * first.height) * 0.4 else {
            throw Failure.invalid("Expected one visible ruler band, got \(changed.count) changed canvas pixels")
        }
        let center = CGPoint(x: changed.reduce(0) { $0 + $1.x } / CGFloat(changed.count),
                             y: changed.reduce(0) { $0 + $1.y } / CGFloat(changed.count))
        var xx: CGFloat = 0, yy: CGFloat = 0, xy: CGFloat = 0
        for point in changed {
            let x = point.x - center.x, y = point.y - center.y
            xx += x * x; yy += y * y; xy += x * y
        }
        let initialAngle = 0.5 * atan2(2 * xy, xx - yy)
        var angle = initialAngle
        var axis = CGPoint(x: cos(angle), y: sin(angle))
        var normal = CGPoint(x: -axis.y, y: axis.x)
        func project(_ point: CGPoint, onto direction: CGPoint) -> CGFloat {
            (point.x - center.x) * direction.x + (point.y - center.y) * direction.y
        }
        func quantile(_ values: [CGFloat], _ fraction: CGFloat) -> CGFloat {
            values[Int(CGFloat(values.count - 1) * fraction)]
        }
        func sections(for axis: CGPoint, normal: CGPoint, along: [CGFloat]) -> [CrossSection] {
            let low = quantile(along, 0.05), high = quantile(along, 0.95)
            let projected = changed.map { (along: project($0, onto: axis), across: project($0, onto: normal)) }
            return (0..<5).compactMap { index in
                let position = low + (high - low) * (0.25 + CGFloat(index) * 0.125)
                var lower = CGFloat.greatestFiniteMagnitude, upper = -CGFloat.greatestFiniteMagnitude
                for point in projected where abs(point.along - position) <= 2 {
                    lower = min(lower, point.across); upper = max(upper, point.across)
                }
                guard lower.isFinite, upper.isFinite, lower < upper else { return nil }
                let endpoints = [lower, upper].map { edge in
                    CGPoint(x: center.x + axis.x * position + normal.x * edge,
                            y: center.y + axis.y * position + normal.y * edge)
                }
                // Clipped sections cannot establish both physical ruler edges.
                guard endpoints.allSatisfy({ region.insetBy(dx: 4, dy: 4).contains($0) }) else { return nil }
                return CrossSection(along: position, lower: lower, upper: upper)
            }
        }
        func checkedSections(_ samples: [CrossSection]) throws -> [CrossSection] {
            guard samples.count >= 3 else {
                throw Failure.invalid("Need at least three unclipped ruler cross-sections in region \(region); got \(samples.count)")
            }
            let widths = samples.map { $0.upper - $0.lower }.sorted()
            let medianWidth = quantile(widths, 0.5)
            // Two screen points allow raster rounding at both visible edges,
            // matching the unchanged same-edge tolerance in the paired test.
            guard medianWidth > 8, widths.allSatisfy({ abs($0 - medianWidth) <= 2 }) else {
                throw Failure.invalid("Ruler cross-sections must have parallel visible edges: \(samples)")
            }
            return samples
        }
        var along = changed.map { project($0, onto: axis) }.sorted()
        let initialSections = try checkedSections(sections(for: axis, normal: normal, along: along))
        let meanAlong = initialSections.reduce(0) { $0 + $1.along } / CGFloat(initialSections.count)
        let meanAcross = initialSections.reduce(0) { $0 + $1.midpoint } / CGFloat(initialSections.count)
        let denominator = initialSections.reduce(CGFloat.zero) { total, section in
            let delta = section.along - meanAlong
            return total + delta * delta
        }
        guard denominator > 0 else { throw Failure.invalid("Ruler cross-sections must span a visible straight edge") }
        let slope = initialSections.reduce(0) { $0 + ($1.along - meanAlong) * ($1.midpoint - meanAcross) } / denominator
        let correction = atan(slope)
        // A 3:1 long band supplies the same bound on its initial axis error.
        guard correction.isFinite, abs(correction) < atan(CGFloat(1) / 3), initialSections.allSatisfy({
            abs($0.midpoint - (meanAcross + slope * ($0.along - meanAlong))) <= 2
        }) else {
            throw Failure.invalid("Observed ruler sections must follow one straight axis: \(initialSections)")
        }
        // Cropping a diagonal strip biases covariance. Refine the initial PCA
        // axis once from the actual edge midpoints, then measure both edges again.
        angle += correction
        axis = CGPoint(x: cos(angle), y: sin(angle))
        normal = CGPoint(x: -axis.y, y: axis.x)
        along = changed.map { project($0, onto: axis) }.sorted()
        let measuredSections = try checkedSections(sections(for: axis, normal: normal, along: along))
        let lowerEdges = measuredSections.map(\.lower).sorted(), upperEdges = measuredSections.map(\.upper).sorted()
        let lowerEdge = quantile(lowerEdges, 0.5), upperEdge = quantile(upperEdges, 0.5)
        guard lowerEdges.allSatisfy({ abs($0 - lowerEdge) <= 2 }), upperEdges.allSatisfy({ abs($0 - upperEdge) <= 2 }) else {
            throw Failure.invalid("Refined ruler edges must agree across the visible band: \(measuredSections)")
        }
        let bandWidth = upperEdge - lowerEdge
        let length = quantile(along, 0.95) - quantile(along, 0.05)
        // Scale the width limit with the actual viewport's normal projection.
        // A visible ruler must remain a long strip and occupy less than one third
        // of the available span across its axis on any device or orientation.
        let normalViewportSpan = abs(normal.x) * region.width + abs(normal.y) * region.height
        guard bandWidth > 8, bandWidth * 3 < normalViewportSpan, length > bandWidth * 3 else {
            throw Failure.invalid("Changed pixels must form a long ruler band: length \(length), width \(bandWidth), normal viewport span \(normalViewportSpan), region \(region)")
        }
        var candidates: [(edge: Edge, points: [CGPoint])] = []
        for (side, edge, sign) in [(Edge.lower, lowerEdge, CGFloat(-1)), (Edge.upper, upperEdge, CGFloat(1))] {
            if let requiredEdge, side != requiredEdge { continue }
            // Stay outside the visible band. The deliberately curved input stays
            // between 3 and 11 screen points from its measured edge.
            let anchor = CGPoint(x: center.x + normal.x * (edge + sign * 7),
                                 y: center.y + normal.y * (edge + sign * 7))
            guard let limits = segmentLimits(anchor: anchor, axis: axis, rect: region.insetBy(dx: 14, dy: 14)) else { continue }
            let low = max(limits.lowerBound, quantile(along, 0.05)) + 12
            let high = min(limits.upperBound, quantile(along, 0.95)) - 12
            guard high - low > 80 else { continue }
            let middle = (low + high) / 2, halfLength = min(high - low, 280) * 0.4
            let offsets: [CGFloat] = [0, 4, -4, 4, 0]
            let points = offsets.enumerated().map { index, offset in
                let distance = middle - halfLength + 2 * halfLength * CGFloat(index) / 4
                return CGPoint(x: anchor.x + axis.x * distance + normal.x * offset,
                               y: anchor.y + axis.y * distance + normal.y * offset)
            }
            if points.allSatisfy({ region.insetBy(dx: 8, dy: 8).contains($0) }) { candidates.append((side, points)) }
        }
        guard let selected = candidates.max(by: { distance($0.points.first!, $0.points.last!) < distance($1.points.first!, $1.points.last!) }) else {
            throw Failure.invalid("The observed ruler must have a reachable edge wholly inside the actual paper")
        }
        return Self(points: selected.points, edge: selected.edge,
                    description: "Native ruler: \(selected.edge.rawValue) edge, PCA \(initialAngle * 180 / .pi)° → measured \(angle * 180 / .pi)°, center \(center), normal \(normal), edges \(lowerEdge)...\(upperEdge), band \(bandWidth) pt, length \(length) pt, normal viewport span \(normalViewportSpan) pt, region \(region), sections \(measuredSections), \(changed.count) changed pixels; actual input \(selected.points)")
    }

    static func maximumDeviation(of stroke: DrawingEvidence.Stroke) throws -> Double {
        let path = try XCTUnwrap(stroke.path)
        XCTAssertEqual(path.count, stroke.pointCount)
        XCTAssertGreaterThanOrEqual(path.count, 2)
        let first = try XCTUnwrap(path.first), last = try XCTUnwrap(path.last)
        let dx = last.x - first.x, dy = last.y - first.y
        let length = hypot(dx, dy)
        XCTAssertGreaterThan(length, 30)
        return path.map { abs(dx * ($0.y - first.y) - dy * ($0.x - first.x)) / max(length, 0.001) }.max() ?? 0
    }

    private struct CrossSection {
        let along: CGFloat
        let lower: CGFloat
        let upper: CGFloat
        var midpoint: CGFloat { (lower + upper) / 2 }
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }

    private static func segmentLimits(anchor: CGPoint, axis: CGPoint, rect: CGRect) -> ClosedRange<CGFloat>? {
        var low = -CGFloat.greatestFiniteMagnitude, high = CGFloat.greatestFiniteMagnitude
        for (origin, direction, minimum, maximum) in [(anchor.x, axis.x, rect.minX, rect.maxX), (anchor.y, axis.y, rect.minY, rect.maxY)] {
            if abs(direction) < 0.0001 {
                if origin < minimum || origin > maximum { return nil }
            } else {
                let a = (minimum - origin) / direction, b = (maximum - origin) / direction
                low = max(low, min(a, b)); high = min(high, max(a, b))
            }
        }
        return low < high ? low...high : nil
    }

    private static func pixels(_ image: UIImage, screenFrame: CGRect, region: CGRect) throws -> (bytes: [UInt8], width: Int, height: Int) {
        guard let source = image.cgImage, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB), screenFrame.contains(region) else {
            throw Failure.invalid("Read actual native screenshot pixels within the visible canvas")
        }
        let scaleX = CGFloat(source.width) / screenFrame.width, scaleY = CGFloat(source.height) / screenFrame.height
        let cropRect = CGRect(x: (region.minX - screenFrame.minX) * scaleX, y: (region.minY - screenFrame.minY) * scaleY,
                              width: region.width * scaleX, height: region.height * scaleY)
        guard let crop = source.cropping(to: cropRect) else { throw Failure.invalid("Crop the actual visible canvas") }
        let width = Int(region.width), height = Int(region.height)
        guard width > 30, height > 30 else { throw Failure.invalid("The visible paper must have room for the ruler gesture") }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = bytes.withUnsafeMutableBytes { storage -> Bool in
            guard let context = CGContext(data: storage.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height)); return true
        }
        guard rendered else { throw Failure.invalid("Decode actual native screenshot pixels") }
        return (bytes, width, height)
    }
}
