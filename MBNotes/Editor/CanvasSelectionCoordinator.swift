import NoteEngine
import PencilKit
import UIKit

/// Captured drawing indices remain valid only while the source content is unchanged.
@MainActor
final class CanvasSelectionCoordinator {
    private weak var host: (any CanvasSelectionHost)?
    let overlay = CanvasSelectionOverlay()
    private var snapshot: CanvasEditingSnapshot?
    private var strokeIndices = Set<Int>()
    private var elementIDs = Set<UUID>()
    private var conversion: Task<Void, Never>?
    private var generation = UUID()
    private var region: SelectionRegion?
    private var filters: [Bool] = []
    private var isPublishing = false

    init(host: any CanvasSelectionHost) {
        self.host = host
        overlay.coordinator = self
    }

    var active: Bool { host?.selectionTools.isActive == true }
    var selectedPageID: UUID? { snapshot?.pageID }

    func update() {
        guard let host else { return }
        host.selectionTools.canPaste = CanvasSelectionClipboard.available
        if !active {
            clear(); overlay.removeFromSuperview()
        } else {
            overlay.rectangle = host.selectionTools.rectangle
            // Host publication can synchronously reload views and call update.
            // The old snapshot is expected to differ until readback completes.
            if !isPublishing {
                if let region, filters != host.selectionTools.configuration.filters { select(region.polygon) }
                if snapshot != nil, !valid() { clear() }
            }
            host.installSelectionOverlay(overlay)
        }
    }

    func stop() {
        host?.selectionTools.isActive = false
        clear(); overlay.removeFromSuperview()
    }

    func perform(_ command: CanvasEditingCommand) {
        guard !isPublishing, let host else { return }
        switch command {
        case .activateLasso(let rectangle):
            clear(); host.selectionTools.rectangle = rectangle; host.selectionTools.isActive = true; update()
        case .captureElement:
            host.selectionTools.capturedElement = nil
            guard valid(), let snapshot else { return }
            do {
                host.selectionTools.capturedElement = try CanvasSelectionClipboard.capture(snapshot, strokeIndices: strokeIndices,
                    elementIDs: elementIDs, package: host.selectionPackage, manifest: host.selectionManifest, catalog: host.selectionCatalog)
            } catch { host.selectionFailed(error.localizedDescription) }
        case .copy, .cut:
            guard valid(), let snapshot else { return }
            do {
                try CanvasSelectionClipboard.capture(snapshot, strokeIndices: strokeIndices, elementIDs: elementIDs,
                                                     package: host.selectionPackage, manifest: host.selectionManifest,
                                                     catalog: host.selectionCatalog).write()
                host.selectionTools.canPaste = true
                if case .cut = command { remove(name: "Cut Selection") }
            } catch { host.selectionFailed(error.localizedDescription) }
        case .delete: remove(name: "Delete Selection")
        case .paste: paste()
        case .duplicate: duplicate()
        case .recolor(let color): recolor(color)
        case .move(let offset): transform(CGAffineTransform(translationX: offset.x, y: offset.y), name: "Move Selection")
        case .resize(let factor):
            guard factor.isFinite, factor > 0, factor <= 10 else { return }
            aroundCenter(CGAffineTransform(scaleX: factor, y: factor), name: "Resize Selection")
        case .rotate(let angle):
            guard angle.isFinite else { return }
            aroundCenter(CGAffineTransform(rotationAngle: angle), name: "Rotate Selection")
        case .convertHandwriting: convert()
        case .laser, .zoomWriting, .zoomNextLine, .eyedropper, .finishTool: break
        }
    }

    func select(_ polygon: [CGPoint]) {
        guard !isPublishing else { return }
        clear()
        guard let host, let region = SelectionRegion(polygon: polygon), let source = host.selectionSnapshot() else { return }
        snapshot = source
        self.region = region
        filters = host.selectionTools.configuration.filters
        strokeIndices = host.selectionTools.includesInk ? InkEditing.selectedIndices(in: source.drawing, region: region) : []
        elementIDs = Set(source.elements.filter { host.selectionTools.accepts($0) && region.intersects($0) }.map(\.id))
        refresh()
    }

    func moved(by offset: CGPoint) { perform(.move(offset)) }
    func resized(from old: CGRect, to new: CGRect) {
        guard old.width > 0, old.height > 0, new.width >= 12, new.height >= 12 else { return }
        let edit = CGAffineTransform(translationX: -old.minX, y: -old.minY)
            .concatenating(CGAffineTransform(scaleX: new.width / old.width, y: new.height / old.height))
            .concatenating(CGAffineTransform(translationX: new.minX, y: new.minY))
        transform(edit, name: "Resize Selection")
    }

    private func valid() -> Bool {
        let current = host?.selectionSnapshot()
        guard let snapshot, let current, snapshot.pageID == current.pageID,
              snapshot.elements == current.elements,
              InkContentEquality.equal(snapshot.drawing, current.drawing) else {
            CanvasSelectionDiagnostics.record("invalid", expected: snapshot, actual: current)
            clear(); return false
        }
        return !strokeIndices.isEmpty || !elementIDs.isEmpty
    }

