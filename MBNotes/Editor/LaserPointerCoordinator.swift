import UIKit

/// Presentation strokes live only in this overlay, never in a note or its undo history.
@MainActor
final class LaserPointerCoordinator {
    private let overlay = LaserPointerView()
    init(host: UIView) {
        overlay.frame = host.bounds
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(overlay)
        overlay.isHidden = true
    }
    func setEnabled(_ enabled: Bool) {
        overlay.isHidden = !enabled
        if enabled { overlay.superview?.bringSubviewToFront(overlay) }
        else { overlay.clear() }
    }
}

private final class LaserPointerView: UIView {
    private var points: [(point: CGPoint, time: TimeInterval)] = []
    private var generatedPointCount = 0
    private var timer: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = true
        accessibilityIdentifier = "canvas-laser-pointer"
        accessibilityLabel = "Laser pointer"
        accessibilityHint = "Draw to point. Marks fade and are not saved."
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began { clear() }
        if gesture.state == .began || gesture.state == .changed || gesture.state == .ended {
            points.append((gesture.location(in: self), ProcessInfo.processInfo.systemUptime))
            generatedPointCount += 1
            updateAccessibilityValue()
            if points.count > 512 { points.removeFirst(points.count - 512) }
            setNeedsDisplay()
            if timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.fade() }
                }
            }
        }
    }

    private func fade() {
        let cutoff = ProcessInfo.processInfo.systemUptime - 0.8
        points.removeAll { $0.time < cutoff }
        updateAccessibilityValue()
        setNeedsDisplay()
        if points.isEmpty { timer?.invalidate(); timer = nil }
    }

    func clear() {
        timer?.invalidate(); timer = nil; points = []
        updateAccessibilityValue()
        setNeedsDisplay()
    }

    private func updateAccessibilityValue() {
        let testing = Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES"
            && ProcessInfo.processInfo.arguments.contains("-uiTesting")
        accessibilityValue = "\(points.count) transient points" + (testing ? ", \(generatedPointCount) generated points" : "")
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext(), let first = points.first else { return }
        context.setStrokeColor(UIColor.systemRed.cgColor)
        context.setLineWidth(3); context.setLineCap(.round); context.setLineJoin(.round)
        context.move(to: first.point)
        for point in points.dropFirst() { context.addLine(to: point.point) }
        context.strokePath()
        if let last = points.last {
            context.setFillColor(UIColor.systemRed.cgColor)
            context.fillEllipse(in: CGRect(x: last.point.x - 4, y: last.point.y - 4, width: 8, height: 8))
        }
    }
    deinit { timer?.invalidate() }
}
