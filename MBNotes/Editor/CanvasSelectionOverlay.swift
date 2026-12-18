import UIKit

/// Transparent gesture layer shown only for explicit mixed selection.
@MainActor
final class CanvasSelectionOverlay: UIView, UIGestureRecognizerDelegate {
    weak var coordinator: CanvasSelectionCoordinator?
    var rectangle = false
    var displayScale: CGFloat = 1 { didSet { layoutHandles(); setNeedsDisplay() } }
    var selectionBounds = CGRect.null { didSet { layoutHandles(); setNeedsDisplay() } }
    private var points: [CGPoint] = []
    private var dragStart = CGPoint.zero
    private var dragging = false
    private var previewOffset = CGPoint.zero
    private var resizeStart = CGRect.null
    private var previewBounds: CGRect?
    private var acceptedOrigins: [ObjectIdentifier: CGPoint] = [:]
    private var gestureTraceCount = 0
    private let handles = (0..<4).map { _ in UIView() }

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear; isOpaque = false
        isAccessibilityElement = true
        accessibilityIdentifier = "canvas-mixed-selection"
        accessibilityLabel = "Select ink and objects"
        accessibilityTraits = .image
        accessibilityValue = "0 strokes, 0 objects"
        let pan = CanvasPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        addGestureRecognizer(pan)
        for (index, handle) in handles.enumerated() {
            handle.tag = index; handle.isHidden = true
            handle.isAccessibilityElement = true
            handle.accessibilityIdentifier = "selection-resize-\(index)"
            handle.accessibilityLabel = ["Top left", "Top right", "Bottom right", "Bottom left"][index] + " selection resize handle"
            let resizePan = CanvasPanGestureRecognizer(target: self, action: #selector(resized(_:)))
            resizePan.maximumNumberOfTouches = 1
            resizePan.delegate = self
            handle.addGestureRecognizer(resizePan)
            addSubview(handle)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        let touchedHandle = handles.first { !$0.isHidden && (touch.view === $0 || touch.view?.isDescendant(of: $0) == true) }
        if gestureRecognizer.view === self {
            guard touchedHandle == nil else { return false }
        } else {
            guard let touchedHandle, gestureRecognizer.view === touchedHandle else { return false }
        }
        // UIPan's translation begins after recognition hysteresis. Capture the
        // real first touch here, while it still identifies the intended hit.
        acceptedOrigins[ObjectIdentifier(gestureRecognizer)] = touch.location(in: self)
        return true
    }

    private func layoutHandles() {
        let rect = previewBounds ?? selectionBounds.offsetBy(dx: previewOffset.x, dy: previewOffset.y)
        let size = 44 / max(0.1, displayScale)
        let corners = [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                       CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
        for (handle, point) in zip(handles, corners) {
            handle.isHidden = selectionBounds.isNull
            if !selectionBounds.isNull {
                handle.bounds = CGRect(x: 0, y: 0, width: size, height: size); handle.center = point
            }
        }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.setStrokeColor(tintColor.cgColor)
        context.setLineWidth(1.5 / max(0.1, displayScale))
        context.setLineDash(phase: 0, lengths: [5 / max(0.1, displayScale), 3 / max(0.1, displayScale)])
        if !selectionBounds.isNull {
            let selection = previewBounds ?? selectionBounds.offsetBy(dx: previewOffset.x, dy: previewOffset.y)
            context.stroke(selection)
            context.setLineDash(phase: 0, lengths: [])
            for handle in handles where !handle.isHidden {
                let dot = CGRect(x: handle.center.x - 4 / displayScale, y: handle.center.y - 4 / displayScale,
                                 width: 8 / displayScale, height: 8 / displayScale)
                context.setFillColor(UIColor.white.cgColor); context.fillEllipse(in: dot); context.strokeEllipse(in: dot)
            }
        }
        guard let first = points.first, let last = points.last else { return }
        if rectangle { context.stroke(CGRect(x: min(first.x, last.x), y: min(first.y, last.y), width: abs(last.x - first.x), height: abs(last.y - first.y))) }
        else {
            context.beginPath(); context.move(to: first)
            points.dropFirst().forEach { context.addLine(to: $0) }; context.strokePath()
        }
    }

    @objc private func panned(_ gesture: UIPanGestureRecognizer) {
        let point = gesture.location(in: self)
        let identity = ObjectIdentifier(gesture)
        switch gesture.state {
        case .began:
            guard let start = acceptedOrigins[identity] else { return }
            dragStart = start
            dragging = !selectionBounds.isNull && selectionBounds.contains(start)
            points = dragging ? [] : [start, point]
            traceGesture("pan-began", start: start, point: point)
        case .changed:
            if dragging { previewOffset = CGPoint(x: point.x - dragStart.x, y: point.y - dragStart.y); layoutHandles() }
            else if let last = points.last, hypot(last.x - point.x, last.y - point.y) >= 2 / max(0.1, displayScale), points.count < 4096 { points.append(point) }
            setNeedsDisplay()
        case .ended:
            defer { acceptedOrigins[identity] = nil }
            guard acceptedOrigins[identity] != nil else { return }
            let finalPoint = dragging ? (gesture as? CanvasPanGestureRecognizer)?.terminalLocation(in: self) ?? point : point
            traceGesture("pan-ended", start: dragStart, point: finalPoint)
            if dragging { coordinator?.moved(by: CGPoint(x: finalPoint.x - dragStart.x, y: finalPoint.y - dragStart.y)) }
            else {
                points.append(point)
                if rectangle, let first = points.first {
                    coordinator?.select([first, CGPoint(x: point.x, y: first.y), point, CGPoint(x: first.x, y: point.y)])
                } else { coordinator?.select(points) }
            }
            points = []; previewOffset = .zero; dragging = false; layoutHandles(); setNeedsDisplay()
        case .cancelled, .failed:
            acceptedOrigins[identity] = nil
            points = []; previewOffset = .zero; dragging = false; layoutHandles(); setNeedsDisplay()
        default: break
        }
    }

    @objc private func resized(_ gesture: UIPanGestureRecognizer) {
        let identity = ObjectIdentifier(gesture)
        guard let index = gesture.view?.tag, !selectionBounds.isNull else {
            acceptedOrigins[identity] = nil; resizeStart = .null; previewBounds = nil
            return
        }
        switch gesture.state {
        case .began:
            guard let start = acceptedOrigins[identity] else { return }
            resizeStart = selectionBounds
            traceGesture("resize-began", start: start, point: gesture.location(in: self))
        case .changed:
            previewBounds = resizedBounds(for: gesture, corner: index)
            layoutHandles(); setNeedsDisplay()
        case .ended:
            if let start = acceptedOrigins[identity], let finalBounds = resizedBounds(for: gesture, corner: index) {
                traceGesture("resize-ended", start: start, point: (gesture as? CanvasPanGestureRecognizer)?.terminalLocation(in: self) ?? gesture.location(in: self))
                coordinator?.resized(from: resizeStart, to: finalBounds)
            }
            acceptedOrigins[identity] = nil; resizeStart = .null
            previewBounds = nil; layoutHandles(); setNeedsDisplay()
        case .cancelled, .failed:
            acceptedOrigins[identity] = nil; resizeStart = .null
            previewBounds = nil; layoutHandles(); setNeedsDisplay()
        default: break
        }
    }

    private func resizedBounds(for gesture: UIPanGestureRecognizer, corner: Int) -> CGRect? {
        guard let start = acceptedOrigins[ObjectIdentifier(gesture)], !resizeStart.isNull else { return nil }
        let point = gesture.state == .ended ? (gesture as? CanvasPanGestureRecognizer)?.terminalLocation(in: self) ?? gesture.location(in: self) : gesture.location(in: self)
        let delta = CGPoint(x: point.x - start.x, y: point.y - start.y)
        let left = corner == 0 || corner == 3, top = corner < 2
        let width = max(12, resizeStart.width + (left ? -delta.x : delta.x))
        let height = max(12, resizeStart.height + (top ? -delta.y : delta.y))
        let scale = max(0.1, min(10, max(width / max(1, resizeStart.width), height / max(1, resizeStart.height))))
        let w = resizeStart.width * scale, h = resizeStart.height * scale
        return CGRect(x: left ? resizeStart.maxX - w : resizeStart.minX,
                      y: top ? resizeStart.maxY - h : resizeStart.minY, width: w, height: h)
    }

    private func traceGesture(_ stage: String, start: CGPoint, point: CGPoint) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"), gestureTraceCount < 32 else { return }
        gestureTraceCount += 1
        print("[Selection gesture] \(stage) start=\(start) point=\(point) bounds=\(selectionBounds) dragging=\(dragging ? 1 : 0)")
    }
}