    private func clear() {
        generation = UUID(); conversion?.cancel(); conversion = nil
        snapshot = nil; strokeIndices = []; elementIDs = []; region = nil
        host?.selectionTools.clearCounts(); overlay.selectionBounds = .null
        overlay.accessibilityValue = "0 strokes, 0 objects"
    }

    private func refresh() {
        guard let snapshot, let host else { return }
        var bounds = InkEditing.selectedBounds(in: snapshot.drawing, indices: strokeIndices)
        for element in snapshot.elements where elementIDs.contains(element.id) { bounds = bounds.union(SelectionRegion.bounds(of: element)) }
        overlay.selectionBounds = bounds
        host.selectionTools.selectedStrokeCount = strokeIndices.count
        host.selectionTools.selectedElementCount = elementIDs.count
        host.selectionTools.selectedRecolorableElementCount = snapshot.elements.filter {
            elementIDs.contains($0.id) && ($0.kind == .text || $0.kind == .shape || $0.kind == .tape)
        }.count
        overlay.accessibilityValue = "\(strokeIndices.count) strokes, \(elementIDs.count) objects"
    }

    @discardableResult private func commit(_ changed: CanvasEditingSnapshot, name: String, strokes: Set<Int>? = nil, elements: Set<UUID>? = nil) -> Bool {
        guard !isPublishing, let host else { return false }
        let proposedIndices = strokes ?? strokeIndices
        let proposedElementIDs = elements ?? elementIDs
        let capturedGeneration = generation
        isPublishing = true
        defer { isPublishing = false }
        guard host.commitSelection(changed, name: name) else {
            CanvasSelectionDiagnostics.record("commit-rejected", expected: changed, actual: host.selectionSnapshot())
            return false
        }
        guard let current = host.selectionSnapshot() else {
            CanvasSelectionDiagnostics.record("publication-unavailable", expected: changed, actual: nil)
            clear(); return true
        }
        // Explicitly stopping the tool during a host callback must remain final.
        guard generation == capturedGeneration else { return true }
        guard current.pageID == changed.pageID else { clear(); return true }
        guard let publishedIndices = host.publishedSelectionIndices(from: changed.drawing, to: current.drawing,
                                                                    selected: proposedIndices) else {
            CanvasSelectionDiagnostics.record("mapping-rejected", expected: changed, actual: current, selected: proposedIndices)
            // Publication already succeeded. Preserve imported dependencies and
            // saved content, but never keep indices whose identity is uncertain.
            clear()
            return true
        }
        snapshot = current
        strokeIndices = publishedIndices
        elementIDs = proposedElementIDs
        refresh()
        return true
    }

    private func remove(name: String) {
        guard valid(), let snapshot else { return }
        let changed = CanvasEditingSnapshot(pageID: snapshot.pageID,
            drawing: InkEditing.removing(snapshot.drawing, indices: strokeIndices),
            elements: snapshot.elements.filter { !elementIDs.contains($0.id) })
        commit(changed, name: name, strokes: [], elements: [])
        clear()
    }

    private func aroundCenter(_ operation: CGAffineTransform, name: String) {
        guard valid(), !overlay.selectionBounds.isNull else { return }
        let center = CGPoint(x: overlay.selectionBounds.midX, y: overlay.selectionBounds.midY)
        transform(CGAffineTransform(translationX: -center.x, y: -center.y).concatenating(operation)
            .concatenating(CGAffineTransform(translationX: center.x, y: center.y)), name: name)
    }

    private func transform(_ edit: CGAffineTransform, name: String) {
        guard valid(), let snapshot else { return }
        let elements = snapshot.elements.map { element -> PageElement in
            guard elementIDs.contains(element.id) else { return element }
            var changed = element
            let center = CGPoint(x: element.frame.x + element.frame.width / 2, y: element.frame.y + element.frame.height / 2).applying(edit)
            let xScale = hypot(edit.a, edit.b), yScale = hypot(edit.c, edit.d)
            changed.frame.width *= xScale; changed.frame.height *= yScale
            changed.frame.x = center.x - changed.frame.width / 2; changed.frame.y = center.y - changed.frame.height / 2
            changed.rotation += atan2(edit.b, edit.a)
            if var shape = changed.shape {
                // Moving a connector explicitly detaches its endpoints from external objects.
                if let attachment = shape.startAttachment, !elementIDs.contains(attachment.elementID) { shape.startAttachment = nil }
                if let attachment = shape.endAttachment, !elementIDs.contains(attachment.elementID) { shape.endAttachment = nil }
                changed.shape = shape
            }
            return changed
        }
        if commit(CanvasEditingSnapshot(pageID: snapshot.pageID, drawing: InkEditing.transforming(snapshot.drawing, indices: strokeIndices, by: edit),
                                         elements: elements), name: name), let region {
            self.region = SelectionRegion(polygon: region.polygon.map { $0.applying(edit) })
        }
    }

