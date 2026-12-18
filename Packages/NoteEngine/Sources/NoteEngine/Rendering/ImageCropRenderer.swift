#if canImport(UIKit)
import UIKit

public enum ImageCropRenderer {
    public static func draw(_ image: UIImage, crop: ImageCropContent, in context: CGContext, rect: CGRect) {
        guard image.size.width > 0, image.size.height > 0, rect.width > 0, rect.height > 0 else { return }
        let source = crop.normalizedRect
        let cropSize = CGSize(width: source.width * image.size.width, height: source.height * image.size.height)
        let scale = min(rect.width / cropSize.width, rect.height / cropSize.height)
        let output = CGRect(x: rect.midX - cropSize.width * scale / 2, y: rect.midY - cropSize.height * scale / 2,
                            width: cropSize.width * scale, height: cropSize.height * scale)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: output)
        if crop.hasValidPolygon {
            let path = CGMutablePath()
            for (index, point) in crop.normalizedPolygon.enumerated() {
                let local = CGPoint(x: output.minX + (point.x - source.x) / source.width * output.width,
                                    y: output.minY + (point.y - source.y) / source.height * output.height)
                if index == 0 { path.move(to: local) } else { path.addLine(to: local) }
            }
            path.closeSubpath()
            context.addPath(path)
            context.clip()
        }
        let originalRect = CGRect(x: output.minX - source.x * image.size.width * scale,
                                  y: output.minY - source.y * image.size.height * scale,
                                  width: image.size.width * scale, height: image.size.height * scale)
        UIGraphicsPushContext(context)
        image.draw(in: originalRect)
        UIGraphicsPopContext()
    }
}
#endif
