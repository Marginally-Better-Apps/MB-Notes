import NoteEngine
import PencilKit
import UIKit
import UniformTypeIdentifiers

/// A zoomable document with one page-local PencilKit canvas per visible page.
/// The model owns ink and undo by page ID, so views can be discarded while scrolling.
@MainActor
final class NoteCanvasController: UIViewController, PKCanvasViewDelegate, PKToolPickerObserver, UIGestureRecognizerDelegate, UIPencilInteractionDelegate, UIDropInteractionDelegate, NoteCanvasSession {
    let model: EditorModel
    let scrollView = NoteScrollView()
    private let underlay = UIView()
    private lazy var writing = WritingToolCoordinator(settings: model.writingTools)
    private var toolPicker: PKToolPicker { writing.picker }
    private lazy var viewport = NotePageViewport(controller: self, underlay: underlay, toolPicker: toolPicker)
    private var pageViews: [UUID: PageView] { viewport.pages }
    private lazy var ink = NoteInkCoordinator(controller: self)
    var layout: PageLayout { viewport.layout }
    private var didInitialZoom = false
    private var applyScheduled = false
    private var isShuttingDown = false
    private var appliedMode: EditorMode?
    private var firstResponderSuspended = false
    private lazy var keyboardResponderTrace = CanvasKeyboardResponderTrace(controller: self,
        mode: { [weak self] in self?.model.mode.rawValue ?? "none" },
        focusedCanvas: { [weak self] in self?.focusedCanvas })
    private var pickerObscuredHeight: CGFloat = 0
    private lazy var navigation = NoteNavigationCoordinator(controller: self)
    private let endPull = EndPullCoordinator()
    private let textInput = CanvasTextInputHost()
    private var lastEditingViewport: CGRect?
    private var editingText: TextElementView? { textInput.editingText }
    private weak var focusedCanvas: NoteCanvas?
    private lazy var textTap = UITapGestureRecognizer(target: self, action: #selector(handleTextTap(_:)))
    private lazy var replayTap = UITapGestureRecognizer(target: self, action: #selector(handleReplayTap(_:)))
    private lazy var deselectTap = UITapGestureRecognizer(target: self, action: #selector(handleDeselectTap(_:)))
    private lazy var undoTap = UITapGestureRecognizer(target: self, action: #selector(handleUndoTap))
    private lazy var redoTap = UITapGestureRecognizer(target: self, action: #selector(handleRedoTap))
    private lazy var zoomTap = UITapGestureRecognizer(target: self, action: #selector(handleZoomTap(_:)))
    private(set) var replayCutoff: Date?
    private var replayRecording: RecordingSummary?
    lazy var mixedSelection = CanvasSelectionCoordinator(host: self)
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
        pageRect: { [weak self] in self?.layout.frames[safe: self?.model.currentPageIndex ?? 0] ?? .zero },
        overview: { [weak self] in
            guard let self, let page = self.model.manifest.pages[safe: self.model.currentPageIndex] else { return nil }
            return self.model.renderer.image(for: page, width: 360, ink: self.model.drawing(for: page.id))
        }, onClose: { [weak self] in self?.perform(.zoomWriting(false)) },
        onViewportChanged: { [weak self] in self?.refreshInkMetadata() })

    var loadedPageIDs: Set<UUID> { Set(pageViews.keys) }

    func inkCanvas(onPage pageID: UUID) -> NoteCanvas? { pageViews[pageID]?.canvas }

    init(model: EditorModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }
    override var undoManager: UndoManager? { model.undoManager }

    override func viewDidLoad() {
        super.viewDidLoad()
        keyboardResponderTrace.start()
        view.backgroundColor = UIColor(AppTheme.current.canvasBackdrop)
        scrollView.model = model
        scrollView.accessibilityIdentifier = "note-canvas"
        scrollView.backgroundColor = .clear
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.maximumZoomScale = 5
        scrollView.minimumZoomScale = 0.25
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        // Pencil touches go to page canvases, never the document's scrolling gesture.
        scrollView.panGestureRecognizer.allowedTouchTypes = [UITouch.TouchType.direct.rawValue as NSNumber]
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        scrollView.addSubview(underlay)
        view.addSubview(endPull.badge)
        installGestures()
        scrollView.addInteraction(UIPencilInteraction(delegate: self))
        scrollView.addInteraction(UIDropInteraction(delegate: self))
        toolPicker.colorUserInterfaceStyle = .light
        toolPicker.addObserver(self)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChange(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChange(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
        rebuildPages()
        apply()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        applyMode(force: true)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard layout.documentSize.width > 0, scrollView.bounds.width > 0 else { return }
        scrollView.minimumZoomScale = min(0.5, fitZoom * 0.6)
        if !didInitialZoom {
            didInitialZoom = true
            scrollView.setZoomScale(min(fitZoom, 1.8), animated: false)
            scroll(toPage: model.currentPageIndex, animated: false)
        }
        updateZoomLayout()
        syncVisiblePages()
        refreshInkMetadata()
        if mixedSelection.active { mixedSelection.update() }
        if let editingText, !isShuttingDown {
            let viewport = CGRect(origin: .zero, size: scrollView.bounds.size).inset(by: scrollView.contentInset)
            if lastEditingViewport != viewport {
                lastEditingViewport = viewport
                if viewport.width > 0, viewport.height > 0 { editingText.revealCaret() }
            }
        } else {
            lastEditingViewport = nil
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        let page = model.currentPageIndex
        let editing = editingText != nil
        coordinator.animate(alongsideTransition: nil) { _ in
            self.updateZoomLayout()
            if editing {
                // Keep typed text at the same scale while the keyboard changes orientation.
                self.editingText?.revealCaret()
            } else {
                self.scrollView.setZoomScale(min(self.fitZoom, 1.8), animated: false)
                self.scroll(toPage: page, animated: false)
            }
        }
    }

    // MARK: Syncing with the model

    func requestApply() {
        guard !applyScheduled, !isShuttingDown else { return }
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
        if viewport.renderedVersion != model.layoutVersion || viewport.renderedAxis != model.pageAxis { rebuildPages() }
        zoomTap.isEnabled = model.mode != .pen || !model.fingerDrawing
        applyMode()
        if let target = model.pendingScroll {
            model.pendingScroll = nil
            view.layoutIfNeeded()
            scroll(toPage: target)
        }
        if !model.convertMode { ink.cancelConversion() }
        syncSelection()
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
        writing.apply(to: pageViews.values.map(\.canvas))
        let mode = replayCutoff == nil ? model.mode : .view
        let touches = model.selectionTools.isActive || (mode == .pen && model.fingerDrawing) ? 2 : 1
        if scrollView.panGestureRecognizer.minimumNumberOfTouches != touches {
            scrollView.panGestureRecognizer.minimumNumberOfTouches = touches
        }
        for page in pageViews.values { configure(page, mode: mode) }
        navigation.recordCanvasState()
        guard force || appliedMode != mode else { return }
        appliedMode = mode
        textTap.isEnabled = mode == .text
        traceInteraction("mode=\(mode.rawValue) textTap=\(textTap.isEnabled) attached=\(view.window != nil)")
        deselectTap.isEnabled = mode == .select
        replayTap.isEnabled = replayCutoff != nil
        if mode == .pen {
            focusCurrentPage()
        } else {
            if let focusedCanvas { toolPicker.setVisible(false, forFirstResponder: focusedCanvas) }
            let ended = view.endEditing(true)
            // UIView.endEditing only walks views. UIKit can promote this
            // paste-capable controller after a text view ends its input session.
            if isFirstResponder { resignFirstResponder() }
            if textInput.responderTracingEnabled {
                traceKeyboardResponders("mode-" + mode.rawValue, ended: ended)
                DispatchQueue.main.async { [weak self] in
                    self?.traceKeyboardResponders("mode-next")
                }
            }
        }
    }

    private func traceKeyboardResponders(_ event: String, ended: Bool? = nil) {
        textInput.traceResponders(event, in: view, canvases: pageViews.values.map(\.canvas),
                                  focusedCanvas: focusedCanvas, ended: ended)
    }

    private func configure(_ page: PageView, mode: EditorMode) {
        page.setMode(mode, interactive: (mode == .text || mode == .select) && replayCutoff == nil)
        page.canvas.drawingPolicy = model.fingerDrawing ? .anyInput : .pencilOnly
        page.canvas.drawingGestureRecognizer.isEnabled = mode == .pen
        writing.configure(page.canvas)
    }

    private func focus(_ canvas: NoteCanvas) {
        guard !firstResponderSuspended, !isShuttingDown else { return }
        if focusedCanvas === canvas, canvas.isFirstResponder, toolPicker.isVisible { return }
        focusedCanvas = canvas
        if view.window != nil, replayCutoff == nil, model.mode == .pen {
            canvas.becomeFirstResponder()
            toolPicker.setVisible(true, forFirstResponder: canvas)
        }
    }

    func focusCurrentPage() {
        guard let page = model.manifest.pages[safe: model.currentPageIndex], let canvas = pageViews[page.id]?.canvas else { return }
        focus(canvas)
    }

    func restoreFirstResponder() {
        guard !isShuttingDown else { return }
        writing.restoreAfterModal(to: pageViews.values.map(\.canvas)) {
            view.endEditing(true)
            if isFirstResponder { resignFirstResponder() }
            firstResponderSuspended = false
            if model.mode == .pen, replayCutoff == nil { focusCurrentPage() }
        }
    }

    /// Modal fields own keyboard focus until their presentation finishes.
    func suspendFirstResponder() {
        writing.suspendPickerAdoption()
        firstResponderSuspended = true
        endTextEditing()
        if let focusedCanvas { toolPicker.setVisible(false, forFirstResponder: focusedCanvas) }
        view.endEditing(true)
    }

    /// Finishes pending edits before closing and stops work tied to the editor's lifetime.
    func shutDown() {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        keyboardResponderTrace.stop()
        mixedSelection.stop()
        if isViewLoaded {
            laserPointer.setEnabled(false)
            if model.selectionTools.eyedropperEnabled { eyedropper.setEnabled(false) }
            if model.selectionTools.zoomWritingEnabled { zoomWriting.setEnabled(false) }
        }
        endTextEditing()
        flushInk()
        ink.shutDown()
        cancelEndPull()
        if let focusedCanvas { toolPicker.setVisible(false, forFirstResponder: focusedCanvas) }
    }

    private func rebuildPages() { viewport.rebuild() }
    var documentViewport: CGRect { viewport.documentViewport }
    func syncVisiblePages() { viewport.syncVisiblePages() }

    var retainedPageIDs: Set<UUID> {
        var retained = ink.toolsInUse
        if model.mode == .pen, (scrollView.isDragging || scrollView.isDecelerating), let focusedCanvas {
            retained.insert(focusedCanvas.pageID)
        }
        if let editingText { retained.insert(editingText.pageID) }
        if let pageID = mixedSelection.selectedPageID, mixedSelection.active { retained.insert(pageID) }
        return retained
    }

    func finishViewportRebuild() {
        updateZoomLayout()
        appliedMode = nil
        syncVisiblePages()
        applyMode()
    }

    func configureLoadedPage(_ page: PageView) {
        setDrawing(replayDrawing(onPage: page.canvas.pageID), on: page.canvas)
        configure(page, mode: replayCutoff == nil ? model.mode : .view)
    }

    func viewportDidSyncPages() {
        syncSelection()
        if appliedMode == .pen, ink.toolsInUse.isEmpty { focusCurrentPage() }
    }

    func willDiscardCanvas(_ canvas: NoteCanvas) {
        if focusedCanvas === canvas {
            toolPicker.setVisible(false, forFirstResponder: canvas)
            canvas.resignFirstResponder()
            focusedCanvas = nil
        }
        ink.discardPage(canvas.pageID)
    }

    func reloadElements(page index: Int) { viewport.reloadElements(page: index) }
    func refreshBackgrounds() { viewport.refreshBackgrounds() }

    // MARK: Ink

    var acceptsInkUpdates: Bool { replayCutoff == nil && viewport.renderedVersion == model.layoutVersion }
    var permitsInkFocus: Bool {
        !firstResponderSuspended && !isShuttingDown && replayCutoff == nil && model.mode == .pen && view.window != nil
    }

    private func setDrawing(_ drawing: PKDrawing, on canvas: NoteCanvas) { ink.setDrawing(drawing, on: canvas) }

    func canReplaceInkCanvas(_ canvas: NoteCanvas) -> Bool {
        let state = canvas.drawingGestureRecognizer.state
        return !ink.toolsInUse.contains(canvas.pageID) && state != .began && state != .changed
    }

    func reloadInk(onPage pageID: UUID) {
        ink.discardPendingInk(onPage: pageID)
        if !viewport.replaceInkCanvas(onPage: pageID), let canvas = pageViews[pageID]?.canvas {
            setDrawing(replayDrawing(onPage: pageID), on: canvas)
        }
        refreshInkMetadata()
    }

    func flushInk(notify: Bool = true) { ink.flushInk(notify: notify); refreshInkMetadata() }
    func flushInk(onPage pageID: UUID, notify: Bool = true) { ink.flushInk(onPage: pageID, notify: notify); refreshInkMetadata() }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        guard let canvas = canvasView as? NoteCanvas, pageViews[canvas.pageID]?.canvas === canvas,
              replayCutoff == nil else { return }
        ink.beganUsingTool(canvas)
        if let index = model.manifest.pages.firstIndex(where: { $0.id == canvas.pageID }) { model.currentPageIndex = index }
        focus(canvas)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        guard let canvas = canvasView as? NoteCanvas, pageViews[canvas.pageID]?.canvas === canvas else { return }
        ink.endedUsingTool(canvas)
        if model.selectionTools.zoomWritingEnabled, let stroke = canvasView.drawing.strokes.last, let last = stroke.path.last {
            let pageOffset = layout.frames[safe: model.currentPageIndex]?.origin ?? .zero
            let point = last.location.applying(stroke.transform)
            zoomWriting.strokeEnded(at: CGPoint(x: point.x + pageOffset.x, y: point.y + pageOffset.y))
        }
        refreshInkMetadata()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard let canvas = canvasView as? NoteCanvas, pageViews[canvas.pageID]?.canvas === canvas else { return }
        ink.drawingDidChange(canvas)
        refreshInkMetadata()
    }

    static func strokes(for shape: StrokeBeautifier.Shape, ink: PKInk, width: CGFloat) -> [PKStroke] {
        NoteInkCoordinator.strokes(for: shape, ink: ink, width: width)
    }

    // MARK: Undo and gestures

    private func installGestures() {
        textTap.delegate = self
        scrollView.addGestureRecognizer(textTap)
        scrollView.addGestureRecognizer(replayTap)
        replayTap.isEnabled = false
        deselectTap.delegate = self
        scrollView.addGestureRecognizer(deselectTap)

        undoTap.numberOfTouchesRequired = 2
        redoTap.numberOfTouchesRequired = 3
        zoomTap.numberOfTapsRequired = 2
        for gesture in [undoTap, redoTap, zoomTap] {
            gesture.allowedTouchTypes = [UITouch.TouchType.direct.rawValue as NSNumber]
            gesture.delegate = self
            scrollView.addGestureRecognizer(gesture)
        }
        undoTap.require(toFail: redoTap)
        for tap in [undoTap, redoTap] {
            tap.require(toFail: scrollView.panGestureRecognizer)
            if let pinch = scrollView.pinchGestureRecognizer { tap.require(toFail: pinch) }
        }
        updateGestureSettings()
    }

    func updateGestureSettings() {
        let enabled = UserDefaults.standard.object(forKey: "tapUndoGestures") as? Bool ?? true
        for gesture in [undoTap, redoTap] {
            let active = enabled && !navigation.blocksHistoryGestures
            if gesture.isEnabled != active { gesture.isEnabled = active }
        }
    }

    @objc private func handleUndoTap() {
        ink.dropAccidentalDot(on: focusedCanvas)
        model.undo()
    }

    @objc private func handleRedoTap() {
        ink.dropAccidentalDot(on: focusedCanvas)
        model.redo()
    }

    @objc private func handleZoomTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: underlay)
        if abs(scrollView.zoomScale - fitZoom) < fitZoom * 0.08 {
            let target = min(scrollView.maximumZoomScale, fitZoom * 2)
            let size = CGSize(width: scrollView.bounds.width / target, height: scrollView.bounds.height / target)
            let origin = CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2)
            scrollView.zoom(to: CGRect(origin: origin, size: size), animated: true)
        } else {
            zoomToFit(animated: true)
        }
    }

    func zoomToFit(animated: Bool) {
        let page = model.currentPageIndex
        scrollView.setZoomScale(fitZoom, animated: animated)
        scroll(toPage: page, animated: animated)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === zoomTap {
            var touchedView = touch.view
            while let current = touchedView, current !== scrollView {
                // Object taps and short drags belong to the object. A preceding
                // selection tap must not turn its drag into document zoom.
                if current is ElementView || current is UITextView { return false }
                touchedView = current.superview
            }
        }
        if gestureRecognizer === textTap || gestureRecognizer === deselectTap || isHistoryGesture(gestureRecognizer) {
            // A tap on an existing element edits or selects it rather than placing or clearing.
            var touchedView = touch.view
            while let current = touchedView, current !== scrollView {
                if current is ElementView || current is UITextView {
                    if gestureRecognizer === textTap { traceInteraction("text tap rejected existing \(type(of: current))") }
                    return false
                }
                touchedView = current.superview
            }
        }
        if gestureRecognizer === textTap { traceInteraction("text tap received by \(String(describing: touch.view.map { type(of: $0) }))") }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // A pinch or pan owns its entire touch sequence, including finger release.
        !isHistoryGesture(gestureRecognizer) && !isHistoryGesture(other)
    }

    private func isHistoryGesture(_ gesture: UIGestureRecognizer) -> Bool {
        [undoTap, redoTap].contains { $0 === gesture }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isHistoryGesture(gestureRecognizer) else { return true }
        return !scrollView.isZooming && !scrollView.isDragging && ink.toolsInUse.isEmpty && editingText == nil
    }

    // MARK: Apple Pencil

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        guard !toolPicker.isVisible else { return }
        switch UIPencilInteraction.preferredTapAction {
        case .switchEraser:
            guard let canvas = focusedCanvas else { return }
            canvas.tool = canvas.tool is PKEraserTool ? PKInkingTool(.pen, color: .black, width: 3) : PKEraserTool(.bitmap)
        case .switchPrevious, .showColorPalette, .showInkAttributes:
            model.mode = .pen
        default:
            break
        }
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended, !toolPicker.isVisible else { return }
        model.mode = .pen
    }

    // MARK: Tool picker and keyboard insets

    nonisolated func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) {
        Task { @MainActor in
            self.updatePickerLayout(isVisible: toolPicker.isVisible, obscuredFrame: toolPicker.frameObscured(in: self.view))
        }
    }

    nonisolated func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) {
        Task { @MainActor in
            self.updatePickerLayout(isVisible: toolPicker.isVisible, obscuredFrame: toolPicker.frameObscured(in: self.view))
        }
    }

    /// Movable pickers report a null frame. Reserve space for their default bottom position.
    func updatePickerLayout(isVisible: Bool, obscuredFrame: CGRect) {
        let height = isVisible ? (obscuredFrame.isNull ? min(140, view.bounds.height / 4) : obscuredFrame.height) : 0
        updatePickerObscuredHeight(height)
    }

    /// Keep a fitted page above the picker, without changing a zoom the user chose.
    private func updatePickerObscuredHeight(_ height: CGFloat) {
        guard pickerObscuredHeight != height else { return }
        let wasFitted = didInitialZoom && abs(scrollView.zoomScale - fitZoom) < fitZoom * 0.08
        let page = model.currentPageIndex
        pickerObscuredHeight = height
        updateZoomLayout()
        if wasFitted {
            scrollView.setZoomScale(min(fitZoom, 1.8), animated: false)
            scroll(toPage: page, animated: false)
        }
    }

    @objc private func keyboardWillChange(_ note: Notification) {
        // Keyboard notifications arrive before the host finishes resizing. Read the layout
        // guide during layout instead of storing an overlap computed against the old frame.
        view.setNeedsLayout()
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.view.layoutIfNeeded()
            self.updateZoomLayout()
            self.editingText?.revealCaret()
        }
    }

