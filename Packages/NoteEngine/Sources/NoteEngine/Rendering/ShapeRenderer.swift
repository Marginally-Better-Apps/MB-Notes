#if canImport(UIKit) && canImport(PencilKit)
import UIKit

public enum ShapeRenderer {
    public static func draw(_ shape: ShapeContent, in context: CGContext, rect: CGRect, scale: CGFloat = 1) {
        guard rect.width > 0, rect.height > 0, scale.isFinite, scale > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let requestedWidth = shape.lineWidth.isFinite ? shape.lineWidth : 2
        let width = min(max(0.5, requestedWidth) * scale, min(rect.width, rect.height) / 2)
        let pathRect = rect.insetBy(dx: width / 2, dy: width / 2)
        let path = ShapeGeometry.path(for: shape.type, in: pathRect)
        if shape.type.isClosed, let fill = shape.fillColor.flatMap(ColorSpec.hex) {
            context.addPath(path)
            context.setFillColor(fill)
            context.fillPath()
        }
        context.addPath(path)
        context.setStrokeColor(ColorSpec.hex(shape.strokeColor) ?? UIColor.black.cgColor)
        context.setLineWidth(width)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.setLineDash(phase: 0, lengths: shape.dash.lengths(lineWidth: Double(width)).map { CGFloat($0) })
        context.strokePath()
        guard !shape.label.isEmpty else { return }
        let labelSize = shape.labelSize.isFinite ? min(144, max(6, shape.labelSize)) : 17
        let text = TextContent(string: shape.label, fontSize: labelSize,
                               color: shape.labelColor, alignment: "center")
        let attributed = PageRenderer.attributedString(for: text, scale: scale)
        let inset = max(width + 2, 6 * scale)
        let labelRect = rect.insetBy(dx: inset, dy: inset)
        guard labelRect.width > 0, labelRect.height > 0 else { return }
        let height = min(labelRect.height, attributed.boundingRect(with: labelRect.size,
            options: [.usesLineFragmentOrigin], context: nil).height)
        let centered = CGRect(x: labelRect.minX, y: labelRect.midY - height / 2, width: labelRect.width, height: height)
        context.clip(to: labelRect)
        UIGraphicsPushContext(context)
        attributed.draw(with: centered, options: [.usesLineFragmentOrigin], context: nil)
        UIGraphicsPopContext()
    }

    public static func drawTape(_ tape: TapeContent, in context: CGContext, rect: CGRect) {
        guard !tape.isRevealed else { return }
        context.saveGState()
        defer { context.restoreGState() }
        // A cover is always opaque, including custom colors with an alpha channel.
        let color = ColorSpec.hex(tape.color) ?? UIColor.orange.cgColor
        context.setFillColor(color.copy(alpha: 1) ?? color)
        context.fill(rect)
    }
}
#endif
