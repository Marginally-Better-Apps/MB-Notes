import NoteEngine
import UIKit
import SwiftUI

/// A movable sticker, image, or text box on a page. Frames are in page points.
class ElementView: UIView, UIGestureRecognizerDelegate, UIContextMenuInteractionDelegate {
    var element: PageElement {
        didSet { applyGeometry(); updateGestureAvailability(); elementDidChange() }
    }
    let pageID: UUID
    let renderer: PageRenderer
    weak var controller: (any ElementEditingController)?
    var isSelected = false {
        didSet { if oldValue != isSelected { updateSelectionAppearance() } }
    }
    private var pan: UIPanGestureRecognizer!
    private var pinch: UIPinchGestureRecognizer!
    private var rotate: UIRotationGestureRecognizer!
    private var tap: UITapGestureRecognizer!
    private var startFrame = Rect(x: 0, y: 0, width: 0, height: 0)
    private var startRotation = 0.0
    private var mode = EditorMode.view
    private var resizeCorner: Int?
    private struct DragOrigin {
        let point: CGPoint
        weak var parent: UIView?
        var correction = CGPoint.zero
        var initiallySingleTouch = true
    }
    private var dragOrigins: [ObjectIdentifier: DragOrigin] = [:]
    private let handles: [UIView] = (0..<4).map { _ in UIView() }

    static func make(for element: PageElement, pageID: UUID, renderer: PageRenderer, controller: (any ElementEditingController)?) -> ElementView {
        switch element.kind {
        case .text: return TextElementView(element: element, pageID: pageID, renderer: renderer, controller: controller)
        case .sticker, .image: return ArtElementView(element: element, pageID: pageID, renderer: renderer, controller: controller)
        case .shape: return ShapeElementView(element: element, pageID: pageID, renderer: renderer, controller: controller)
        case .tape: return TapeElementView(element: element, pageID: pageID, renderer: renderer, controller: controller)
        }
    }

