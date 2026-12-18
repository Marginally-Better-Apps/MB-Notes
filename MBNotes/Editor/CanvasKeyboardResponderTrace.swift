import UIKit

/// Opt-in native input diagnostics; records public responder state without text.
@MainActor
final class CanvasKeyboardResponderTrace {
    enum Event: String {
        case selectionOptionsDoneBeforeDismiss = "selection-options-done-before-dismiss"
        case selectionOptionsDoneAfterDismiss = "selection-options-done-after-dismiss"
        case editorSheetSome = "editor-sheet-some"
        case editorSheetNone = "editor-sheet-none"
        case editorSheetDismissBeforeRestore = "editor-sheet-dismiss-before-restore"
        case editorSheetDismissAfterRestore = "editor-sheet-dismiss-after-restore"
    }

    private static var eventCount = 0

    static func recordEvent(_ event: Event) {
        let arguments = ProcessInfo.processInfo.arguments
        guard eventCount < 32,
              Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              arguments.contains("-uiTesting"), arguments.contains("-captureKeyboardResponder") else { return }
        eventCount += 1
        print("[Editor sheet event] record=\(eventCount) event=\(event.rawValue)")
    }

    private weak var controller: UIViewController?
    private let mode: () -> String
    private let focusedCanvas: () -> UIView?
    private var observers: [NSObjectProtocol] = []
    private var recordCount = 0
    private var isActive = false

    init(controller: UIViewController, mode: @escaping () -> String, focusedCanvas: @escaping () -> UIView?) {
        self.controller = controller
        self.mode = mode
        self.focusedCanvas = focusedCanvas
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    func start() {
        let arguments = ProcessInfo.processInfo.arguments
        guard !isActive,
              Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              arguments.contains("-uiTesting"), arguments.contains("-captureKeyboardResponder") else { return }
        isActive = true
        let phases: [(Notification.Name, String)] = [
            (UIResponder.keyboardWillShowNotification, "will-show"),
            (UIResponder.keyboardDidShowNotification, "did-show"),
            (UIResponder.keyboardWillHideNotification, "will-hide"),
        ]
        for (name, phase) in phases {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                MainActor.assumeIsolated { self?.record(notification, phase: phase) }
            })
        }
    }

    func stop() {
        isActive = false
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
    }

    private func record(_ notification: Notification, phase: String) {
        guard isActive, recordCount < 32, let controller else { return }
        recordCount += 1
        let keyboard = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
        let local = (notification.userInfo?[UIResponder.keyboardIsLocalUserInfoKey] as? NSNumber)?.boolValue
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        var seen = Set<ObjectIdentifier>()
        var responders: [String] = []
        func visit(_ responder: UIResponder) {
            guard seen.insert(ObjectIdentifier(responder)).inserted else { return }
            if responder.isFirstResponder { responders.append(Self.describe(responder)) }
            if let view = responder as? UIView { for child in view.subviews { visit(child) } }
            if let next = responder.next { visit(next) }
        }
        for window in windows { visit(window) }
        let geometry = windows.enumerated().map { index, window in
            "\(index):\(String(describing: type(of: window))) key=\(window.isKeyWindow ? 1 : 0) hidden=\(window.isHidden ? 1 : 0) frame=\(window.frame)"
        }.joined(separator: ";")
        let canvas = focusedCanvas().map(Self.describe) ?? "none"
        let guide = controller.isViewLoaded ? controller.view.keyboardLayoutGuide.layoutFrame : .zero
        let localValue = local.map { $0 ? "1" : "0" } ?? "na"
        print("[Keyboard notification responders] event=\(phase) record=\(recordCount) mode=\(mode()) local=\(localValue) endFrame=\(keyboard) guide=\(guide) controller=\(Self.describe(controller)) canvas=\(canvas) first=[\(responders.joined(separator: ";"))] windows=[\(geometry)]")
    }

    private static func describe(_ responder: UIResponder) -> String {
        let input = responder.inputView.map { String(describing: type(of: $0)) } ?? "none"
        let accessory = responder.inputAccessoryView.map { String(describing: type(of: $0)) } ?? "none"
        return "\(String(describing: type(of: responder))) first=\(responder.isFirstResponder ? 1 : 0) keyInput=\(responder is UIKeyInput ? 1 : 0) textInput=\(responder is UITextInput ? 1 : 0) input=\(input) accessory=\(accessory)"
    }
}
