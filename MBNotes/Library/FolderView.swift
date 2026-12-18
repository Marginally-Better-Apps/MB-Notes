import NoteEngine
import OSLog
import SwiftUI
import UniformTypeIdentifiers

/// One folder of the library as a gallery or list, with search, selection, and creation.
struct FolderView: View {
    let folder: URL
    @Environment(AppModel.self) private var app
    @Environment(SceneModel.self) private var scene
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @AppStorage("libraryLayout") private var layoutRaw = LibraryLayout.gallery.rawValue
    @AppStorage("librarySort") private var sortRaw = LibrarySort.modified.rawValue
    @State private var collection = LibraryCollection()
    @State private var query = ""
    @State private var searchScope = SearchScope.all
    @State private var search = LibrarySearchModel()
    @State private var isSearching = false
    @State private var sheet: Sheet?
    @State private var renaming: LibraryEntry?
    @State private var newName = ""
    @State private var showImporter = false
    @State private var showScanner = false
    @State private var editMode = EditMode.inactive
    @State private var selection = Set<URL>()
    @State private var dropTarget: URL?
    @State private var pendingDeletion: [LibraryEntry] = []
    @State private var createdCount = 0
    @State private var deletedCount = 0
    @State private var itemFrames: [CGRect] = []
    @ScaledMetric private var tileWidth: CGFloat = 150

    enum Sheet: Identifiable {
        case newNotebook, newFolder
        case editFolder(LibraryEntry)
        case move([LibraryEntry])

        var id: String {
            switch self {
            case .newNotebook: return "notebook"
            case .newFolder: return "folder"
            case .editFolder(let item): return "edit-\(item.url.path)"
            case .move(let items): return "move-" + items.map(\.url.path).joined()
            }
        }
    }

    private var isRoot: Bool { app.library.relativePath(of: folder)?.isEmpty ?? true }
    private var title: String { isRoot ? "All Notes" : folder.lastPathComponent }
    private var compact: Bool { sizeClass == .compact }
    private var layout: LibraryLayout {
        dynamicTypeSize.isAccessibilitySize ? .list : (LibraryLayout(rawValue: layoutRaw) ?? .gallery)
    }
    private var isEditing: Bool { editMode == .active }
    private var items: [LibraryEntry] { collection.items }
    private var pinned: [LibraryEntry] { collection.pinned }
    private var folders: [LibraryEntry] { collection.folders }
    private var notes: [LibraryEntry] { collection.notes }

