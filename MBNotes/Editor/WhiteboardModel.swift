import NoteEngine
import Observation
import PencilKit
import UIKit

/// Only chunk metadata and a bounded cache live here. History retains file IDs, not drawings.
@MainActor @Observable
final class WhiteboardModel {
    let package: NotePackage
    private(set) var manifest: NoteManifest
    private(set) var spec: WhiteboardSpec
    private(set) var revision = 0
    private(set) var canUndo = false
    private(set) var canRedo = false
    let catalog: PackCatalog
    var mode: EditorMode = .view { didSet { if mode != .select { selection = nil } } }
    var selection: UUID?
    let writingTools = WritingToolSettings()
    var selectionTools = CanvasSelectionTools()
    var textStyle = TextContent(string: "")
    var isDrawing: Bool {
        get { mode == .pen }
        set { mode = newValue ? .pen : .view }
    }
    var fingerDrawing: Bool {
        didSet { UserDefaults.standard.set(fingerDrawing, forKey: "fingerDrawing") }
    }
    var errorMessage: String?
    private let persistence: NotePersistenceService
    private var journal: WhiteboardUndoJournal
    private var index: WhiteboardSpatialIndex
    @ObservationIgnored private var cache: [UUID: PKDrawing] = [:]
    @ObservationIgnored private var recent: [UUID] = []
    @ObservationIgnored private var cachedStrokes = 0
    @ObservationIgnored private var painterGeneration: UInt64
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var objectFailureFixture: WhiteboardObjectFailureFixture?
    @ObservationIgnored weak var controller: (any WhiteboardCanvasSession)?
    var cachedChunkCount: Int { cache.count }
    var storageRevision: UInt64? { journal.storageRevision }

    init(package: NotePackage, catalog: PackCatalog = .empty) throws {
        try Self.blockHistoryForUITest(package)
        self.catalog = catalog
        var manifest = try package.readManifest()
        var spec = manifest.whiteboard ?? WhiteboardSpec()
        let journal: WhiteboardUndoJournal
        if let saved = try package.readWhiteboardUndo(), saved.noteID == manifest.id {
            journal = saved
            spec.chunks = saved.current
            spec.elements = saved.currentElements ?? spec.elements
            if let embedded = saved.currentEmbedded {
                manifest.embedded.papers.merge(embedded.papers) { _, recovered in recovered }
                manifest.embedded.covers.merge(embedded.covers) { _, recovered in recovered }
                manifest.embedded.stickers.merge(embedded.stickers) { _, recovered in recovered }
            }
            if let center = saved.center { spec.center = center }
            if let zoom = saved.zoom { spec.zoom = zoom }
        } else { journal = WhiteboardUndoJournal(noteID: manifest.id, current: spec.chunks) }
        self.package = package
        persistence = NotePersistenceService(package: package)
        self.manifest = manifest
        self.spec = spec
        self.journal = journal
        var generation = Self.maximumPainterGeneration(in: manifest.whiteboard?.chunks ?? [], after: 0)
        generation = Self.maximumPainterGeneration(in: journal.current, after: generation)
        for entry in journal.undo {
            generation = Self.maximumPainterGeneration(in: entry.before, after: generation)
            generation = Self.maximumPainterGeneration(in: entry.after, after: generation)
        }
        for entry in journal.redo {
            generation = Self.maximumPainterGeneration(in: entry.before, after: generation)
            generation = Self.maximumPainterGeneration(in: entry.after, after: generation)
        }
        painterGeneration = generation
        index = WhiteboardSpatialIndex(chunks: spec.chunks)
        fingerDrawing = UserDefaults.standard.object(forKey: "fingerDrawing") as? Bool ?? !UIPencilInteraction.prefersPencilOnlyDrawing
        if let data = UserDefaults.standard.data(forKey: "textStyle"),
           let style = try? NoteJSON.decoder.decode(TextContent.self, from: data) {
            textStyle = style.defaultStyle
        }
        refreshHistory()
    }

