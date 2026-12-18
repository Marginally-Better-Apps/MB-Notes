import NoteEngine
import OSLog
import PencilKit
import SwiftUI
import UIKit

/// A finite rendering window is rebased over an unbounded world. Strokes cross cells intact.
@MainActor
final class WhiteboardCanvasController: UIViewController, UIScrollViewDelegate, PKCanvasViewDelegate, PKToolPickerObserver, UIGestureRecognizerDelegate, ElementEditingController, WhiteboardCanvasSession {
    let model: WhiteboardModel
    let scrollView = UIScrollView()
    let canvas = WhiteboardInkCanvas()
    private let surface = UIView()
    private let elementsLayer = UIView()
    private let tapeLayer = CanvasOverlayLayer()
    private var elementViews: [UUID: ElementView] = [:]
    private let textInput = CanvasTextInputHost()
    private var lastEditingViewport: CGRect?
    private var editingText: TextElementView? { textInput.editingText }
    private lazy var contentTap = UITapGestureRecognizer(target: self, action: #selector(handleContentTap(_:)))
    private lazy var writing = WritingToolCoordinator(settings: model.writingTools)
    private var picker: PKToolPicker { writing.picker }
    private(set) var worldOrigin = CGPoint(x: -4096, y: -4096)
    private(set) var loadedIDs = Set<UUID>()
    private var renderedRevision = -1
    private var applying = false
    private var appliedMode: EditorMode?
    private var appliedFingerDrawing: Bool?
    private var appliedSelectionActive: Bool?
    private var requestedConfiguration: WhiteboardCanvasConfiguration?
    private var applyScheduled = false
    private var isShuttingDown = false
    private var firstResponderSuspended = false
    private var usingTool = false
    private var dirty = false
    private var initialized = false
    private var commitTask: Task<Void, Never>?
    private var displayed = PKDrawing()
    private let windowSide: CGFloat = 8192
    private let logger = Logger(subsystem: "com.marginallybetter.notes", category: "Whiteboard")
    lazy var mixedSelection = CanvasSelectionCoordinator(host: self)
    var selectionPublication: CanvasSelectionStrokeMapping.Publication?
    lazy var laserPointer = LaserPointerCoordinator(host: view)
    lazy var eyedropper = CanvasEyedropperCoordinator(host: view, onColor: { [weak self] color in
        guard let self else { return }
        self.model.selectionTools.eyedropperEnabled = false
        self.model.writingTools.applySampledColor(color)
        self.model.mode = .pen
        self.apply()
    }, onCancel: { [weak self] in
        guard let self else { return }
        self.model.selectionTools.eyedropperEnabled = false
        self.apply()
    })
    lazy var zoomWriting = ZoomWritingCoordinator(host: view, scrollView: scrollView,
        pageRect: { [weak self] in self?.zoomWritingPage ?? .zero },
        overview: { [weak self] in self?.zoomWritingOverview() },
        onClose: { [weak self] in self?.perform(.zoomWriting(false)) },
        onViewportChanged: { [weak self] in self?.refreshInkMetadata() })
    var zoomWritingPage = CGRect.zero
    var selectionSurface: UIView { surface }
    private var toolBaseline: PKDrawing?
    private var strokeConfiguration: WritingConfiguration?
    private var strokeProcessed = false
    private var cleanToolBaseline = true

    init(model: WhiteboardModel) { self.model = model; super.init(nibName: nil, bundle: nil); model.controller = self }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    override func viewDidLoad() {
        super.viewDidLoad()
        scrollView.delegate = self
        scrollView.accessibilityIdentifier = "whiteboard-canvas"
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.maximumZoomScale = 4
        scrollView.minimumZoomScale = 0.25
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scrollView)
        surface.frame = CGRect(x: 0, y: 0, width: windowSide, height: windowSide)
        let format = UIGraphicsImageRendererFormat(); format.scale = 2; format.opaque = true
        let dots = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 32), format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
            UIColor(white: 0.78, alpha: 1).setFill(); context.cgContext.fillEllipse(in: CGRect(x: 15, y: 15, width: 1.5, height: 1.5))
        }
        surface.backgroundColor = UIColor(patternImage: dots)
        scrollView.addSubview(surface)
        canvas.frame = surface.bounds
        canvas.contentSize = surface.bounds.size
        canvas.backgroundColor = .clear
        canvas.isAccessibilityElement = true
        canvas.accessibilityIdentifier = "whiteboard-ink"
        canvas.accessibilityLabel = "Whiteboard handwriting"
        canvas.accessibilityTraits = .image
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.model = model
        canvas.delegate = self
        elementsLayer.frame = surface.bounds
        surface.addSubview(elementsLayer)
        surface.addSubview(canvas)
        tapeLayer.frame = surface.bounds
        surface.addSubview(tapeLayer)
        canvas.controller = self
        contentTap.delegate = self
        scrollView.addGestureRecognizer(contentTap)
        picker.colorUserInterfaceStyle = .light
        picker.addObserver(canvas)
        picker.addObserver(self)
        scrollView.contentSize = surface.bounds.size
        applyMode()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrollView.minimumZoomScale = max(0.25, max(view.bounds.width, view.bounds.height) / 6144)
        updateTextViewport()
        if !initialized, view.bounds.width > 0 {
            // Capture recovery state before UIKit's zoom delegates can publish a viewport.
            let center = model.spec.center.cgPoint
            let zoom = model.spec.zoom
            initialized = true
            applying = true
            scrollView.setZoomScale(max(scrollView.minimumZoomScale, min(4, zoom)), animated: false)
            applying = false
            move(to: center)
            let restored = worldViewport
            logger.notice("Restored viewport saved=(\(Double(center.x), privacy: .public),\(Double(center.y), privacy: .public)) zoom=\(zoom, privacy: .public) resulting=(\(Double(restored.midX), privacy: .public),\(Double(restored.midY), privacy: .public)) zoom=\(Double(self.scrollView.zoomScale), privacy: .public) elements=\(self.model.spec.elements.count, privacy: .public) materialized=\(self.elementViews.count, privacy: .public)")
        }
        if let editingText, !isShuttingDown {
            let viewport = CGRect(origin: .zero, size: scrollView.bounds.size).inset(by: scrollView.contentInset)
            if lastEditingViewport != viewport {
                lastEditingViewport = viewport
                if viewport.width > 0, viewport.height > 0 { editingText.revealCaret() }
            }
        } else {
            lastEditingViewport = nil
        }
        refreshInkMetadata()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self else { return }
            self.updateTextViewport()
            self.editingText?.revealCaret()
        }
    }

    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); applyMode(force: true) }

    /// SwiftUI reads an immutable configuration during its update. UIKit effects happen
    /// after that update, so responder callbacks cannot publish into the same transaction.
    func requestApply(_ configuration: WhiteboardCanvasConfiguration) {
        guard !isShuttingDown, requestedConfiguration != configuration else { return }
        requestedConfiguration = configuration
        guard !applyScheduled else { return }
        applyScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.applyScheduled = false
            guard !self.isShuttingDown else { return }
            self.apply()
        }
    }

    func apply() {
        guard isViewLoaded, !isShuttingDown else { return }
        applyMode()
        if renderedRevision != model.revision, !usingTool { reloadViewport(force: true) }
        syncElements()
        mixedSelection.update()
    }

    private func applyMode(force: Bool = false) {
        if model.mode != .view, model.selectionTools.isActive { mixedSelection.stop() }
        if model.mode != .view, model.selectionTools.laserEnabled {
            model.selectionTools.laserEnabled = false; laserPointer.setEnabled(false)
        }
        if model.mode != .view, model.selectionTools.eyedropperEnabled {
            model.selectionTools.eyedropperEnabled = false; eyedropper.setEnabled(false)
        }
        writing.apply(to: [canvas])
        guard force || appliedMode != model.mode || appliedFingerDrawing != model.fingerDrawing
                || appliedSelectionActive != model.selectionTools.isActive else { return }
        // Set the guard before responder/picker calls, which may synchronously reenter UIKit.
        appliedMode = model.mode
        appliedFingerDrawing = model.fingerDrawing
        appliedSelectionActive = model.selectionTools.isActive
        contentTap.isEnabled = model.mode == .text || model.mode == .select
        for element in elementViews.values { element.setInteractive(model.mode == .text || model.mode == .select, mode: model.mode) }
        tapeLayer.isUserInteractionEnabled = model.mode == .view || model.mode == .text || model.mode == .select
        if model.mode != .text { endTextEditing() }
        canvas.drawingPolicy = model.fingerDrawing ? .anyInput : .pencilOnly
        canvas.drawingGestureRecognizer.isEnabled = model.isDrawing
        scrollView.panGestureRecognizer.minimumNumberOfTouches = model.selectionTools.isActive || (model.isDrawing && model.fingerDrawing) ? 2 : 1
        if view.window != nil {
            if model.isDrawing && !firstResponderSuspended {
                if !canvas.isFirstResponder { canvas.becomeFirstResponder() }
                if !picker.isVisible { picker.setVisible(true, forFirstResponder: canvas) }
            } else {
                if picker.isVisible { picker.setVisible(false, forFirstResponder: canvas) }
                if canvas.isFirstResponder { canvas.resignFirstResponder() }
            }
        }
    }

    /// Keep PencilKit below modal controls and let their fields own the keyboard.
    func suspendFirstResponder() {
        writing.suspendPickerAdoption()
        firstResponderSuspended = true
        endTextEditing()
        picker.setVisible(false, forFirstResponder: canvas)
        view.endEditing(true)
    }

    func restoreFirstResponder() {
        guard !isShuttingDown else { return }
        writing.restoreAfterModal(to: [canvas]) {
            view.endEditing(true)
            firstResponderSuspended = false
            applyMode(force: true)
        }
    }

    var worldViewport: CGRect {
        let local = surface.convert(scrollView.bounds, from: scrollView)
        return local.offsetBy(dx: worldOrigin.x, dy: worldOrigin.y)
    }

    func move(to center: CGPoint) {
        flush()
        guard !dirty else { return }
        let aligned = CanvasCell(point: center).origin
        worldOrigin = CGPoint(x: aligned.x - windowSide / 2, y: aligned.y - windowSide / 2)
        applying = true
        let zoom = scrollView.zoomScale
        scrollView.contentOffset = CGPoint(x: (center.x - worldOrigin.x) * zoom - scrollView.bounds.width / 2,
                                          y: (center.y - worldOrigin.y) * zoom - scrollView.bounds.height / 2)
        applying = false
        reloadViewport(force: true)
        rememberViewport()
    }

    private func rebaseIfNeeded() {
        guard !usingTool, editingText == nil, !model.selectionTools.zoomWritingEnabled else { return }
        let viewport = worldViewport
        let center = CGPoint(x: viewport.midX, y: viewport.midY)
        let local = CGPoint(x: center.x - worldOrigin.x, y: center.y - worldOrigin.y)
        if abs(local.x - windowSide / 2) > 1024 || abs(local.y - windowSide / 2) > 1024 { move(to: center) }
    }

    func reloadViewport(force: Bool = false) {
        guard initialized, !usingTool else { return }
        let ids = model.chunks(in: worldViewport.insetBy(dx: -512, dy: -512))
        guard force || ids != loadedIDs else { syncElements(); return }
        flush()
        guard !dirty else { return }
        let refreshedIDs = model.chunks(in: worldViewport.insetBy(dx: -512, dy: -512))
        do {
            let drawing = try model.drawing(for: refreshedIDs, relativeTo: worldOrigin)
            applying = true
            replaceFinishedInk(drawing)
            displayed = canvas.drawing
            loadedIDs = refreshedIDs
            renderedRevision = model.revision
            refreshInkMetadata()
            applying = false
            syncElements()
        } catch { applying = false; model.errorMessage = error.localizedDescription }
    }

    func localElement(_ element: PageElement) -> PageElement {
        var local = element
        local.frame.x -= worldOrigin.x; local.frame.y -= worldOrigin.y
        return local
    }
    func worldElement(_ element: PageElement) -> PageElement {
        var world = element
        world.frame.x += worldOrigin.x; world.frame.y += worldOrigin.y
        return world
    }
    private func syncElements() {
        guard initialized else { return }
        let viewport = worldViewport.insetBy(dx: -512, dy: -512)
        let visible = model.spec.elements.filter {
            CGRect(x: $0.frame.x, y: $0.frame.y, width: $0.frame.width, height: $0.frame.height).intersects(viewport)
                || editingText?.element.id == $0.id || model.selection == $0.id
        }
        let ids = Set(visible.map(\.id))
        for (id, element) in elementViews where !ids.contains(id) { element.removeFromSuperview(); elementViews[id] = nil }
        let renderer = PageRenderer(package: model.package, manifest: model.manifest, catalog: model.catalog)
        for element in visible {
            let local = localElement(element)
            let elementView: ElementView
            if let existing = elementViews[element.id] {
                elementView = existing
                if existing.element != local { existing.element = local }
            } else {
                elementView = ElementView.make(for: local, pageID: model.manifest.id, renderer: renderer, controller: self)
                elementViews[element.id] = elementView
                if element.kind == .tape { tapeLayer.addSubview(elementView) }
                else { elementsLayer.addSubview(elementView) }
            }
            elementView.superview?.bringSubviewToFront(elementView)
            elementView.setInteractive(model.mode == .text || model.mode == .select, mode: model.mode)
            elementView.isSelected = model.mode == .select && model.selection == element.id
        }
    }

    func elementHit(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard model.mode == .text || model.mode == .select,
              let hit = elementsLayer.hitTest(point, with: event), hit !== elementsLayer else { return nil }
        return hit
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var hit = touch.view
        while let view = hit { if view is ElementView { return false }; hit = view.superview }
        return true
    }
    @objc private func handleContentTap(_ gesture: UITapGestureRecognizer) {
        if model.mode == .select { select(nil); return }
        endTextEditing()
        let point = gesture.location(in: surface)
        let local = PageElement.text("", frame: Rect(x: point.x, y: point.y - 14, width: 280, height: 34), style: model.textStyle)
        model.addElement(worldElement(local))
        model.mode = .text
        syncElements()
        (elementViews[local.id] as? TextElementView)?.beginEditing()
    }
    func select(_ view: ElementView?) { model.selection = view?.element.id; syncElements() }
    func elementChanged(_ element: PageElement, pageID: UUID, undoable: Bool) { model.updateElement(worldElement(element), undoable: undoable) }
    func elementDeleted(_ id: UUID, pageID: UUID) { model.removeElement(id) }
    func elementDuplicated(_ element: PageElement, pageID: UUID) {
        var copy = worldElement(element); copy.id = UUID(); copy.frame.x += 20; copy.frame.y += 20
        copy.shape?.startAttachment = nil; copy.shape?.endAttachment = nil
        model.addElement(copy)
    }
    func arrangeElement(_ id: UUID, pageID: UUID, front: Bool) { model.arrangeElement(id, front: front) }
    func originalElement(_ id: UUID, pageID: UUID) -> PageElement? { model.spec.elements.first { $0.id == id }.map(localElement) }
    func applyTextStyle(color: String, to id: UUID, pageID: UUID) {
        guard var element = model.spec.elements.first(where: { $0.id == id }) else { return }
        element.text?.color = color
        model.updateElement(element)
    }
    func commitTextEdit(before: PageElement, after: PageElement?, pageID: UUID) {
        model.commitTextEdit(before: worldElement(before), after: after.map(worldElement))
    }
    func textStyleChanged(_ text: TextContent) { model.rememberTextStyle(text) }
    func textEditingBegan(_ element: TextElementView) {
        textInput.beginEditing(element, in: view)
        updateTextViewport()
    }
    func textEditingEnded() { textInput.didEndEditing(); updateTextViewport() }
    func endTextEditing() { if editingText != nil { textInput.endEditing(in: view) } }
    private func updateTextViewport() {
        let bottom = textInput.bottomObstruction(in: view)
        let insets = UIEdgeInsets(top: view.safeAreaInsets.top + (model.selectionTools.zoomWritingEnabled ? 112 : 0), left: 0, bottom: bottom, right: 0)
        if scrollView.contentInset != insets { scrollView.contentInset = insets }
        scrollView.scrollIndicatorInsets = insets
    }

    func historyDidChange() {
        if let manager = canvas.undoManager {
            NotificationCenter.default.post(name: .NSUndoManagerDidCloseUndoGroup, object: manager)
        }
    }
    func finishTextEditing() { endTextEditing(); model.mode = .view }
    func scrollToVisible(rect: CGRect, onPage pageID: UUID) {
        let zoom = scrollView.zoomScale
        let caret = CGRect(x: rect.minX * zoom, y: rect.minY * zoom, width: rect.width * zoom, height: rect.height * zoom)
        let target = CanvasViewportGeometry.caretTarget(caret, viewport: scrollView.bounds.size,
            insets: scrollView.contentInset, padding: CGSize(width: 20, height: 60))
        scrollView.scrollRectToVisible(target, animated: true)
    }

    @discardableResult func flush() -> Bool {
        commitTask?.cancel(); commitTask = nil
        guard dirty else { return true }
        selectionPublication = nil
        do {
            if !usingTool, !strokeProcessed, let original = toolBaseline, let configuration = strokeConfiguration {
                if cleanToolBaseline, configuration.circleToSelect, configuration.tool.inkType != nil,
                   canvas.drawing.strokes.count == original.strokes.count + 1,
                   let newest = canvas.drawing.strokes.last,
                   let region = EditingGestureClassifier.closedLoop(newest.path.map { $0.location.applying(newest.transform) }) {
                    applying = true
                    replaceFinishedInk(original)
                    displayed = canvas.drawing; applying = false
                    dirty = false; toolBaseline = nil; strokeConfiguration = nil
                    DispatchQueue.main.async { [weak self] in
                        guard let self, !self.isShuttingDown else { return }
                        self.perform(.activateLasso(rectangle: false)); self.mixedSelection.select(region.polygon)
                    }
                    refreshInkMetadata(); return true
                }
                let processed = WritingStrokeProcessor.processed(original: original, drawing: canvas.drawing, configuration: configuration)
                if !InkContentEquality.equal(processed, canvas.drawing) {
                    applying = true
                    replaceFinishedInk(processed)
                    displayed = canvas.drawing; applying = false
                }
                strokeProcessed = true
            }
            try model.commit(canvas.drawing, relativeTo: worldOrigin, replacing: loadedIDs)
            dirty = false
            toolBaseline = nil; strokeConfiguration = nil; strokeProcessed = false
            // Include newly created chunks in the next edit, even for a stroke crossing cells.
            loadedIDs = model.chunks(in: worldViewport.insetBy(dx: -512, dy: -512))
            renderedRevision = model.revision
            refreshInkMetadata()
            return true
        } catch {
            model.errorMessage = error.localizedDescription
            return false
        }
    }

    private func replaceFinishedInk(_ drawing: PKDrawing) {
        CanvasInkReplacement.apply(drawing, to: canvas, toolIsActive: usingTool) {
            !firstResponderSuspended && !isShuttingDown && model.isDrawing && view.window != nil
        }
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        cleanToolBaseline = flush(); toolBaseline = canvasView.drawing; strokeConfiguration = model.writingTools.configuration
        strokeProcessed = false; usingTool = true
    }
    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        usingTool = false; scheduleCommit()
        if strokeConfiguration?.tool == .eraser { model.writingTools.finishedErasing() }
        if let last = canvasView.drawing.strokes.last?.path.last {
            if model.selectionTools.zoomWritingEnabled {
                zoomWriting.strokeEnded(at: last.location.applying(canvasView.drawing.strokes.last!.transform))
            }
        }
    }
    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !applying, !InkContentEquality.equal(canvas.drawing, displayed) else { return }
        selectionPublication = nil
        displayed = canvas.drawing
        refreshInkMetadata()
        dirty = true
        scheduleCommit()
    }
    private func scheduleCommit() {
        commitTask?.cancel()
        commitTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, !self.usingTool else { return }
            self.flush()
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { surface }
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !applying, initialized else { return }
        rebaseIfNeeded(); reloadViewport()
    }
    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        if !applying { reloadViewport() }
        if mixedSelection.active { mixedSelection.overlay.displayScale = scrollView.zoomScale }
    }
    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateTextViewport()
        if editingText != nil { view.setNeedsLayout() }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if !applying, initialized { rememberViewport() }
    }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !applying, initialized, !decelerate { rememberViewport() }
    }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard !applying, initialized else { return }
        rebaseIfNeeded()
        reloadViewport()
        rememberViewport()
    }
    func rememberViewport() { let frame = worldViewport; model.rememberViewport(center: CGPoint(x: frame.midX, y: frame.midY), zoom: scrollView.zoomScale) }
    func shutDown() {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        mixedSelection.stop()
        if isViewLoaded {
            laserPointer.setEnabled(false)
            if model.selectionTools.eyedropperEnabled { eyedropper.setEnabled(false) }
            if model.selectionTools.zoomWritingEnabled { zoomWriting.setEnabled(false) }
        }
        endTextEditing()
        flush()
        if initialized, scrollView.bounds.width > 0, scrollView.bounds.height > 0 {
            rememberViewport()
        }
        picker.setVisible(false, forFirstResponder: canvas)
        commitTask?.cancel()
    }
}

