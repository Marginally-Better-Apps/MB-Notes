import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct WhiteboardElementPersistenceTests {
    private func model() throws -> WhiteboardModel {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("board-elements-\(UUID().uuidString).mbnote")
        return try WhiteboardModel(package: NotePackage.create(at: url,
            manifest: NoteFactory.whiteboard(title: "Durable objects", accentColor: "#8056F6")))
    }

    private func blockJournal(_ package: NotePackage) throws {
        for path in ["history/whiteboard.json", "whiteboard-recovery.json"] {
            let url = package.url.appendingPathComponent(path)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    private func allowRecovery(_ package: NotePackage) throws {
        try FileManager.default.removeItem(at: package.url.appendingPathComponent("whiteboard-recovery.json"))
    }

    private func edit(_ action: String, model: WhiteboardModel, element: PageElement) {
        switch action {
        case "add": model.addElement(.text("New object", frame: Rect(x: 200, y: 40, width: 180, height: 60)))
        case "resize":
            var changed = element; changed.frame.width = 110
            model.updateElement(changed)
        case "remove": model.removeElement(element.id)
        default: model.arrangeElement(element.id, front: false)
        }
    }

    private func importedVectorSticker(into package: NotePackage) throws -> CanvasSelectionClipboard.ImportedSelection {
        let reference = ContentRef(packID: "source.pack", itemID: "triangle")
        var layer = Layer(type: "star")
        layer.points = 3; layer.innerRatio = 1; layer.fill = "#8056F6"
        var resources = EmbeddedResources()
        resources.stickers[reference.rawValue] = StickerDefinition(id: reference.itemID, name: "Triangle", layers: [layer], canvas: .a5)
        let element = PageElement(kind: .sticker, frame: Rect(x: 20, y: 40, width: 80, height: 80), sticker: reference)
        return try CanvasSelectionClipboard(version: 1, ink: try InkDrawingArchive.data(for: PKDrawing()),
            elements: [element], images: [:], embedded: resources).importing(into: package)
    }

    private func canvas(for model: WhiteboardModel) -> WhiteboardCanvasController {
        let controller = WhiteboardCanvasController(model: model)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 430, height: 800)
        controller.view.setNeedsLayout(); controller.view.layoutIfNeeded()
        return controller
    }

    @Test(arguments: [false, true])
    func vectorPasteRecoversBeforeAutosaveIncludingUndoRedoResources(fallback: Bool) throws {
        let model = try model()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        if fallback {
            try Data("block normal history".utf8).write(to: model.package.url.appendingPathComponent("history"))
        }
        let controller = canvas(for: model)
        let imported = try importedVectorSticker(into: model.package)
        let reference = try #require(imported.elements.first?.sticker)
        #expect(controller.commitSelection(CanvasEditingSnapshot(pageID: model.manifest.id,
            drawing: imported.drawing, elements: imported.elements, embedded: imported.embedded), name: "Paste Selection"))
        let elements = model.spec.elements
        let onDiskManifest = try model.package.readManifest()
        #expect(onDiskManifest.embedded.stickers[reference.rawValue] == nil,
                "recovery must work before the asynchronous manifest save")
        #expect(onDiskManifest.whiteboard?.elements.isEmpty == true)
        let journal = try #require(try model.package.readWhiteboardUndo())
        #expect(journal.currentEmbedded?.stickers[reference.rawValue] == imported.embedded.stickers[reference.rawValue])
        let reopened = try WhiteboardModel(package: model.package)
        defer { reopened.close() }
        #expect(reopened.spec.elements == elements)
        #expect(PackCatalog.empty.resolveSticker(reference, embedded: reopened.manifest.embedded) != nil)
        reopened.undo()
        #expect(reopened.spec.elements.isEmpty)
        let afterUndo = try WhiteboardModel(package: model.package)
        defer { afterUndo.close() }
        #expect(afterUndo.canRedo)
        afterUndo.redo()
        #expect(afterUndo.spec.elements == elements)
        #expect(PackCatalog.empty.resolveSticker(reference, embedded: afterUndo.manifest.embedded) != nil)
    }

    @Test func failedVectorPastePublishesNeitherObjectsNorResourcesAndRetryRecovers() throws {
        let model = try model()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let controller = canvas(for: model)
        let imported = try importedVectorSticker(into: model.package)
        let reference = try #require(imported.elements.first?.sticker)
        let snapshot = CanvasEditingSnapshot(pageID: model.manifest.id,
            drawing: imported.drawing, elements: imported.elements, embedded: imported.embedded)
        let originalSpec = model.spec
        let originalEmbedded = model.manifest.embedded
        let revision = model.revision
        try blockJournal(model.package)
        #expect(!controller.commitSelection(snapshot, name: "Paste Selection"))
        #expect(model.errorMessage != nil)
        #expect(model.spec == originalSpec && model.manifest.embedded == originalEmbedded)
        #expect(model.revision == revision && !model.canUndo && !model.canRedo)
        #expect(model.manifest.embedded.stickers[reference.rawValue] == nil)
        try allowRecovery(model.package)
        model.errorMessage = nil
        #expect(controller.commitSelection(snapshot, name: "Paste Selection"))
        #expect(model.errorMessage == nil)
        let saved = try #require(try model.package.readWhiteboardUndo())
        #expect(saved.undo.count == 1 && saved.redo.isEmpty)
        let reopened = try WhiteboardModel(package: model.package)
        defer { reopened.close() }
        #expect(reopened.spec.elements == model.spec.elements)
        #expect(PackCatalog.empty.resolveSticker(reference, embedded: reopened.manifest.embedded) != nil)
    }

    @Test(arguments: ["add", "resize", "remove", "arrange"])
    func failedObjectJournalLeavesContentSelectionAndRedoUnchangedAndRetryIsDurable(action: String) throws {
        let model = try model()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let first = PageElement.text("First", frame: Rect(x: 10, y: 40, width: 180, height: 60))
        let second = PageElement.text("Second", frame: Rect(x: 30, y: 140, width: 180, height: 60))
        model.addElement(first); model.addElement(second)
        var resized = second; resized.frame.width = 90
        model.updateElement(resized); model.undo()
        let spec = model.spec
        let revision = model.revision
        let previous = try #require(try model.package.readWhiteboardUndo())
        let selected = model.selection
        let mode = model.mode
        #expect(model.canUndo && model.canRedo)
        try blockJournal(model.package)
        edit(action, model: model, element: second)
        #expect(model.errorMessage != nil)
        #expect(model.spec == spec)
        #expect(model.revision == revision)
        #expect(model.selection == selected)
        #expect(model.mode == mode)
        #expect(model.canUndo && model.canRedo)
        try allowRecovery(model.package)
        model.errorMessage = nil
        edit(action, model: model, element: second)
        #expect(model.errorMessage == nil)
        let next = model.spec
        #expect(next != spec)
        let saved = try #require(try model.package.readWhiteboardUndo())
        #expect(saved.undo.count == previous.undo.count + 1)
        #expect(saved.redo.isEmpty)
        #expect(saved.currentElements == next.elements)
        model.close()
        let reopened = try WhiteboardModel(package: model.package)
        defer { reopened.close() }
        #expect(reopened.spec.elements == next.elements)
        reopened.undo()
        #expect(reopened.spec.elements == spec.elements)
        reopened.redo()
        #expect(reopened.spec.elements == next.elements)
    }

    @Test(arguments: [false, true])
    func failedTextCompletionRollsBackPreviewWithoutConsumingHistoryThenRetries(remove: Bool) throws {
        let model = try model()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let before = PageElement.text("Original writing", frame: Rect(x: 20, y: 40, width: 240, height: 60))
        model.addElement(before)
        let previous = try #require(try model.package.readWhiteboardUndo())
        try blockJournal(model.package)
        var after = before; after.text?.string = "Edited writing"
        model.updateElement(after, undoable: false)
        let previewRevision = model.revision
        model.commitTextEdit(before: before, after: remove ? nil : after)
        #expect(model.errorMessage != nil)
        #expect(model.spec.elements == [before])
        #expect(model.revision == previewRevision)
        #expect(model.canUndo && !model.canRedo)
        try allowRecovery(model.package)
        model.errorMessage = nil
        model.commitTextEdit(before: before, after: remove ? nil : after)
        #expect(model.errorMessage == nil)
        let saved = try #require(try model.package.readWhiteboardUndo())
        #expect(saved.undo.count == previous.undo.count + 1)
        #expect(saved.currentElements == (remove ? [] : [after]))
        model.close()
        let reopened = try WhiteboardModel(package: model.package)
        defer { reopened.close() }
        #expect(reopened.spec.elements == (remove ? [] : [after]))
        reopened.undo()
        #expect(reopened.spec.elements == [before])
        reopened.redo()
        #expect(reopened.spec.elements == (remove ? [] : [after]))
    }

    @Test func objectActionsAbortWhenActualPendingInkCannotFlushToEitherJournalSlot() throws {
        let model = try model()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let first = PageElement.text("First", frame: Rect(x: 10, y: 40, width: 180, height: 60))
        let second = PageElement.text("Second", frame: Rect(x: 30, y: 140, width: 180, height: 60))
        model.addElement(first); model.addElement(second)
        let controller = WhiteboardCanvasController(model: model)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 430, height: 800)
        controller.view.setNeedsLayout(); controller.view.layoutIfNeeded()
        let points = [CGPoint(x: 20, y: 300), CGPoint(x: 200, y: 300)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.2, size: CGSize(width: 3, height: 3),
                opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)))])
        let spec = model.spec
        let revision = model.revision
        let previous = try #require(try model.package.readWhiteboardUndo())
        try blockJournal(model.package)
        controller.canvasViewDidBeginUsingTool(controller.canvas)
        controller.canvas.drawing = drawing
        controller.canvasViewDrawingDidChange(controller.canvas)
        controller.canvasViewDidEndUsingTool(controller.canvas)
        #expect(!controller.flush())
        let pending = controller.canvas.drawing
        for action in ["add", "resize", "remove", "arrange"] {
            edit(action, model: model, element: second)
            #expect(model.spec == spec)
            #expect(model.revision == revision)
            #expect(controller.canvas.drawing == pending)
        }
        var edited = second; edited.text?.string = "Must wait for ink"
        model.commitTextEdit(before: second, after: edited)
        #expect(model.spec == spec)
        #expect(model.revision == revision)
        #expect(controller.canvas.drawing == pending)
        try allowRecovery(model.package)
        #expect(controller.flush())
        let saved = try #require(try model.package.readWhiteboardUndo())
        #expect(saved.undo.count == previous.undo.count + 1)
        #expect(saved.currentElements == spec.elements)
        #expect(model.spec.chunks.count == 1)
        controller.shutDown()
    }
}
