import NoteEngine
import SwiftUI
import UIKit

/// Stickers and images, drawn by the engine so they match exports exactly.
final class ArtElementView: ElementView {
    override var accessibilityValue: String? {
        get {
            let objects = superview?.subviews.compactMap { $0 as? ElementView } ?? []
            guard let index = objects.firstIndex(where: { $0 === self }) else { return nil }
            let crop = element.imageCrop == nil ? "" : ", Cropped"
            let lock = element.editingLocked ? ", Locked" : ""
            return "Layer \(index + 1) of \(objects.count)" + crop + lock
        }
        set {}
    }

    override init(element: PageElement, pageID: UUID, renderer: PageRenderer, controller: (any ElementEditingController)?) {
        super.init(element: element, pageID: pageID, renderer: renderer, controller: controller)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .image
        if let ref = element.sticker {
            accessibilityLabel = renderer.catalog.resolveSticker(ref, embedded: renderer.manifest.embedded)?.name ?? "Sticker"
            accessibilityIdentifier = "sticker-" + ref.itemID
        } else {
            accessibilityLabel = "Photo"
            accessibilityIdentifier = "image-" + element.id.uuidString
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func elementDidChange() { setNeedsDisplay() }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        var local = element
        local.frame = Rect(x: 0, y: 0, width: bounds.width, height: bounds.height)
        local.rotation = 0
        var page = PageSpec(size: PageSize(width: bounds.width, height: bounds.height), paper: PaperRef(template: .blankPaper))
        page.elements = [local]
        renderer.drawElements(page, in: ctx, rect: bounds)
    }
}
