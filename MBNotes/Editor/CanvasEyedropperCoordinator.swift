import NoteEngine
import UIKit

/// Samples the rendered viewport without changing document contents or capturing its own controls.
@MainActor
final class CanvasEyedropperCoordinator {
    private weak var host: UIView?
    private let onColor: (String) -> Void
    private let onCancel: () -> Void
    private var overlay: CanvasEyedropperOverlay?
    private var snapshot: UIImage?
    private var sampledColor: String?
    private(set) var isEnabled = false

    init(host: UIView, onColor: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.host = host; self.onColor = onColor; self.onCancel = onCancel
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        overlay?.removeFromSuperview(); overlay = nil
        snapshot = nil; sampledColor = nil; isEnabled = false
        guard enabled, let host, host.window != nil else { return }
        let view = CanvasEyedropperOverlay(frame: host.bounds)
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.sample = { [weak self] point in self?.sample(at: point) }
        view.cancel = { [weak self] in
            guard let self else { return }
            self.setEnabled(false); self.onCancel()
        }
        view.confirm = { [weak self] in
            guard let self, let color = self.sampledColor else { return }
            self.setEnabled(false); self.onColor(color)
        }
        overlay = view; host.addSubview(view); isEnabled = true
    }

    private func sample(at point: CGPoint) {
        guard let host, let overlay, host.bounds.contains(point) else { return }
        if snapshot == nil || snapshot?.size != host.bounds.size {
            overlay.isHidden = true
            defer { overlay.isHidden = false }
            let format = UIGraphicsImageRendererFormat()
            format.scale = host.window?.screen.scale ?? 1
            format.preferredRange = .standard
            var captured = false
            let image = UIGraphicsImageRenderer(size: host.bounds.size, format: format).image { _ in
                captured = host.drawHierarchy(in: CGRect(origin: .zero, size: host.bounds.size), afterScreenUpdates: true)
            }
            guard captured, image.cgImage != nil else {
                sampledColor = nil; overlay.showFailure(); return
            }
            snapshot = image
        }
        guard let snapshot, let color = CanvasPixelSampler.hex(in: snapshot, at: point) else {
            sampledColor = nil; overlay.showFailure(); return
        }
        sampledColor = color; overlay.show(image: snapshot, point: point, color: color)
    }
}

/// A real sampled pixel is converted to sRGB; invalid captures do not produce a default color.
enum CanvasPixelSampler {
    static func hex(in image: UIImage, at point: CGPoint) -> String? {
        guard let source = image.cgImage, image.size.width > 0, image.size.height > 0,
              point.x.isFinite, point.y.isFinite, point.x >= 0, point.y >= 0,
              point.x < image.size.width, point.y < image.size.height else { return nil }
        let x = floor(point.x * CGFloat(source.width) / image.size.width)
        let y = floor(point.y * CGFloat(source.height) / image.size.height)
        guard let pixel = source.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: 4)
        let rendered = bytes.withUnsafeMutableBytes { storage -> Bool in
            guard let context = CGContext(data: storage.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1)); return true
        }
        guard rendered, bytes[3] > 0 else { return nil }
        let alpha = CGFloat(bytes[3])
        return ColorSpec.hexString(r: min(1, CGFloat(bytes[0]) / alpha),
                                  g: min(1, CGFloat(bytes[1]) / alpha), b: min(1, CGFloat(bytes[2]) / alpha))
    }
}

