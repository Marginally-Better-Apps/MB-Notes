import CoreGraphics
import Foundation

/// Shared path construction keeps canvas, thumbnails and PDF exports identical.
public enum ShapeGeometry {
    public static func path(for shape: ShapeType, in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        guard rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite,
              rect.size.width > 0, rect.size.height > 0 else { return path }
        switch shape {
        case .rectangle: path.addRect(rect)
        case .ellipse: path.addEllipse(in: rect)
        case .line, .arrow:
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            if shape == .arrow {
                let head = min(rect.width * 0.25, rect.height * 0.5)
                path.move(to: CGPoint(x: rect.maxX - head, y: rect.midY - head))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX - head, y: rect.midY + head))
            }
        case .triangle:
            polygon([CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.maxY),
                     CGPoint(x: rect.minX, y: rect.maxY)], into: path)
        case .diamond:
            polygon([CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.midY),
                     CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.midY)], into: path)
        case .star:
            let points = (0..<10).map { index -> CGPoint in
                let angle = CGFloat(index) * .pi / 5 - .pi / 2
                let radius: CGFloat = index.isMultiple(of: 2) ? 1 : 0.42
                return CGPoint(x: rect.midX + cos(angle) * rect.width * 0.5 * radius,
                               y: rect.midY + sin(angle) * rect.height * 0.5 * radius)
            }
            polygon(points, into: path)
        }
        return path
    }

    /// The attached point follows the target's frame and rotation, in page coordinates.
    public static func attachmentPoint(_ attachment: ShapeAttachment, elements: [PageElement]) -> CGPoint? {
        guard let target = elements.first(where: { $0.id == attachment.elementID }),
              target.frame.width.isFinite, target.frame.height.isFinite,
              target.frame.x.isFinite, target.frame.y.isFinite, target.rotation.isFinite,
              attachment.x.isFinite, attachment.y.isFinite else { return nil }
        let center = CGPoint(x: target.frame.x + target.frame.width / 2, y: target.frame.y + target.frame.height / 2)
        let x = (min(1, max(0, attachment.x)) - 0.5) * target.frame.width
        let y = (min(1, max(0, attachment.y)) - 0.5) * target.frame.height
        let point = CGPoint(x: center.x + x * cos(target.rotation) - y * sin(target.rotation),
                            y: center.y + x * sin(target.rotation) + y * cos(target.rotation))
        return point.x.isFinite && point.y.isFinite ? point : nil
    }

    /// Recompute attached line/arrow geometry from one immutable target snapshot.
    /// Missing targets detach that endpoint while preserving its last visible location.
    public static func resolvingConnections(in elements: [PageElement]) -> [PageElement] {
        elements.map { element in
            guard var shape = element.shape, !shape.type.isClosed,
                  shape.startAttachment != nil || shape.endAttachment != nil,
                  element.frame.x.isFinite, element.frame.y.isFinite,
                  element.frame.width.isFinite, element.frame.height.isFinite,
                  element.rotation.isFinite else { return element }
            var result = element
            let center = CGPoint(x: element.frame.x + element.frame.width / 2, y: element.frame.y + element.frame.height / 2)
            let lineWidth = shape.lineWidth.isFinite ? max(0.5, shape.lineWidth) : 2
            let padding = min(lineWidth, min(element.frame.width, element.frame.height) / 2) / 2
            let halfLength = max(0, element.frame.width / 2 - padding)
            let axis = CGPoint(x: cos(element.rotation), y: sin(element.rotation))
            var start = CGPoint(x: center.x - axis.x * halfLength, y: center.y - axis.y * halfLength)
            var end = CGPoint(x: center.x + axis.x * halfLength, y: center.y + axis.y * halfLength)
            if let attachment = shape.startAttachment {
                if attachment.elementID != element.id, let point = attachmentPoint(attachment, elements: elements) { start = point }
                else { shape.startAttachment = nil }
            }
            if let attachment = shape.endAttachment {
                if attachment.elementID != element.id, let point = attachmentPoint(attachment, elements: elements) { end = point }
                else { shape.endAttachment = nil }
            }
            let length = hypot(end.x - start.x, end.y - start.y)
            let width = max(0.001, length) + lineWidth
            let height = max(24, lineWidth * 8)
            guard length.isFinite, width.isFinite, height.isFinite else { return element }
            result.frame = Rect(x: (start.x + end.x - width) / 2, y: (start.y + end.y - height) / 2, width: width, height: height)
            result.rotation = length > 0.001 ? atan2(end.y - start.y, end.x - start.x) : element.rotation
            result.shape = shape
            return result
        }
    }

    private static func polygon(_ points: [CGPoint], into path: CGMutablePath) {
        guard let first = points.first else { return }
        path.move(to: first)
        points.dropFirst().forEach { path.addLine(to: $0) }
        path.closeSubpath()
    }
}
