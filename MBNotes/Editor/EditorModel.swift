import NoteEngine
import Observation
import PencilKit
import SwiftUI

/// Everything about the open note: pages, ink, elements, undo, and saving.
@MainActor
@Observable
final class EditorModel {
    let package: NotePackage
    private(set) var catalog: PackCatalog
    var manifest: NoteManifest
    /// Ink per page in page coordinates.
    private(set) var drawings: [UUID: PKDrawing] = [:]

    var mode: EditorMode = .view {
        didSet { if mode != .select { selection = nil } }
    }
    /// While on, handwriting turns into typed text a moment after the pen lifts.
    var convertMode = false
    var fingerDrawing: Bool {
        didSet { UserDefaults.standard.set(fingerDrawing, forKey: "fingerDrawing") }
    }
    var shapeSnapping: Bool {
        didSet { UserDefaults.standard.set(shapeSnapping, forKey: "shapeSnapping") }
    }
    /// Side by side or continuous; the note can override the app setting.
    var pageAxis: PageLayout.Axis {
        didSet {
            canvas?.endTextEditing()
            canvas?.flushInk()
            manifest.extensions["mbnotes.pageAxis"] = .string(pageAxis.rawValue)
            layoutVersion += 1
            pendingScroll = currentPageIndex
            scheduleSave()
        }
    }
    var currentPageIndex = 0
    var pageCount: Int { manifest.pages.count }
    /// Bumped when pages are added, removed, reordered, or restyled.
    private(set) var layoutVersion = 0
    /// A page the canvas should show once it has rebuilt.
    var pendingScroll: Int?
    var selection: ElementSelection?
    let writingTools = WritingToolSettings()
    var selectionTools = CanvasSelectionTools()
    var recognitionByPage: [UUID: PageRecognition] = [:]
    var errorMessage: String?
    /// A short message to flash over the canvas, such as "Undo · Stroke".
    var hud: String?
    /// The style new text boxes get; follows the last style the user set.
    var textStyle: TextContent

    /// One undo stack per note, shared by PencilKit, text views, and model changes.
    private let undoState = NoteUndoController()
    var undoManager: UndoManager { undoState.manager }
    var canUndo: Bool { undoState.canUndo }
    var canRedo: Bool { undoState.canRedo }
    var undoTitle: String { undoState.undoTitle }
    var redoTitle: String { undoState.redoTitle }

    @ObservationIgnored weak var canvas: (any NoteCanvasSession)?
    let recording: RecordingController

    private var saveTask: Task<Void, Never>?
    private var hudTask: Task<Void, Never>?
    private let textService: NoteTextService
    private let documentConverter: (URL) async throws -> URL
    private var isClosed = false
    private let history: NoteHistoryStore
    private let persistence: NotePersistenceService
    private var rebuildingHistory = false
    private var preparedHistoryMove: NoteHistoryStore.Move?
    @ObservationIgnored private var conversionDiagnosticCount = 0
    @ObservationIgnored private var historyDiagnosticCount = 0
    /// Pages removed from the manifest; their files go when the note is saved and they
    /// are still gone, so undo can bring them back in the meantime.
    private var orphanedPages = Set<UUID>()

