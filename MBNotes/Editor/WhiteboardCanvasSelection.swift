import NoteEngine
import PencilKit
import UIKit

extension WhiteboardCanvasController: CanvasSelectionHost {
    func clearVisibleArea() {
        guard let source = selectionSnapshot() else { return }
        let visible = worldViewport.offsetBy(dx: -worldOrigin.x, dy: -worldOrigin.y)
        guard let region = SelectionRegion(rectangle: visible) else { return }
        let elements = source.elements.filter { $0.editingLocked || !region.intersects($0) }
        _ = commitSelection(CanvasEditingSnapshot(pageID: source.pageID,
            drawing: InkEditing.clearing(source.drawing, in: visible), elements: elements), name: "Clear Visible Area")
        mixedSelection.update()
    }
    func refreshInkMetadata() {
        guard isViewLoaded else { return }
        InkAutomationMetadata.update(in: view, identifier: "whiteboard-ink-metadata",
            drawing: canvas.drawing, scrollView: scrollView, pageID: model.manifest.id, origin: worldOrigin)
    }
    var selectionTools: CanvasSelectionTools { model.selectionTools }
    var selectionPackage: NotePackage { model.package }
    var selectionManifest: NoteManifest { model.manifest }
    var selectionCatalog: PackCatalog { model.catalog }

    func selectionSnapshot() -> CanvasEditingSnapshot? {
        guard isViewLoaded, flush() else { return nil }
        return CanvasEditingSnapshot(pageID: model.manifest.id, drawing: canvas.drawing, elements: model.spec.elements.map(localElement))
    }

    func commitSelection(_ snapshot: CanvasEditingSnapshot, name: String) -> Bool {
        selectionPublication = nil
        guard flush() else { return false }
        do {
            let proposedOrders = try model.commit(snapshot.drawing, relativeTo: worldOrigin, replacing: loadedIDs,
                elements: snapshot.elements.map(worldElement), embedded: snapshot.embedded)
            reloadViewport(force: true)
            do {
                let published = try model.orderedStrokes(for: loadedIDs, relativeTo: worldOrigin)
                if let revision = model.storageRevision {
                    selectionPublication = CanvasSelectionStrokeMapping.Publication(proposed: snapshot.drawing, proposedOrders: proposedOrders,
                        published: PKDrawing(strokes: published.map(\.stroke)), publishedOrders: published.map(\.order),
                        storageRevision: revision, origin: worldOrigin)
                }
            } catch { model.errorMessage = error.localizedDescription }
            // A failed receipt read must not turn a durable publication into a
            // rejected paste whose imported dependencies would be discarded.
            return true
        } catch { model.errorMessage = error.localizedDescription; return false }
    }

    func publishedSelectionIndices(from proposed: PKDrawing, to published: PKDrawing, selected: Set<Int>) -> Set<Int>? {
        // This receipt exists only after our own successful durable commit. Its
        // drawing guards remain exact; it never canonicalizes live snapshots.
        guard let receipt = selectionPublication else { return nil }
        selectionPublication = nil
        return receipt.indices(from: proposed, to: published, selected: selected, storageRevision: model.storageRevision, origin: worldOrigin)
    }

    func installSelectionOverlay(_ overlay: CanvasSelectionOverlay) {
        if overlay.superview !== selectionSurface { overlay.removeFromSuperview(); selectionSurface.addSubview(overlay) }
        overlay.frame = selectionSurface.bounds
        overlay.displayScale = scrollView.zoomScale
        selectionSurface.bringSubviewToFront(overlay)
        scrollView.panGestureRecognizer.minimumNumberOfTouches = 2
    }

    func selectionInsertionPoint() -> CGPoint {
        CGPoint(x: worldViewport.midX - worldOrigin.x, y: worldViewport.midY - worldOrigin.y)
    }
    func selectionFailed(_ message: String) { model.errorMessage = message }
    func convertSelectionInk(_ drawing: PKDrawing) async throws -> PageElement? {
        try await NoteTextService().textElement(for: drawing,
            pageSize: PageSize(width: selectionSurface.bounds.width, height: selectionSurface.bounds.height), style: model.textStyle)
    }

    func zoomWritingOverview() -> UIImage? {
        let region = zoomWritingPage
        guard region.width > 0, region.height > 0 else { return nil }
        let elements = model.spec.elements.map { element -> PageElement in
            var local = localElement(element); local.frame.x -= region.minX; local.frame.y -= region.minY; return local
        }
        let page = PageSpec(size: PageSize(width: region.width, height: region.height), paper: PaperRef(template: .blankPaper), elements: elements)
        let drawing = canvas.drawing.transformed(using: CGAffineTransform(translationX: -region.minX, y: -region.minY))
        return PageRenderer(package: model.package, manifest: model.manifest, catalog: model.catalog).image(for: page, width: 360, ink: drawing)
    }

    func perform(_ command: CanvasEditingCommand) {
        if case .finishTool = command {
            endTextEditing(); _ = flush(); mixedSelection.stop()
            if model.selectionTools.laserEnabled { laserPointer.setEnabled(false) }
            if model.selectionTools.eyedropperEnabled { eyedropper.setEnabled(false) }
            if model.selectionTools.zoomWritingEnabled { zoomWriting.setEnabled(false) }
            model.selectionTools.laserEnabled = false
            model.selectionTools.eyedropperEnabled = false
            model.selectionTools.zoomWritingEnabled = false
            model.mode = .view
            view.setNeedsLayout(); apply()
            return
        }
        guard flush() else { return }
        if case .eyedropper = command {} else if model.selectionTools.eyedropperEnabled {
            model.selectionTools.eyedropperEnabled = false; eyedropper.setEnabled(false)
        }
        switch command {
        case .eyedropper(let enabled):
            endTextEditing(); mixedSelection.stop(); model.mode = .view
            model.selectionTools.laserEnabled = false; laserPointer.setEnabled(false)
            if model.selectionTools.zoomWritingEnabled {
                model.selectionTools.zoomWritingEnabled = false; zoomWriting.setEnabled(false)
            }
            view.setNeedsLayout(); view.layoutIfNeeded()
            eyedropper.setEnabled(enabled)
            model.selectionTools.eyedropperEnabled = eyedropper.isEnabled
            apply()
        case .activateLasso, .paste:
            endTextEditing(); model.mode = .view
            model.selectionTools.laserEnabled = false; laserPointer.setEnabled(false)
            mixedSelection.perform(command); apply()
        case .laser(let enabled):
            endTextEditing(); mixedSelection.stop(); model.mode = .view
            model.selectionTools.laserEnabled = enabled; laserPointer.setEnabled(enabled); apply()
        case .zoomWriting(let enabled):
            endTextEditing(); mixedSelection.stop()
            model.selectionTools.laserEnabled = false; laserPointer.setEnabled(false)
            if enabled { model.mode = .pen }
            if enabled { zoomWritingPage = worldViewport.offsetBy(dx: -worldOrigin.x, dy: -worldOrigin.y) }
            model.selectionTools.zoomWritingEnabled = enabled
            zoomWriting.setEnabled(enabled)
            model.selectionTools.zoomWritingEnabled = zoomWriting.isEnabled
            view.setNeedsLayout(); apply()
        case .zoomNextLine: zoomWriting.nextLine()
        default: mixedSelection.perform(command)
        }
    }
}
