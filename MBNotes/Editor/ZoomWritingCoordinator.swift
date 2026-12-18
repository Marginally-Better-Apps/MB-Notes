import UIKit

/// Magnifies the existing canvas. The overview is read-only and owns no ink or history.
@MainActor
final class ZoomWritingCoordinator {
    private weak var host: UIView?
    private weak var scrollView: UIScrollView?
    private let pageRect: () -> CGRect
    private let overviewImage: () -> UIImage?
    private let onClose: () -> Void
    private let onViewportChanged: () -> Void
    private let panel = ZoomWritingPanel()
    private var originalZoom: CGFloat = 1
    private var originalOffset = CGPoint.zero
    private var region = CGRect.zero
    private(set) var isEnabled = false

    init(host: UIView, scrollView: UIScrollView, pageRect: @escaping () -> CGRect,
         overview: @escaping () -> UIImage?, onClose: @escaping () -> Void,
         onViewportChanged: @escaping () -> Void) {
        self.host = host; self.scrollView = scrollView; self.pageRect = pageRect
        overviewImage = overview; self.onClose = onClose
        self.onViewportChanged = onViewportChanged
        panel.frame = CGRect(x: 0, y: 0, width: host.bounds.width, height: 112)
        panel.autoresizingMask = [.flexibleWidth]
        host.addSubview(panel); panel.isHidden = true
        panel.close = onClose
        panel.advance = { [weak self] in self?.nextLine() }
        panel.moveRegion = { [weak self] dx, dy in self?.move(dx: dx, dy: dy) }
        panel.resizeRegion = { [weak self] scale in self?.resize(scale) }
    }

    func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled, let scrollView else { return }
        if enabled {
            let page = pageRect()
            guard page.width > 0, page.height > 0 else { return }
            originalZoom = scrollView.zoomScale; originalOffset = scrollView.contentOffset
            region = CGRect(x: page.minX + 24, y: page.minY + min(120, page.height / 4),
                            width: max(80, page.width * 0.6), height: min(88, page.height))
            isEnabled = true; panel.isHidden = false
            host?.bringSubviewToFront(panel)
            host?.setNeedsLayout(); host?.layoutIfNeeded()
            showRegion()
        } else {
            isEnabled = false; panel.isHidden = true
            host?.setNeedsLayout(); host?.layoutIfNeeded()
            scrollView.setZoomScale(originalZoom, animated: false)
            scrollView.setContentOffset(originalOffset, animated: false)
            onViewportChanged()
        }
    }

    func nextLine() {
        guard isEnabled else { return }
        let page = pageRect()
        region.origin.x = page.minX + 24
        region.origin.y += panel.lineHeight
        showRegion()
    }

    func strokeEnded(at point: CGPoint) {
        guard isEnabled, panel.autoAdvance, point.x > region.minX + region.width * 0.8 else { return }
        let page = pageRect()
        if region.maxX < page.maxX - 24 {
            region.origin.x += region.width * 0.75
            showRegion()
        } else { nextLine() }
    }

    private func move(dx: CGFloat, dy: CGFloat) {
        guard isEnabled else { return }
        region.origin.x += dx; region.origin.y += dy; showRegion()
    }
    private func resize(_ scale: CGFloat) {
        guard isEnabled, scale.isFinite, scale > 0 else { return }
        let width = min(pageRect().width, max(80, region.width / scale))
        region.size.width = width; showRegion()
    }
    private func showRegion() {
        guard isEnabled, let scrollView else { return }
        let page = pageRect()
        region.size.width = min(region.width, page.width)
        region.size.height = min(region.height, page.height)
        region.origin.x = min(max(page.minX, region.minX), page.maxX - region.width)
        region.origin.y = min(max(page.minY, region.minY), page.maxY - region.height)
        scrollView.zoom(to: region, animated: false)
        panel.set(image: overviewImage(), page: page, region: region)
        onViewportChanged()
    }
}
