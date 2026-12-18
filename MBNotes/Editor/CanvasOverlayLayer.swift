import UIKit

/// Empty overlay space must leave document ink and scrolling touchable.
final class CanvasOverlayLayer: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}
