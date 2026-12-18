import NoteEngine
import SwiftUI

enum SidebarItem: Hashable {
    case library, recents, trash
    case folder(URL)

    /// A string form for scene restoration.
    var restorationValue: String {
        switch self {
        case .library: return "library"
        case .recents: return "recents"
        case .trash: return "trash"
        case .folder(let url): return "folder:" + url.path
        }
    }

    init?(restorationValue: String) {
        switch restorationValue {
        case "library": self = .library
        case "recents": self = .recents
        case "trash": self = .trash
        default:
            guard restorationValue.hasPrefix("folder:") else { return nil }
            self = .folder(URL(fileURLWithPath: String(restorationValue.dropFirst(7)), isDirectory: true))
        }
    }
}

/// Sidebar with the library's collections and folder tree; the selected folder on the right.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(SceneModel.self) private var scene
    @Environment(\.horizontalSizeClass) private var sizeClass
    @SceneStorage("sidebarSelection") private var storedSelection = "library"
    @SceneStorage("folderPath") private var storedPath = ""
    @State private var selection: SidebarItem? = .library
    @State private var path: [URL] = []
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic
    @State private var preferredColumn = NavigationSplitViewColumn.detail
    @State private var tree: [FolderNode] = []
    @State private var showSettings = false
    @State private var newFolderParent: URL?
    @State private var newFolderName = ""
    @State private var dropTarget: URL?
    @State private var pendingDeletion: [LibraryEntry] = []

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility, preferredCompactColumn: $preferredColumn) {
            sidebar
        } detail: {
            NavigationStack(path: $path) {
                detail
                    .navigationDestination(for: URL.self) { url in
                        FolderView(folder: url).id(url)
                    }
            }
        }
        .task(id: app.libraryVersion) {
            tree = FolderNode.tree(for: app.library)
            validateLocation()
        }
        .onAppear(perform: restore)
        .onChange(of: selection) { _, new in
            storedSelection = new?.restorationValue ?? "library"
            // A dead folder (deleted in Files) falls back to the library.
            if case .folder(let url) = new, !FileManager.default.fileExists(atPath: url.path) { selection = .library }
        }
        .onChange(of: path) { _, new in
            storedPath = new.map(\.path).joined(separator: "\n")
        }
        .onReceive(NotificationCenter.default.publisher(for: .navigateToFolder)) { note in
            if let url = note.object as? URL { path.append(url) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .folderDeleted)) { note in
            guard let url = note.object as? URL else { return }
            if case .folder(let selected) = selection, selected == url || selected.path.hasPrefix(url.path + "/") { selection = .library }
            path.removeAll { $0 == url || $0.path.hasPrefix(url.path + "/") }
        }
        .onReceive(NotificationCenter.default.publisher(for: .libraryLocationChanged)) { notification in
            guard let change = notification.object as? LibraryOperations.LocationChange else { return }
            if case .folder(let selected) = selection {
                let replacement = change.replacing(selected)
                if replacement != selected {
                    selection = .folder(replacement)
                }
            }
            path = path.map(change.replacing)
        }
        .onReceive(NotificationCenter.default.publisher(for: .showLibrarySettings)) { _ in showSettings = true }
        .onChange(of: sizeClass) { _, value in
            columnVisibility = value == .regular ? .all : .automatic
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsView()
                    #if DEBUG
                    .navigationDestination(isPresented: .constant(UserDefaults.standard.bool(forKey: "showTheme"))) { ThemePicker() }
                    #endif
            }
                .environment(app)
                .environment(scene)
        }
        .alert("New Folder", isPresented: Binding(get: { newFolderParent != nil }, set: { if !$0 { newFolderParent = nil } })) {
            TextField("Name", text: $newFolderName)
                .accessibilityIdentifier("folder-name-field")
            Button("Cancel", role: .cancel) { newFolderParent = nil }
            Button("Create") {
                if let parent = newFolderParent {
                    do {
                        let url = try app.createFolder(named: newFolderName, in: parent)
                        path = []
                        selection = .folder(url)
                    } catch { scene.show(error) }
                }
                newFolderParent = nil
            }.disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("folder-create")
        }
        .confirmationDialog(LibraryOperations.deleteTitle(pendingDeletion), isPresented: Binding(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } }), titleVisibility: .visible) {
            Button("Delete Folder", role: .destructive) { deletePendingFolder() }
        } message: {
            Text("Its notes move to Recently Deleted for 30 days.")
        }
    }

    private var sidebar: some View {
        List(selection: sidebarSelection) {
            Section {
                Label("All Notes", systemImage: "note.text").tag(SidebarItem.library)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("library-navigation-all")
                Label("Recents", systemImage: "clock").tag(SidebarItem.recents)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("library-navigation-recents")
                Label("Recently Deleted", systemImage: "trash").tag(SidebarItem.trash)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("library-navigation-trash")
            }
            Section("Folders") {
                OutlineGroup(tree, children: \.children) { node in
                    folderRow(node)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Folders")
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                Button {
                    newFolderName = ""
                    newFolderParent = app.library.root
                } label: {
                    Label("New Folder", systemImage: "folder.badge.plus")
                }
            }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            }
        }
    }

    private var sidebarSelection: Binding<SidebarItem?> {
        Binding(get: { selection }, set: { new in
            if new != selection { path = [] }
            selection = new
        })
    }

    private func folderRow(_ node: FolderNode) -> some View {
        Label {
            Text(node.name)
        } icon: {
            Image(systemName: node.metadata.symbol).foregroundStyle(Color(hex: node.metadata.color))
                .accessibilityHidden(true)
        }
        .badge(node.noteCount)
        .tag(SidebarItem.folder(node.url))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(node.name)
        .accessibilityValue(node.noteCount == 1 ? "1 note" : "\(node.noteCount) notes")
        .accessibilityIdentifier("sidebar-folder-" + node.name)
        .listRowBackground(dropTarget == node.url ? Color.accentColor.opacity(0.15) : nil)
        .dropDestination(for: URL.self) { urls, _ in
            LibraryOperations.acceptDrop(urls, into: node.url, app: app, scene: scene)
        } isTargeted: { dropTarget = $0 ? node.url : nil }
        .contextMenu {
            Button { newFolderName = ""; newFolderParent = node.url } label: { Label("New Subfolder", systemImage: "folder.badge.plus") }
            Divider()
            Button(role: .destructive) {
                guard let item = app.library.item(at: node.url) else { return }
                pendingDeletion = [item]
                if !LibraryOperations.requiresDeleteConfirmation([item]) { deletePendingFolder() }
            } label: { Label("Delete", systemImage: "trash") }
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection ?? .library {
        case .library: FolderView(folder: app.library.root)
        case .recents: RecentsView()
        case .trash: TrashView()
        case .folder(let url): FolderView(folder: url).id(url)
        }
    }

    private func restore() {
        columnVisibility = sizeClass == .regular ? .all : .automatic
        #if DEBUG
        // Screenshot hook: `-showSettings 1` opens Settings on launch; `-showTheme 1` the theme picker.
        if UserDefaults.standard.bool(forKey: "showSettings") || UserDefaults.standard.bool(forKey: "showTheme") { showSettings = true }
        #endif
        if let item = SidebarItem(restorationValue: storedSelection) { selection = item }
        let urls = storedPath.split(separator: "\n").map { URL(fileURLWithPath: String($0), isDirectory: true) }
        if urls.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) { path = urls }
        validateLocation()
    }

    private func validateLocation() {
        if case .folder(let url) = selection, !FileManager.default.fileExists(atPath: url.path) { selection = .library }
        if let missing = path.firstIndex(where: { !FileManager.default.fileExists(atPath: $0.path) }) {
            path = Array(path.prefix(missing))
        }
    }

    private func deletePendingFolder() {
        do { try LibraryOperations.delete(pendingDeletion, app: app) } catch { scene.show(error) }
        pendingDeletion = []
    }
}
