import UIKit

/// A compact page icon with the hold duration drawn around it.
final class PageAddIndicator: UIView {
    var progress: Double = 0 { didSet { setNeedsDisplay() } }
    private let icon = UIImageView(image: UIImage(systemName: "doc.badge.plus"))

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityIdentifier = "page-add-progress"
        accessibilityLabel = "Add page"
        icon.contentMode = .scaleAspectFit
        addSubview(icon)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func layoutSubviews() {
        super.layoutSubviews()
        icon.frame = bounds.insetBy(dx: 15, dy: 15)
    }
    override func draw(_ rect: CGRect) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let radius = min(bounds.width, bounds.height) / 2 - 5
        let track = UIBezierPath(arcCenter: center, radius: radius, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true)
        track.lineWidth = 2.5
        tintColor.withAlphaComponent(0.18).setStroke()
        track.stroke()
        let ring = UIBezierPath(arcCenter: center, radius: radius, startAngle: -.pi / 2,
                                endAngle: -.pi / 2 + .pi * 2 * min(1, max(0, progress)), clockwise: true)
        ring.lineWidth = 2.5
        ring.lineCapStyle = .round
        tintColor.setStroke()
        ring.stroke()
        accessibilityValue = "\(Int(min(1, max(0, progress)) * 100)) percent"
    }
}
