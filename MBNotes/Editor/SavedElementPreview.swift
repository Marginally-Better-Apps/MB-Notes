import NoteEngine
import PencilKit
import UIKit

@MainActor
enum SavedElementPreview {
    static func image(for clipboard: CanvasSelectionClipboard, maxSize: CGSize = CGSize(width: 320, height: 240)) -> UIImage? {
        guard let ink = try? InkDrawingArchive.drawing(from: clipboard.ink) else { return nil }
        var bounds = ink.bounds
        for element in clipboard.elements {
            let rect = CGRect(x: element.frame.x, y: element.frame.y, width: element.frame.width, height: element.frame.height)
            let rotation = CGAffineTransform(translationX: rect.midX, y: rect.midY)
                .rotated(by: element.rotation).translatedBy(x: -rect.midX, y: -rect.midY)
            bounds = bounds.union(rect.applying(rotation))
        }
        guard !bounds.isNull, bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return nil }
        bounds = bounds.insetBy(dx: -8, dy: -8)
        guard maxSize.width.isFinite, maxSize.height.isFinite, maxSize.width > 0, maxSize.height > 0 else { return nil }
        let scale = min(maxSize.width / bounds.width, maxSize.height / bounds.height)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { output in
            UIColor.white.setFill(); output.fill(CGRect(origin: .zero, size: size))
            let context = output.cgContext
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -bounds.minX, y: -bounds.minY)
            for element in clipboard.elements where element.kind != .tape { draw(element, clipboard: clipboard, in: context) }
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                ink.image(from: bounds, scale: scale * 2).draw(in: bounds)
            }
            for element in clipboard.elements where element.kind == .tape { draw(element, clipboard: clipboard, in: context) }
        }
    }

    private static func draw(_ element: PageElement, clipboard: CanvasSelectionClipboard, in context: CGContext) {
        let rect = CGRect(x: element.frame.x, y: element.frame.y, width: element.frame.width, height: element.frame.height)
        context.saveGState(); defer { context.restoreGState() }
        context.translateBy(x: rect.midX, y: rect.midY)
        context.rotate(by: element.rotation)
        context.translateBy(x: -rect.midX, y: -rect.midY)
        switch element.kind {
        case .text:
            if let text = element.text { PageRenderer.attributedString(for: text).draw(with: rect, options: [.usesLineFragmentOrigin], context: nil) }
        case .shape:
            if let shape = element.shape { ShapeRenderer.draw(shape, in: context, rect: rect) }
        case .tape:
            if let tape = element.tape { ShapeRenderer.drawTape(tape, in: context, rect: rect) }
        case .image:
            guard let path = element.image, let data = clipboard.images[path], let image = UIImage(data: data) else { return }
            if let crop = element.imageCrop { ImageCropRenderer.draw(image, crop: crop, in: context, rect: rect) }
            else {
                let ratio = min(rect.width / image.size.width, rect.height / image.size.height)
                image.draw(in: CGRect(x: rect.midX - image.size.width * ratio / 2, y: rect.midY - image.size.height * ratio / 2,
                                      width: image.size.width * ratio, height: image.size.height * ratio))
            }
        case .sticker:
            guard let ref = element.sticker else { return }
            let sticker = clipboard.embedded.stickers[ref.rawValue] ?? (ref.packID == EmojiPack.id
                ? StickerDefinition(id: ref.itemID, name: ref.itemID, category: "Emoji", emoji: ref.itemID) : nil)
            if let sticker { TemplateRenderer.drawSticker(sticker, in: context, rect: rect, environment: RenderEnvironment()) }
        }
    }
}
