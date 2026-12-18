import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct CanvasSelectionModelTests {
    private func drawing(y: CGFloat = 40) -> PKDrawing {
        let points: [PKStrokePoint] = (0...12).map { i -> PKStrokePoint in
            let location = CGPoint(x: 20 + CGFloat(i) * 8, y: y)
            return PKStrokePoint(location: location, timeOffset: Double(i) * 0.01,
                          size: CGSize(width: 3, height: 3), opacity: 1, force: 0.5, azimuth: 0.2, altitude: 1.2)
        }
        return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)))])
    }

    private func firstPoint(_ drawing: PKDrawing) -> CGPoint {
        guard let stroke = drawing.strokes.first, let point = stroke.path.first else { return .zero }
        return point.location.applying(stroke.transform)
    }

    @Test(arguments: [false, true])
    func boardDuplicateSelectionMovesAndDeletesOnlyCopiesAfterPublication(equalDates: Bool) throws {
        let model = try selectionBoard(equalDates: equalDates)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let host = PersistedBoardSelectionHost(model: model)
        let coordinator = CanvasSelectionCoordinator(host: host)
        let original = try #require(host.selectionSnapshot()).drawing
        coordinator.perform(.activateLasso(rectangle: true))
        coordinator.select([CGPoint(x: 0, y: 10), CGPoint(x: 2300, y: 10), CGPoint(x: 2300, y: 110), CGPoint(x: 0, y: 110)])
        #expect(model.selectionTools.selectedStrokeCount == 2)
        coordinator.perform(.duplicate)
        #expect(model.selectionTools.selectedStrokeCount == 2)
        coordinator.perform(.captureElement)
        let copied = try #require(model.selectionTools.capturedElement)
        let copyInk = try copied.validatedDrawing()
        #expect(copyInk.strokes.count == 2)
        #expect(copyInk.strokes.allSatisfy { $0.path.creationDate > original.strokes.map(\.path.creationDate).max()! },
                "The selected content must contain the newly duplicated stroke identities")
        coordinator.perform(.move(CGPoint(x: 20, y: 0)))
        let moved = try #require(host.selectionSnapshot()).drawing
        #expect(moved.strokes.count == 4)
        for stroke in original.strokes {
            let unchanged = try #require(moved.strokes.first { $0.path.creationDate == stroke.path.creationDate && strokeColor($0) == strokeColor(stroke) })
            #expect(InkContentEquality.equal(unchanged, stroke), "Duplicate then Move must leave each original untouched")
        }
        let movedCopies = moved.strokes.filter { $0.path.creationDate > original.strokes.map(\.path.creationDate).max()! }
        #expect(movedCopies.map(firstPoint) == [CGPoint(x: 60, y: 60), CGPoint(x: 2108, y: 100)])
        coordinator.perform(.delete)
        let remaining = try #require(host.selectionSnapshot()).drawing
        #expect(InkContentEquality.equal(remaining, original), "Deleting the still-selected copies must preserve both actual originals")
        model.close()
        let reopened = try WhiteboardModel(package: model.package)
        defer { reopened.close() }
        let saved = try reopened.drawing(for: Set(reopened.spec.chunks.map(\.id)), relativeTo: .zero)
        #expect(saved.strokes.map(firstPoint) == original.strokes.map(firstPoint))
        #expect(saved.strokes.map(strokeColor) == original.strokes.map(strokeColor))
    }

    @Test(arguments: ["recolor", "move"])
    func selectedStrokeRemapsAcrossPublishedOrderChangesBeforeAnotherMoveAndDelete(action: String) throws {
        let model = try selectionBoard(equalDates: true)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let host = PersistedBoardSelectionHost(model: model, reorderPublishedDrawing: true)
        let coordinator = CanvasSelectionCoordinator(host: host)
        let original = try #require(host.selectionSnapshot()).drawing
        #expect(original.strokes.map(strokeColor) == ["#FF0000", "#0000FF"])
        coordinator.perform(.activateLasso(rectangle: true))
        coordinator.select([CGPoint(x: 5, y: 20), CGPoint(x: 150, y: 20), CGPoint(x: 150, y: 60), CGPoint(x: 5, y: 60)])
        #expect(model.selectionTools.selectedStrokeCount == 1)
        if action == "recolor" { coordinator.perform(.recolor("#FFFF00")) }
        else { coordinator.perform(.move(CGPoint(x: 4096, y: 0))) }
        let published = try #require(host.selectionSnapshot()).drawing
        let selectedColor = action == "recolor" ? "#FFFF00" : "#FF0000"
        #expect(published.strokes.map(strokeColor) == ["#0000FF", selectedColor],
                "The host must actually publish a changed order so index remapping remains independently covered")
        #expect(model.selectionTools.selectedStrokeCount == 1)
        coordinator.perform(.captureElement)
        let clipboard = try #require(model.selectionTools.capturedElement)
        #expect(try clipboard.validatedDrawing().strokes.map(strokeColor) == [selectedColor])
        coordinator.perform(.move(CGPoint(x: 20, y: 0)))
        let moved = try #require(host.selectionSnapshot()).drawing
        let selected = try #require(moved.strokes.first { strokeColor($0) == selectedColor })
        #expect(firstPoint(selected) == CGPoint(x: action == "recolor" ? 40 : 4136, y: 40))
        let blue = try #require(moved.strokes.first { strokeColor($0) == "#0000FF" })
        #expect(InkContentEquality.equal(blue, original.strokes[1]),
                "A follow-up Move must not operate on the unselected stroke at the old selected index")
        coordinator.perform(.delete)
        let remaining = try #require(host.selectionSnapshot()).drawing
        #expect(remaining.strokes.count == 1 && remaining.strokes.map(strokeColor) == ["#0000FF"])
        #expect(firstPoint(remaining.strokes[0]) == CGPoint(x: 2068, y: 80))
    }

    @Test func pastingOldInkCreatesAFreshSelectedIdentityAndMoveDeleteProtectsOriginals() throws {
        let model = try selectionBoard(equalDates: false)
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let host = PersistedBoardSelectionHost(model: model)
        let original = try #require(host.selectionSnapshot())
        let clipboard = try CanvasSelectionClipboard.capture(original, strokeIndices: [0], elementIDs: [],
            package: model.package, manifest: model.manifest, catalog: model.catalog)
        let savedClipboard = UIPasteboard.general.items
        defer { UIPasteboard.general.setItems(savedClipboard) }
        try clipboard.write()
        let normalized = try clipboard.validatedDrawing()
        #expect(normalized.strokes[0].path.creationDate == original.drawing.strokes[0].path.creationDate,
                "The copied fixture must begin with the real older source identity")
        let offset = CGPoint(x: 100 - normalized.bounds.midX, y: 100 - normalized.bounds.midY)
        let pastedPoint = firstPoint(normalized.strokes[0]).applying(CGAffineTransform(translationX: offset.x, y: offset.y))
        let coordinator = CanvasSelectionCoordinator(host: host)
        coordinator.perform(.paste)
        #expect(model.selectionTools.selectedStrokeCount == 1)
        let published = try #require(host.selectionSnapshot()).drawing
        #expect(published.strokes.count == 3)
        let pasted = published.strokes[2]
        #expect(pasted.path.creationDate > original.drawing.strokes.map(\.path.creationDate).max()!,
                "Import must assign a fresh identity after all existing source timestamps")
        coordinator.perform(.captureElement)
        let selected = try #require(model.selectionTools.capturedElement)
        let selectedInk = try selected.validatedDrawing()
        #expect(selectedInk.strokes.count == 1)
        let selectedStroke = try #require(selectedInk.strokes.first)
        #expect(selectedStroke.path.creationDate == pasted.path.creationDate,
                "The actual captured selection must identify the newly pasted stroke")
        var normalizedPasted = pasted
        normalizedPasted.transform = selectedStroke.transform
        #expect(InkContentEquality.equal(selectedStroke, normalizedPasted),
                "Selection capture may normalize position but must preserve the pasted ink's exact native content")
        coordinator.perform(.move(CGPoint(x: 20, y: 0)))
        let moved = try #require(host.selectionSnapshot()).drawing
        #expect(moved.strokes.count == 3)
        #expect(moved.strokes.contains { firstPoint($0) == CGPoint(x: pastedPoint.x + 20, y: pastedPoint.y) })
        for stroke in original.drawing.strokes {
            #expect(moved.strokes.contains { InkContentEquality.equal($0, stroke) },
                    "Moving the pasted selection must protect both earlier originals")
        }
        coordinator.perform(.delete)
        #expect(try InkContentEquality.equal(#require(host.selectionSnapshot()).drawing, original.drawing))
    }

    @Test func exactPostPublicationMappingConsumesSelectedTwinsButRejectsAmbiguousUnselectedOriginal() throws {
        let source = try #require(drawing().strokes.first)
        let other = try #require(drawing(y: 100).strokes.first)
        let proposed = PKDrawing(strokes: [source, source, other])
        let published = PKDrawing(strokes: [other, source, source])
        #expect(proposed.strokes.count == 3 && published.strokes.count == 3)
        #expect(CanvasSelectionStrokeMapping.indices(from: proposed, to: published, selected: [0, 1]) == [1, 2])
        #expect(CanvasSelectionStrokeMapping.indices(from: proposed, to: published, selected: [1]) == nil,
                "An indistinguishable unselected original must never be guessed as the selected copy")
    }

    @Test func largeSameDateSeedAndPathCountSelectionMapsActualReorderedGeometry() throws {
        let count = 8192, source = try #require(drawing().strokes.first)
        let strokes = (0..<count).map { index -> PKStroke in
            var stroke = source
            stroke.transform = CGAffineTransform(translationX: CGFloat(index) * 4, y: 0)
            return stroke
        }
        let proposed = PKDrawing(strokes: strokes), published = PKDrawing(strokes: strokes.reversed())
        let selected = Set(stride(from: 0, to: count, by: 3))
        let started = ContinuousClock.now
        let mapped = try #require(CanvasSelectionStrokeMapping.indices(from: proposed, to: published, selected: selected))
        #expect(mapped == Set(selected.map { count - 1 - $0 }))
        let actualPublished = published.strokes
        #expect(mapped.allSatisfy { index in
            selected.contains(count - 1 - index) && InkContentEquality.equal(actualPublished[index], strokes[count - 1 - index])
        }, "Each remapped selection must identify the actual selected native stroke, not a neighboring equal-date path")
        #expect(started.duration(to: .now) < .seconds(10), "A loaded Board selection must not repeatedly scan all path points")
    }

    private func firstPoint(_ stroke: PKStroke) -> CGPoint {
        stroke.path.first!.location.applying(stroke.transform)
    }
    private func strokeColor(_ stroke: PKStroke) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        #expect(stroke.ink.color.getRed(&r, green: &g, blue: &b, alpha: &a))
        return ColorSpec.hexString(r: r, g: g, b: b)
    }
    private func selectionBoard(equalDates: Bool) throws -> WhiteboardModel {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("selected-board-\(UUID().uuidString).mbnote")
        let ids = [UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, UUID(uuidString: "00000000-0000-0000-0000-000000000002")!]
        var first = drawing(y: 40).strokes[0], second = drawing(y: 80).strokes[0]
        first.ink = PKInk(.pen, color: .red)
        second.ink = PKInk(.pen, color: .blue)
        if !equalDates { second.path = PKStrokePath(controlPoints: second.path, creationDate: first.path.creationDate.addingTimeInterval(1)) }
        let chunks = [WhiteboardChunk(id: ids[0], origin: CanvasPoint(), bounds: Rect(x: 18, y: 38, width: 100, height: 4), strokeCount: 1),
                      WhiteboardChunk(id: ids[1], origin: CanvasPoint(x: 2048), bounds: Rect(x: 2066, y: 78, width: 100, height: 4), strokeCount: 1)]
        var manifest = NoteManifest(title: "Published selection", kind: .whiteboard, accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper))
        manifest.whiteboard = WhiteboardSpec(chunks: chunks)
        let package = try NotePackage.create(at: url, manifest: manifest)
        try package.writeInk(InkDrawingArchive.data(for: PKDrawing(strokes: [first])), for: ids[0])
        try package.writeInk(InkDrawingArchive.data(for: PKDrawing(strokes: [second])), for: ids[1])
        return try WhiteboardModel(package: package)
    }

    @Test(arguments: ["delete", "recolor", "copy"])
    func reconstructedSameStrokeBoardSnapshotsRemainValidForActualSelectionActions(action: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("selection-live-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let paper = PaperRef(template: .blankPaper)
        let manifest = NoteManifest(title: "Live selection", kind: .note, accentColor: "#4C3AD6", defaultPaper: paper,
                                    pages: [PageSpec(size: .letter, paper: paper)])
        let package = try NotePackage.create(at: root, manifest: manifest)
        let original = drawing()
        let host = LiveSelectionHost(package: package, manifest: manifest, drawing: original)
        let first = try #require(host.selectionSnapshot())
        let second = try #require(host.selectionSnapshot())
        #expect(InkContentEquality.equal(first.drawing, second.drawing), "Exact content equality must accept board-style reconstruction of the same strokes")
        let coordinator = CanvasSelectionCoordinator(host: host)
        coordinator.select([CGPoint(x: 5, y: 20), CGPoint(x: 140, y: 20), CGPoint(x: 140, y: 60), CGPoint(x: 5, y: 60)])
        #expect(host.selectionTools.selectedStrokeCount == 1)
        let savedClipboard = UIPasteboard.general.items
        defer { UIPasteboard.general.setItems(savedClipboard) }
        UIPasteboard.general.setItems([[CanvasSelectionClipboard.type: Data("untouched clipboard".utf8)]])
        switch action {
        case "delete":
            coordinator.perform(.delete)
            #expect(host.commits == 1 && host.current.strokes.isEmpty)
        case "recolor":
            coordinator.perform(.recolor("#00AA33"))
            #expect(host.commits == 1 && host.current.strokes.count == 1)
            let stroke = try #require(host.current.strokes.first)
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            #expect(stroke.ink.color.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
            #expect(abs(red) < 0.005 && abs(green - 170.0 / 255) < 0.005 && abs(blue - 51.0 / 255) < 0.005)
        default:
            coordinator.perform(.copy)
            let copied = try #require(try CanvasSelectionClipboard.read())
            #expect(try copied.validatedDrawing().strokes.count == 1)
            #expect(host.commits == 0 && host.current.strokes.count == 1)
        }
    }

    @Test(arguments: ["subpixel", "hiddenInsert", "hiddenRemove", "hiddenOrder", "visibleOrder", "creationDate"], ["delete", "recolor", "copy"])
    func changedSnapshotRejectsStaleSelectedIndicesBeforeEditingOrClipboardWrites(reason: String, action: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("selection-stale-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let paper = PaperRef(template: .blankPaper)
        let manifest = NoteManifest(title: "Stale selection", kind: .note, accentColor: "#4C3AD6", defaultPaper: paper,
                                    pages: [PageSpec(size: .letter, paper: paper)])
        let package = try NotePackage.create(at: root, manifest: manifest)
        let first = try #require(drawing().strokes.first), second = try #require(drawing(y: 80).strokes.first)
        func hidden(_ y: CGFloat) throws -> PKStroke {
            let source = try #require(drawing(y: y).strokes.first)
            let result = PKStroke(ink: source.ink, path: source.path, transform: source.transform,
                mask: UIBezierPath(rect: CGRect(x: -1000, y: -1000, width: 1, height: 1)), randomSeed: source.randomSeed)
            #expect(result.maskedPathRanges.isEmpty, "The regression must contain genuinely invisible masked ink")
            return result
        }
        let hiddenFirst = try hidden(140), hiddenSecond = try hidden(200)
        let original = PKDrawing(strokes: [first, second, hiddenFirst, hiddenSecond])
        #expect(original.strokes.count == 4)
        let host = LiveSelectionHost(package: package, manifest: manifest, drawing: original)
        let coordinator = CanvasSelectionCoordinator(host: host)
        coordinator.select([CGPoint(x: 5, y: 20), CGPoint(x: 140, y: 20), CGPoint(x: 140, y: 60), CGPoint(x: 5, y: 60)])
        #expect(host.selectionTools.selectedStrokeCount == 1)
        var altered = original.strokes
        switch reason {
        case "subpixel":
            func moved(_ delta: CGFloat) -> PKDrawing {
                var source = first; source.transform = source.transform.concatenating(CGAffineTransform(translationX: delta, y: 0))
                return PKDrawing(strokes: [source, second, hiddenFirst, hiddenSecond])
            }
            let candidate = moved(0.0001)
            host.current = NoteTextService.fingerprint(of: candidate) == NoteTextService.fingerprint(of: original) ? candidate : moved(-0.0001)
            #expect(host.current.strokes[0].transform != first.transform)
        case "hiddenInsert": altered.insert(try hidden(260), at: 0); host.current = PKDrawing(strokes: altered)
        case "hiddenRemove": altered.remove(at: 2); host.current = PKDrawing(strokes: altered)
        case "hiddenOrder": altered.swapAt(2, 3); host.current = PKDrawing(strokes: altered)
        case "visibleOrder": altered.swapAt(0, 1); host.current = PKDrawing(strokes: altered)
        default:
            let changedPath = PKStrokePath(controlPoints: first.path, creationDate: first.path.creationDate.addingTimeInterval(1))
            altered[0] = PKStroke(ink: first.ink, path: changedPath, transform: first.transform,
                mask: first.mask, randomSeed: first.randomSeed)
            host.current = PKDrawing(strokes: altered)
            #expect(host.current.strokes[0].path.creationDate != first.path.creationDate)
        }
        if reason != "visibleOrder" {
            #expect(NoteTextService.fingerprint(of: host.current) == NoteTextService.fingerprint(of: original),
                    "OCR-equivalent content must still invalidate strict selection snapshots")
        }
        #expect(!InkContentEquality.equal(host.current, original), "Strict public content equality must detect changes that make selected indices stale")
        let changed = host.current
        let savedClipboard = UIPasteboard.general.items
        defer { UIPasteboard.general.setItems(savedClipboard) }
        let sentinel = Data("untouched clipboard".utf8)
        UIPasteboard.general.setItems([[CanvasSelectionClipboard.type: sentinel]])
        switch action {
        case "delete": coordinator.perform(.delete)
        case "recolor": coordinator.perform(.recolor("#00AA33"))
        default: coordinator.perform(.copy)
        }
        #expect(host.commits == 0, "Stale indices must not publish any edit")
        #expect(InkContentEquality.equal(host.current, changed), "The newly changed actual ink must be preserved")
        #expect(!host.selectionTools.hasSelection, "The stale selection must clear before commands can use its indices")
        #expect(UIPasteboard.general.data(forPasteboardType: CanvasSelectionClipboard.type) == sentinel,
                "A rejected Copy must preserve the existing clipboard")
    }

    @Test func mixedNoteEditUndoesOnceAndPreservesOtherPagesAfterRestart() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mixed-note-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let paper = PaperRef(template: .blankPaper)
        let pages = [PageSpec(size: .letter, paper: paper), PageSpec(size: .letter, paper: paper)]
        let package = try NotePackage.create(at: root, manifest: NoteManifest(title: "Mixed", kind: .note,
            accentColor: "#4C3AD6", defaultPaper: paper, pages: pages))
        let model = try EditorModel(package: package, catalog: .empty)
        let source = drawing(), otherPage = drawing(y: 300)
        let text = PageElement.text("Selected object", frame: Rect(x: 20, y: 60, width: 200, height: 40))
        model.commitCanvasEdit(onPage: pages[0].id, drawing: source, elements: [text], name: "Original Content")
        model.commitInk(otherPage, onPage: pages[1].id)
        var moved = text; moved.frame.x += 50; moved.frame.y += 25
        let changed = InkEditing.transforming(source, indices: [0], by: CGAffineTransform(translationX: 50, y: 25))
        model.commitCanvasEdit(onPage: pages[0].id, drawing: changed, elements: [moved], name: "Move Selection")
        model.undo()
        #expect(firstPoint(model.drawing(for: pages[0].id)) == firstPoint(source))
        #expect(model.manifest.pages[0].elements == [text])
        #expect(firstPoint(model.drawing(for: pages[1].id)) == firstPoint(otherPage))
        model.redo(); model.close()
        let reopened = try EditorModel(package: package, catalog: .empty)
        defer { reopened.close() }
        #expect(firstPoint(reopened.drawing(for: pages[0].id)) == firstPoint(changed))
        #expect(reopened.manifest.pages[0].elements == [moved])
        reopened.undo()
        #expect(firstPoint(reopened.drawing(for: pages[0].id)) == firstPoint(source))
        #expect(reopened.manifest.pages[0].elements == [text])
        #expect(firstPoint(reopened.drawing(for: pages[1].id)) == firstPoint(otherPage))
    }

    @Test func mixedBoardEditUndoesOnceAndPreservesRemoteInkAcrossRestart() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mixed-board-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let package = try NotePackage.create(at: root, manifest: NoteFactory.whiteboard(title: "Mixed board", accentColor: "#8056F6"))
        let model = try WhiteboardModel(package: package)
        let source = drawing()
        let text = PageElement.text("Selected object", frame: Rect(x: 20, y: 60, width: 200, height: 40))
        try model.commit(source, relativeTo: .zero, replacing: [], elements: [text])
        let remoteOrigin = CGPoint(x: 1_000_000, y: -1_000_000)
        try model.commit(drawing(y: 120), relativeTo: remoteOrigin, replacing: [])
        let nearby = CGRect(x: -10, y: -10, width: 500, height: 500)
        let remoteRect = CGRect(x: remoteOrigin.x, y: remoteOrigin.y, width: 500, height: 500)
        let remoteIDs = model.chunks(in: remoteRect)
        var moved = text; moved.frame.x += 50; moved.frame.y += 25
        let changed = InkEditing.transforming(source, indices: [0], by: CGAffineTransform(translationX: 50, y: 25))
        try model.commit(changed, relativeTo: .zero, replacing: model.chunks(in: nearby), elements: [moved])
        model.undo()
        #expect(model.spec.elements == [text])
        #expect(firstPoint(try model.drawing(for: model.chunks(in: nearby), relativeTo: .zero)) == firstPoint(source))
        #expect(model.chunks(in: remoteRect) == remoteIDs)
        model.redo(); model.close()
        let reopened = try WhiteboardModel(package: package)
        defer { reopened.close() }
        #expect(reopened.spec.elements == [moved] && reopened.chunks(in: remoteRect) == remoteIDs)
        reopened.undo()
        #expect(reopened.spec.elements == [text])
        #expect(firstPoint(try reopened.drawing(for: reopened.chunks(in: nearby), relativeTo: .zero)) == firstPoint(source))
        #expect(reopened.chunks(in: remoteRect) == remoteIDs)
    }

    @Test func clipboardImageAndVectorDependenciesSurviveDeletingTheirSource() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("clipboard-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let paper = PaperRef(template: .blankPaper)
        let manifest = NoteManifest(title: "Clipboard", kind: .note, accentColor: "#4C3AD6", defaultPaper: paper,
                                    pages: [PageSpec(size: .letter, paper: paper)])
        let source = try NotePackage.create(at: base.appendingPathComponent("source.mbnote"), manifest: manifest)
        let destination = try NotePackage.create(at: base.appendingPathComponent("destination.mbnote"), manifest: manifest)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.systemPink.setFill(); context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }.pngData()!
        let path = try source.addData(image, into: "media", fileExtension: "png")
        let photo = PageElement(kind: .image, frame: Rect(x: 40, y: 40, width: 80, height: 80), image: path)
        let ref = ContentRef(packID: "source.pack", itemID: "triangle")
        var layer = Layer(type: "star"); layer.points = 3; layer.innerRatio = 1; layer.fill = "#8056F6"
        var embedded = manifest; embedded.embedded.stickers[ref.rawValue] = StickerDefinition(id: ref.itemID, name: "Triangle", layers: [layer], canvas: .a5)
        let sticker = PageElement(kind: .sticker, frame: Rect(x: 180, y: 40, width: 80, height: 80), sticker: ref)
        let snapshot = CanvasEditingSnapshot(pageID: manifest.pages[0].id, drawing: drawing(), elements: [photo, sticker])
        let captured = try CanvasSelectionClipboard.capture(snapshot, strokeIndices: [0], elementIDs: [photo.id, sticker.id],
                                                            package: source, manifest: embedded, catalog: .empty)
        try captured.write()
        let internalData = try #require(UIPasteboard.general.data(forPasteboardType: CanvasSelectionClipboard.type))
        #expect(try NoteJSON.decoder.decode(CanvasSelectionClipboard.self, from: internalData).images[path] == image)
        let previewData = try #require(UIPasteboard.general.data(forPasteboardType: "public.png"))
        let preview = try #require(UIImage(data: previewData))
        #expect(max(preview.size.width, preview.size.height) == 1024)
        var previewBounds = try InkDrawingArchive.drawing(from: captured.ink).bounds
        for element in captured.elements { previewBounds = previewBounds.union(SelectionRegion.bounds(of: element)) }
        previewBounds = previewBounds.insetBy(dx: -8, dy: -8)
        let scale = min(1024 / previewBounds.width, 1024 / previewBounds.height)
        let copiedCenter = CGPoint(x: (80 - previewBounds.minX) * scale, y: (80 - previewBounds.minY) * scale)
        let originalImage = try #require(UIImage(data: image))
        #expect(CanvasPixelSampler.hex(in: preview, at: copiedCenter) == CanvasPixelSampler.hex(in: originalImage, at: CGPoint(x: 10, y: 10)))
        let encoded = try NoteJSON.encoder.encode(captured)
        try FileManager.default.removeItem(at: source.url)
        let restored = try NoteJSON.decoder.decode(CanvasSelectionClipboard.self, from: encoded).importing(into: destination)
        #expect(restored.drawing.strokes.count == 1)
        #expect(restored.elements.allSatisfy { $0.id != photo.id && $0.id != sticker.id })
        let copiedPhoto = try #require(restored.elements.first(where: { $0.kind == .image }))
        let copiedPath = try #require(copiedPhoto.image)
        let copiedURL = try #require(destination.fileURL(copiedPath))
        #expect(try Data(contentsOf: copiedURL) == image)
        let copiedSticker = try #require(restored.elements.first(where: { $0.kind == .sticker })?.sticker)
        #expect(copiedSticker != ref)
        #expect(restored.embedded.stickers[copiedSticker.rawValue]?.layers == [layer])
    }
    @Test func blockedJournalRejectsShapeMixedClearAndPageEditsWithoutPhantomUndo() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("blocked-journal-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let package = try NotePackage.create(at: root, manifest: NoteFactory.note(title: "Durable", accentColor: "#4C3AD6", paper: PaperRef(template: .blankPaper), size: .letter, catalog: .empty))
        let model = try EditorModel(package: package, catalog: .empty)
        let pageID = model.manifest.pages[0].id
        let text = PageElement.text("Saved baseline", frame: Rect(x: 20, y: 60, width: 200, height: 40))
        let ink = drawing()
        model.commitCanvasEdit(onPage: pageID, drawing: ink, elements: [text], name: "Baseline")
        model.save()
        let state = root.appendingPathComponent("history/state.json")
        let beforeData = try Data(contentsOf: state)
        try FileManager.default.removeItem(at: state)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: false)
        let shape = PageElement(kind: .shape, frame: Rect(x: 100, y: 100, width: 80, height: 80), shape: ShapeContent())
        model.addElement(shape, toPage: 0)
        #expect(model.manifest.pages[0].elements == [text])
        model.clearCurrentPage()
        #expect(model.manifest.pages[0].elements == [text])
        #expect(firstPoint(model.drawing(for: pageID)) == firstPoint(ink))
        model.addPage()
        #expect(model.manifest.pages.count == 1 && model.currentPageIndex == 0)
        #expect(model.canUndo && !model.canRedo && model.undoTitle == "Baseline")
        model.undo()
        #expect(model.manifest.pages[0].elements == [text])
        #expect(model.canUndo && !model.canRedo)
        try FileManager.default.removeItem(at: state)
        try beforeData.write(to: state, options: .atomic)
        model.close()
        let journal = try #require(try package.readUndoJournal())
        #expect(journal.entries.count == 1 && journal.cursor == 1)
        let reopened = try EditorModel(package: package, catalog: .empty)
        defer { reopened.close() }
        #expect(reopened.manifest.pages[0].elements == [text])
        reopened.undo()
        #expect(reopened.manifest.pages[0].elements.isEmpty)
        #expect(reopened.drawing(for: pageID).strokes.isEmpty)
        #expect(!reopened.canUndo && reopened.canRedo)
    }

    @Test func missingUndoAndRedoInkDoNotAdvanceEitherCursor() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("missing-history-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let package = try NotePackage.create(at: root, manifest: NoteFactory.note(title: "Durable", accentColor: "#4C3AD6", paper: PaperRef(template: .blankPaper), size: .letter, catalog: .empty))
        let model = try EditorModel(package: package, catalog: .empty)
        defer { model.close() }
        let pageID = model.manifest.pages[0].id
        let first = drawing(y: 40), second = drawing(y: 140)
        model.commitInk(first, onPage: pageID)
        model.commitInk(second, onPage: pageID)
        let journal = try #require(try package.readUndoJournal())
        let firstPath = try #require(journal.entries.last?.before.ink[pageID])
        let firstURL = try #require(package.fileURL(firstPath))
        let firstData = try Data(contentsOf: firstURL)
        try FileManager.default.removeItem(at: firstURL)
        model.undo()
        #expect(firstPoint(model.drawing(for: pageID)) == firstPoint(second))
        #expect(try package.readUndoJournal()?.cursor == 2)
        #expect(model.canUndo && !model.canRedo)
        // Hardware/native manager calls receive the same protection and rebuild after completion.
        model.undoManager.undo()
        await Task.yield(); await Task.yield()
        #expect(model.canUndo && !model.canRedo)
        #expect(try package.readUndoJournal()?.cursor == 2)
        try firstData.write(to: firstURL, options: .atomic)
        model.undo()
        #expect(firstPoint(model.drawing(for: pageID)) == firstPoint(first))
        let secondPath = try #require(journal.entries.last?.after.ink[pageID])
        let secondURL = try #require(package.fileURL(secondPath))
        let secondData = try Data(contentsOf: secondURL)
        try Data([1,2,3]).write(to: secondURL, options: .atomic)
        model.redo()
        #expect(firstPoint(model.drawing(for: pageID)) == firstPoint(first))
        #expect(try package.readUndoJournal()?.cursor == 1)
        #expect(model.canRedo)
        try secondData.write(to: secondURL, options: .atomic)
        model.redo()
        #expect(firstPoint(model.drawing(for: pageID)) == firstPoint(second))
        #expect(try package.readUndoJournal()?.cursor == 2)
    }

    @Test func failedCheckpointDoesNotReplaceInMemoryJournal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("checkpoint-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let manifest = NoteFactory.note(title: "Durable", accentColor: "#4C3AD6", paper: PaperRef(template: .blankPaper), size: .letter, catalog: .empty)
        let package = try NotePackage.create(at: root, manifest: manifest)
        let store = NoteHistoryStore(package: package)
        let initial = NoteUndoSnapshot(pages: manifest.pages, defaultPaper: manifest.defaultPaper, pageIndex: 0, ink: [:])
        try store.initialize(noteID: manifest.id, snapshot: initial)
        let state = root.appendingPathComponent("history/state.json")
        try FileManager.default.removeItem(at: state)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: false)
        var changed = initial
        changed.pages[0].elements = [.text("Unsaved", frame: Rect(x: 0, y: 0, width: 100, height: 40))]
        #expect(throws: (any Error).self) { try store.checkpoint(changed) }
        #expect(store.currentJournal?.current == initial)
        #expect(store.currentJournal?.cursor == 0)
    }

}