    private func recolor(_ color: String) {
        guard valid(), let snapshot, host?.selectionTools.canRecolorSelection == true, ColorSpec.hex(color) != nil else { return }
        let elements = snapshot.elements.map { element -> PageElement in
            guard elementIDs.contains(element.id) else { return element }
            var changed = element
            if let text = changed.text { changed.text = text.applyingStyle(in: nil) { $0.color = color } }
            if changed.shape != nil { changed.shape?.strokeColor = color }
            if changed.tape != nil { changed.tape?.color = color }
            return changed
        }
        commit(CanvasEditingSnapshot(pageID: snapshot.pageID, drawing: InkEditing.recoloring(snapshot.drawing, indices: strokeIndices, colorHex: color),
                                     elements: elements), name: "Recolor Selection")
    }

    private func duplicate() {
        guard valid(), let snapshot else { return }
        let ids = Dictionary(uniqueKeysWithValues: snapshot.elements.filter { elementIDs.contains($0.id) }.map { ($0.id, UUID()) })
        let copies = snapshot.elements.compactMap { element -> PageElement? in
            guard let id = ids[element.id] else { return nil }
            var copy = element; copy.id = id; copy.frame.x += 20; copy.frame.y += 20
            if var shape = copy.shape {
                if let attachment = shape.startAttachment, let target = ids[attachment.elementID] { shape.startAttachment?.elementID = target }
                else { shape.startAttachment = nil }
                if let attachment = shape.endAttachment, let target = ids[attachment.elementID] { shape.endAttachment?.elementID = target }
                else { shape.endAttachment = nil }
                copy.shape = shape
            }
            return copy
        }
        let drawing = InkEditing.duplicating(snapshot.drawing, indices: strokeIndices)
        commit(CanvasEditingSnapshot(pageID: snapshot.pageID, drawing: drawing, elements: snapshot.elements + copies), name: "Duplicate Selection",
               strokes: Set(snapshot.drawing.strokes.count..<drawing.strokes.count), elements: Set(copies.map(\.id)))
    }

    private func paste() {
        guard let host, let source = host.selectionSnapshot() else { return }
        do {
            guard let clipboard = try CanvasSelectionClipboard.read() else { return }
            let imported = try clipboard.importing(into: host.selectionPackage)
            var didCommit = false
            defer { if !didCommit { imported.discardDependencies(in: host.selectionPackage) } }
            var bounds = imported.drawing.bounds
            for element in imported.elements { bounds = bounds.union(SelectionRegion.bounds(of: element)) }
            guard !bounds.isNull else { return }
            let point = host.selectionInsertionPoint()
            let offset = CGPoint(x: point.x - bounds.midX, y: point.y - bounds.midY)
            let transform = CGAffineTransform(translationX: offset.x, y: offset.y)
            let pasted = imported.drawing.transformed(using: transform)
            let elements = imported.elements.map { element -> PageElement in
                var element = element; element.frame.x += offset.x; element.frame.y += offset.y; return element
            }
            host.selectionTools.isActive = true
            snapshot = source; strokeIndices = []; elementIDs = []
            didCommit = commit(CanvasEditingSnapshot(pageID: source.pageID, drawing: PKDrawing(strokes: source.drawing.strokes + pasted.strokes),
                                         elements: source.elements + elements, embedded: imported.embedded), name: "Paste Selection",
                   strokes: Set(source.drawing.strokes.count..<(source.drawing.strokes.count + pasted.strokes.count)), elements: Set(elements.map(\.id)))
            update()
        } catch { host.selectionFailed(error.localizedDescription) }
    }

    private func convert() {
        guard valid(), let snapshot, let host, !strokeIndices.isEmpty else { return }
        let capturedGeneration = generation
        let selected = PKDrawing(strokes: snapshot.drawing.strokes.enumerated().compactMap { strokeIndices.contains($0.offset) ? $0.element : nil })
        conversion?.cancel()
        CanvasSelectionDiagnostics.conversion("start", strokes: selected.strokes.count)
        conversion = Task { [weak self, weak host] in
            do {
                let element = try await host?.convertSelectionInk(selected)
                CanvasSelectionDiagnostics.conversion("recognized", strokes: selected.strokes.count,
                    hasElement: element != nil, generationMatches: self?.generation == capturedGeneration, cancelled: Task.isCancelled)
                guard let element, !Task.isCancelled,
                      let self, self.generation == capturedGeneration, self.valid() else { return }
                let committed = self.commit(CanvasEditingSnapshot(pageID: snapshot.pageID, drawing: InkEditing.removing(snapshot.drawing, indices: self.strokeIndices),
                                                  elements: snapshot.elements + [element]), name: "Convert Selected Handwriting", strokes: [], elements: [element.id])
                CanvasSelectionDiagnostics.conversion(committed ? "committed" : "rejected", strokes: selected.strokes.count)
            } catch {
                CanvasSelectionDiagnostics.conversion("error", strokes: selected.strokes.count, cancelled: Task.isCancelled)
                if !Task.isCancelled { host?.selectionFailed(error.localizedDescription) }
            }
        }
    }
}
