import UIKit

final class ZoomWritingPanel: UIView {
    var close: (() -> Void)?
    var advance: (() -> Void)?
    var moveRegion: ((CGFloat, CGFloat) -> Void)?
    var resizeRegion: ((CGFloat) -> Void)?
    private let overview = WritingRegionOverview()
    private let autoSwitch = UISwitch()
    private let lineButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)
    private let autoLabel = UILabel()
    private let lineHeightButton = UIButton(type: .system)
    var autoAdvance: Bool { autoSwitch.isOn }
    private(set) var lineHeight: CGFloat = 24

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemBackground
        layer.borderWidth = 0.5; layer.borderColor = UIColor.separator.cgColor
        lineButton.setTitle("Next Line", for: .normal)
        lineButton.accessibilityIdentifier = "zoom-writing-next-line"
        lineButton.addAction(UIAction { [weak self] _ in self?.advance?() }, for: .primaryActionTriggered)
        closeButton.setTitle("Close", for: .normal)
        closeButton.accessibilityIdentifier = "zoom-writing-close"
        closeButton.addAction(UIAction { [weak self] _ in self?.close?() }, for: .primaryActionTriggered)
        autoLabel.text = "Auto"; autoLabel.font = .preferredFont(forTextStyle: .caption1)
        autoSwitch.isOn = UserDefaults.standard.object(forKey: "writingWindowAutoAdvance") as? Bool ?? true
        autoSwitch.accessibilityLabel = "Auto Advance"
        autoSwitch.accessibilityIdentifier = "zoom-writing-auto-advance"
        autoSwitch.addAction(UIAction { [weak self] _ in
            UserDefaults.standard.set(self?.autoSwitch.isOn ?? true, forKey: "writingWindowAutoAdvance")
        }, for: .valueChanged)
        let storedHeight = UserDefaults.standard.integer(forKey: "writingWindowLineHeight")
        lineHeight = [18, 24, 32, 44].contains(storedHeight) ? CGFloat(storedHeight) : 24
        lineHeightButton.setTitle("Line \(Int(lineHeight)) pt", for: .normal)
        lineHeightButton.accessibilityIdentifier = "zoom-writing-line-height"
        lineHeightButton.showsMenuAsPrimaryAction = true
        lineHeightButton.menu = UIMenu(children: [18, 24, 32, 44].map { height in
            UIAction(title: "\(height) pt") { [weak self] _ in
                self?.lineHeight = CGFloat(height)
                self?.lineHeightButton.setTitle("Line \(height) pt", for: .normal)
                UserDefaults.standard.set(height, forKey: "writingWindowLineHeight")
            }
        })
        overview.accessibilityIdentifier = "zoom-writing-overview"
        overview.accessibilityLabel = "Writing region overview"
        overview.move = { [weak self] dx, dy in self?.moveRegion?(dx, dy) }
        overview.resize = { [weak self] scale in self?.resizeRegion?(scale) }
        for item in [lineButton, closeButton, autoLabel, autoSwitch, lineHeightButton, overview] { addSubview(item) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        closeButton.frame = CGRect(x: 4, y: 0, width: 60, height: 44)
        lineButton.frame = CGRect(x: bounds.width - 84, y: 0, width: 80, height: 44)
        autoLabel.frame = CGRect(x: 70, y: 0, width: 30, height: 44)
        autoSwitch.frame.origin = CGPoint(x: 102, y: 6)
        lineHeightButton.frame = CGRect(x: bounds.width - 88, y: 44, width: 84, height: 64)
        overview.frame = CGRect(x: 4, y: 44, width: bounds.width - 100, height: 64)
    }
    func set(image: UIImage?, page: CGRect, region: CGRect) {
        overview.image = image; overview.page = page; overview.region = region; overview.setNeedsDisplay()
        overview.accessibilityValue = "x \(Int(region.minX - page.minX)), y \(Int(region.minY - page.minY)), width \(Int(region.width))"
    }
}

private final class WritingRegionOverview: UIView {
    var image: UIImage?
    var page = CGRect.zero
    var region = CGRect.zero
    var move: ((CGFloat, CGFloat) -> Void)?
    var resize: ((CGFloat) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear; isOpaque = false; isAccessibilityElement = true
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:))))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var imageFrame: CGRect {
        guard page.width > 0, page.height > 0 else { return .zero }
        let scale = min(bounds.width / page.width, bounds.height / page.height)
        return CGRect(x: (bounds.width - page.width * scale) / 2, y: 0, width: page.width * scale, height: page.height * scale)
    }
    @objc private func pan(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .changed, imageFrame.width > 0 else { return }
        let delta = gesture.translation(in: self)
        move?(delta.x * page.width / imageFrame.width, delta.y * page.height / imageFrame.height)
        gesture.setTranslation(.zero, in: self)
    }
    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        guard gesture.state == .changed else { return }
        resize?(gesture.scale); gesture.scale = 1
    }
    override func draw(_ rect: CGRect) {
        image?.draw(in: imageFrame)
        guard let context = UIGraphicsGetCurrentContext(), page.width > 0 else { return }
        let scale = imageFrame.width / page.width
        let box = CGRect(x: imageFrame.minX + (region.minX - page.minX) * scale,
                         y: imageFrame.minY + (region.minY - page.minY) * scale,
                         width: region.width * scale, height: region.height * scale)
        context.setStrokeColor(tintColor.cgColor); context.setLineWidth(2); context.stroke(box)
    }
}
