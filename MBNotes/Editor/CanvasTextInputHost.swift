import UIKit

/// Keeps text controls outside the zoomed canvas, in the editor's hit-testing hierarchy.
@MainActor
final class CanvasTextInputHost {
    private(set) weak var editingText: TextElementView?
    private var constraints: [NSLayoutConstraint] = []
    private var responderTraceCount = 0
    var responderTracingEnabled: Bool {
        Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES"
            && ProcessInfo.processInfo.arguments.contains("-uiTesting") && responderTraceCount < 16
    }

    func beginEditing(_ text: TextElementView, in view: UIView) {
        guard editingText !== text || text.formatStrip.superview !== view else { return }
        trace("begin", text: text)
        removeControls()
        editingText = text
        let strip = text.formatStrip
        strip.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(strip)
        constraints = [
            strip.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            strip.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            strip.heightAnchor.constraint(equalToConstant: 48),
        ]
        NSLayoutConstraint.activate(constraints)
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    func didEndEditing() {
        removeControls()
        editingText = nil
    }

    func endEditing(in view: UIView) {
        let ended = view.endEditing(true)
        guard responderTracingEnabled else { return }
        traceResponders("endEditing", in: view, ended: ended)
        DispatchQueue.main.async { [weak self, weak view] in
            guard let self, let view else { return }
            self.traceResponders("endEditing-next", in: view)
        }
    }

    /// Temporary diagnostics for the native keyboard dismissal investigation.
    /// Only classes, booleans and geometry are recorded; never text content.
    func traceResponders(_ event: String, in view: UIView, canvases: [UIView] = [],
                         focusedCanvas: UIView? = nil, ended: Bool? = nil) {
        guard responderTracingEnabled else { return }
        responderTraceCount += 1
        func responder(in root: UIView) -> UIView? {
            if root.isFirstResponder { return root }
            for child in root.subviews {
                if let found = responder(in: child) { return found }
            }
            return nil
        }
        func responderClass(in root: UIView?) -> String {
            guard let root else { return "none" }
            if let found = responder(in: root) { return String(describing: type(of: found)) }
            var next = root.next
            while let current = next {
                if current.isFirstResponder { return String(describing: type(of: current)) }
                next = current.next
            }
            return "none"
        }
        let canvasCount = canvases.filter(\.isFirstResponder).count
        let result = ended.map { $0 ? "1" : "0" } ?? "na"
        print("[Keyboard responders] event=\(event) ended=\(result) focused=\(focusedCanvas?.isFirstResponder == true ? 1 : 0) canvases=\(canvasCount)/\(canvases.count) root=\(responderClass(in: view)) window=\(responderClass(in: view.window)) keyboard=\(view.keyboardLayoutGuide.layoutFrame) bounds=\(view.bounds) viewInWindow=\(view.convert(view.bounds, to: view.window)) windowFrame=\(view.window?.frame ?? .zero)")
    }

    func bottomObstruction(in view: UIView) -> CGFloat {
        let strip = editingText.flatMap { text in
            text.formatStrip.superview === view ? text.formatStrip.frame : nil
        }
        return CanvasViewportGeometry.bottomObstruction(bounds: view.bounds,
            keyboard: view.keyboardLayoutGuide.layoutFrame, formatStrip: strip, safeBottom: view.safeAreaInsets.bottom)
    }

    private func removeControls() {
        if let text = editingText { trace("remove", text: text) }
        NSLayoutConstraint.deactivate(constraints)
        constraints = []
        editingText?.formatStrip.removeFromSuperview()
    }

    private func trace(_ event: String, text: TextElementView) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES" else { return }
        let strip = text.formatStrip
        print("[Text controls] \(event) text=\(ObjectIdentifier(text)) strip=\(ObjectIdentifier(strip)) frame=\(strip.frame) window=\(strip.window != nil)")
    }
}