final class WhiteboardInkCanvas: PKCanvasView {
    override var accessibilityValue: String? {
        get { "\(drawing.strokes.count) strokes" }
        set {}
    }
    weak var controller: WhiteboardCanvasController?
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, !isHidden, alpha > 0.01,
              self.point(inside: point, with: event) else { return nil }
        if let hit = controller?.elementHit(point, with: event) { return hit }
        if model?.mode == .text { return nil }
        return super.hitTest(point, with: event)
    }
    weak var model: WhiteboardModel? { didSet { inkUndo.model = model } }
    private let inkUndo = WhiteboardInkUndo()
    override var undoManager: UndoManager? { inkUndo }
}

/// PencilKit's UI uses file-backed history instead of registrations targeting discarded views.
final class WhiteboardInkUndo: UndoManager {
    weak var model: WhiteboardModel?
    override init() { super.init(); disableUndoRegistration() }
    override var canUndo: Bool { model?.canUndo ?? false }
    override var canRedo: Bool { model?.canRedo ?? false }
    override var undoActionName: String { canUndo ? "Ink" : "" }
    override var redoActionName: String { canRedo ? "Ink" : "" }
    override func undo() { model?.undo() }
    override func redo() { model?.redo() }
}

struct WhiteboardCanvasConfiguration: Equatable {
    let mode: EditorMode
    let fingerDrawing: Bool
    let revision: Int
    let selection: UUID?
    var writingRevision: Int = 0
    var selectionConfiguration: CanvasSelectionConfiguration? = nil
}

struct WhiteboardCanvasRepresentable: UIViewControllerRepresentable {
    let model: WhiteboardModel
    func makeUIViewController(context: Context) -> WhiteboardCanvasController { WhiteboardCanvasController(model: model) }
    func updateUIViewController(_ controller: WhiteboardCanvasController, context: Context) {
        controller.requestApply(WhiteboardCanvasConfiguration(mode: model.mode,
            fingerDrawing: model.fingerDrawing, revision: model.revision, selection: model.selection,
            writingRevision: model.writingTools.revision, selectionConfiguration: model.selectionTools.configuration))
    }
    static func dismantleUIViewController(_ controller: WhiteboardCanvasController, coordinator: ()) {
        withExtendedLifetime(controller) { controller.model.close() }
    }
}
