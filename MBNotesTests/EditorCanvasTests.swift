import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor
@Suite struct EditorCanvasTests {
    private func makeModel(pageCount: Int = 2, axis: PageLayout.Axis = .horizontal) throws -> EditorModel {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("editor-\(UUID().uuidString)")
        let paper = PaperRef(template: .blankPaper)
        var manifest = NoteManifest(title: "Canvas regression", kind: .note, accentColor: "#4C3AD6", defaultPaper: paper)
        manifest.pages = (0..<pageCount).map { _ in PageSpec(size: .letter, paper: paper) }
        manifest.extensions["mbnotes.pageAxis"] = .string(axis.rawValue)
        let package = try LibraryStore(root: root).createNote(manifest, in: root)
        let model = try EditorModel(package: package, catalog: PackCatalog(packs: []))
        model.mode = .view
        return model
    }

    private func makeController(_ model: EditorModel) -> NoteCanvasController {
        let controller = NoteCanvasController(model: model)
        model.canvas = controller
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 430, height: 800)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        return controller
    }

    private func ink(color: UIColor = .black, x: CGFloat = 100, date: Date = Date()) -> PKDrawing {
        let points = (0..<12).map { i in
            PKStrokePoint(location: CGPoint(x: x + CGFloat(i) * 8, y: 100), timeOffset: Double(i) * 0.01,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: color), path: PKStrokePath(controlPoints: points, creationDate: date))])
    }

    private func draw(_ drawing: PKDrawing, on pageID: UUID, in controller: NoteCanvasController) throws {
        let canvas = try #require(controller.inkCanvas(onPage: pageID))
        controller.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing = drawing
        controller.canvasViewDrawingDidChange(canvas)
        controller.canvasViewDidEndUsingTool(canvas)
        controller.flushInk()
    }

    @Test func inactiveInkSurfaceLetsDocumentNavigationThroughAndKeepsTextAndPenTargets() throws {
        let model = try makeModel(pageCount: 1)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let text = PageElement.text("Editable object", frame: Rect(x: 80, y: 80, width: 200, height: 60))
        model.addElement(text, toPage: 0)
        let controller = makeController(model)
        let canvas = try #require(controller.inkCanvas(onPage: model.manifest.pages[0].id))
        let empty = CGPoint(x: 400, y: 400)
        for mode in [EditorMode.view, .text, .select] {
            model.mode = mode; controller.apply()
            #expect(canvas.hitTest(empty, with: nil) == nil,
                    "Inactive PencilKit tiles must leave blank-paper touches to the document")
        }
        model.mode = .text; controller.apply()
        #expect(canvas.hitTest(CGPoint(x: 120, y: 100), with: nil) != nil,
                "The actual text element must still receive its editing touch")
        model.mode = .pen; controller.apply()
        #expect(canvas.hitTest(empty, with: nil) != nil,
                "Pen must keep its actual native input surface")
    }

    @Test func historyReloadReplacesOnlyInkCanvasAndIgnoresObsoleteNativeEvents() throws {
        let model = try makeModel(pageCount: 1)
        let configuration = model.writingTools.configuration
        defer {
            model.close(); model.writingTools.configuration = configuration
            try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent())
        }
        model.writingTools.configuration = WritingConfiguration()
        let pageID = model.manifest.pages[0].id
        let text = PageElement.text("Objects stay mounted", frame: Rect(x: 70, y: 40, width: 220, height: 50))
        model.addElement(text, toPage: 0)
        let controller = makeController(model)
        let original = ink(date: Date(timeIntervalSince1970: 1_700_000_000))
        try draw(original, on: pageID, in: controller)
        try draw(PKDrawing(), on: pageID, in: controller)
        let obsolete = try #require(controller.inkCanvas(onPage: pageID))
        let page = try #require(obsolete.superview as? PageView)
        let object = try #require(page.elementViews[text.id])
        let pageFrame = page.frame
        let zoom = controller.scrollView.zoomScale
        model.undo()
        let current = try #require(controller.inkCanvas(onPage: pageID))
        #expect(current !== obsolete)
        #expect(current.superview === page && page.elementViews[text.id] === object)
        #expect(page.frame == pageFrame && controller.scrollView.zoomScale == zoom)
        #expect(obsolete.delegate == nil && obsolete.controller == nil && obsolete.superview == nil)
        expectInkContent(current.drawing, equals: original)

        // A detached canvas may finish asynchronous native rendering later.
        obsolete.drawing = ink(color: .red, x: 20)
        controller.canvasViewDidBeginUsingTool(obsolete)
        controller.canvasViewDrawingDidChange(obsolete)
        controller.canvasViewDidEndUsingTool(obsolete)
        controller.flushInk()
        expectInkContent(model.drawing(for: pageID), equals: original)
        let ordinary = PKDrawing(strokes: original.strokes + ink(color: .blue, x: 220).strokes)
        try draw(ordinary, on: pageID, in: controller)
        expectInkContent(model.drawing(for: pageID), equals: ordinary)
        model.undo()
        expectInkContent(try #require(controller.inkCanvas(onPage: pageID)?.drawing), equals: original)
        model.redo(); model.save()
        let saved = try #require(model.package.readInk(for: pageID))
        expectInkContent(try InkDrawingArchive.drawing(from: saved), equals: ordinary)
    }

    @Test func authoritativeReloadRetainsAnActiveCanvasUntilItsToolFinishes() throws {
        let model = try makeModel(pageCount: 1)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        let pageID = model.manifest.pages[0].id
        let active = try #require(controller.inkCanvas(onPage: pageID))
        controller.canvasViewDidBeginUsingTool(active)
        controller.reloadInk(onPage: pageID)
        #expect(controller.inkCanvas(onPage: pageID) === active)
        #expect(!controller.canReplaceInkCanvas(active))
        controller.canvasViewDidEndUsingTool(active)
        controller.reloadInk(onPage: pageID)
        #expect(controller.inkCanvas(onPage: pageID) !== active)
    }

    @Test func inkUndoSurvivesInsertingAPageAboveAndRedo() throws {
        let model = try makeModel()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        let pageID = model.manifest.pages[0].id
        let drawing = ink()
        try draw(drawing, on: pageID, in: controller)
        model.addPage(after: -1)
        #expect(model.manifest.pages[1].id == pageID)
        expectInkContent(model.drawing(for: pageID), equals: drawing)
        model.undo()
        #expect(model.manifest.pages[0].id == pageID)
        expectInkContent(model.drawing(for: pageID), equals: drawing)
        model.undo()
        #expect(model.drawing(for: pageID).strokes.isEmpty)
        #expect(controller.inkCanvas(onPage: pageID)?.drawing.strokes.isEmpty == true)
        model.redo()
        model.redo()
        #expect(model.manifest.pages[1].id == pageID)
        expectInkContent(model.drawing(for: pageID), equals: drawing)
        #expect(model.manifest.pages.filter { $0.id != pageID }.allSatisfy { model.drawing(for: $0.id).strokes.isEmpty })
    }

    @Test func inkUndoSurvivesReorderingDeletionAndSaving() throws {
        let model = try makeModel(pageCount: 3)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        let pageID = model.manifest.pages[0].id
        let drawing = ink()
        try draw(drawing, on: pageID, in: controller)
        model.movePage(from: IndexSet(integer: 0), to: 3)
        model.deletePage(2)
        model.save()
        model.undo()
        #expect(model.manifest.pages[2].id == pageID)
        expectInkContent(model.drawing(for: pageID), equals: drawing)
        model.undo()
        #expect(model.manifest.pages[0].id == pageID)
        model.undo()
        #expect(model.drawing(for: pageID).strokes.isEmpty)
        model.redo()
        model.save()
        let saved = try #require(model.package.readInk(for: pageID))
        expectInkContent(try InkDrawingArchive.drawing(from: saved), equals: drawing)
    }

    @Test(arguments: [PageLayout.Axis.horizontal, .vertical])
    func longNotesDiscardCanvasesAndKeepInkUndo(axis: PageLayout.Axis) async throws {
        let model = try makeModel(pageCount: 150, axis: axis)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = autoreleasepool { makeController(model) }
        let pageID = model.manifest.pages[0].id
        let drawing = ink()
        weak var originalCanvas: NoteCanvas?
        try autoreleasepool {
            originalCanvas = controller.inkCanvas(onPage: pageID)
            try draw(drawing, on: pageID, in: controller)
            controller.scroll(toPage: 75, animated: false)
        }
        #expect(controller.loadedPageIDs.count <= 5)
        #expect(controller.loadedPageIDs.contains(model.manifest.pages[75].id))
        #expect(!controller.loadedPageIDs.contains(pageID))
        // PencilKit's asynchronous rendering can retain a detached view until it finishes.
        try await Task.sleep(for: .milliseconds(200))
        #expect(originalCanvas == nil, "undo must not retain discarded canvases")
        model.undo()
        #expect(model.drawing(for: pageID).strokes.isEmpty)
        model.redo()
        controller.scroll(toPage: 0, animated: false)
        expectInkContent(try #require(controller.inkCanvas(onPage: pageID)?.drawing), equals: drawing)
        #expect(controller.loadedPageIDs.count <= 5)
    }

    @Test func savingDuringAStrokePreservesItsWholeUndoStep() throws {
        let model = try makeModel()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        let pageID = model.manifest.pages[0].id
        let canvas = try #require(controller.inkCanvas(onPage: pageID))
        controller.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing = ink()
        controller.canvasViewDrawingDidChange(canvas)
        model.save()
        let final = ink(x: 150)
        canvas.drawing = final
        controller.canvasViewDrawingDidChange(canvas)
        controller.canvasViewDidEndUsingTool(canvas)
        controller.flushInk()
        expectInkContent(model.drawing(for: pageID), equals: final)
        model.undo()
        #expect(model.drawing(for: pageID).strokes.isEmpty)
        model.redo()
        expectInkContent(model.drawing(for: pageID), equals: final)
    }

    @Test func editsWithTheSameBoundsRefreshThumbnailsAndUndo() throws {
        let model = try makeModel()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let id = model.manifest.pages[0].id
        let date = Date()
        let black = ink(date: date)
        let red = ink(color: .red, date: date)
        #expect(black.bounds == red.bounds)
        model.commitInk(black, onPage: id)
        let revision = model.pageRevision(id)
        model.commitInk(red, onPage: id)
        #expect(model.pageRevision(id) != revision)
        model.undo()
        expectInkContent(model.drawing(for: id), equals: black)
        model.undo()
        #expect(model.drawing(for: id).strokes.isEmpty)
    }

    @Test func conversionUndoRestoresInkAndRemovesText() throws {
        let model = try makeModel()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        let id = model.manifest.pages[0].id
        let drawing = ink()
        try draw(drawing, on: id, in: controller)
        model.replaceInkWithText("Converted", onPage: id)
        #expect(model.drawing(for: id).strokes.isEmpty)
        #expect(controller.inkCanvas(onPage: id)?.drawing.strokes.isEmpty == true)
        #expect(model.manifest.pages[0].elements.first?.text?.string == "Converted")
        model.undo()
        expectInkContent(model.drawing(for: id), equals: drawing)
        #expect(model.manifest.pages[0].elements.isEmpty)
        model.redo()
        #expect(model.drawing(for: id).strokes.isEmpty)
        #expect(model.manifest.pages[0].elements.count == 1)
    }

    @Test func pencilKitUndoControlsUseTheNoteHistory() throws {
        let model = try makeModel()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        let id = model.manifest.pages[0].id
        let drawing = ink()
        try draw(drawing, on: id, in: controller)
        let manager = try #require(controller.inkCanvas(onPage: id)?.undoManager)
        #expect(manager.canUndo)
        #expect(manager.undoActionName == "Stroke")
        manager.undo()
        #expect(model.drawing(for: id).strokes.isEmpty)
        #expect(!manager.canUndo && !manager.canRedo,
                "A discarded canvas's adapter must no longer control document history")
        manager.redo()
        #expect(model.drawing(for: id).strokes.isEmpty)
        let currentManager = try #require(controller.inkCanvas(onPage: id)?.undoManager)
        #expect(currentManager !== manager)
        #expect(currentManager.canRedo && currentManager.redoActionName == "Stroke")
        currentManager.redo()
        expectInkContent(model.drawing(for: id), equals: drawing)
        expectInkContent(try #require(controller.inkCanvas(onPage: id)?.drawing), equals: drawing)
    }

    @Test func replaySurvivesScrollingAndNeverSavesFadedInk() throws {
        let model = try makeModel(pageCount: 150)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let start = Date().addingTimeInterval(-20)
        let drawing = ink(date: start.addingTimeInterval(8))
        let firstID = model.manifest.pages[0].id
        let lastID = model.manifest.pages[149].id
        model.commitInk(drawing, onPage: firstID)
        model.commitInk(drawing, onPage: lastID)
        let controller = makeController(model)
        let recording = RecordingSummary(title: "Replay", startedAt: start, duration: 10)
        controller.showReplay(until: start.addingTimeInterval(4), recording: recording)
        let firstAlpha = try #require(controller.inkCanvas(onPage: firstID)?.drawing.strokes.first?.ink.color.cgColor.alpha)
        #expect(abs(firstAlpha - 0.14) < 0.001)
        controller.scroll(toPage: 149, animated: false)
        let lastAlpha = try #require(controller.inkCanvas(onPage: lastID)?.drawing.strokes.first?.ink.color.cgColor.alpha)
        #expect(abs(lastAlpha - 0.14) < 0.001)
        model.save()
        let saved = try #require(model.package.readInk(for: lastID))
        expectInkContent(try InkDrawingArchive.drawing(from: saved), equals: drawing)
        controller.showReplay(until: nil, recording: nil)
        expectInkContent(try #require(controller.inkCanvas(onPage: lastID)?.drawing), equals: drawing)
    }

    @Test func zoomedPageCoordinatesAndElementTouchesStayLocal() throws {
        let model = try makeModel()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let id = model.manifest.pages[1].id
        model.addElement(.text("Tap me", frame: Rect(x: 80, y: 80, width: 240, height: 40)), toPage: 1)
        let controller = makeController(model)
        controller.scroll(toPage: 1, animated: false)
        controller.scrollView.setZoomScale(2, animated: false)
        let canvas = try #require(controller.inkCanvas(onPage: id))
        let local = CGPoint(x: 100, y: 100)
        let location = try #require(controller.pageLocation(of: canvas.convert(local, to: controller.scrollView)))
        #expect(location.index == 1)
        #expect(abs(location.point.x - local.x) < 0.01)
        #expect(abs(location.point.y - local.y) < 0.01)
        model.mode = .text
        controller.apply()
        let hit = try #require(canvas.hitTest(local, with: nil))
        var ancestor: UIView? = hit
        while ancestor != nil, !(ancestor is TextElementView) { ancestor = ancestor?.superview }
        #expect(ancestor is TextElementView, "the tap must reach the text element beneath the ink")
    }

    @Test func scrollingRetainsAPageUntilItsStrokeEnds() throws {
        let model = try makeModel(pageCount: 150)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        let id = model.manifest.pages[0].id
        let canvas = try #require(controller.inkCanvas(onPage: id))
        controller.canvasViewDidBeginUsingTool(canvas)
        let drawing = ink()
        canvas.drawing = drawing
        controller.canvasViewDrawingDidChange(canvas)
        controller.scroll(toPage: 75, animated: false)
        #expect(controller.inkCanvas(onPage: id) === canvas)
        controller.canvasViewDidEndUsingTool(canvas)
        controller.scroll(toPage: 76, animated: false)
        #expect(controller.inkCanvas(onPage: id) == nil)
        expectInkContent(model.drawing(for: id), equals: drawing)
        model.undo()
        #expect(model.drawing(for: id).strokes.isEmpty)
    }

    @Test func changingPageAxisFlushesPendingInk() throws {
        let model = try makeModel()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        let id = model.manifest.pages[0].id
        let canvas = try #require(controller.inkCanvas(onPage: id))
        let drawing = ink()
        controller.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing = drawing
        controller.canvasViewDrawingDidChange(canvas)
        controller.canvasViewDidEndUsingTool(canvas)
        model.pageAxis = .vertical
        controller.apply()
        expectInkContent(model.drawing(for: id), equals: drawing)
        expectInkContent(try #require(controller.inkCanvas(onPage: id)?.drawing), equals: drawing)
        model.undo()
        #expect(model.drawing(for: id).strokes.isEmpty)
    }

    @Test(arguments: [CGRect.null, CGRect(x: 0, y: 0, width: 400, height: 150)])
    func aFittedPageStaysAboveThePickerWithoutChangingUserZoom(obscuredFrame: CGRect) throws {
        let model = try makeModel()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        controller.view.frame = CGRect(x: 0, y: 0, width: 1032, height: 1250)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        controller.scroll(toPage: 1, animated: false)
        controller.zoomToFit(animated: false)
        let previousZoom = controller.scrollView.zoomScale
        controller.updatePickerLayout(isVisible: true, obscuredFrame: obscuredFrame)
        #expect(controller.scrollView.zoomScale < previousZoom)
        #expect(abs(controller.scrollView.zoomScale - controller.fitZoom) < 0.001)
        #expect(model.currentPageIndex == 1)
        let canvas = try #require(controller.inkCanvas(onPage: model.manifest.pages[1].id))
        let page = canvas.convert(canvas.bounds, to: controller.scrollView)
        #expect(abs(page.midX - controller.scrollView.bounds.midX) < 1, "even the last page must remain centered at fit")
        #expect(page.minY >= controller.scrollView.bounds.minY + controller.scrollView.contentInset.top - 1)
        #expect(page.maxY <= controller.scrollView.bounds.maxY - controller.scrollView.contentInset.bottom + 1)
        controller.scrollView.setZoomScale(2, animated: false)
        controller.updatePickerLayout(isVisible: false, obscuredFrame: .null)
        #expect(controller.scrollView.zoomScale == 2, "hiding the picker must preserve a zoom chosen by the user")
    }
    @Test func undoAndRedoSurviveClosingAndReopening() throws {
        let model = try makeModel()
        let package = model.package
        defer { try? FileManager.default.removeItem(at: package.url.deletingLastPathComponent()) }
        let pageID = model.manifest.pages[0].id
        model.commitInk(ink(), onPage: pageID)
        model.addPage(after: -1)
        _ = model.addText(at: CGPoint(x: 40, y: 100), onPage: 1)
        model.undo()
        model.close()
        let reopened = try EditorModel(package: package, catalog: .empty)
        defer { reopened.close() }
        #expect(reopened.canUndo && reopened.canRedo)
        reopened.redo()
        #expect(reopened.manifest.pages[1].elements.count == 1)
        reopened.undo()
        reopened.undo()
        #expect(reopened.manifest.pages[0].id == pageID)
        reopened.undo()
        #expect(reopened.drawing(for: pageID).strokes.isEmpty)
        reopened.redo()
        #expect(!reopened.drawing(for: pageID).strokes.isEmpty)
    }

    @Test func journalRecoversAnEditBeforeAutosaveAndAnInterruptedStroke() throws {
        let model = try makeModel()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let id = model.manifest.pages[0].id
        model.commitInk(ink(), onPage: id)
        // No close or save. Simulate process death immediately after the edit was committed.
        let reopened = try EditorModel(package: model.package, catalog: .empty)
        #expect(!reopened.drawing(for: id).strokes.isEmpty)
        reopened.undo()
        #expect(reopened.drawing(for: id).strokes.isEmpty)
        reopened.close()

        let fresh = try makeModel()
        defer { fresh.close(); try? FileManager.default.removeItem(at: fresh.package.url.deletingLastPathComponent()) }
        let controller = makeController(fresh)
        let freshID = fresh.manifest.pages[0].id
        let canvas = try #require(controller.inkCanvas(onPage: freshID))
        controller.canvasViewDidBeginUsingTool(canvas)
        canvas.drawing = ink()
        controller.canvasViewDrawingDidChange(canvas)
        fresh.save()
        let recovered = try EditorModel(package: fresh.package, catalog: .empty)
        #expect(recovered.canUndo)
        recovered.undo()
        #expect(recovered.drawing(for: freshID).strokes.isEmpty)
        recovered.close()
    }

    @Test func sidewaysSwipeCentersExactlyOnePageAndHoldAddsOnlyOnce() async throws {
        let model = try makeModel(pageCount: 5)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let controller = makeController(model)
        let scroll = controller.scrollView
        controller.scrollViewWillBeginDragging(scroll)
        // Even if the indicator has crossed a midpoint, the swipe is anchored at its start.
        model.currentPageIndex = 1
        var target = CGPoint(x: 2000, y: scroll.contentOffset.y)
        controller.scrollViewWillEndDragging(scroll, withVelocity: CGPoint(x: 2, y: 0), targetContentOffset: &target)
        #expect(abs(target.x - controller.layout.centeredOffset(for: 1, viewportLength: scroll.bounds.width, zoom: scroll.zoomScale)) < 0.001)
        controller.scroll(toPage: 4, animated: false)
        controller.scrollViewWillBeginDragging(scroll)
        controller.updateEndPull(distance: 80, isDragging: true)
        try await Task.sleep(for: .milliseconds(650))
        #expect(model.pageCount == 6)
        #expect(model.currentPageIndex == 5)
        controller.updateEndPull(distance: 100, isDragging: true)
        try await Task.sleep(for: .milliseconds(600))
        #expect(model.pageCount == 6)
        model.undo()
        #expect(model.pageCount == 5)
    }

    @Test func textDoneIsVisibleWithoutScrollingFormatControls() throws {
        var change: TextFormatStrip.Change?
        let strip = TextFormatStrip { change = $0 }
        strip.frame = CGRect(x: 0, y: 0, width: 320, height: 48)
        strip.layoutIfNeeded()
        let done = try #require(strip.subviews.compactMap { $0 as? UIButton }.first { $0.accessibilityIdentifier == "text-format-done" })
        #expect(done.frame.maxX <= 320 && done.frame.minX >= 0)
        done.sendActions(for: .touchUpInside)
        if case .done? = change {} else { Issue.record("Done did not end editing") }
    }

    @Test func editingAnExistingTextBoxIsUndoableAfterRestart() throws {
        let model = try makeModel()
        defer { try? FileManager.default.removeItem(at: model.package.url.deletingLastPathComponent()) }
        let pageID = model.manifest.pages[0].id
        let before = PageElement.text("Before", frame: Rect(x: 40, y: 100, width: 240, height: 50))
        model.addElement(before, toPage: 0)
        var after = before; after.text?.string = "After"
        model.updateElement(after, onPage: pageID, undoable: false)
        model.commitTextEdit(before: before, after: after, onPage: pageID)
        model.close()
        let reopened = try EditorModel(package: model.package, catalog: .empty)
        #expect(reopened.manifest.pages[0].elements[0].text?.string == "After")
        reopened.undo()
        #expect(reopened.manifest.pages[0].elements[0].text?.string == "Before")
        reopened.redo()
        #expect(reopened.manifest.pages[0].elements[0].text?.string == "After")
        reopened.close()
    }

}
