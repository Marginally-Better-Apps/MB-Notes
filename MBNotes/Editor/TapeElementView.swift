import NoteEngine
import UIKit

/// A study cover can be revealed with a finger while the document is read-only.
final class TapeElementView: ElementView {
    private var revealTap: UITapGestureRecognizer!

    override init(element: PageElement, pageID: UUID, renderer: PageRenderer, controller: (any ElementEditingController)?) {
        super.init(element: element, pageID: pageID, renderer: renderer, controller: controller)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = .button
        revealTap = UITapGestureRecognizer(target: self, action: #selector(toggleReveal))
        revealTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addGestureRecognizer(revealTap)
        updateAccessibility()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func setInteractive(_ interactive: Bool, mode: EditorMode) {
        super.setInteractive(interactive, mode: mode)
        revealTap.isEnabled = mode == .view
        if mode == .view { isUserInteractionEnabled = true }
    }

    override func elementDidChange() {
        updateAccessibility()
        setNeedsDisplay()
    }

    private func updateAccessibility() {
        accessibilityLabel = "Study tape"
        accessibilityIdentifier = "tape-" + element.id.uuidString
        accessibilityValue = element.tape?.isRevealed == true ? "Revealed" : "Covered"
        accessibilityHint = element.tape?.isRevealed == true ? "Double tap to cover" : "Double tap to reveal"
    }

    override func accessibilityActivate() -> Bool {
        guard revealTap.isEnabled else { return false }
        toggleReveal()
        return true
    }

    @objc private func toggleReveal() {
        guard var tape = element.tape else { return }
        tape.isRevealed.toggle()
        element.tape = tape
        controller?.elementChanged(element, pageID: pageID)
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), let tape = element.tape else { return }
        ShapeRenderer.drawTape(tape, in: context, rect: bounds)
        if tape.isRevealed {
            // A light outline keeps revealed tape discoverable without masking the answer.
            context.setStrokeColor((ColorSpec.hex(tape.color) ?? UIColor.orange.cgColor).copy(alpha: 0.7) ?? UIColor.orange.cgColor)
            context.setLineWidth(1)
            context.setLineDash(phase: 0, lengths: [4, 3])
            context.stroke(bounds.insetBy(dx: 0.5, dy: 0.5))
        }
    }
}