/// Rebuilds a drawing from the same native strokes for every read, like a board chunk snapshot.
@MainActor private final class LiveSelectionHost: CanvasSelectionHost {
    let selectionTools = CanvasSelectionTools()
    let selectionPackage: NotePackage
    let selectionManifest: NoteManifest
    var selectionCatalog: PackCatalog { .empty }
    var current: PKDrawing
    var commits = 0

    init(package: NotePackage, manifest: NoteManifest, drawing: PKDrawing) {
        selectionPackage = package; selectionManifest = manifest; current = drawing
    }

    func selectionSnapshot() -> CanvasEditingSnapshot? {
        guard let pageID = selectionManifest.pages.first?.id else { return nil }
        return CanvasEditingSnapshot(pageID: pageID, drawing: PKDrawing(strokes: current.strokes), elements: [])
    }
    func commitSelection(_ snapshot: CanvasEditingSnapshot, name: String) -> Bool {
        commits += 1; current = snapshot.drawing; return true
    }
    func installSelectionOverlay(_ overlay: CanvasSelectionOverlay) {}
    func selectionInsertionPoint() -> CGPoint { CGPoint(x: 100, y: 100) }
    func selectionFailed(_ message: String) { Issue.record("Unexpected selection failure: \(message)") }
    func convertSelectionInk(_ drawing: PKDrawing) async throws -> PageElement? { nil }
}

