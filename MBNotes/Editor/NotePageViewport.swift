import NoteEngine
import PencilKit
import UIKit

/// Creates visible pages, retains active editing pages and disposes offscreen canvases.
@MainActor
final class NotePageViewport {
    private weak var controller: NoteCanvasController?
    private let model: EditorModel
    private let underlay: UIView
    private let toolPicker: PKToolPicker
    private(set) var pages: [UUID: PageView] = [:]
    private(set) var layout = PageLayout(sizes: [], axis: .vertical)
    private(set) var renderedVersion = -1
    private(set) var renderedAxis: PageLayout.Axis?
    private(set) var isUpdating = false
    private var isSyncing = false

    init(controller: NoteCanvasController, underlay: UIView, toolPicker: PKToolPicker) {
        self.controller = controller
        model = controller.model
        self.underlay = underlay
        self.toolPicker = toolPicker
    }

    var documentViewport: CGRect {
        guard let scrollView = controller?.scrollView else { return .zero }
        return underlay.convert(scrollView.bounds.inset(by: scrollView.adjustedContentInset), from: scrollView)
    }

    func rebuild() {
        guard let controller else { return }
        let scrollView = controller.scrollView
        isUpdating = true
        defer { isUpdating = false }
        renderedVersion = model.layoutVersion
        renderedAxis = model.pageAxis
        layout = PageLayout(sizes: model.manifest.pages.map(\.size), axis: model.pageAxis)
        scrollView.alwaysBounceVertical = layout.axis == .vertical
        scrollView.alwaysBounceHorizontal = layout.axis == .horizontal
        scrollView.decelerationRate = layout.axis == .horizontal ? .fast : .normal
        let zoom = scrollView.zoomScale
        scrollView.setZoomScale(1, animated: false)
        underlay.frame = CGRect(origin: .zero, size: layout.documentSize)
        scrollView.contentSize = layout.documentSize
        let renderer = model.renderer
        for (id, pageView) in pages {
            guard let index = model.manifest.pages.firstIndex(where: { $0.id == id }) else {
                removePage(id)
                continue
            }
            pageView.frame = layout.frames[index]
            pageView.setPageNumber(index + 1)
            pageView.update(page: model.manifest.pages[index], renderer: renderer)
            controller.reloadInk(onPage: id)
        }
        scrollView.setZoomScale(zoom, animated: false)
        controller.finishViewportRebuild()
    }

    func syncVisiblePages() {
        guard let controller, !isSyncing,
              controller.scrollView.bounds.width > 0, controller.scrollView.bounds.height > 0 else { return }
        isSyncing = true
        defer { isSyncing = false }
        let indices = layout.visiblePages(in: documentViewport)
        var needed = Set(indices.compactMap { model.manifest.pages[safe: $0]?.id })
        needed.formUnion(controller.retainedPageIDs)
        for id in Array(pages.keys) where !needed.contains(id) {
            controller.flushInk(onPage: id)
            removePage(id)
        }
        guard Set(pages.keys) != needed else { return }
        let renderer = model.renderer
        for index in indices {
            guard let page = model.manifest.pages[safe: index], pages[page.id] == nil else { continue }
            let pageView = PageView(page: page, renderer: renderer, controller: controller)
            pageView.frame = layout.frames[index]
            pageView.setPageNumber(index + 1)
            pages[page.id] = pageView
            underlay.addSubview(pageView)
            let canvas = pageView.canvas
            canvas.controller = controller
            canvas.pageID = page.id
            controller.configureLoadedPage(pageView)
            canvas.delegate = controller
            toolPicker.addObserver(canvas)
            pageView.updateContentScale(controller.scrollView.zoomScale * (controller.view.window?.screen.scale ?? 2))
        }
        controller.viewportDidSyncPages()
    }

    private func removePage(_ id: UUID) {
        guard let page = pages.removeValue(forKey: id) else { return }
        guard let controller else { page.removeFromSuperview(); return }
        controller.willDiscardCanvas(page.canvas)
        toolPicker.removeObserver(page.canvas)
        page.canvas.delegate = nil
        page.canvas.controller = nil
        page.removeFromSuperview()
    }

    func replaceInkCanvas(onPage id: UUID) -> Bool {
        guard let controller, let page = pages[id], controller.canReplaceInkCanvas(page.canvas) else { return false }
        let old = page.canvas
        // Disconnect events before responder/input teardown can publish old ink.
        old.delegate = nil
        old.controller = nil
        toolPicker.removeObserver(old)
        controller.willDiscardCanvas(old)
        old.drawingGestureRecognizer.isEnabled = false
        let replacement = page.replaceInkCanvas()
        replacement.controller = controller
        replacement.pageID = id
        controller.configureLoadedPage(page)
        replacement.delegate = controller
        toolPicker.addObserver(replacement)
        page.updateContentScale(controller.scrollView.zoomScale * (controller.view.window?.screen.scale ?? 2))
        controller.viewportDidSyncPages()
        return true
    }

    func reloadElements(page index: Int) {
        guard let page = model.manifest.pages[safe: index], let pageView = pages[page.id] else { return }
        pageView.page = page
        pageView.reloadElements()
        controller?.syncSelection()
    }

    func refreshBackgrounds() {
        let renderer = model.renderer
        for page in model.manifest.pages { pages[page.id]?.update(page: page, renderer: renderer) }
    }
}
