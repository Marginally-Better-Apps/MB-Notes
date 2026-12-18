import NoteEngine
import UIKit

/// Draws the whole paper at once, avoiding tile flashes during page swipes.
final class PageBackgroundView: UIView {
    var page: PageSpec
    var renderer: PageRenderer

    init(page: PageSpec, renderer: PageRenderer) {
        self.page = page
        self.renderer = renderer
        super.init(frame: .zero)
        isOpaque = true
        backgroundColor = .white
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }


    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.clip(to: rect)
        renderer.drawBackground(page, in: ctx, rect: bounds)
    }
}

/// One page: a hairline edge, paper background, and interactive elements.
final class PageView: UIView {
    var page: PageSpec
    private var renderer: PageRenderer
    private let background: PageBackgroundView
    private let elementsLayer = UIView()
    private let tapeLayer = CanvasOverlayLayer()
    private weak var controller: NoteCanvasController?
    private(set) var elementViews: [UUID: ElementView] = [:]
    private var mode = EditorMode.view
    var acceptsInkInput: Bool { mode == .pen }
    private(set) lazy var canvas = NoteCanvas(pageView: self)

    var elementsInteractive = false {
        didSet { updateInteractivity() }
    }

    init(page: PageSpec, renderer: PageRenderer, controller: NoteCanvasController) {
        self.page = page
        self.renderer = renderer
        self.controller = controller
        background = PageBackgroundView(page: page, renderer: renderer)
        super.init(frame: CGRect(x: 0, y: 0, width: page.size.width, height: page.size.height))
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.08
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
        background.frame = bounds
        background.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(background)
        elementsLayer.frame = bounds
        elementsLayer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        elementsLayer.clipsToBounds = true
        addSubview(elementsLayer)
        canvas.frame = bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvas.contentSize = bounds.size
        addSubview(canvas)
        tapeLayer.frame = bounds
        tapeLayer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(tapeLayer)
        reloadElements()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setPageNumber(_ number: Int) {
        background.isAccessibilityElement = true
        background.accessibilityIdentifier = "page-surface-\(number)"
        background.accessibilityLabel = "Page \(number)"
        background.accessibilityTraits = .image
        background.accessibilityValue = renderer.catalog.resolvePaper(page.paper.template, embedded: renderer.manifest.embedded).name
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.contentSize = bounds.size
        layer.shadowPath = UIBezierPath(rect: bounds).cgPath
    }

    /// Text and selection touches reach the elements beneath the transparent ink surface.
    func elementHit(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard elementsInteractive, let hit = elementsLayer.hitTest(elementsLayer.convert(point, from: self), with: event),
              hit !== elementsLayer else { return nil }
        return hit
    }

    func update(page: PageSpec, renderer: PageRenderer) {
        self.page = page
        self.renderer = renderer
        background.page = page
        background.accessibilityValue = renderer.catalog.resolvePaper(page.paper.template, embedded: renderer.manifest.embedded).name
        background.renderer = renderer
        background.layer.contents = nil
        background.setNeedsDisplay()
        reloadElements()
    }

    func setMode(_ mode: EditorMode, interactive: Bool) {
        self.mode = mode
        if elementsInteractive != interactive { elementsInteractive = interactive }
        else { updateInteractivity() }
    }

    private func updateInteractivity() {
        elementsLayer.isUserInteractionEnabled = elementsInteractive
        tapeLayer.isUserInteractionEnabled = mode == .view || elementsInteractive
        elementViews.values.forEach { $0.setInteractive(elementsInteractive, mode: mode) }
    }

    /// Rebuilds element views to match the page, in the page's z-order.
    func reloadElements() {
        let ids = Set(page.elements.map(\.id))
        for (id, view) in elementViews where !ids.contains(id) {
            view.removeFromSuperview()
            elementViews[id] = nil
        }
        for element in page.elements {
            if let existing = elementViews[element.id] {
                if existing.element != element { existing.element = element }
                existing.superview?.bringSubviewToFront(existing)
                continue
            }
            let view = ElementView.make(for: element, pageID: page.id, renderer: renderer, controller: controller)
            elementViews[element.id] = view
            if element.kind == .tape { tapeLayer.addSubview(view) }
            else { elementsLayer.addSubview(view) }
        }
        updateInteractivity()
    }

    func beginEditing(_ id: UUID) {
        (elementViews[id] as? TextElementView)?.beginEditing()
    }

    /// Authoritative history keeps the page and its objects while starting a
    /// fresh public PencilKit input session without cached, processed raw ink.
    func replaceInkCanvas() -> NoteCanvas {
        let old = canvas
        let replacement = NoteCanvas(pageView: self)
        replacement.frame = bounds
        replacement.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        replacement.contentSize = bounds.size
        canvas = replacement
        insertSubview(replacement, belowSubview: tapeLayer)
        old.removeFromSuperview()
        return replacement
    }

    func updateContentScale(_ scale: CGFloat) {
        // Keep neighboring pages bounded to four million pixels each.
        let budget = sqrt(4_000_000 / max(1, bounds.width * bounds.height))
        let backgroundScale = min(scale, budget)
        if abs(background.contentScaleFactor - backgroundScale) > 0.05 {
            background.contentScaleFactor = backgroundScale
            background.setNeedsDisplay()
        }
        for view in elementViews.values { view.updateContentScale(scale) }
    }
}
