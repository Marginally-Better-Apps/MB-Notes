import UIKit
import UIKit.UIGestureRecognizerSubclass

/// UIKit's pan filtering can omit the release position of a very short drag.
/// Keep public touch coordinates for the final single-finger document edit.
@MainActor
final class CanvasPanGestureRecognizer: UIPanGestureRecognizer {
    private weak var coordinateWindow: UIWindow?
    private weak var firstTouch: UITouch?
    private var activeTouches = Set<UITouch>()
    private var firstWindowLocation: CGPoint?
    private var terminalWindowLocation: CGPoint?
    private var usedMultipleTouches = false
    private static var diagnosticCount = 0

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if activeTouches.isEmpty {
            clearCoordinates()
            if touches.count == 1, let touch = touches.first, let window = touch.window {
                coordinateWindow = window
                firstTouch = touch
                firstWindowLocation = touch.location(in: window)
            }
        }
        activeTouches.formUnion(touches)
        if activeTouches.count != 1 { usedMultipleTouches = true }
        terminalWindowLocation = nil
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if !usedMultipleTouches, activeTouches.count == 1,
           let touch = firstTouch, touches.contains(touch),
           let window = coordinateWindow, touch.window === window {
            // Capture before super can release its tracked touch or finalize its
            // filtered position. No touch state or delivery is changed here.
            terminalWindowLocation = touch.location(in: window)
            traceRelease(in: window)
        }
        super.touchesEnded(touches, with: event)
        activeTouches.subtract(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        clearCoordinates()
        activeTouches.subtract(touches)
        super.touchesCancelled(touches, with: event)
    }

    override func reset() {
        clearCoordinates()
        activeTouches.removeAll()
        super.reset()
    }

    /// Multi-finger gestures retain UIPan's centroid and translation semantics.
    func singleTouchTerminalLocation(in view: UIView?) -> CGPoint? {
        guard !usedMultipleTouches, let point = terminalWindowLocation,
              let window = coordinateWindow, self.view?.window === window,
              view == nil || view?.window === window else { return nil }
        return window.convert(point, to: view)
    }

    func terminalLocation(in view: UIView?) -> CGPoint {
        singleTouchTerminalLocation(in: view) ?? location(in: view)
    }

    private func clearCoordinates() {
        coordinateWindow = nil
        firstTouch = nil
        firstWindowLocation = nil
        terminalWindowLocation = nil
        usedMultipleTouches = false
    }

    private func traceRelease(in window: UIWindow) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"), Self.diagnosticCount < 24 else { return }
        Self.diagnosticCount += 1
        print("[CanvasPan release] sequence=\(Self.diagnosticCount) first=\(String(describing: firstWindowLocation)) raw=\(String(describing: terminalWindowLocation)) filtered=\(location(in: window)) translation=\(translation(in: window)) state=\(state.rawValue) touches=\(numberOfTouches)")
    }
}