    private static func maximumPainterGeneration(in chunks: [WhiteboardChunk], after previous: UInt64) -> UInt64 {
        var maximum = previous
        for chunk in chunks {
            for order in chunk.painterOrders ?? [] { maximum = max(maximum, order.generation) }
        }
        return maximum
    }

    private static func blockHistoryForUITest(_ package: NotePackage) throws {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-uiTesting"), arguments.contains("-uiTestingBlockWhiteboardHistory"),
              Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES" else { return }
        let testRoot = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("UITestLibrary", isDirectory: true).resolvingSymlinksInPath().path
        guard package.url.resolvingSymlinksInPath().path.hasPrefix(testRoot + "/") else { return }
        let history = package.url.appendingPathComponent("history")
        guard !FileManager.default.fileExists(atPath: history.path) else { return }
        // A real file prevents the normal history directory from being created.
        try Data("UI test history obstruction".utf8).write(to: history, options: .atomic)
    }

    func chunks(in viewport: CGRect) -> Set<UUID> { index.intersecting(viewport) }

    private func read(_ chunk: WhiteboardChunk) throws -> PKDrawing {
        if let drawing = cache[chunk.id] { return drawing }
        guard let data = package.readInk(for: chunk.id) else { throw CocoaError(.fileReadNoSuchFile) }
        let drawing = try InkDrawingArchive.drawing(from: data)
        guard drawing.strokes.count == chunk.strokeCount else { throw CocoaError(.fileReadCorruptFile) }
        // Bound both file count and stroke count, even if the user traverses the whole board.
        while !recent.isEmpty && (cache.count >= 32 || cachedStrokes + drawing.strokes.count > 8192) {
            let id = recent.removeFirst()
            cachedStrokes -= cache.removeValue(forKey: id)?.strokes.count ?? 0
        }
        if drawing.strokes.count <= 8192 {
            cache[chunk.id] = drawing
            recent.append(chunk.id)
            cachedStrokes += drawing.strokes.count
        }
        return drawing
    }

