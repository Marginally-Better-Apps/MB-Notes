import UIKit

/// Temporary opt-in event evidence. Never sends actions or changes tracking.
@MainActor
enum TextDoneEventDiagnostics {
    private static var nextIdentity = 0
    private static var recordCount = 0

    private static var enabled: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES"
            && arguments.contains("-uiTesting")
            && arguments.contains("-captureTextDoneEvents")
    }

    static func makeIdentity() -> Int {
        guard enabled else { return 0 }
        nextIdentity += 1
        return nextIdentity
    }

    static func install(on button: UIButton, strip: UIView, identity: Int) {
        guard enabled else { return }
        let events: [(UIControl.Event, String)] = [
            (.touchDown, "touch-down"),
            (.touchUpInside, "touch-up-inside"),
            (.touchUpOutside, "touch-up-outside"),
            (.touchCancel, "touch-cancel"),
            (.primaryActionTriggered, "primary-observer"),
        ]
        for (controlEvent, name) in events {
            button.addAction(UIAction { [weak button, weak strip] action in
                record(name, identity: identity,
                       button: action.sender as? UIButton ?? button, strip: strip)
            }, for: controlEvent)
        }
    }

    static func record(_ event: String, identity: Int, button: UIButton?, strip: UIView?) {
        guard enabled, recordCount < 32 else { return }
        recordCount += 1
        let window = button?.window
        let frameInWindow: CGRect
        if let button, let window {
            frameInWindow = button.convert(button.bounds, to: window)
        } else {
            frameInWindow = .null
        }
        // Capture only geometry, identities and public control/recognizer state.
        // UIAction has no UIEvent parameter; these are NOT finger coordinates.
        let centerInWindow = frameInWindow.isNull ? CGPoint(x: CGFloat.nan, y: CGFloat.nan)
            : CGPoint(x: frameInWindow.midX, y: frameInWindow.midY)
        let parent = strip?.superview
        var ancestors: [String] = []
        var current = button?.superview
        while let view = current, ancestors.count < 8 {
            let recognizers = view.gestureRecognizers ?? []
            let states = recognizers.prefix(8).map { gesture in
                "\(describe(gesture)):state=\(gesture.state.rawValue),enabled=\(flag(gesture.isEnabled)),cancel=\(flag(gesture.cancelsTouchesInView)),delayBegin=\(flag(gesture.delaysTouchesBegan)),delayEnd=\(flag(gesture.delaysTouchesEnded))"
            }.joined(separator: ";")
            ancestors.append("\(describe(view)):frame=\(view.frame),bounds=\(view.bounds),hidden=\(flag(view.isHidden)),alpha=\(view.alpha),interactive=\(flag(view.isUserInteractionEnabled)),gestures=[\(states)],omitted=\(max(0, recognizers.count - 8))")
            current = view.superview
        }
        print("[Text Done events] record=\(recordCount) instance=\(identity) uptime=\(ProcessInfo.processInfo.systemUptime) event=\(event) button=\(describe(button)) strip=\(describe(strip)) ownerAlive=\(flag(strip != nil)) parent=\(describe(parent)) window=\(describe(window)) windowFrame=\(window?.frame ?? .null) frameInWindow=\(frameInWindow) centerInWindow=\(centerInWindow) bounds=\(button?.bounds ?? .null) enabled=\(flag(button?.isEnabled == true)) highlighted=\(flag(button?.isHighlighted == true)) tracking=\(flag(button?.isTracking == true)) touchInside=\(flag(button?.isTouchInside == true)) stripFrame=\(strip?.frame ?? .null) stripAttached=\(flag(strip?.window != nil)) ancestors=[\(ancestors.joined(separator: "|"))]")
    }

    private static func flag(_ value: Bool) -> Int { value ? 1 : 0 }

    private static func describe(_ object: AnyObject?) -> String {
        guard let object else { return "none" }
        return "\(String(describing: type(of: object)))@\(ObjectIdentifier(object))"
    }
}