    init(package: NotePackage, catalog: PackCatalog, textService: NoteTextService? = nil,
         documentConverter: @escaping (URL) async throws -> URL = DocumentImporter.convertToPDF) throws {
        self.textService = textService ?? NoteTextService()
        self.documentConverter = documentConverter
        self.package = package
        try NoteHistoryWriteTestFixture.restoreIfRequested(in: package)
        history = NoteHistoryStore(package: package)
        persistence = NotePersistenceService(package: package)
        self.catalog = catalog
        var manifest = try package.readManifest()
        if manifest.pages.isEmpty {
            manifest.pages = [PageSpec(size: .letter, paper: manifest.defaultPaper)]
        }
        // A recording that was running when the app died becomes a normal recording.
        var recovered = false
        for index in manifest.recordings.indices where manifest.recordings[index].inProgress {
            if let fixed = RecordingController.recover(manifest.recordings[index], in: package) {
                manifest.recordings[index] = fixed
            } else {
                manifest.recordings[index].inProgress = false
            }
            recovered = true
        }
        self.manifest = manifest
        let defaults = UserDefaults.standard
        fingerDrawing = defaults.object(forKey: "fingerDrawing") as? Bool ?? !UIPencilInteraction.prefersPencilOnlyDrawing
        shapeSnapping = defaults.object(forKey: "shapeSnapping") as? Bool ?? true
        if case .string(let raw) = manifest.extensions["mbnotes.pageAxis"], let axis = PageLayout.Axis(rawValue: raw) {
            pageAxis = axis
        } else {
            pageAxis = PageLayout.Axis(rawValue: defaults.string(forKey: "pageScrollAxis") ?? "") ?? .horizontal
        }
        if let data = defaults.data(forKey: "textStyle"), let style = try? NoteJSON.decoder.decode(TextContent.self, from: data) {
            textStyle = style.defaultStyle
        } else {
            textStyle = TextContent(fontSize: 17, color: "#1C1C1E")
        }
        recording = RecordingController(package: package)
        var inkLoadingError: Error?
        for page in manifest.pages {
            let data: Data?
            do { data = try Data(contentsOf: package.inkURL(for: page.id)) }
            catch let error as CocoaError where error.code == .fileReadNoSuchFile { data = nil }
            catch { data = nil; inkLoadingError = inkLoadingError ?? error }
            if let data {
                do {
                    drawings[page.id] = try InkDrawingArchive.drawing(from: data)
                    persistence.rememberInk(data, for: page.id)
                } catch { inkLoadingError = inkLoadingError ?? error }
            }
            if let recognition = package.readRecognition(for: page.id) {
                recognitionByPage[page.id] = recognition
            }
        }
        recording.editor = self
        try restoreHistory(inkLoadingError: inkLoadingError)
        try NoteHistoryWriteTestFixture.blockIfRequested(in: self)
        if recovered { save() }
    }

    var renderer: PageRenderer { PageRenderer(package: package, manifest: manifest, catalog: catalog) }

    func drawing(for page: UUID) -> PKDrawing {
        drawings[page] ?? PKDrawing()
    }

    /// Changes whenever a page's ink or elements change, so thumbnails refresh.
    func pageRevision(_ pageID: UUID) -> Int {
        var hasher = Hasher()
        hasher.combine(inkRevisions[pageID] ?? 0)
        hasher.combine(manifest.pages.first { $0.id == pageID }?.elements)
        hasher.combine(manifest.pages.first { $0.id == pageID }?.paper)
        return hasher.finalize()
    }

    // MARK: Undo

    func undo() {
        traceHistory("undo-entry")
        canvas?.endTextEditing(); canvas?.flushInk()
        traceHistory("undo-after-flush")
        guard undoManager.canUndo else { traceHistory("undo-unavailable"); return }
        do {
            guard let move = try history.move(undoing: true) else { traceHistory("undo-no-move"); return }
            traceHistory("undo-candidate", moved: true)
            preparedHistoryMove = move
            let name = undoState.undo()
            traceHistory("undo-native-return", moved: name != nil)
            if let name { flash(name.isEmpty ? "Undo" : "Undo · \(name)") }
        } catch {
            traceHistory("undo-error", failed: true)
            errorMessage = error.localizedDescription
        }
    }

    func redo() {
        canvas?.endTextEditing(); canvas?.flushInk()
        guard undoManager.canRedo else { return }
        do {
            guard let move = try history.move(undoing: false) else { return }
            preparedHistoryMove = move
            if let name = undoState.redo() { flash(name.isEmpty ? "Redo" : "Redo · \(name)") }
        } catch { errorMessage = error.localizedDescription }
    }

