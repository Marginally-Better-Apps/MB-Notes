import PencilKit
import UIKit

/// The document's responder chain exposes the note's history to keyboard commands.
final class NoteScrollView: UIScrollView {
    weak var model: EditorModel?
    override var undoManager: UndoManager? { model?.undoManager }
    private var navigationTouchDiagnosticCount = 0

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let target = super.hitTest(point, with: event)
        if Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
           ProcessInfo.processInfo.arguments.contains("-uiTesting"), event?.type == .touches, bounds.contains(point),
           let model, model.mode == .view, !model.selectionTools.isActive, model.pageCount > 1,
           navigationTouchDiagnosticCount < 12 {
            navigationTouchDiagnosticCount += 1
            print("[Note navigation hit] point=\(point) target=\(String(describing: target.map { type(of: $0) })) page=\(model.currentPageIndex) minTouches=\(panGestureRecognizer.minimumNumberOfTouches) scrollEnabled=\(isScrollEnabled) panEnabled=\(panGestureRecognizer.isEnabled) panState=\(panGestureRecognizer.state.rawValue) bounds=\(bounds) size=\(contentSize)")
        }
        return target
    }
}

/// PencilKit's own view-targeted undo registrations must not outlive virtualized views.
/// Ignore those registrations and route its undo controls to the model's page-ID history.
final class PageInkUndoManager: UndoManager {
    // Availability and commands come from document history. This canvas adds no
    // native undo registrations and manufactures no undo-manager notifications.
    weak var model: EditorModel?

    override init() {
        super.init()
        disableUndoRegistration()
    }

    override var canUndo: Bool { model?.undoManager.canUndo ?? false }
    override var canRedo: Bool { model?.undoManager.canRedo ?? false }
    override var undoActionName: String { model?.undoManager.undoActionName ?? "" }
    override var redoActionName: String { model?.undoManager.redoActionName ?? "" }
    override func undo() { model?.undo() }
    override func redo() { model?.redo() }
}

/// A page-local writing surface with scrolling and zooming owned by the document.
final class NoteCanvas: PKCanvasView {
    override var accessibilityValue: String? {
        get { "\(drawing.strokes.count) strokes" }
        set {}
    }
    weak var controller: NoteCanvasController? {
        didSet { inkUndoManager.model = controller?.model }
    }
    var pageID = UUID()
    private let inkUndoManager = PageInkUndoManager()
    // PencilKit keeps first-responder ownership for its picker and commands.
    // The ink canvas receives drawing touches, never software text input. A
    // stable empty input view prevents native menus restoring a text keyboard.
    private let nonTextInputView = UIView(frame: .zero)
    override var inputView: UIView? { nonTextInputView }
    override var undoManager: UndoManager? { inkUndoManager }
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }
    private weak var pageView: PageView?

    init(pageView: PageView) {
        self.pageView = pageView
        super.init(frame: .zero)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityIdentifier = "note-ink"
        accessibilityLabel = "Handwriting"
        accessibilityTraits = .image
        isOpaque = false
        overrideUserInterfaceStyle = .light
        isScrollEnabled = false
        contentInsetAdjustmentBehavior = .never
        pinchGestureRecognizer?.isEnabled = false
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01,
              self.point(inside: point, with: event) else { return nil }
        if let pageView {
            if let hit = pageView.elementHit(convert(point, to: pageView), with: event) { return hit }
            // Outside Pen, the document and object layers own touches. Native
            // tiled gestures can otherwise swallow a swipe even with ink disabled.
            if !pageView.acceptsInkInput { return nil }
        }
        return super.hitTest(point, with: event)
    }
}
