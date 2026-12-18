import SwiftUI
import UIKit

struct LibraryItemFrames: PreferenceKey {
    static var defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

extension View {
    func libraryItemFrame() -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(key: LibraryItemFrames.self, value: [geometry.frame(in: .named("library-content"))])
            }
        }
    }
}

/// Background gesture detection never intercepts an item or lifts its preview.
struct LibraryBlankSpace: UIViewRepresentable {
    @Environment(\.isSearching) private var isSearching
    var enabled: Bool
    var itemFrames: [CGRect]
    var onLongPress: (CGPoint) -> Void
    var quickNote: () -> Void

    func makeUIView(context: Context) -> BlankSpaceView { BlankSpaceView() }
    func updateUIView(_ view: BlankSpaceView, context: Context) {
        view.enabled = enabled && !isSearching
        view.itemFrames = itemFrames
        view.onLongPress = onLongPress
        view.quickNote = quickNote
    }
    static func dismantleUIView(_ view: BlankSpaceView, coordinator: ()) {
        view.detach()
        view.onLongPress = nil
        view.quickNote = nil
    }
}

final class BlankSpaceView: UIView, UIGestureRecognizerDelegate {
    var enabled = true {
        didSet {
            guard enabled != oldValue else { return }
            // Cancel an accepted gesture when a menu or modal takes ownership.
            // A delegate guard alone only rejects touches that have not begun.
            hold.isEnabled = enabled
            doubleTap.isEnabled = enabled
        }
    }
    var itemFrames: [CGRect] = []
    var onLongPress: ((CGPoint) -> Void)?
    var quickNote: (() -> Void)?
    private weak var attachedWindow: UIWindow?
    private lazy var hold = UILongPressGestureRecognizer(target: self, action: #selector(showMenu(_:)))
    private lazy var doubleTap = UITapGestureRecognizer(target: self, action: #selector(createNote))

    override init(frame: CGRect) {
        super.init(frame: frame)
        hold.delegate = self
        hold.cancelsTouchesInView = false
        doubleTap.delegate = self
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delaysTouchesEnded = false
        doubleTap.cancelsTouchesInView = false
        accessibilityIdentifier = "library-blank-space"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        detach()
        guard let window else { return }
        attachedWindow = window
        window.addGestureRecognizer(hold)
        window.addGestureRecognizer(doubleTap)
    }
    func detach() {
        attachedWindow?.removeGestureRecognizer(hold)
        attachedWindow?.removeGestureRecognizer(doubleTap)
        attachedWindow = nil
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let point = touch.location(in: self)
        guard enabled, bounds.contains(point), !itemFrames.contains(where: { $0.contains(point) }) else { return false }
        // Window gestures must stay within this library's hosting view, including
        // while an editor or sheet covers it in the same window.
        var scope = superview
        while let candidate = scope, !String(describing: type(of: candidate)).contains("HostingView") { scope = candidate.superview }
        guard let scope, let touched = touch.view, touched.isDescendant(of: scope) else { return false }
        var hit = touch.view
        while let view = hit {
            if view is UIControl || view is UITextView || view is UITextField || view is UINavigationBar || view is UIToolbar { return false }
            hit = view.superview
        }
        return true
    }
    @objc private func showMenu(_ gesture: UILongPressGestureRecognizer) {
        guard enabled, gesture.state == .began, let onLongPress else { return }
        let point = gesture.location(in: self)
        // Stop both window recognizers before presenting controls under this touch.
        enabled = false
        onLongPress(point)
    }
    @objc private func createNote() {
        guard enabled else { return }
        quickNote?()
    }
}