    func orderedStrokes(for ids: Set<UUID>, relativeTo origin: CGPoint) throws -> [WhiteboardOrderedStroke] {
        var strokes: [WhiteboardOrderedStroke] = []
        for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
            guard let chunk = index.chunk(for: id) else { continue }
            let drawing = try read(chunk)
            let transform = CGAffineTransform(translationX: chunk.origin.x - origin.x, y: chunk.origin.y - origin.y)
            for (offset, stroke) in drawing.transformed(using: transform).strokes.enumerated() {
                strokes.append(WhiteboardOrderedStroke(stroke: stroke, order: chunk.painterOrder(at: offset)))
            }
        }
        strokes.sort {
            $0.stroke.path.creationDate == $1.stroke.path.creationDate ? $0.order < $1.order
                : $0.stroke.path.creationDate < $1.stroke.path.creationDate
        }
        return strokes
    }

    func drawing(for ids: Set<UUID>, relativeTo origin: CGPoint) throws -> PKDrawing {
        PKDrawing(strokes: try orderedStrokes(for: ids, relativeTo: origin).map(\.stroke))
    }

    /// Commits only loaded chunks. Remote parts of the board remain untouched.
    @discardableResult
    func commit(_ drawing: PKDrawing, relativeTo origin: CGPoint, replacing ids: Set<UUID>, elements: [PageElement]? = nil, embedded: EmbeddedResources? = nil) throws -> [WhiteboardPainterOrder] {
        let before = spec.chunks.filter { ids.contains($0.id) }
        let originalOrders = try orderedStrokes(for: ids, relativeTo: origin)
        let orders = try WhiteboardPainterOrdering.assigned(to: drawing, originals: originalOrders,
            nextGeneration: painterGeneration == UInt64.max ? nil : painterGeneration + 1, source: UUID())
        var grouped: [CanvasCell: [WhiteboardOrderedStroke]] = [:]
        for (index, stroke) in drawing.strokes.enumerated() {
            let bounds = stroke.renderBounds
            let cell = CanvasCell(point: CGPoint(x: origin.x + bounds.midX, y: origin.y + bounds.midY))
            let local = PKDrawing(strokes: [stroke]).transformed(using: CGAffineTransform(translationX: origin.x - cell.origin.x, y: origin.y - cell.origin.y))
            for localStroke in local.strokes {
                grouped[cell, default: []].append(WhiteboardOrderedStroke(stroke: localStroke, order: orders[index]))
            }
        }
        var after: [WhiteboardChunk] = []
        var written: [UUID] = []
        do {
            for cell in grouped.keys.sorted(by: { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }) {
                let strokes = grouped[cell]!
                for offset in stride(from: 0, to: strokes.count, by: 256) {
                    let section = Array(strokes[offset..<min(offset + 256, strokes.count)])
                    let local = PKDrawing(strokes: section.map(\.stroke))
                    if let unchanged = try before.first(where: { chunk in
                        guard chunk.origin == cell.origin, !after.contains(where: { $0.id == chunk.id }),
                              section.indices.allSatisfy({ chunk.painterOrder(at: $0) == section[$0].order }) else { return false }
                        return try InkContentEquality.equal(read(chunk), local)
                    }) {
                        after.append(unchanged)
                        continue
                    }
                    let bounds = local.bounds.offsetBy(dx: cell.origin.x, dy: cell.origin.y)
                    let chunk = WhiteboardChunk(origin: cell.origin, bounds: Rect(x: bounds.minX, y: bounds.minY, width: max(1, bounds.width), height: max(1, bounds.height)),
                        strokeCount: local.strokes.count, painterOrders: section.map(\.order))
                    try package.writeInk(InkDrawingArchive.data(for: local), for: chunk.id)
                    written.append(chunk.id)
                    after.append(chunk)
                }
            }
            let nextElements = ShapeGeometry.resolvingConnections(in: elements ?? spec.elements)
            var nextEmbedded = manifest.embedded
            if let embedded {
                nextEmbedded.papers.merge(embedded.papers) { original, _ in original }
                nextEmbedded.covers.merge(embedded.covers) { original, _ in original }
                nextEmbedded.stickers.merge(embedded.stickers) { original, _ in original }
            }
            guard Set(before.map(\.id)) != Set(after.map(\.id)) || nextElements != spec.elements || nextEmbedded != manifest.embedded else { return orders }
            var committedJournal = journal
            committedJournal.push(WhiteboardUndoEntry(before: before, after: after,
                beforeElements: nextElements == spec.elements ? nil : spec.elements,
                afterElements: nextElements == spec.elements ? nil : nextElements))
            let removed = Set(before.map(\.id))
            committedJournal.current = spec.chunks.filter { !removed.contains($0.id) } + after
            committedJournal.currentElements = nextElements
            committedJournal.currentEmbedded = nextEmbedded
            committedJournal.center = spec.center
            committedJournal.zoom = spec.zoom
            // Publish only a durable commit. On failure the canvas keeps its original
            // loaded IDs and dirty drawing, so retry must see the same model state.
            committedJournal.storageRevision = try package.writeWhiteboardUndo(committedJournal)
            journal = committedJournal
            for order in orders { painterGeneration = max(painterGeneration, order.generation) }
            replace(before, with: after)
            spec.elements = nextElements
            manifest.embedded = nextEmbedded
        } catch {
            for id in written { package.removePageFiles(id) }
            throw error
        }
        refreshHistory()
        scheduleSave()
        return orders
    }

    private func replace(_ removed: [WhiteboardChunk], with added: [WhiteboardChunk]) {
        let ids = Set(removed.map(\.id))
        spec.chunks.removeAll { ids.contains($0.id) }
        spec.chunks += added
        for chunk in removed { index.remove(chunk.id) }
        for chunk in added { index.insert(chunk) }
        revision += 1
    }

    private func persistHistory() throws {
        var candidate = journal
        candidate.current = spec.chunks
        candidate.currentElements = spec.elements
        candidate.currentEmbedded = manifest.embedded
        candidate.center = spec.center
        candidate.zoom = spec.zoom
        candidate.storageRevision = try package.writeWhiteboardUndo(candidate)
        journal = candidate
    }

    func undo() { restoreHistory(redoing: false) }
    func redo() { restoreHistory(redoing: true) }

    private func restoreHistory(redoing: Bool) {
        controller?.endTextEditing()
        guard controller?.flush() ?? true else { return }
        var candidate = journal
        guard let entry = redoing ? candidate.redo.popLast() : candidate.undo.popLast() else { return }
        let removed = redoing ? entry.before : entry.after
        let added = redoing ? entry.after : entry.before
        let elements = ShapeGeometry.resolvingConnections(in: (redoing ? entry.afterElements : entry.beforeElements) ?? spec.elements)
        if redoing { candidate.undo.append(entry) }
        else { candidate.redo.append(entry) }
        let ids = Set(removed.map(\.id))
        candidate.current = spec.chunks.filter { !ids.contains($0.id) } + added
        candidate.currentElements = elements
        candidate.currentEmbedded = manifest.embedded
        candidate.center = spec.center
        candidate.zoom = spec.zoom
        do {
            candidate.storageRevision = try package.writeWhiteboardUndo(candidate)
            journal = candidate
            replace(removed, with: added)
            spec.elements = elements
            selection = nil
            refreshHistory()
            scheduleSave()
        } catch { errorMessage = error.localizedDescription }
    }
    private func refreshHistory() {
        let undo = !journal.undo.isEmpty
        let redo = !journal.redo.isEmpty
        if canUndo != undo { canUndo = undo }
        if canRedo != redo { canRedo = redo }
        controller?.historyDidChange()
    }

    func rememberViewport(center: CGPoint, zoom: CGFloat) {
        guard abs(spec.center.x - center.x) > 0.01 || abs(spec.center.y - center.y) > 0.01
                || abs(spec.zoom - zoom) > 0.0001 else { return }
        spec.center = CanvasPoint(x: center.x, y: center.y)
        spec.zoom = zoom
        do { try persistHistory() } catch { errorMessage = error.localizedDescription }
        scheduleSave()
    }

    func addElement(_ element: PageElement) {
        guard changeElements({ $0.append(element) }) else { return }
        mode = .select
        selection = element.id
    }

    func updateElement(_ element: PageElement, undoable: Bool = true) {
        guard let index = spec.elements.firstIndex(where: { $0.id == element.id }), spec.elements[index] != element else { return }
        if undoable {
            changeElements { elements in
                if let index = elements.firstIndex(where: { $0.id == element.id }) { elements[index] = element }
            }
        }
        else {
            spec.elements[index] = element
            spec.elements = ShapeGeometry.resolvingConnections(in: spec.elements)
            revision += 1; saveElementHistory()
        }
    }

    func commitTextEdit(before: PageElement, after: PageElement?) {
        var previous = spec.elements
        if let index = previous.firstIndex(where: { $0.id == before.id }) { previous[index] = before }
        previous = ShapeGeometry.resolvingConnections(in: previous)
        guard controller?.flush() ?? true else {
            spec.elements = previous
            return
        }
        var next = spec.elements
        if let after, let index = next.firstIndex(where: { $0.id == before.id }) { next[index] = after }
        else if after == nil { next.removeAll { $0.id == before.id } }
        next = ShapeGeometry.resolvingConnections(in: next)
        guard previous != next else { return }
        if !commitElements(before: previous, after: next) { spec.elements = previous }
    }

    func removeElement(_ id: UUID) {
        guard spec.elements.first(where: { $0.id == id })?.editingLocked != true else { return }
        if changeElements({ $0.removeAll { $0.id == id } }) { selection = nil }
    }
    func arrangeElement(_ id: UUID, front: Bool) {
        guard let element = spec.elements.first(where: { $0.id == id }) else { return }
        changeElements { elements in
            elements.removeAll { $0.id == id }
            elements.insert(element, at: front ? elements.count : 0)
        }
    }
    @discardableResult
    private func changeElements(_ change: (inout [PageElement]) -> Void) -> Bool {
        guard controller?.flush() ?? true else { return false }
        let before = spec.elements
        var next = before
        change(&next)
        next = ShapeGeometry.resolvingConnections(in: next)
        guard before != next else { return false }
        return commitElements(before: before, after: next)
    }
    private func commitElements(before: [PageElement], after: [PageElement]) -> Bool {
        do {
            if objectFailureFixture == nil, WhiteboardObjectFailureFixture.isRequested(for: package) {
                try persistHistory()
                objectFailureFixture = try WhiteboardObjectFailureFixture.install(in: package)
            }
            var candidate = journal
            candidate.push(WhiteboardUndoEntry(before: [], after: [], beforeElements: before, afterElements: after))
            candidate.current = spec.chunks
            candidate.currentElements = after
            candidate.currentEmbedded = manifest.embedded
            candidate.center = spec.center
            candidate.zoom = spec.zoom
            candidate.storageRevision = try package.writeWhiteboardUndo(candidate)
            journal = candidate
            spec.elements = after
            revision += 1
            refreshHistory()
            scheduleSave()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
    private func saveElementHistory() {
        do { try persistHistory() } catch { errorMessage = error.localizedDescription }
        refreshHistory()
        scheduleSave()
    }

    func addSticker(_ ref: ContentRef) {
        let frame = controller?.worldViewport ?? CGRect(x: -150, y: -150, width: 300, height: 300)
        addElement(PageElement(kind: .sticker, frame: Rect(x: frame.midX - 60, y: frame.midY - 60, width: 120, height: 120), sticker: ref))
    }
    func addEmoji(_ emoji: String) { addSticker(ContentRef(packID: EmojiPack.id, itemID: emoji)) }

    func rememberTextStyle(_ style: TextContent) {
        textStyle = style.defaultStyle
        if let data = try? NoteJSON.encoder.encode(textStyle) { UserDefaults.standard.set(data, forKey: "textStyle") }
    }

    func rename(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { manifest.title = trimmed; scheduleSave() }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        saveTask?.cancel()
        manifest.whiteboard = spec
        let resources = journal.retainedResources(in: manifest, catalog: catalog)
        do {
            if journal.currentEmbedded != resources {
                var candidate = journal
                candidate.currentEmbedded = resources
                candidate.storageRevision = try package.writeWhiteboardUndo(candidate)
                journal = candidate
            }
            try persistence.saveManifest(&manifest, catalog: catalog, retaining: resources)
        }
        catch { errorMessage = error.localizedDescription }
    }

    func close() {
        guard !isClosed else { return }
        objectFailureFixture?.restore()
        objectFailureFixture = nil
        controller?.shutDown()
        isClosed = true
        save()
        let renderer = PageRenderer(package: package, manifest: manifest, catalog: catalog)
        if let data = renderer.whiteboardThumbnail(width: 360).pngData() { try? package.writeThumbnail(data) }
        // Old immutable files support undo until closing. Never remove a live file.
        let live = journal.referencedIDs
        let directory = package.url.appendingPathComponent("ink", isDirectory: true)
        for file in (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            if let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent), !live.contains(id) { package.removePageFiles(id) }
        }
        cache = [:]; recent = []; cachedStrokes = 0
    }
}