    // MARK: Zoom and scrolling

    /// Side by side fits the whole page; continuous fits the width.
    var fitZoom: CGFloat {
        guard layout.documentSize.width > 0, scrollView.bounds.width > 0 else { return 1 }
        let frame = layout.frames[safe: model.currentPageIndex] ?? layout.frames.first ?? CGRect(x: 0, y: 0, width: 612, height: 792)
        let safe = view.safeAreaInsets
        let availableWidth = scrollView.bounds.width - 16
        let availableHeight = scrollView.bounds.height - safe.top - max(safe.bottom, pickerObscuredHeight)
            - (model.selectionTools.zoomWritingEnabled ? 112 : 0) - 16
        switch layout.axis {
        case .vertical: return availableWidth / layout.documentSize.width
        case .horizontal: return min(availableWidth / frame.width, availableHeight / frame.height)
        }
    }

    func updateZoomLayout() {
        let zoom = scrollView.zoomScale
        let contentSize = CGSize(width: layout.documentSize.width * zoom, height: layout.documentSize.height * zoom)
        if scrollView.contentSize != contentSize { scrollView.contentSize = contentSize }
        let safe = view.safeAreaInsets
        let first = layout.frames.first
        let last = layout.frames.last
        let left = layout.axis == .horizontal ? max(0, scrollView.bounds.width / 2 - (first?.midX ?? 0) * zoom) : max(0, (scrollView.bounds.width - contentSize.width) / 2)
        let right = layout.axis == .horizontal ? max(0, scrollView.bounds.width / 2 - (layout.documentSize.width - (last?.midX ?? 0)) * zoom) : left
        let bottom = max(pickerObscuredHeight, textInput.bottomObstruction(in: view))
        let vertical = layout.axis == .horizontal ? max(0, (scrollView.bounds.height - safe.top - bottom - layout.documentSize.height * zoom) / 2) : 0
        let top = safe.top + vertical + (model.selectionTools.zoomWritingEnabled ? 112 : 0)
        let insets = UIEdgeInsets(top: top, left: left, bottom: bottom + vertical, right: right)
        if scrollView.contentInset != insets { scrollView.contentInset = insets }
        scrollView.scrollIndicatorInsets = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateZoomLayout()
        if editingText != nil { view.setNeedsLayout() }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        scrollView === self.scrollView ? underlay : nil
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        navigation.scrollViewDidZoom(scrollView)
        if mixedSelection.active { mixedSelection.overlay.displayScale = scrollView.zoomScale }
    }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { navigation.scrollViewWillBeginZooming(scrollView, with: view) }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { navigation.scrollViewDidEndZooming(scrollView, with: view, atScale: scale) }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { navigation.scrollViewDidScroll(scrollView) }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { navigation.scrollViewWillBeginDragging(scrollView) }
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        navigation.scrollViewWillEndDragging(scrollView, withVelocity: velocity, targetContentOffset: targetContentOffset)
    }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { navigation.scrollViewDidEndDecelerating(scrollView) }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { navigation.scrollViewDidEndScrollingAnimation(scrollView) }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { navigation.scrollViewDidEndDragging(scrollView, willDecelerate: decelerate) }

    var isUpdatingViewport: Bool { viewport.isUpdating }
    var endPullHasAddedPage: Bool { endPull.hasAddedPage }
    func beginEndPullDrag() { endPull.beginDrag() }
    func updatePageContentScale(_ scale: CGFloat) { for page in pageViews.values { page.updateContentScale(scale) } }

    func updateEndPull(distance: CGFloat, isDragging: Bool) {
        let eligible = isDragging && distance >= 48 && replayCutoff == nil && editingText == nil
            && ink.toolsInUse.isEmpty && model.currentPageIndex == model.pageCount - 1
        let horizontal = layout.axis == .horizontal
        let safe = view.safeAreaInsets
        let frame = CGRect(x: horizontal ? max(8, view.bounds.width - 56) : (view.bounds.width - 48) / 2,
                           y: horizontal ? view.bounds.midY - 24 : view.bounds.height - max(safe.bottom, pickerObscuredHeight) - 56,
                           width: 48, height: 48)
        endPull.update(eligible: eligible, frame: frame) { [weak self] in
            self?.navigation.appendPageAfterPull()
        }
    }

    func cancelEndPull() { endPull.cancel() }

    func scroll(toPage index: Int, animated: Bool = true) { navigation.scroll(toPage: index, animated: animated) }

    /// Scrolls so a rect on a page (page coordinates) is visible, used for the text caret.
    func scrollToVisible(rect: CGRect, onPage pageID: UUID) {
        guard let index = model.manifest.pages.firstIndex(where: { $0.id == pageID }), let frame = layout.frames[safe: index] else { return }
        let zoom = scrollView.zoomScale
        let doc = rect.offsetBy(dx: frame.minX, dy: frame.minY)
        let caret = CGRect(x: doc.minX * zoom, y: doc.minY * zoom, width: doc.width * zoom, height: doc.height * zoom)
        let target = CanvasViewportGeometry.caretTarget(caret, viewport: scrollView.bounds.size,
            insets: scrollView.contentInset, padding: CGSize(width: 40, height: 60))
        scrollView.scrollRectToVisible(target, animated: true)
    }

    /// The center of the visible part of a page, in page coordinates.
    func visibleCenter(onPage index: Int) -> CGPoint? {
        guard let frame = layout.frames[safe: index] else { return nil }
        let overlap = documentViewport.intersection(frame)
        let center = overlap.isNull ? CGPoint(x: frame.midX, y: frame.midY) : CGPoint(x: overlap.midX, y: overlap.midY)
        return CGPoint(x: center.x - frame.minX, y: center.y - frame.minY)
    }

    /// Converts a canvas point to a page index and page coordinates.
    func pageLocation(of point: CGPoint) -> (index: Int, point: CGPoint)? {
        let doc = underlay.convert(point, from: scrollView)
        guard let index = layout.frames.firstIndex(where: { $0.contains(doc) }) else { return nil }
        return (index, CGPoint(x: doc.x - layout.frames[index].minX, y: doc.y - layout.frames[index].minY))
    }

    // MARK: Elements

    @objc private func handleTextTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: scrollView)
        traceInteraction("text tap point=\(point) document=\(underlay.convert(point, from: scrollView)) zoom=\(scrollView.zoomScale) mode=\(model.mode.rawValue)")
        guard let location = pageLocation(of: point) else {
            traceInteraction("text tap outside document frames=\(layout.frames)")
            return
        }
        guard let id = model.addText(at: location.point, onPage: location.index) else { return }
        traceInteraction("text created page=\(location.index) loaded=\(pageViews[model.manifest.pages[location.index].id] != nil)")
        pageViews[model.manifest.pages[location.index].id]?.beginEditing(id)
    }

    private func traceInteraction(_ message: @autoclosure () -> String) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES" else { return }
        print("[Canvas interaction] \(message())")
    }

    @objc private func handleDeselectTap(_ gesture: UITapGestureRecognizer) {
        select(nil)
    }

    func select(_ view: ElementView?) {
        if let view {
            model.selection = ElementSelection(pageID: view.pageID, elementID: view.element.id)
        } else {
            model.selection = nil
        }
        syncSelection()
    }

    func syncSelection() {
        for page in pageViews.values {
            for (id, view) in page.elementViews {
                view.isSelected = model.selection?.elementID == id && model.mode == .select
            }
        }
    }

    func elementChanged(_ element: PageElement, pageID: UUID, undoable: Bool = true) {
        model.updateElement(element, onPage: pageID, undoable: undoable)
    }

    func elementDeleted(_ id: UUID, pageID: UUID) {
        model.removeElement(id, onPage: pageID)
    }

    func elementDuplicated(_ element: PageElement, pageID: UUID) {
        guard let index = model.manifest.pages.firstIndex(where: { $0.id == pageID }) else { return }
        var copy = element
        copy.id = UUID()
        copy.frame.x += 20
        copy.frame.y += 20
        copy.shape?.startAttachment = nil; copy.shape?.endAttachment = nil
        model.addElement(copy, toPage: index)
    }

    func applyTextStyle(color: String, to id: UUID, pageID: UUID) {
        model.applyTextStyle(color: color, to: id, onPage: pageID)
    }

    func commitTextEdit(before: PageElement, after: PageElement?, pageID: UUID) {
        model.commitTextEdit(before: before, after: after, onPage: pageID)
    }

    func textStyleChanged(_ text: TextContent) {
        model.rememberTextStyle(text)
    }

    func textEditingBegan(_ view: TextElementView) {
        textInput.beginEditing(view, in: self.view)
        updateZoomLayout()
    }

    func textEditingEnded() {
        textInput.didEndEditing()
        updateZoomLayout()
    }

    func endTextEditing() {
        textInput.endEditing(in: view)
        if isFirstResponder { resignFirstResponder() }
    }

    /// Deletes the selected element, for the keyboard's Delete key.
    func deleteSelection() {
        if mixedSelection.active { mixedSelection.perform(.delete); return }
        guard let selection = model.selection else { return }
        model.removeElement(selection.elementID, onPage: selection.pageID)
    }

    // MARK: Paste and drop

    // Canvas and text views own input. Menu restoration must not promote this
    // controller into the text keyboard's previous input session. Paste actions
    // still reach its handler through the active view's responder chain.
    override var canBecomeFirstResponder: Bool { false }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)) {
            return UIPasteboard.general.hasImages || UIPasteboard.general.hasStrings
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func paste(_ sender: Any?) {
        guard !isShuttingDown else { return }
        let board = UIPasteboard.general
        if let image = board.image, let data = image.pngData() {
            model.addImage(data)
        } else if let string = board.string {
            let index = model.currentPageIndex
            let center = visibleCenter(onPage: index) ?? CGPoint(x: 100, y: 100)
            if let id = model.addText(at: CGPoint(x: max(24, center.x - 160), y: center.y), onPage: index),
               let page = model.manifest.pages[safe: index],
               var element = page.elements.first(where: { $0.id == id }) {
                element.text?.string = string
                model.updateElement(element, onPage: page.id, undoable: false)
            }
        }
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        session.hasItemsConforming(toTypeIdentifiers: [UTType.image.identifier, UTType.plainText.identifier])
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        for item in session.items {
            if item.itemProvider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                item.itemProvider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] data, _ in
                    guard let data else { return }
                    Task { @MainActor [weak self] in
                        guard let self, !self.isShuttingDown else { return }
                        self.model.addImage(data)
                    }
                }
            } else if item.itemProvider.canLoadObject(ofClass: NSString.self) {
                _ = item.itemProvider.loadObject(ofClass: NSString.self) { [weak self] object, _ in
                    guard let string = object as? String else { return }
                    Task { @MainActor [weak self] in
                        guard let self, !self.isShuttingDown else { return }
                        UIPasteboard.general.string = string
                        self.paste(nil)
                    }
                }
            }
        }
    }

    // MARK: Ink replay

    /// Fades future ink on loaded pages; newly visible pages use the same replay cutoff.
    func showReplay(until date: Date?, recording: RecordingSummary?) {
        if date == nil || recording == nil {
            guard replayCutoff != nil else { return }
            replayCutoff = nil
            replayRecording = nil
        } else {
            if replayCutoff == nil { flushInk() }
            replayCutoff = date
            replayRecording = recording
        }
        for (id, page) in pageViews { setDrawing(replayDrawing(onPage: id), on: page.canvas) }
        applyMode(force: true)
    }

    private func replayDrawing(onPage pageID: UUID) -> PKDrawing {
        let drawing = model.drawing(for: pageID)
        guard let date = replayCutoff, let recording = replayRecording else { return drawing }
        let start = recording.startedAt
        let end = recording.wallClock(forAudioTime: recording.duration).addingTimeInterval(5)
        let strokes = drawing.strokes.map { stroke -> PKStroke in
            let created = stroke.path.creationDate
            guard created >= start, created <= end, created > date else { return stroke }
            let ink = PKInk(stroke.ink.inkType, color: stroke.ink.color.withAlphaComponent(0.14))
            return PKStroke(ink: ink, path: stroke.path, transform: stroke.transform, mask: stroke.mask)
        }
        return PKDrawing(strokes: strokes)
    }

    @objc private func handleReplayTap(_ gesture: UITapGestureRecognizer) {
        guard let location = pageLocation(of: gesture.location(in: scrollView)),
              let page = model.manifest.pages[safe: location.index] else { return }
        let candidates = model.drawing(for: page.id).strokes.filter { $0.renderBounds.insetBy(dx: -12, dy: -12).contains(location.point) }
        guard let stroke = candidates.max(by: { $0.path.creationDate < $1.path.creationDate }) else { return }
        model.recording.seek(toStrokeDate: stroke.path.creationDate)
    }
}