    func flash(_ message: String) {
        hud = message
        hudTask?.cancel()
        hudTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { self?.hud = nil }
        }
    }

    /// Persists a serializable edit and registers its native undo command.
    @discardableResult
    private func performPageChange(_ name: String, _ change: () -> Void) -> Bool {
        canvas?.endTextEditing(); canvas?.flushInk()
        let originalManifest = manifest, originalDrawings = drawings
        let originalIndex = currentPageIndex, originalOrphans = orphanedPages, originalRecognition = recognitionByPage
        do {
            let before = try historySnapshot()
            change()
            try recordEdit(name, before: before, after: historySnapshot())
            pagesChanged()
            return true
        } catch {
            manifest = originalManifest; drawings = originalDrawings; currentPageIndex = originalIndex
            orphanedPages = originalOrphans; recognitionByPage = originalRecognition
            canvas?.apply(); errorMessage = error.localizedDescription
            return false
        }
    }

    private func historySnapshot(inkOverride: (UUID, PKDrawing)? = nil) throws -> NoteUndoSnapshot {
        try history.snapshot(manifest: manifest, catalog: catalog, pageIndex: currentPageIndex,
                             drawings: drawings, inkOverride: inkOverride)
    }

    private func recordEdit(_ name: String, before: NoteUndoSnapshot, after: NoteUndoSnapshot) throws {
        try NoteHistoryWriteTestFixture.blockForNextRecord(in: package)
        if let entry = try history.record(name, noteID: manifest.id, before: before, after: after) {
            registerHistoryAction(entry, undoing: true)
        }
    }

    private func registerHistoryAction(_ entry: NoteUndoEntry, undoing: Bool) {
        registerUndo(entry.name) { model in
            if model.rebuildingHistory { model.registerHistoryAction(entry, undoing: !undoing); return }
            model.traceHistory(undoing ? "native-undo-entry" : "native-redo-entry")
            do {
                let move: NoteHistoryStore.Move?
                if let prepared = model.preparedHistoryMove { move = prepared; model.preparedHistoryMove = nil }
                else { move = try model.history.move(undoing: undoing) }
                guard let move else { model.traceHistory("native-no-move"); return }
                model.traceHistory("native-before-apply", moved: true)
                try model.applyHistory(move.snapshot, drawings: move.drawings)
                model.pagesChanged()
                model.registerHistoryAction(entry, undoing: !undoing)
                model.traceHistory("native-complete", moved: true)
            } catch {
                model.traceHistory("native-error", failed: true)
                model.preparedHistoryMove = nil
                model.errorMessage = error.localizedDescription
                // Direct keyboard/PencilKit undo can enter without the public preflight.
                // Rebuild after UndoManager finishes, preserving the unchanged durable cursor.
                Task { @MainActor [weak model] in
                    guard let model, !model.isClosed, let saved = model.history.currentJournal else { return }
                    model.rebuildNativeHistory(saved)
                }
            }
        }
    }

    private func rebuildNativeHistory(_ saved: NoteUndoJournal) {
        undoManager.removeAllActions()
        rebuildingHistory = true
        for entry in saved.entries { registerHistoryAction(entry, undoing: true) }
        for _ in saved.cursor..<saved.entries.count { undoManager.undo() }
        rebuildingHistory = false
        undoState.refresh()
    }

    private func applyHistory(_ snapshot: NoteUndoSnapshot, drawings loaded: [UUID: PKDrawing]? = nil) throws {
        let restored = try loaded ?? history.drawings(for: snapshot)
        manifest.pages = snapshot.pages
        for index in manifest.pages.indices {
            manifest.pages[index].elements = ShapeGeometry.resolvingConnections(in: manifest.pages[index].elements)
        }
        manifest.defaultPaper = snapshot.defaultPaper
        if let embedded = snapshot.embedded { manifest.embedded = embedded }
        drawings = restored
        for page in snapshot.pages { inkRevisions[page.id, default: 0] += 1 }
        orphanedPages.subtract(snapshot.pages.map(\.id))
        currentPageIndex = min(snapshot.pageIndex, max(0, snapshot.pages.count - 1))
        pendingScroll = currentPageIndex
        traceHistory("apply-history-complete", moved: true)
    }

    private func restoreHistory(inkLoadingError: Error? = nil) throws {
        guard let saved = try history.restore(noteID: manifest.id) else {
            // A valid journal can recover damaged document ink. Without one, do
            // not publish an empty baseline or allow a later save to erase its bytes.
            if inkLoadingError != nil {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey:
                    "The note's ink could not be read. Its original files have been kept."])
            }
            try history.initialize(noteID: manifest.id, snapshot: historySnapshot())
            return
        }
        // The journal is written before autosave, so it recovers the latest committed edit after a crash.
        try applyHistory(saved.current)
        rebuildNativeHistory(saved)
        save()
    }

    private func registerUndo(_ name: String, _ action: @escaping (EditorModel) -> Void) {
        undoState.register(name, target: self, action: action)
    }

    // MARK: Ink

    private var inkRevisions: [UUID: Int] = [:]

    /// Commits a page-local edit. Undo captures data and a page ID, never a canvas view.
    func commitInk(_ drawing: PKDrawing, onPage pageID: UUID, replacing before: PKDrawing? = nil, name: String = "Stroke") {
        guard pageIndex(pageID) != nil else { return }
        let previous = before ?? self.drawing(for: pageID)
        guard previous != drawing else { return }
        do {
            let beforeState = try historySnapshot(inkOverride: (pageID, previous))
            replaceInk(drawing, onPage: pageID)
            try recordEdit(name, before: beforeState, after: historySnapshot())
            scheduleRecognition(for: pageID)
            scheduleSave()
        } catch {
            replaceInk(previous, onPage: pageID); canvas?.reloadInk(onPage: pageID)
            errorMessage = error.localizedDescription
        }
    }

    /// Copies in-flight ink for saving without ending the user's stroke or undo step.
    func replaceInk(_ drawing: PKDrawing, onPage pageID: UUID) {
        guard drawings[pageID] != drawing else { return }
        drawings[pageID] = drawing
        inkRevisions[pageID, default: 0] += 1
    }

    /// Ink and objects changed by one selection command form one durable undo step.
    func commitCanvasEdit(onPage pageID: UUID, drawing: PKDrawing, elements: [PageElement], name: String, embedded: EmbeddedResources? = nil) {
        guard let index = pageIndex(pageID) else { return }
        canvas?.endTextEditing(); canvas?.flushInk()
        let oldDrawing = self.drawing(for: pageID)
        let oldElements = manifest.pages[index].elements
        let oldEmbedded = manifest.embedded
        guard oldDrawing != drawing || oldElements != elements || embedded != nil else { return }
        do {
            let before = try historySnapshot()
            replaceInk(drawing, onPage: pageID)
            manifest.pages[index].elements = ShapeGeometry.resolvingConnections(in: elements)
            if let embedded { mergeEmbedded(embedded) }
            do { try recordEdit(name, before: before, after: historySnapshot()) }
            catch {
                replaceInk(oldDrawing, onPage: pageID)
                manifest.pages[index].elements = oldElements
                manifest.embedded = oldEmbedded
                throw error
            }
            canvas?.reloadElements(page: index)
            canvas?.reloadInk(onPage: pageID)
            scheduleRecognition(for: pageID); scheduleSave()
        } catch { errorMessage = error.localizedDescription }
    }

    private func mergeEmbedded(_ resources: EmbeddedResources) {
        manifest.embedded.papers.merge(resources.papers) { original, _ in original }
        manifest.embedded.covers.merge(resources.covers) { original, _ in original }
        manifest.embedded.stickers.merge(resources.stickers) { original, _ in original }
    }

    func clearCurrentPage() {
        guard let page = manifest.pages[safe: currentPageIndex] else { return }
        commitCanvasEdit(onPage: page.id, drawing: PKDrawing(), elements: [], name: "Clear Page")
    }

    /// A document command captures values, not view references, in the note's history.
    func performDocumentEdit(_ name: String, change: (inout NoteManifest, inout [UUID: PKDrawing]) -> Void) {
        canvas?.endTextEditing(); canvas?.flushInk()
        let originalManifest = manifest, originalDrawings = drawings
        do {
            let before = try historySnapshot()
            change(&manifest, &drawings)
            guard manifest != originalManifest || drawings != originalDrawings else { return }
            do { try recordEdit(name, before: before, after: historySnapshot()) }
            catch { manifest = originalManifest; drawings = originalDrawings; throw error }
            layoutVersion += 1
            currentPageIndex = min(currentPageIndex, max(0, manifest.pages.count - 1))
            pendingScroll = currentPageIndex
            for page in manifest.pages { inkRevisions[page.id, default: 0] += 1; scheduleRecognition(for: page.id) }
            scheduleSave()
        } catch { errorMessage = error.localizedDescription }
    }

    // MARK: Pages

    func addPage(after index: Int? = nil, paper: PaperRef? = nil) {
        let reference = manifest.pages[safe: index ?? currentPageIndex] ?? manifest.pages.last
        let size = reference?.size ?? .letter
        let page = PageSpec(size: size, paper: paper ?? reference?.paper ?? manifest.defaultPaper)
        let insertAt = min((index ?? currentPageIndex) + 1, manifest.pages.count)
        guard performPageChange("Add Page", {
            manifest.pages.insert(page, at: insertAt)
            currentPageIndex = insertAt
        }) else { return }
        pendingScroll = insertAt
        flash("Page \(insertAt + 1) added")
    }

    func duplicatePage(_ index: Int) {
        guard let original = manifest.pages[safe: index] else { return }
        var copy = original
        copy.id = UUID()
        copy.elements = ElementDuplication.copying(original.elements)
        guard performPageChange("Duplicate Page", {
            manifest.pages.insert(copy, at: index + 1)
            replaceInk(drawing(for: original.id), onPage: copy.id)
            if let recognition = recognitionByPage[original.id] { recognitionByPage[copy.id] = recognition }
        }) else { return }
        pendingScroll = index + 1
    }

    func deletePage(_ index: Int) {
        guard manifest.pages.count > 1, let page = manifest.pages[safe: index] else { return }
        guard performPageChange("Delete Page", {
            manifest.pages.remove(at: index)
            orphanedPages.insert(page.id)
            currentPageIndex = min(currentPageIndex, manifest.pages.count - 1)
        }) else { return }
        flash("Page deleted")
    }

    func movePage(from source: IndexSet, to destination: Int) {
        performPageChange("Move Page") {
            manifest.pages.move(fromOffsets: source, toOffset: destination)
        }
    }

    func setPaper(_ paper: PaperRef, forPage index: Int? = nil, allPages: Bool = false) {
        performPageChange("Change Paper") {
            if allPages {
                for i in manifest.pages.indices where manifest.pages[i].source == nil { manifest.pages[i].paper = paper }
                manifest.defaultPaper = paper
            } else if let i = index ?? Optional(currentPageIndex), manifest.pages.indices.contains(i) {
                manifest.pages[i].paper = paper
            }
        }
    }

    func appendDocument(_ url: URL) async {
        guard !isClosed, !Task.isCancelled else { return }
        canvas?.flushInk()
        do {
            let pdf = try await documentConverter(url)
            guard !isClosed, !Task.isCancelled else { return }
            var updated = manifest
            let added = try DocumentImporter.appendPDF(pdf, to: package, manifest: &updated)
            performPageChange("Insert Document") { manifest = updated }
            if let first = added.first, let index = manifest.pages.firstIndex(where: { $0.id == first.id }) {
                pendingScroll = index
            }
        } catch {
            guard !isClosed, !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func pagesChanged() {
        layoutVersion += 1
        canvas?.apply()
        scheduleSave()
    }

    // MARK: Elements

    private func pageIndex(_ pageID: UUID) -> Int? {
        manifest.pages.firstIndex { $0.id == pageID }
    }

    /// Snapshots a page's elements, runs `change`, and registers an undo.
    private func performElementChange(_ name: String, onPage pageID: UUID, _ change: (inout [PageElement]) -> Void) {
        guard let p = pageIndex(pageID) else { return }
        let original = manifest.pages[p].elements
        do {
            let before = try historySnapshot()
            change(&manifest.pages[p].elements)
            manifest.pages[p].elements = ShapeGeometry.resolvingConnections(in: manifest.pages[p].elements)
            try recordEdit(name, before: before, after: historySnapshot())
            canvas?.reloadElements(page: p); scheduleSave()
        } catch {
            manifest.pages[p].elements = original; canvas?.reloadElements(page: p)
            errorMessage = error.localizedDescription
        }
    }

    func addElement(_ element: PageElement, toPage index: Int) {
        guard let page = manifest.pages[safe: index] else { return }
        let name: String
        switch element.kind {
        case .text: name = "Add Text"
        case .sticker: name = "Add Sticker"
        case .image: name = "Add Photo"
        case .shape: name = "Add Shape"
        case .tape: name = "Add Tape"
        }
        performElementChange(name, onPage: page.id) { $0.append(element) }
    }

    /// Updates an element. Drags and typing pass `undoable: false` and commit once at the end.
    func updateElement(_ element: PageElement, onPage pageID: UUID, undoable: Bool = true) {
        guard let p = pageIndex(pageID), let e = manifest.pages[p].elements.firstIndex(where: { $0.id == element.id }) else { return }
        if undoable {
            let name = ElementEditAction.name(before: manifest.pages[p].elements[e], after: element)
            performElementChange(name, onPage: pageID) { $0[e] = element }
        } else {
            manifest.pages[p].elements[e] = element
            manifest.pages[p].elements = ShapeGeometry.resolvingConnections(in: manifest.pages[p].elements)
            scheduleSave()
        }
    }

    func commitTextEdit(before element: PageElement, after: PageElement?, onPage pageID: UUID) {
        guard let p = pageIndex(pageID), let e = manifest.pages[p].elements.firstIndex(where: { $0.id == element.id }) else { return }
        var baseline = manifest.pages[p].elements
        baseline[e] = element
        baseline = ShapeGeometry.resolvingConnections(in: baseline)
        do {
            var before = try historySnapshot()
            before.pages[p].elements = baseline
            if let after { manifest.pages[p].elements[e] = after }
            else { manifest.pages[p].elements.remove(at: e) }
            try recordEdit(after == nil ? "Delete Text" : "Edit Text", before: before, after: historySnapshot())
            canvas?.reloadElements(page: p); scheduleSave()
        } catch {
            manifest.pages[p].elements = baseline; canvas?.reloadElements(page: p)
            errorMessage = error.localizedDescription
        }
    }

    func removeElement(_ id: UUID, onPage pageID: UUID) {
        guard manifest.pages.first(where: { $0.id == pageID })?.elements.first(where: { $0.id == id })?.editingLocked != true else { return }
        if selection?.elementID == id { selection = nil }
        performElementChange("Delete", onPage: pageID) { $0.removeAll { $0.id == id } }
    }

    func bringToFront(_ id: UUID, onPage pageID: UUID) {
        performElementChange("Bring to Front", onPage: pageID) { elements in
            if let i = elements.firstIndex(where: { $0.id == id }) { elements.append(elements.remove(at: i)) }
        }
    }

    func sendToBack(_ id: UUID, onPage pageID: UUID) {
        performElementChange("Send to Back", onPage: pageID) { elements in
            if let i = elements.firstIndex(where: { $0.id == id }) { elements.insert(elements.remove(at: i), at: 0) }
        }
    }

    func applyTextStyle(color: String? = nil, fontSize: Double? = nil, alignment: String? = nil, to id: UUID, onPage pageID: UUID) {
        performElementChange("Change Style", onPage: pageID) { elements in
            guard let i = elements.firstIndex(where: { $0.id == id }), var text = elements[i].text else { return }
            if let color { text.color = color }
            if let fontSize { text.fontSize = fontSize }
            if let alignment { text.alignment = alignment }
            elements[i].text = text
            rememberTextStyle(text)
        }
    }

    func rememberTextStyle(_ text: TextContent) {
        textStyle = text.defaultStyle
        if let data = try? NoteJSON.encoder.encode(textStyle) { UserDefaults.standard.set(data, forKey: "textStyle") }
    }

    /// Places an empty text box and returns its id so the canvas can start editing.
    func addText(at point: CGPoint, onPage index: Int) -> UUID? {
        guard let page = manifest.pages[safe: index] else { return nil }
        let width = min(340, max(120, page.size.width - 48))
        let x = min(max(0, point.x), page.size.width - width)
        let element = PageElement.text("", frame: Rect(x: x, y: point.y - 14, width: width, height: 34), style: textStyle)
        addElement(element, toPage: index)
        return element.id
    }

    func addSticker(_ ref: ContentRef) {
        let index = currentPageIndex
        guard let page = manifest.pages[safe: index] else { return }
        let side = min(page.size.width, page.size.height) * 0.2
        let center = canvas?.visibleCenter(onPage: index) ?? CGPoint(x: page.size.width / 2, y: page.size.height / 2)
        var frame = Rect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side)
        if let sticker = catalog.sticker(ref), let canvas = sticker.canvas, canvas.width > canvas.height {
            frame.height = side * canvas.height / canvas.width
            frame.width = side
        }
        let element = PageElement(kind: .sticker, frame: frame, rotation: 0, sticker: ref)
        addElement(element, toPage: index)
        mode = .select
        selection = ElementSelection(pageID: page.id, elementID: element.id)
    }

    /// An emoji sticker from the keyboard, stored as a character so it stays crisp.
    func addEmoji(_ emoji: String) {
        addSticker(ContentRef(packID: EmojiPack.id, itemID: emoji))
    }

    func addImage(_ data: Data) {
        guard !isClosed else { return }
        guard let image = UIImage(data: data), let png = image.pngData() ?? image.jpegData(compressionQuality: 0.9) else { return }
        let index = currentPageIndex
        guard let page = manifest.pages[safe: index], let path = try? package.addData(png, into: "media", fileExtension: "png") else { return }
        let width = page.size.width * 0.5
        let height = width * image.size.height / max(image.size.width, 1)
        let center = canvas?.visibleCenter(onPage: index) ?? CGPoint(x: page.size.width / 2, y: page.size.height / 2)
        let element = PageElement(kind: .image, frame: Rect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height), image: path)
        addElement(element, toPage: index)
        mode = .select
        selection = ElementSelection(pageID: page.id, elementID: element.id)
    }

    // MARK: Convert handwriting

    /// Turns the given strokes on a page into a text box, as one undoable step.
    func convertStrokes(_ strokes: [PKStroke], onPage pageID: UUID) async {
        guard !isClosed, let page = manifest.pages.first(where: { $0.id == pageID }), !strokes.isEmpty else { return }
        let revision = inkRevisions[pageID, default: 0]
        let element = try? await textService.textElement(for: PKDrawing(strokes: strokes), pageSize: page.size, style: textStyle)
        traceConversion("recognized", strokes: strokes.count, hasElement: element != nil,
            revisionMatches: inkRevisions[pageID, default: 0] == revision)
        guard let element, !isClosed, !Task.isCancelled, inkRevisions[pageID, default: 0] == revision,
              manifest.pages.contains(where: { $0.id == pageID && $0.size == page.size }) else { return }
        replaceInk(removing: strokes, onPage: pageID, with: element, name: "Convert to Text")
    }

    /// Replaces the page's whole ink with a text box.
    func replaceInkWithText(_ text: String, onPage pageID: UUID) {
        guard let page = manifest.pages.first(where: { $0.id == pageID }) else { return }
        let strokes = drawing(for: pageID).strokes
        let frame = Rect(x: 60, y: 60, width: page.size.width - 120, height: 200)
        replaceInk(removing: strokes, onPage: pageID, with: PageElement.text(text, frame: frame, style: textStyle), name: "Convert Page to Text")
    }

    private func replaceInk(removing strokes: [PKStroke], onPage pageID: UUID, with element: PageElement, name: String) {
        canvas?.flushInk()
        let current = drawing(for: pageID)
        guard pageIndex(pageID) != nil, !strokes.isEmpty else { return }
        guard let removed = InkStrokeOccurrences.indices(of: strokes, in: current.strokes) else {
            traceConversion("exact-occurrences-rejected", strokes: strokes.count, hasElement: true, revisionMatches: true)
            return
        }
        let remaining = InkEditing.removing(current, indices: removed)
        performPageChange(name) {
            replaceInk(remaining, onPage: pageID)
            if let index = pageIndex(pageID) { manifest.pages[index].elements.append(element) }
        }
        scheduleRecognition(for: pageID)
    }

    private func traceConversion(_ stage: String, strokes: Int, hasElement: Bool, revisionMatches: Bool) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"), conversionDiagnosticCount < 16 else { return }
        conversionDiagnosticCount += 1
        print("[Automatic ink conversion] stage=\(stage) sequence=\(conversionDiagnosticCount) strokes=\(strokes) element=\(hasElement) revisionMatches=\(revisionMatches) closed=\(isClosed) cancelled=\(Task.isCancelled)")
    }

    private func traceHistory(_ stage: String, moved: Bool = false, failed: Bool = false) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"),
              ProcessInfo.processInfo.arguments.contains("-captureHandwritingRecognition"),
              historyDiagnosticCount < 32 else { return }
        historyDiagnosticCount += 1
        let journal = history.currentJournal
        let strokes = drawings.values.reduce(0) { $0 + $1.strokes.count }
        let elements = manifest.pages.reduce(0) { $0 + $1.elements.count }
        print("[Note history diagnostic] stage=\(stage) sequence=\(historyDiagnosticCount) cursor=\(journal?.cursor ?? -1) entries=\(journal?.entries.count ?? 0) strokes=\(strokes) elements=\(elements) nativeUndo=\(undoManager.canUndo) nativeRedo=\(undoManager.canRedo) undoing=\(undoManager.isUndoing) redoing=\(undoManager.isRedoing) prepared=\(preparedHistoryMove != nil) moved=\(moved) failed=\(failed)")
    }

    // MARK: Saving

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        saveTask?.cancel()
        canvas?.flushInk(notify: false)
        do {
            try history.checkpoint(historySnapshot())
            let removed = try persistence.save(&manifest, catalog: catalog, drawings: drawings,
                                               orphanedPages: orphanedPages, canUndo: undoManager.canUndo)
            for id in removed { drawings[id] = nil }
            orphanedPages.subtract(removed)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Saves and writes the library thumbnail when the note closes.
    func close() {
        guard !isClosed else { return }
        recording.shutDown()
        canvas?.shutDown()
        isClosed = true
        textService.cancelAll()
        hudTask?.cancel()
        save()
        undoState.close()
        history.pruneUnusedInk()
        if let first = manifest.pages.first {
            let image = renderer.image(for: first, width: 360, ink: drawings[first.id])
            if let png = image.pngData() { try? package.writeThumbnail(png) }
        }
        persistence.inferTags(from: manifest.title + "\n" + noteContext(includeTranscripts: false))
    }

    func rename(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != manifest.title else { return }
        manifest.title = trimmed
        scheduleSave()
    }

    // MARK: Handwriting recognition

    private func scheduleRecognition(for pageID: UUID) {
        textService.schedule(pageID: pageID) { [weak self] in await self?.recognize(pageID) }
    }

    func recognize(_ pageID: UUID) async {
        guard !isClosed, let page = manifest.pages.first(where: { $0.id == pageID }) else { return }
        let drawing = drawing(for: pageID)
        let fingerprint = NoteTextService.fingerprint(of: drawing)
        let revision = inkRevisions[pageID, default: 0]
        if recognitionByPage[pageID]?.inkFingerprint == fingerprint { return }
        guard let recognition = try? await textService.recognize(drawing, pageSize: page.size, fingerprint: fingerprint),
              !isClosed, !Task.isCancelled,
              manifest.pages.contains(where: { $0.id == pageID && $0.size == page.size }),
              inkRevisions[pageID, default: 0] == revision else { return }
        recognitionByPage[pageID] = recognition
        try? package.writeRecognition(recognition, for: pageID)
    }

    /// Recognizes every page that has changed, for exports and AI.
    func recognizeAll() async {
        for page in manifest.pages { await recognize(page.id) }
    }

    // MARK: Text for search, export, and AI

    func noteContext(includeTranscripts: Bool = true) -> String {
        textService.context(manifest: manifest, package: package, recognition: recognitionByPage,
                            includeTranscripts: includeTranscripts)
    }

    // MARK: Export

    func exportPDF(includeTranscripts: Bool) async -> URL? {
        save()
        await recognizeAll()
        return try? PDFExporter(renderer: renderer).export(options: .init(includeRecognizedText: true, includeTranscripts: includeTranscripts), inkOverrides: drawings)
    }
}
