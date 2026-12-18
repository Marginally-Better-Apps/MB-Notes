import UIKit

/// Measures obstruction in the current canvas bounds, after its host has finished layout.
/// A keyboard outside a resized host contributes no second reservation.
enum CanvasViewportGeometry {
    static func bottomObstruction(bounds: CGRect, keyboard: CGRect, formatStrip: CGRect?, safeBottom: CGFloat) -> CGFloat {
        let keyboard = keyboard.intersection(bounds)
        let strip = formatStrip?.intersection(bounds)
        var top = bounds.maxY
        if !keyboard.isNull, !keyboard.isEmpty { top = min(top, keyboard.minY) }
        if let strip, !strip.isNull, !strip.isEmpty { top = min(top, strip.minY) }
        return min(bounds.height, max(0, safeBottom, bounds.maxY - top))
    }

    /// Keep caret padding smaller than the usable viewport on a phone in landscape.
    static func caretTarget(_ caret: CGRect, viewport: CGSize, insets: UIEdgeInsets, padding: CGSize) -> CGRect {
        let width = max(0, viewport.width - insets.left - insets.right)
        let height = max(0, viewport.height - insets.top - insets.bottom)
        let horizontal = max(0, min(padding.width, (width - caret.width) / 2 - 8))
        let vertical = max(0, min(padding.height, (height - caret.height) / 2 - 8))
        return caret.insetBy(dx: -horizontal, dy: -vertical)
    }
}
