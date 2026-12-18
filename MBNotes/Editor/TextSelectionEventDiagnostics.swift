import UIKit

/// Temporary public native selection evidence; never assigns selection or sends input.
@MainActor
enum TextSelectionEventDiagnostics {
    private static var count = 0
    private static var enabled: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES"
            && arguments.contains("-uiTesting") && arguments.contains("-captureTextSelectionEvents")
    }

    static func record(_ event: String, textView: UITextView, applying: Bool? = nil,
                       incomingRange: NSRange? = nil, replacementLength: Int? = nil,
                       containsReturn: Bool = false, touchDetail: String = "none") {
        guard enabled, count < 128 else { return }
        count += 1
        let selected = textView.selectedRange
        let caret = textView.selectedTextRange.map { textView.caretRect(for: $0.end) } ?? .null
        let window = textView.window
        let windowFrame = window.map { textView.convert(textView.bounds, to: $0) } ?? .null
        let caretWindow = window.map { textView.convert(caret, to: $0) } ?? .null
        let incoming = incomingRange.map { "\($0.location),\($0.length)" } ?? "none"
        let applyingValue = applying.map { $0 ? "1" : "0" } ?? "na"
        print("[Text selection events] record=\(count) uptime=\(ProcessInfo.processInfo.systemUptime) event=\(event) view=\(ObjectIdentifier(textView)) applying=\(applyingValue) selected=\(selected.location),\(selected.length) incoming=\(incoming) replacementLength=\(replacementLength ?? -1) containsReturn=\(containsReturn ? 1 : 0) nativeLength=\(textView.attributedText.length) first=\(textView.isFirstResponder ? 1 : 0) editable=\(textView.isEditable ? 1 : 0) selectable=\(textView.isSelectable ? 1 : 0) attached=\(window != nil ? 1 : 0) bounds=\(textView.bounds) frameInWindow=\(windowFrame) inset=\(textView.textContainerInset) padding=\(textView.textContainer.lineFragmentPadding) caret=\(caret) caretInWindow=\(caretWindow) touch=\(touchDetail)")
    }

    static func recordTouches(_ event: String, in textView: UITextView, touches: Set<UITouch>) {
        guard enabled, count < 128 else { return }
        for touch in touches.prefix(2) {
            let point = touch.location(in: textView)
            let screen = textView.window.map { touch.location(in: $0) } ?? CGPoint(x: CGFloat.nan, y: CGFloat.nan)
            let nearest = textView.closestPosition(to: point).map {
                textView.offset(from: textView.beginningOfDocument, to: $0)
            } ?? -1
            let detail = "id=\(ObjectIdentifier(touch)),timestamp=\(touch.timestamp),phase=\(touch.phase.rawValue),type=\(touch.type.rawValue),tapCount=\(touch.tapCount),local=\(point),window=\(screen),nearestOffset=\(nearest),count=\(touches.count)"
            record(event, textView: textView, touchDetail: detail)
        }
    }
}