/// Publishes through actual chunk files/history and rereads the board's canonical drawing order.
@MainActor private final class PersistedBoardSelectionHost: CanvasSelectionHost {
    let model: WhiteboardModel
    let reorderPublishedDrawing: Bool
    private var commits = 0
    var selectionTools: CanvasSelectionTools { model.selectionTools }
    var selectionPackage: NotePackage { model.package }
    var selectionManifest: NoteManifest { model.manifest }
    var selectionCatalog: PackCatalog { model.catalog }
    init(model: WhiteboardModel, reorderPublishedDrawing: Bool = false) {
        self.model = model; self.reorderPublishedDrawing = reorderPublishedDrawing
    }
    func selectionSnapshot() -> CanvasEditingSnapshot? {
        do {
            let drawing = try model.drawing(for: Set(model.spec.chunks.map(\.id)), relativeTo: .zero)
            let published = reorderPublishedDrawing && commits > 0 ? PKDrawing(strokes: drawing.strokes.reversed()) : drawing
            return CanvasEditingSnapshot(pageID: model.manifest.id, drawing: published, elements: model.spec.elements)
        } catch { Issue.record("Unexpected persisted board read failure: \(error)"); return nil }
    }
    func commitSelection(_ snapshot: CanvasEditingSnapshot, name: String) -> Bool {
        do {
            try model.commit(snapshot.drawing, relativeTo: .zero, replacing: Set(model.spec.chunks.map(\.id)), elements: snapshot.elements,
                             embedded: snapshot.embedded)
            commits += 1
            return true
        } catch { Issue.record("Unexpected persisted board commit failure: \(error)"); return false }
    }
    func installSelectionOverlay(_ overlay: CanvasSelectionOverlay) {}
    func selectionInsertionPoint() -> CGPoint { CGPoint(x: 100, y: 100) }
    func selectionFailed(_ message: String) { Issue.record("Unexpected selection failure: \(message)") }
    func convertSelectionInk(_ drawing: PKDrawing) async throws -> PageElement? { nil }
}