private final class CanvasEyedropperOverlay: UIView, UIGestureRecognizerDelegate {
    var sample: ((CGPoint) -> Void)?
    var cancel: (() -> Void)?
    var confirm: (() -> Void)?
    private let controls = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let cancelButton = UIButton(type: .system)
    private let useButton = UIButton(type: .system)
    private let colorLabel = UILabel()
    private let instruction = UILabel()
    private let magnifier = CanvasColorMagnifier()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        accessibilityIdentifier = "canvas-eyedropper"
        cancelButton.setTitle("Cancel", for: .normal)
        cancelButton.accessibilityIdentifier = "canvas-eyedropper-cancel"
        cancelButton.addAction(UIAction { [weak self] _ in self?.cancel?() }, for: .primaryActionTriggered)
        useButton.setTitle("Use Color", for: .normal); useButton.isEnabled = false
        useButton.accessibilityIdentifier = "canvas-eyedropper-use"
        useButton.addAction(UIAction { [weak self] _ in self?.confirm?() }, for: .primaryActionTriggered)
        colorLabel.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
        colorLabel.textAlignment = .center; colorLabel.text = "Pick a color"
        colorLabel.accessibilityIdentifier = "canvas-eyedropper-color"
        colorLabel.accessibilityLabel = "Sampled color"
        instruction.text = "Tap or drag on the page to sample a color."
        instruction.font = .preferredFont(forTextStyle: .footnote)
        instruction.numberOfLines = 0; instruction.textAlignment = .center
        instruction.accessibilityIdentifier = "canvas-eyedropper-status"
        addSubview(magnifier); addSubview(controls)
        for child in [cancelButton, useButton, colorLabel, instruction] { controls.contentView.addSubview(child) }
        let tap = UITapGestureRecognizer(target: self, action: #selector(pick(_:)))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pick(_:)))
        tap.delegate = self; pan.delegate = self
        addGestureRecognizer(tap); addGestureRecognizer(pan)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = safeAreaInsets
        controls.frame = CGRect(x: inset.left, y: bounds.height - inset.bottom - 88,
                                width: bounds.width - inset.left - inset.right, height: 88)
        cancelButton.frame = CGRect(x: 8, y: 0, width: 76, height: 44)
        useButton.frame = CGRect(x: controls.bounds.width - 100, y: 0, width: 92, height: 44)
        colorLabel.frame = CGRect(x: 88, y: 0, width: max(0, controls.bounds.width - 192), height: 44)
        instruction.frame = CGRect(x: 12, y: 44, width: controls.bounds.width - 24, height: 40)
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let view = touch.view else { return false }
        return !view.isDescendant(of: controls)
    }
    @objc private func pick(_ gesture: UIGestureRecognizer) {
        if gesture.state == .began || gesture.state == .changed || gesture.state == .ended { sample?(gesture.location(in: self)) }
    }
    func showFailure() {
        instruction.text = "This viewport could not be sampled. Cancel and try again after the page finishes rendering."
        colorLabel.text = "Unavailable"; colorLabel.accessibilityValue = "Unavailable"
        useButton.isEnabled = false; magnifier.isHidden = true
    }
    func show(image: UIImage, point: CGPoint, color: String) {
        instruction.text = "Use Color applies this color to the drawing tool."
        colorLabel.text = color; colorLabel.accessibilityValue = color; useButton.isEnabled = true
        magnifier.image = image; magnifier.point = point; magnifier.color = color; magnifier.isHidden = false
        let size: CGFloat = 88
        let x = min(bounds.width - size - 8, max(8, point.x - size / 2))
        let preferredY = point.y - size - 24
        let y = preferredY >= safeAreaInsets.top + 8 ? preferredY : point.y + 24
        magnifier.frame = CGRect(x: x, y: min(controls.frame.minY - size - 8, max(safeAreaInsets.top + 8, y)), width: size, height: size)
        magnifier.setNeedsDisplay()
    }
}

private final class CanvasColorMagnifier: UIView {
    var image: UIImage?
    var point = CGPoint.zero
    var color = "#000000"
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear; isOpaque = false; isHidden = true; isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override func draw(_ rect: CGRect) {
        guard let image, let context = UIGraphicsGetCurrentContext() else { return }
        context.saveGState()
        context.addEllipse(in: bounds.insetBy(dx: 2, dy: 2)); context.clip()
        let scale: CGFloat = 4
        image.draw(in: CGRect(x: bounds.midX - point.x * scale, y: bounds.midY - point.y * scale,
                              width: image.size.width * scale, height: image.size.height * scale))
        context.restoreGState()
        context.setStrokeColor(UIColor.label.cgColor); context.setLineWidth(2)
        context.strokeEllipse(in: bounds.insetBy(dx: 2, dy: 2))
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        context.setStrokeColor(UIColor.white.cgColor); context.setLineWidth(3)
        crosshair(in: context, center: center)
        context.setStrokeColor(UIColor.black.cgColor); context.setLineWidth(1)
        crosshair(in: context, center: center)
    }
    private func crosshair(in context: CGContext, center: CGPoint) {
        context.move(to: CGPoint(x: center.x - 8, y: center.y)); context.addLine(to: CGPoint(x: center.x + 8, y: center.y))
        context.move(to: CGPoint(x: center.x, y: center.y - 8)); context.addLine(to: CGPoint(x: center.x, y: center.y + 8)); context.strokePath()
    }
}
