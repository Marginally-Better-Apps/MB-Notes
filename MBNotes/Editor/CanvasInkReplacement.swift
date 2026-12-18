import PencilKit
import NoteEngine
import UIKit

/// A finished edit replaces both PencilKit's snapshot and its touch input session.
/// Otherwise a later touch can replay ink removed by a processed stroke or Undo.
@MainActor
enum CanvasInkReplacement {
    private static var replacing = Set<ObjectIdentifier>()
    private static var pending = [ObjectIdentifier: PKDrawing]()

    static func apply(_ drawing: PKDrawing, to canvas: PKCanvasView, toolIsActive: Bool,
                      canRestoreFocus: () -> Bool) {
        let identity = ObjectIdentifier(canvas)
        // UIKit can synchronously call delegates while cancelling input or
        // changing responders. Keep the latest authoritative nested request.
        if replacing.contains(identity) {
            pending[identity] = drawing
            return
        }
        guard !InkContentEquality.equal(canvas.drawing, drawing) else { return }
        let recognizer = canvas.drawingGestureRecognizer
        let touchIsActive = recognizer.state == .began || recognizer.state == .changed
        guard !toolIsActive && !touchIsActive else { canvas.drawing = drawing; return }
        replacing.insert(identity)
        defer {
            replacing.remove(identity)
            if let next = pending.removeValue(forKey: identity) {
                apply(next, to: canvas, toolIsActive: toolIsActive, canRestoreFocus: canRestoreFocus)
            }
        }
        let inputWasEnabled = recognizer.isEnabled
        let ownedFocus = canvas.isFirstResponder
        recognizer.isEnabled = false
        if ownedFocus { canvas.resignFirstResponder() }
        canvas.drawing = drawing
        recognizer.isEnabled = inputWasEnabled
        if ownedFocus && canRestoreFocus() { canvas.becomeFirstResponder() }
    }
}