    var body: some View {
        content
            .coordinateSpace(name: "library-content")
            .onPreferenceChange(LibraryItemFrames.self) { itemFrames = $0 }
            .overlay {
                LibraryBackgroundActions(enabled: query.isEmpty && !isSearching && !isEditing
                    && scene.openNote == nil && scene.alert == nil && sheet == nil
                    && renaming == nil && pendingDeletion.isEmpty && !showImporter && !showScanner,
                    itemFrames: itemFrames, actions: creationActions.backgroundActions, quickNote: createQuickNote)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(isRoot ? .large : .inline)
            .searchable(text: $query, isPresented: $isSearching, placement: .automatic, prompt: "Search")
            .searchScopes($searchScope, activation: .onSearchPresentation) {
                ForEach(isRoot ? [SearchScope.all] : SearchScope.allCases) { Text($0.title).tag($0) }
            }
            .task(id: "\(query)|\(searchScope.rawValue)|\(app.libraryVersion)|\(folder.path)") {
                await search.search(query, in: app.library, folder: searchScope == .folder ? folder : nil)
            }
            .toolbar { toolbar }
            .environment(\.editMode, $editMode)
            .task(id: app.libraryVersion) { reload() }
            .onChange(of: sortRaw) { reload() }
            .onChange(of: editMode) { if !isEditing { selection = [] } }
            .onChange(of: scene.openNote?.id) { _, noteID in
                if noteID != nil { isSearching = false }
            }
            .focusedSceneValue(\.libraryActions, LibraryActions(
                newNote: createQuickNote, newNotebook: { sheet = .newNotebook }, newFolder: { sheet = .newFolder },
                importFiles: { showImporter = true }, scan: { showScanner = true }, setLayout: { layoutRaw = $0.rawValue }))
            .sensoryFeedback(.success, trigger: createdCount)
            .sensoryFeedback(.warning, trigger: deletedCount)
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .newNotebook: NotebookSheet(folder: folder)
                case .newFolder: FolderEditorSheet(parent: folder, editing: nil)
                case .editFolder(let item): FolderEditorSheet(parent: folder, editing: item)
                case .move(let items): MoveSheet(items: items)
                }
            }
            .fullScreenCover(isPresented: $showScanner) {
                DocumentScannerView(onError: { scene.show($0, title: "Couldn't Scan Document") }) { url in
                    Task { await scene.importFiles([url], into: folder) }
                }
                    .ignoresSafeArea()
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: DocumentImporter.supportedTypes + [.mbNote, .mbNoteArchive, .mbPack, .zip], allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls): Task { await scene.importFiles(urls, into: folder) }
                case .failure(let error): LibraryOperations.showImportFailure(error, scene: scene)
                }
            }
            .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $newName)
                    .accessibilityIdentifier("rename-name-field")
                Button("Cancel", role: .cancel) { renaming = nil }
                Button("Rename") {
                    if let item = renaming {
                        do { try LibraryOperations.rename(item, to: newName, app: app) } catch { scene.show(error) }
                    }
                    renaming = nil
                }.disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .confirmationDialog(LibraryOperations.deleteTitle(pendingDeletion), isPresented: Binding(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } }), titleVisibility: .visible) {
                Button(pendingDeletion.count == 1 ? "Delete Folder" : "Delete Items", role: .destructive) {
                    delete(pendingDeletion, confirmed: true)
                }
            } message: {
                Text("Its notes move to Recently Deleted for 30 days.")
            }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            SearchResultsList(results: search.results, query: query.trimmingCharacters(in: .whitespacesAndNewlines), phase: search.phase)
        } else if items.isEmpty {
            emptyState
        } else if layout == .list {
            list
        } else {
            gallery
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Notes", systemImage: "note.text")
        } description: {
            Text("Start writing, or import a PDF or slide deck to write on.")
        } actions: {
            Button("New Note", action: createQuickNote).buttonStyle(.borderedProminent).libraryItemFrame()
            Button("Import…") { showImporter = true }.libraryItemFrame()
        }
        .dropDestination(for: URL.self, action: handleDrop)
    }

    private var gallery: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: compact ? 16 : 24) {
                if !pinned.isEmpty { gallerySection(pinned, title: "Pinned") }
                if !folders.isEmpty {
                    if compact {
                        VStack(alignment: .leading, spacing: 8) {
                            gridHeader("Folders")
                            VStack(spacing: 0) {
                                ForEach(folders) { item in
                                    row(for: item)
                                        .accessibilityIdentifier("folder-tile-" + item.name)
                                        .frame(minHeight: 52)
                                        .background(dropTarget == item.url ? Color.accentColor.opacity(0.1) : Color.clear)
                                        .overlay(alignment: .bottom) { Divider() }
                                }
                            }
                        }
                    } else { gallerySection(folders, title: "Folders") }
                }
                if !notes.isEmpty {
                    gallerySection(notes, title: !pinned.isEmpty || !folders.isEmpty ? "Notes" : nil)
                }
            }
            .padding(.horizontal, compact ? 16 : 20)
            .padding(.vertical, 12)
        }
        .dropDestination(for: URL.self, action: handleDrop)
    }

    private func gallerySection(_ entries: [LibraryEntry], title: String?) -> some View {
        let columns = compact
            ? [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: 16, alignment: .top)]
            : [GridItem(.adaptive(minimum: tileWidth * 0.9, maximum: tileWidth * 1.15), spacing: 20, alignment: .top)]
        return VStack(alignment: .leading, spacing: 12) {
            if let title { gridHeader(title) }
            LazyVGrid(columns: columns, alignment: .leading, spacing: compact ? 16 : 24) {
                ForEach(entries) { tile(for: $0) }
            }
        }
    }

    private func gridHeader(_ text: String) -> some View {
        Text(text).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, compact ? 0 : 8)
    }

    private var list: some View {
        List {
            if !pinned.isEmpty {
                Section("Pinned") { ForEach(pinned) { row(for: $0) } }
            }
            if !folders.isEmpty {
                Section("Folders") { ForEach(folders) { row(for: $0) } }
            }
            if sortRaw == LibrarySort.modified.rawValue {
                ForEach(LibraryDateGroup.group(notes)) { group in
                    Section(group.title) { ForEach(group.items) { row(for: $0) } }
                }
            } else if !notes.isEmpty {
                Section("Notes") { ForEach(notes) { row(for: $0) } }
            }
        }
        .dropDestination(for: URL.self, action: handleDrop)
    }

    // MARK: Items

    @ViewBuilder private func tile(for item: LibraryEntry) -> some View {
        let selected = selection.contains(item.url)
        Button {
            activate(item)
        } label: {
            Group {
                if item.isFolder {
                    FolderTile(item: item, highlighted: dropTarget == item.url, selected: selected)
                } else {
                    NoteTile(item: item, selected: selected, location: collection.location(for: item))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .libraryItemFrame()
        .accessibilityIdentifier(item.isFolder ? "folder-tile-" + item.name : "note-tile-" + item.name)
        .hoverEffect(.lift)
        .draggable(item.url)
        .contextMenu {
            LibraryItemMenu(item: item, actions: actions).environment(app).environment(scene)
        } preview: {
            if item.isFolder { FolderTile(item: item).padding().frame(width: 200) } else { NoteMenuPreview(item: item) }
        }
        .modifier(FolderDrop(item: item, dropTarget: $dropTarget, onDrop: handleDrop(into:_:)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func row(for item: LibraryEntry) -> some View {
        Group {
            if item.isFolder {
                Button { activate(item) } label: { selectableRow(item) { FolderRow(item: item) } }
            } else {
                Button { activate(item) } label: { selectableRow(item) { NoteRow(item: item, location: collection.location(for: item)) } }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier((item.isFolder ? "folder-row-" : "note-row-") + item.name)
        .accessibilityAddTraits(selection.contains(item.url) ? .isSelected : [])
        .libraryItemFrame()
        .draggable(item.url)
        .contextMenu { LibraryItemMenu(item: item, actions: actions).environment(app).environment(scene) }
        .modifier(FolderDrop(item: item, dropTarget: $dropTarget, onDrop: handleDrop(into:_:)))
        .listRowBackground(dropTarget == item.url ? Color.accentColor.opacity(0.15) : nil)
        .swipeActions(edge: .leading) {
            if !item.isFolder {
                Button { app.togglePinned(item) } label: { Label(item.isPinned ? "Unpin" : "Pin", systemImage: item.isPinned ? "pin.slash" : "pin") }
                    .tint(.orange)
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { delete([item]) } label: { Label("Delete", systemImage: "trash") }
            Button { sheet = .move([item]) } label: { Label("Move", systemImage: "folder") }
        }
    }

    private func selectableRow<Content: View>(_ item: LibraryEntry, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            if isEditing {
                Image(systemName: selection.contains(item.url) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selection.contains(item.url) ? Color.accentColor : Color.secondary)
                    .font(.title3)
                    .accessibilityHidden(true)
            }
            content()
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .contentShape(.rect)
    }

    /// Accepts dropped notes and folders, highlighting the folder while hovering.
    private struct FolderDrop: ViewModifier {
        let item: LibraryEntry
        @Binding var dropTarget: URL?
        let onDrop: (URL, [URL]) -> Bool

        func body(content: Content) -> some View {
            if item.isFolder {
                content.dropDestination(for: URL.self) { urls, _ in
                    onDrop(item.url, urls)
                } isTargeted: { dropTarget = $0 ? item.url : nil }
            } else {
                content
            }
        }
    }

    private var actions: LibraryItemActions {
        LibraryItemActions(
            rename: { item in newName = item.name; renaming = item },
            customize: { item in sheet = .editFolder(item) },
            move: { items in sheet = .move(items) },
            delete: { items in delete(items) }
        )
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if isEditing {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") { withAnimation { editMode = .inactive } }
                    .accessibilityIdentifier("library-selection-done")
            }
            ToolbarItem(placement: .bottomBar) {
                Button { sheet = .move(selectedItems) } label: {
                    Label("Move", systemImage: "folder")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                    .buttonStyle(.plain)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Move")
                    .accessibilityIdentifier("library-selection-move")
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                Text(selection.isEmpty ? "Select Items" : "\(selection.count) Selected")
                    .font(.footnote)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityIdentifier("library-selection-status")
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                Button(role: .destructive) { delete(selectedItems) } label: {
                    Label("Delete", systemImage: "trash")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                    .buttonStyle(.plain)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(.rect)
                    .disabled(selection.isEmpty)
                    .accessibilityLabel("Delete")
                    .accessibilityIdentifier("library-selection-delete")
            }
        } else {
            if !isRoot {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 0) {
                        if let entry = app.library.item(at: folder) {
                            LibraryFolderTitleButton(title: title, maximumWidth: compact ? 120 : 200,
                                rename: { newName = entry.name; renaming = entry },
                                customize: { sheet = .editFolder(entry) },
                                move: { sheet = .move([entry]) },
                                delete: { delete([entry]) })
                                .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: 0) {
                    LibraryOptionsMenu(layout: $layoutRaw, sort: $sortRaw, canSelect: !items.isEmpty && query.isEmpty) {
                        withAnimation { editMode = .active }
                    }
                    Menu { LibraryCreationMenu(actions: creationActions) } label: {
                        Label("Add", systemImage: "plus")
                            .labelStyle(.iconOnly)
                            .font(.system(size: 20))
                            .frame(width: 44, height: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .accessibilityIdentifier("library-add-button")
                    newNoteButton
                }
                .frame(height: 44)
            }
            if compact {
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
        }
    }

    private var creationActions: LibraryCreationActions {
        LibraryCreationActions(note: createQuickNote, notebook: { sheet = .newNotebook }, whiteboard: createWhiteboard,
                               folder: {
                                   if Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES" {
                                       print("[Library interaction] Create Folder action received")
                                   }
                                   sheet = .newFolder
                               }, scan: DocumentScannerView.isSupported ? { showScanner = true } : nil,
                               importFiles: { showImporter = true })
    }

    /// One tap starts a note with the last-used paper.
    private var newNoteButton: some View {
        Button(action: createQuickNote) {
            Label("New Note", systemImage: "square.and.pencil")
                .labelStyle(.iconOnly)
                .font(.system(size: 20))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
        .accessibilityIdentifier("new-note-button")
    }

    // MARK: Actions

    private var selectedItems: [LibraryEntry] { items.filter { selection.contains($0.url) } }

    private func toggleSelection(_ item: LibraryEntry) {
        if selection.contains(item.url) { selection.remove(item.url) } else { selection.insert(item.url) }
    }

    private func activate(_ item: LibraryEntry) {
        if item.isFolder,
           Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES" {
            print("[Library interaction] Folder activation received")
        }
        if isEditing { toggleSelection(item) }
        else if item.isFolder { navigate(to: item.url) }
        else {
            LibraryCreationTrace.transition("note-activation-before-open")
            scene.open(item.url)
            LibraryCreationTrace.transition("note-activation-after-open")
        }
    }

    private func navigate(to url: URL) {
        NotificationCenter.default.post(name: .navigateToFolder, object: url)
    }

    private func createQuickNote() {
        let captureCreation = LibraryCreationTrace.begin()
        let logger = Logger(subsystem: "com.marginallybetter.notes", category: "Library")
        logger.notice("Quick note tap received")
        do {
            let package = try app.createQuickNote(in: folder)
            if captureCreation { print("[Library creation] saved") }
            logger.notice("Quick note saved")
            createdCount += 1
            scene.openNote = .init(package: package)
            if captureCreation { print("[Library creation] presentation requested") }
            logger.notice("Quick note editor requested")
        } catch {
            if captureCreation { print("[Library creation] failed") }
            logger.error("Quick note creation failed")
            scene.show(error)
        }
    }

    private func createWhiteboard() {
        do {
            let package = try app.createWhiteboard(in: folder)
            createdCount += 1
            scene.openNote = .init(package: package)
        } catch { scene.show(error) }
    }

    private func delete(_ targets: [LibraryEntry], confirmed: Bool = false) {
        // Folders with contents ask first; notes go straight to Recently Deleted, which can restore them.
        if !confirmed, LibraryOperations.requiresDeleteConfirmation(targets) {
            pendingDeletion = targets
            return
        }
        do {
            try LibraryOperations.delete(targets, app: app)
            deletedCount += 1
            selection.subtract(targets.map(\.url))
        } catch {
            scene.show(error)
        }
        pendingDeletion = []
    }

    private func handleDrop(_ urls: [URL], _ location: CGPoint) -> Bool {
        handleDrop(into: folder, urls)
    }

    /// Library items move; anything else is imported.
    private func handleDrop(into destination: URL, _ urls: [URL]) -> Bool {
        LibraryOperations.acceptDrop(urls, into: destination, app: app, scene: scene)
    }

    private func reload() {
        collection = LibraryCollection(folder: folder, library: app.library, sort: LibrarySort(rawValue: sortRaw) ?? .modified)
        selection = selection.filter { url in items.contains { $0.url == url } }
    }
}

extension Notification.Name {
    /// Posted with a folder URL to push it onto the detail navigation stack.
    static let navigateToFolder = Notification.Name("MBNotes.navigateToFolder")
    static let folderDeleted = Notification.Name("MBNotes.folderDeleted")
}
