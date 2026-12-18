import NoteEngine
import PencilKit
import UIKit

extension NoteCanvasController: CanvasSelectionHost {
    func circleSelected(_ polygon: [CGPoint], onPage pageID: UUID) {
        guard let index = model.manifest.pages.firstIndex(where: { $0.id == pageID }), !polygon.isEmpty else { return }
        model.currentPageIndex = index
        perform(.activateLasso(rectangle: false)); mixedSelection.select(polygon)
    }
    func refreshInkMetadata() {
        guard isViewLoaded, let page = model.manifest.pages[safe: model.currentPageIndex] else { return }
        InkAutomationMetadata.update(in: view, identifier: "note-ink-metadata",
            drawing: inkCanvas(onPage: page.id)?.drawing ?? model.drawing(for: page.id), scrollView: scrollView, pageID: page.id)
    }
    var selectionTools: CanvasSelectionTools { model.selectionTools }
    var selectionPackage: NotePackage { model.package }
    var selectionManifest: NoteManifest { model.manifest }
    var selectionCatalog: PackCatalog { model.catalog }

    func selectionSnapshot() -> CanvasEditingSnapshot? {
        guard replayCutoff == nil, let page = model.manifest.pages[safe: model.currentPageIndex] else { return nil }
        flushInk()
        return CanvasEditingSnapshot(pageID: page.id, drawing: model.drawing(for: page.id), elements: page.elements)
    }

    func commitSelection(_ snapshot: CanvasEditingSnapshot, name: String) -> Bool {
        guard model.manifest.pages.contains(where: { $0.id == snapshot.pageID }) else { return false }
        model.commitCanvasEdit(onPage: snapshot.pageID, drawing: snapshot.drawing, elements: snapshot.elements,
                               name: name, embedded: snapshot.embedded)
        return InkContentEquality.equal(model.drawing(for: snapshot.pageID), snapshot.drawing)
            && model.manifest.pages.first(where: { $0.id == snapshot.pageID })?.elements == ShapeGeometry.resolvingConnections(in: snapshot.elements)
    }

    func installSelectionOverlay(_ overlay: CanvasSelectionOverlay) {
        guard let page = model.manifest.pages[safe: model.currentPageIndex],
              let surface = inkCanvas(onPage: page.id)?.superview else { return }
        if overlay.superview !== surface { overlay.removeFromSuperview(); surface.addSubview(overlay) }
        overlay.frame = surface.bounds
        overlay.displayScale = scrollView.zoomScale
        surface.bringSubviewToFront(overlay)
        scrollView.panGestureRecognizer.minimumNumberOfTouches = 2
    }

    func selectionInsertionPoint() -> CGPoint {
        visibleCenter(onPage: model.currentPageIndex) ?? CGPoint(x: 306, y: 396)
    }
    func selectionFailed(_ message: String) { model.errorMessage = message }
    func convertSelectionInk(_ drawing: PKDrawing) async throws -> PageElement? {
        guard let page = model.manifest.pages[safe: model.currentPageIndex] else { return nil }
        return try await NoteTextService().textElement(for: drawing, pageSize: page.size, style: model.textStyle)
    }

    func perform(_ command: CanvasEditingCommand) {
        if case .finishTool = command {
            endTextEditing(); flushInk(); mixedSelection.stop()
            if model.selectionTools.laserEnabled { laserPointer.setEnabled(false) }
            if model.selectionTools.eyedropperEnabled { eyedropper.setEnabled(false) }
            if model.selectionTools.zoomWritingEnabled { zoomWriting.setEnabled(false) }
            model.selectionTools.laserEnabled = false
            model.selectionTools.eyedropperEnabled = false
            model.selectionTools.zoomWritingEnabled = false
            model.mode = .view
            updateZoomLayout(); view.setNeedsLayout(); apply()
            return
        }
        if case .eyedropper = command {} else if model.selectionTools.eyedropperEnabled {
            model.selectionTools.eyedropperEnabled = false; eyedropper.setEnabled(false)
        }
        switch command {
        case .eyedropper(let enabled):
            flushInk(); endTextEditing(); mixedSelection.stop(); model.mode = .view
            model.selectionTools.laserEnabled = false; laserPointer.setEnabled(false)
            if model.selectionTools.zoomWritingEnabled {
                model.selectionTools.zoomWritingEnabled = false; zoomWriting.setEnabled(false)
            }
            updateZoomLayout(); view.setNeedsLayout(); view.layoutIfNeeded()
            eyedropper.setEnabled(enabled)
            model.selectionTools.eyedropperEnabled = eyedropper.isEnabled
            apply()
        case .activateLasso, .paste:
            endTextEditing(); flushInk(); model.mode = .view
            model.selectionTools.laserEnabled = false; laserPointer.setEnabled(false)
            mixedSelection.perform(command); apply()
        case .laser(let enabled):
            endTextEditing(); flushInk(); mixedSelection.stop(); model.mode = .view
            model.selectionTools.laserEnabled = enabled; laserPointer.setEnabled(enabled); apply()
        case .zoomWriting(let enabled):
            endTextEditing(); flushInk(); mixedSelection.stop()
            model.selectionTools.laserEnabled = false; laserPointer.setEnabled(false)
            if enabled { model.mode = .pen }
            model.selectionTools.zoomWritingEnabled = enabled
            zoomWriting.setEnabled(enabled)
            model.selectionTools.zoomWritingEnabled = zoomWriting.isEnabled
            updateZoomLayout(); apply()
        case .zoomNextLine: zoomWriting.nextLine()
        default: mixedSelection.perform(command)
        }
    }
}