    init(element: PageElement, pageID: UUID, renderer: PageRenderer, controller: (any ElementEditingController)?) {
        self.element = element
        self.pageID = pageID
        self.renderer = renderer
        self.controller = controller
        super.init(frame: .zero)
        pan = CanvasPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        rotate = UIRotationGestureRecognizer(target: self, action: #selector(handleRotate(_:)))
        tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        for gesture in [pan!, pinch!, rotate!, tap!] as [UIGestureRecognizer] {
            gesture.delegate = self
            addGestureRecognizer(gesture)
        }
        addInteraction(UIContextMenuInteraction(delegate: self))
        for (index, handle) in handles.enumerated() {
            handle.backgroundColor = .white
            handle.layer.cornerRadius = 22
            handle.layer.borderWidth = 1.5
            handle.layer.borderColor = tintColor.cgColor
            handle.isHidden = true
            handle.isUserInteractionEnabled = true
            handle.tag = index
            handle.isAccessibilityElement = true
            handle.accessibilityLabel = ["Top left", "Top right", "Bottom right", "Bottom left"][index] + " resize handle"
            handle.accessibilityIdentifier = "resize-handle-\(index)"
            let resize = CanvasPanGestureRecognizer(target: self, action: #selector(handleResize(_:)))
            resize.maximumNumberOfTouches = 1
            resize.delegate = self
            handle.addGestureRecognizer(resize)
            let dot = UIView(frame: CGRect(x: 17, y: 17, width: 10, height: 10))
            dot.backgroundColor = .white
            dot.layer.cornerRadius = 5
            dot.layer.borderWidth = 1.5
            dot.layer.borderColor = tintColor.cgColor
            dot.isUserInteractionEnabled = false
            handle.backgroundColor = .clear
            handle.layer.borderWidth = 0
            handle.addSubview(dot)
            addSubview(handle)
        }
        applyGeometry()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func applyGeometry() {
        transform = .identity
        bounds = CGRect(x: 0, y: 0, width: element.frame.width, height: element.frame.height)
        center = CGPoint(x: element.frame.x + element.frame.width / 2, y: element.frame.y + element.frame.height / 2)
        transform = CGAffineTransform(rotationAngle: element.rotation)
        layoutHandles()
    }

    private func layoutHandles() {
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: bounds.width, y: 0), CGPoint(x: bounds.width, y: bounds.height), CGPoint(x: 0, y: bounds.height)]
        for (handle, corner) in zip(handles, corners) {
            handle.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
            handle.center = corner
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.contains(point) || (isSelected && handles.contains { !$0.isHidden && $0.frame.contains(point) })
    }

    func elementDidChange() {}

    /// Explicit width edits may reflow text; loading stored geometry never does.
    func resizedHeight(width: Double, proposedHeight: Double) -> Double { proposedHeight }

    func setInteractive(_ interactive: Bool, mode: EditorMode) {
        self.mode = mode
        isUserInteractionEnabled = interactive
        updateGestureAvailability()
        if mode != .select { isSelected = false }
        updateSelectionAppearance()
    }

    private func updateGestureAvailability() {
        guard pan != nil else { return }
        let selecting = mode == .select
        if !selecting || element.editingLocked { dragOrigins.removeAll() }
        pan.isEnabled = selecting && !element.editingLocked
        pinch.isEnabled = selecting && !element.editingLocked
        rotate.isEnabled = selecting && !element.editingLocked
        tap.isEnabled = selecting
        updateSelectionAppearance()
    }

    private func updateSelectionAppearance() {
        if isSelected { accessibilityTraits.insert(.selected) }
        else { accessibilityTraits.remove(.selected) }
        layer.borderWidth = isSelected ? 1.5 : 0
        layer.borderColor = tintColor.withAlphaComponent(0.9).cgColor
        handles.forEach { $0.isHidden = !isSelected || element.editingLocked; $0.subviews.first?.layer.borderColor = tintColor.cgColor }
        bringSubviewsToFront()
    }

    private func bringSubviewsToFront() {
        handles.forEach(bringSubviewToFront)
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        updateSelectionAppearance()
    }

    func updateContentScale(_ scale: CGFloat) {
        func apply(_ view: UIView) {
            view.contentScaleFactor = scale
            view.layer.contentsScale = scale
            view.setNeedsDisplay()
            view.subviews.forEach(apply)
        }
        apply(self)
    }

    private func commit() {
        controller?.elementChanged(element, pageID: pageID)
    }

    @objc private func handleTap() {
        controller?.select(self)
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            traceDrag("pan began", gesture: gesture)
            startFrame = element.frame
            controller?.select(self)
            beginDrag(gesture)
            applyMove(dragTranslation(gesture))
        case .changed:
            applyMove(dragTranslation(gesture))
        case .ended:
            traceDrag("pan ended", gesture: gesture)
            // A short drag may begin and end without a changed callback.
            applyMove(dragTranslation(gesture))
            dragOrigins.removeValue(forKey: ObjectIdentifier(gesture))
            commit()
        case .cancelled:
            traceDrag("pan cancelled", gesture: gesture)
            dragOrigins.removeValue(forKey: ObjectIdentifier(gesture))
            commit()
        default: break
        }
    }

    private func applyMove(_ translation: CGPoint) {
        element.frame.x = startFrame.x + translation.x
        element.frame.y = startFrame.y + translation.y
    }

    @objc private func handleResize(_ gesture: UIPanGestureRecognizer) {
        guard !element.editingLocked, let corner = gesture.view?.tag else { return }
        switch gesture.state {
        case .began:
            traceDrag("resize began", gesture: gesture)
            startFrame = element.frame
            resizeCorner = corner
            beginDrag(gesture)
            applyResize(dragTranslation(gesture), corner: corner)
        case .changed:
            applyResize(dragTranslation(gesture), corner: corner)
        case .ended:
            traceDrag("resize ended", gesture: gesture)
            applyResize(dragTranslation(gesture), corner: corner)
            dragOrigins.removeValue(forKey: ObjectIdentifier(gesture))
            resizeCorner = nil
            commit()
        case .cancelled:
            traceDrag("resize cancelled", gesture: gesture)
            dragOrigins.removeValue(forKey: ObjectIdentifier(gesture))
            resizeCorner = nil
            element.frame = startFrame
        default: break
        }
    }

    private func applyResize(_ delta: CGPoint, corner: Int) {
        // Translate into unrotated coordinates, keeping the opposite corner fixed.
        let c = cos(element.rotation), s = sin(element.rotation)
        let dx = delta.x * c + delta.y * s
        let dy = -delta.x * s + delta.y * c
        let left = corner == 0 || corner == 3
        let top = corner == 0 || corner == 1
        let width = max(24, startFrame.width + (left ? -dx : dx))
        let height = resizedHeight(width: width, proposedHeight: max(24, startFrame.height + (top ? -dy : dy)))
        let shiftX = (width - startFrame.width) * (left ? -0.5 : 0.5)
        let shiftY = (height - startFrame.height) * (top ? -0.5 : 0.5)
        let centerX = startFrame.x + startFrame.width / 2 + shiftX * c - shiftY * s
        let centerY = startFrame.y + startFrame.height / 2 + shiftX * s + shiftY * c
        element.frame = Rect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let accepted: Bool
        if gestureRecognizer === pinch || gestureRecognizer === rotate {
            // Both fingers can begin within the visible corner handles. Those
            // regions retain object transforms as well as one-finger resizing.
            accepted = mode == .select && !element.editingLocked
        } else if gestureRecognizer === pan || gestureRecognizer === tap {
            accepted = !handles.contains { touch.view === $0 || touch.view?.isDescendant(of: $0) == true }
        } else {
            accepted = mode == .select && isSelected && !element.editingLocked
        }
        if let gesture = gestureRecognizer as? UIPanGestureRecognizer {
            traceDrag(gesture === pan ? "pan touch" : "resize touch", gesture: gesture, touch: touch)
            let key = ObjectIdentifier(gesture)
            if gesture.numberOfTouches == 0 {
                dragOrigins[key] = accepted ? DragOrigin(point: touch.location(in: superview), parent: superview) : nil
            } else if accepted, gesture.state == .possible {
                // Preserve UIKit's centroid semantics for gestures that begin
                // with multiple fingers, including simultaneous pinch/rotation.
                dragOrigins[key]?.initiallySingleTouch = false
            }
        }
        return accepted
    }

    private func beginDrag(_ gesture: UIPanGestureRecognizer) {
        let key = ObjectIdentifier(gesture)
        guard var origin = dragOrigins[key], origin.initiallySingleTouch,
              gesture.numberOfTouches == 1, origin.parent === superview else { return }
        let location = gesture.location(in: superview), translation = gesture.translation(in: superview)
        // UIKit's recognition hysteresis may be excluded from translation.
        // Recover only the measured difference, never a fixed pixel offset.
        origin.correction = CGPoint(x: location.x - origin.point.x - translation.x,
                                    y: location.y - origin.point.y - translation.y)
        dragOrigins[key] = origin
    }

    private func dragTranslation(_ gesture: UIPanGestureRecognizer) -> CGPoint {
        let translation = gesture.translation(in: superview)
        guard let origin = dragOrigins[ObjectIdentifier(gesture)], origin.parent === superview else {
            dragOrigins.removeValue(forKey: ObjectIdentifier(gesture))
            return translation
        }
        if gesture.state == .ended, origin.initiallySingleTouch,
           let location = (gesture as? CanvasPanGestureRecognizer)?.singleTouchTerminalLocation(in: superview) {
            return CGPoint(x: location.x - origin.point.x, y: location.y - origin.point.y)
        }
        return CGPoint(x: translation.x + origin.correction.x, y: translation.y + origin.correction.y)
    }

    /// Numeric-only evidence for native automation; does not observe or modify gesture state.
    private func traceDrag(_ stage: String, gesture: UIPanGestureRecognizer, touch: UITouch? = nil) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting") else { return }
        let location = touch?.location(in: superview) ?? gesture.location(in: superview)
        let windowLocation = touch?.location(in: window) ?? gesture.location(in: window)
        let detail = "id=\(element.id) state=\(gesture.state.rawValue) touches=\(gesture.numberOfTouches) location=\(location) window=\(windowLocation) translation=\(gesture.translation(in: superview)) correction=\(String(describing: dragOrigins[ObjectIdentifier(gesture)]?.correction)) model=\(element.frame) view=\(frame) parentBounds=\(String(describing: superview?.bounds)) parentTransform=\(String(describing: superview?.transform))"
        NSLog("MBNotes element drag %@ %@", stage, detail)
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began: startFrame = element.frame
        case .changed:
            let s = max(0.2, min(gesture.scale, 6))
            var frame = startFrame
            frame.width = max(24, startFrame.width * s)
            // Text reflows at the requested width; art keeps its aspect ratio.
            frame.height = resizedHeight(width: frame.width, proposedHeight: max(24, startFrame.height * s))
            frame.x = startFrame.x + (startFrame.width - frame.width) / 2
            frame.y = startFrame.y + (startFrame.height - frame.height) / 2
            element.frame = frame
        case .ended, .cancelled: commit()
        default: break
        }
    }

    @objc private func handleRotate(_ gesture: UIRotationGestureRecognizer) {
        switch gesture.state {
        case .began: startRotation = element.rotation
        case .changed: element.rotation = startRotation + gesture.rotation
        case .ended, .cancelled: commit()
        default: break
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        resizeCorner == nil && gestureRecognizer.view === self && other.view === self
            && gestureRecognizer !== tap && other !== tap
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer.view !== self else { return true }
        // Opposite-corner touches reach two separate one-finger handles. The
        // object's two-finger recognizers own that sequence before resizing.
        return pinch.numberOfTouches < 2 && rotate.numberOfTouches < 2
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard mode == .select, !element.editingLocked,
              gestureRecognizer === pinch || gestureRecognizer === rotate,
              let ancestor = other.view as? UIScrollView, isDescendant(of: ancestor) else { return false }
        // Resolve this priority for each gesture attempt without retaining a
        // dependency from the document to a virtualized element's recognizers.
        return other === ancestor.pinchGestureRecognizer
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard mode == .select || mode == .text else { return nil }
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            guard let self else { return nil }
            var children: [UIMenuElement] = []
            if element.kind == .text, let text = element.text {
                children.append(Self.colorMenu(current: text.color) { [weak self] hex in
                    guard let self else { return }
                    self.controller?.applyTextStyle(color: hex, to: self.element.id, pageID: self.pageID)
                })
            }
            children += [
                UIAction(title: element.editingLocked ? "Unlock Object" : "Lock Object", image: UIImage(systemName: element.editingLocked ? "lock.open" : "lock")) { [weak self] _ in
                    guard let self else { return }
                    let wasLocked = self.element.editingLocked
                    self.element.isLocked = !wasLocked
                    if wasLocked { self.element.shape?.isLocked = false }
                    self.controller?.elementChanged(self.element, pageID: self.pageID)
                },
                UIAction(title: "Duplicate", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in
                    guard let self else { return }
                    self.controller?.elementDuplicated(self.element, pageID: self.pageID)
                },
                UIMenu(title: "Arrange", image: UIImage(systemName: "square.3.layers.3d"), children: [
                    UIAction(title: "Bring to Front", image: UIImage(systemName: "square.3.layers.3d.top.filled")) { [weak self] _ in
                        guard let self else { return }
                        self.controller?.arrangeElement(self.element.id, pageID: self.pageID, front: true)
                    },
                    UIAction(title: "Send to Back", image: UIImage(systemName: "square.3.layers.3d.bottom.filled")) { [weak self] _ in
                        guard let self else { return }
                        self.controller?.arrangeElement(self.element.id, pageID: self.pageID, front: false)
                    },
                ]),
                UIAction(title: "Delete", image: UIImage(systemName: "trash"), attributes: element.editingLocked ? [.destructive, .disabled] : .destructive) { [weak self] _ in
                    guard let self else { return }
                    guard !self.element.editingLocked else { return }
                    self.controller?.elementDeleted(self.element.id, pageID: self.pageID)
                },
            ]
            return UIMenu(children: children)
        })
    }

    /// Text colors that read well on paper, as a palette menu.
    static let textColors: [(name: String, hex: String)] = [
        ("Black", "#1C1C1E"), ("Gray", "#636366"), ("Violet", BrandPalette.violet), ("Blue", "#0A62C9"), ("Teal", "#00747F"),
        ("Green", "#2E7650"), ("Orange", "#B8471A"), ("Red", "#BE1E3D"), ("Pink", "#B5336D"), ("Brown", "#7F5537"),
    ]

    static func colorMenu(current: String, apply: @escaping (String) -> Void) -> UIMenu {
        let actions = textColors.map { entry in
            let swatch = UIImage(systemName: "circle.fill")?.withTintColor(UIColor(Color(hex: entry.hex)), renderingMode: .alwaysOriginal)
            let action = UIAction(title: entry.name, image: swatch, state: current.caseInsensitiveCompare(entry.hex) == .orderedSame ? .on : .off) { _ in apply(entry.hex) }
            return action
        }
        // A palette is a single horizontal row. Keep each row short enough to fit
        // beside the keyboard on compact iPhones instead of hiding later colors.
        let rows = stride(from: 0, to: actions.count, by: 4).map { start in
            UIMenu(title: "", options: [.displayInline, .displayAsPalette],
                children: Array(actions[start..<min(start + 4, actions.count)]))
        }
        return UIMenu(title: "Color", image: UIImage(systemName: "paintpalette"), children: rows)
    }
}
