import NoteEngine
import UIKit

/// Owns drag anchoring, snap targets and animated navigation completion.
@MainActor
final class NoteNavigationCoordinator {
    private weak var controller: NoteCanvasController?
    private let model: EditorModel
    private let scrollView: UIScrollView
    private var dragStartPage = 0
    private var dragSnapPage: Int?
    private var navigationTarget: Int?
    private var completingEndPull = false
    private var navigationDiagnosticCount = 0
    private(set) var blocksHistoryGestures = false
    private var layout: PageLayout { controller?.layout ?? PageLayout(sizes: [], axis: .vertical) }
    private var fitZoom: CGFloat { controller?.fitZoom ?? 1 }

    init(controller: NoteCanvasController) {
        self.controller = controller
        model = controller.model
        scrollView = controller.scrollView
    }

    func appendPageAfterPull() {
        guard let controller else { return }
        completingEndPull = true
        dragSnapPage = nil
        // Release the old pan before scrolling to the newly appended page.
        scrollView.panGestureRecognizer.isEnabled = false
        model.addPage(after: model.pageCount - 1)
        controller.apply()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        DispatchQueue.main.async { [weak self] in
            self?.scrollView.panGestureRecognizer.isEnabled = true
            self?.completingEndPull = false
        }
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView, controller?.isUpdatingViewport == false else { return }
        controller?.updateZoomLayout()
        controller?.syncVisiblePages()
    }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        traceNavigation("zoom-begin")
        controller?.cancelEndPull()
        blockHistoryDuringNavigation()
    }

    private func blockHistoryDuringNavigation() {
        blocksHistoryGestures = true
        controller?.updateGestureSettings()
    }

    private func restoreHistoryAfterNavigation() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.scrollView.isZooming, !self.scrollView.isDragging else { return }
            self.blocksHistoryGestures = false
            self.controller?.updateGestureSettings()
        }
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard scrollView === self.scrollView else { return }
        traceNavigation("zoom-end")
        restoreHistoryAfterNavigation()
        let contentScale = scale * (controller?.view.window?.screen.scale ?? 2)
        controller?.updatePageContentScale(contentScale)
        // Settling near fit snaps to fit.
        if abs(scale - fitZoom) < fitZoom * 0.08, scale != fitZoom {
            scrollView.setZoomScale(fitZoom, animated: true)
            UISelectionFeedbackGenerator().selectionChanged()
        }
        // Pure zoom need not lay out the controller or mutate ink. Publish its
        // actual completed scale for the existing read-only automation evidence.
        controller?.refreshInkMetadata()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView, controller?.isUpdatingViewport == false else { return }
        if navigationTarget == nil, let index = layout.visiblePage(in: controller?.documentViewport ?? .zero), index != model.currentPageIndex {
            model.currentPageIndex = index
        }
        controller?.syncVisiblePages()
        let maximum = layout.axis == .horizontal ? max(-scrollView.contentInset.left, scrollView.contentSize.width - scrollView.bounds.width + scrollView.contentInset.right) : max(-scrollView.contentInset.top, scrollView.contentSize.height - scrollView.bounds.height + scrollView.contentInset.bottom)
        let offset = layout.axis == .horizontal ? scrollView.contentOffset.x : scrollView.contentOffset.y
        controller?.updateEndPull(distance: offset - maximum, isDragging: scrollView.isDragging)
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView else { return }
        blockHistoryDuringNavigation()
        navigationTarget = nil
        dragStartPage = layout.visiblePage(in: controller?.documentViewport ?? .zero) ?? model.currentPageIndex
        dragSnapPage = nil
        controller?.beginEndPullDrag()
        controller?.cancelEndPull()
        traceNavigation("begin")
    }

    /// Snap in full screen coordinates, independent of the centering insets.
    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard controller != nil, scrollView === self.scrollView, !completingEndPull else { return }
        let proposed = targetContentOffset.pointee
        defer { traceNavigation("willEnd", proposed: proposed, velocity: velocity, target: targetContentOffset.pointee) }
        controller?.cancelEndPull()
        let width = (layout.frames[safe: dragStartPage]?.width ?? 612) * scrollView.zoomScale
        guard width <= scrollView.bounds.width + 1,
              let index = layout.snapPage(from: dragStartPage, proposedOffset: targetContentOffset.pointee.x, velocity: velocity.x,
                                          viewportLength: scrollView.bounds.width, zoom: scrollView.zoomScale) else { return }
        dragSnapPage = controller?.endPullHasAddedPage == true ? model.currentPageIndex : index
        targetContentOffset.pointee.x = layout.centeredOffset(for: dragSnapPage!, viewportLength: scrollView.bounds.width, zoom: scrollView.zoomScale)
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settlePageSwipe(scrollView) }
    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard scrollView === self.scrollView else { return }
        if let target = navigationTarget {
            navigationTarget = nil
            scroll(toPage: target, animated: false)
        } else {
            controller?.syncVisiblePages()
            controller?.focusCurrentPage()
        }
    }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        controller?.cancelEndPull()
        restoreHistoryAfterNavigation()
        if !decelerate {
            // UIKit finishes its drag bookkeeping after this delegate callback.
            // Apply the final center on the next run loop so it cannot overwrite it.
            DispatchQueue.main.async { [weak self] in self?.settlePageSwipe(scrollView) }
        }
    }

    private func settlePageSwipe(_ scrollView: UIScrollView) {
        guard controller != nil, scrollView === self.scrollView, !completingEndPull else { return }
        if let index = dragSnapPage { scroll(toPage: index, animated: false) }
        traceNavigation("settle")
        dragSnapPage = nil
        controller?.focusCurrentPage()
        controller?.syncVisiblePages()
    }

    func recordCanvasState() { traceNavigation("mode-applied") }

    private func traceNavigation(_ stage: String, proposed: CGPoint? = nil, velocity: CGPoint? = nil, target: CGPoint? = nil) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"), navigationDiagnosticCount < 96 else { return }
        navigationDiagnosticCount += 1
        let viewport = controller?.documentViewport ?? .zero
        let inset = scrollView.contentInset
        let adjusted = scrollView.adjustedContentInset
        print("[NoteNavigation] stage=\(stage) sequence=\(navigationDiagnosticCount) minTouches=\(scrollView.panGestureRecognizer.minimumNumberOfTouches) mode=\(model.mode.rawValue) selection=\(model.selectionTools.isActive) page=\(model.currentPageIndex) startPage=\(dragStartPage) snap=\(dragSnapPage ?? -1) navigationTarget=\(navigationTarget ?? -1) axis=\(layout.axis) zoom=\(scrollView.zoomScale) fit=\(fitZoom) offset=\(scrollView.contentOffset) inset=\(inset) adjustedInset=\(adjusted) bounds=\(scrollView.bounds) contentSize=\(scrollView.contentSize) viewport=\(viewport) proposed=\(String(describing: proposed)) velocity=\(String(describing: velocity)) target=\(String(describing: target)) dragging=\(scrollView.isDragging) decelerating=\(scrollView.isDecelerating)")
    }

    func scroll(toPage index: Int, animated: Bool = true) {
        guard let frame = layout.frames[safe: index] else { return }
        controller?.view.layoutIfNeeded()
        navigationTarget = animated ? index : nil
        let zoom = scrollView.zoomScale
        switch layout.axis {
        case .vertical:
            let y = frame.minY * zoom - scrollView.contentInset.top + 8
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: max(-scrollView.contentInset.top, y)), animated: animated)
        case .horizontal:
            let x = layout.centeredOffset(for: index, viewportLength: scrollView.bounds.width, zoom: zoom)
            let viewportHeight = scrollView.bounds.height - scrollView.contentInset.top - scrollView.contentInset.bottom
            var y = scrollView.contentOffset.y
            if frame.height * zoom <= viewportHeight + 1 {
                let centered = frame.midY * zoom - viewportHeight / 2 - scrollView.contentInset.top
                let maximum = max(-scrollView.contentInset.top, scrollView.contentSize.height - scrollView.bounds.height + scrollView.contentInset.bottom)
                y = min(maximum, max(-scrollView.contentInset.top, centered))
            }
            scrollView.setContentOffset(CGPoint(x: x, y: y), animated: animated)
        }
        if model.currentPageIndex != index { model.currentPageIndex = index }
        controller?.syncVisiblePages()
        if !animated { controller?.focusCurrentPage() }
    }

}
