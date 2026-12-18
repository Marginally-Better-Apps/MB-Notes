import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

/// Autosave while an imported object is undone must not destroy Redo's artwork.
@MainActor @Suite struct ImportedResourceHistoryTests {
    private func vector(into package: NotePackage) throws -> CanvasSelectionClipboard.ImportedSelection {
        let reference = ContentRef(packID: "external.vector", itemID: "triangle")
        var layer = Layer(type: "star")
        layer.points = 3; layer.innerRatio = 1; layer.fill = "#8056F6"
        let resources = EmbeddedResources(stickers: [reference.rawValue:
            StickerDefinition(id: reference.itemID, name: "Retained triangle", layers: [layer], canvas: .a5)])
        let element = PageElement(kind: .sticker, frame: Rect(x: 20, y: 40, width: 80, height: 80), sticker: reference)
        return try CanvasSelectionClipboard(version: 1, ink: InkDrawingArchive.data(for: PKDrawing()),
            elements: [element], images: [:], embedded: resources).importing(into: package)
    }

    @Test(arguments: [false, true])
    func boardSaveWhileUndoneRetainsExactResourcesForRedoAndRestart(fallback: Bool) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("resource-board-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: url) }
        let package = try NotePackage.create(at: url,
            manifest: NoteFactory.whiteboard(title: "Resource ownership", accentColor: "#8056F6"))
        if fallback { try Data("blocked primary history".utf8).write(to: url.appendingPathComponent("history")) }
        let initial = try WhiteboardModel(package: package)
        defer { initial.close() }
        let controller = WhiteboardCanvasController(model: initial)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 430, height: 800)
        controller.view.setNeedsLayout(); controller.view.layoutIfNeeded()
        let imported = try vector(into: package)
        let element = try #require(imported.elements.first)
        let reference = try #require(element.sticker)
        let definition = try #require(imported.embedded.stickers[reference.rawValue])
        #expect(controller.commitSelection(CanvasEditingSnapshot(pageID: initial.manifest.id,
            drawing: imported.drawing, elements: imported.elements, embedded: imported.embedded), name: "Paste Selection"))
        var worldElements = imported.elements
        for index in worldElements.indices {
            worldElements[index].frame.x += controller.worldOrigin.x
            worldElements[index].frame.y += controller.worldOrigin.y
        }
        #expect(initial.spec.elements == worldElements)
        initial.save()
        #expect(initial.manifest.embedded.stickers[reference.rawValue] == definition)
        if fallback { #expect(FileManager.default.fileExists(atPath: url.appendingPathComponent("whiteboard-recovery.json").path)) }
        initial.close()

        let undone = try WhiteboardModel(package: package)
        defer { undone.close() }
        undone.undo()
        #expect(undone.spec.elements.isEmpty && undone.canRedo)
        undone.save() // The native gate's AX wait lets this autosave run before Redo.
        #expect(undone.manifest.embedded.stickers[reference.rawValue] == definition)
        let absentManifest = try package.readManifest()
        #expect(absentManifest.whiteboard?.elements.isEmpty == true)
        #expect(absentManifest.embedded.stickers[reference.rawValue] == definition)
        let absentJournal = try #require(try package.readWhiteboardUndo())
        #expect(absentJournal.currentElements?.isEmpty == true)
        #expect(absentJournal.currentEmbedded?.stickers[reference.rawValue] == definition)
        undone.close()

        let redo = try WhiteboardModel(package: package)
        defer { redo.close() }
        #expect(redo.spec.elements.isEmpty && redo.canRedo)
        redo.redo(); redo.save()
        #expect(redo.spec.elements == worldElements)
        #expect(redo.manifest.embedded.stickers[reference.rawValue] == definition)
        #expect(PackCatalog.empty.resolveSticker(reference, embedded: redo.manifest.embedded) == definition)
        #expect(try package.readManifest().embedded.stickers[reference.rawValue] == definition)
        #expect(try package.readWhiteboardUndo()?.currentEmbedded?.stickers[reference.rawValue] == definition)
        try expectVectorPixel(element, manifest: redo.manifest, package: package)
        redo.close()

        let saved = try WhiteboardModel(package: package)
        defer { saved.close() }
        #expect(saved.spec.elements == worldElements)
        #expect(saved.manifest.embedded.stickers[reference.rawValue] == definition)
        try expectVectorPixel(element, manifest: saved.manifest, package: package)
    }

    @Test func noteSnapshotsRetainExactVectorAfterAbsentObjectSaveAndRestart() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("resource-note-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: url) }
        let package = try NotePackage.create(at: url, manifest: NoteFactory.note(title: "Snapshot resources",
            accentColor: "#8056F6", paper: PaperRef(template: .blankPaper), size: .letter, catalog: .empty))
        let initial = try EditorModel(package: package, catalog: .empty)
        defer { initial.close() }
        let imported = try vector(into: package)
        let element = try #require(imported.elements.first)
        let reference = try #require(element.sticker)
        let definition = try #require(imported.embedded.stickers[reference.rawValue])
        let pageID = try #require(initial.manifest.pages.first?.id)
        initial.commitCanvasEdit(onPage: pageID, drawing: imported.drawing, elements: imported.elements,
                                 name: "Paste Selection", embedded: imported.embedded)
        initial.save(); initial.close()

        let undone = try EditorModel(package: package, catalog: .empty)
        defer { undone.close() }
        undone.undoManager.undo(); undone.save()
        #expect(undone.manifest.pages.first?.elements.isEmpty == true)
        #expect(undone.undoManager.canRedo)
        let journal = try #require(try package.readUndoJournal())
        #expect(journal.entries.last?.after.embedded?.stickers[reference.rawValue] == definition)
        undone.close()

        let redo = try EditorModel(package: package, catalog: .empty)
        defer { redo.close() }
        #expect(redo.undoManager.canRedo)
        redo.undoManager.redo(); redo.save()
        #expect(redo.manifest.pages.first?.elements == imported.elements)
        #expect(redo.manifest.embedded.stickers[reference.rawValue] == definition)
        #expect(try package.readManifest().embedded.stickers[reference.rawValue] == definition)
        try expectVectorPixel(element, manifest: redo.manifest, package: package)
        redo.close()

        let saved = try EditorModel(package: package, catalog: .empty)
        defer { saved.close() }
        #expect(saved.manifest.pages.first?.elements == imported.elements)
        #expect(saved.manifest.embedded.stickers[reference.rawValue] == definition)
        try expectVectorPixel(element, manifest: saved.manifest, package: package)
    }

    private func expectVectorPixel(_ element: PageElement, manifest: NoteManifest, package: NotePackage) throws {
        var local = element
        local.frame = Rect(x: 0, y: 0, width: 80, height: 80)
        var page = PageSpec(size: PageSize(width: 80, height: 80), paper: PaperRef(template: .blankPaper))
        page.elements = [local]
        let renderer = PageRenderer(package: package, manifest: manifest, catalog: .empty)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 80), format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
            renderer.drawElements(page, in: context.cgContext, rect: CGRect(x: 0, y: 0, width: 80, height: 80))
        }
        let cgImage = try #require(image.cgImage)
        let pixel = try #require(cgImage.cropping(to: CGRect(x: 40, y: 40, width: 1, height: 1)))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try #require(CGContext(data: storage.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        for (actual, expected) in zip(bytes.prefix(3), [128, 86, 246]) {
            #expect(abs(Int(actual) - expected) <= 4, "The actual retained vector must render violet, not a missing-resource blank")
        }
    }
}
