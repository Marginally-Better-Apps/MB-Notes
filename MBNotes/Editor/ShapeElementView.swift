import NoteEngine
import UIKit

/// Shapes use the shared element geometry and durable editing callbacks.
final class ShapeElementView: ElementView {
    override init(element: PageElement, pageID: UUID, renderer: PageRenderer, controller: (any ElementEditingController)?) {
        super.init(element: element, pageID: pageID, renderer: renderer, controller: controller)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .image
        updateAccessibility()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func elementDidChange() {
        updateAccessibility()
        setNeedsDisplay()
    }

    private func updateAccessibility() {
        guard let shape = element.shape else { return }
        accessibilityLabel = shape.type.rawValue.capitalized + " shape"
        accessibilityIdentifier = "shape-" + element.id.uuidString
        let lock = element.editingLocked ? "Locked" : ""
        accessibilityValue = [shape.label, lock].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), let shape = element.shape else { return }
        ShapeRenderer.draw(shape, in: context, rect: bounds)
    }
}
