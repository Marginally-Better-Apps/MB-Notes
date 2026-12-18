import Foundation
import NoteEngine

/// The All Notes collection includes descendants; individual folders show direct contents.
struct LibraryCollection {
    private(set) var items: [LibraryEntry] = []
    private var root: URL?
    private var showsAllNotes = false

    init() {}

    init(folder: URL, library: LibraryStore, sort: LibrarySort) {
        root = library.root
        showsAllNotes = folder == library.root
        let direct = library.contents(of: folder, sort: sort)
        guard showsAllNotes else { items = direct; return }
        let notes = library.allNotes().sorted { lhs, rhs in
            switch sort {
            case .modified: return lhs.modifiedAt > rhs.modifiedAt
            case .created: return (lhs.manifest?.createdAt ?? .distantPast) > (rhs.manifest?.createdAt ?? .distantPast)
            case .name: return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
        items = direct.filter(\.isFolder) + notes
    }

    var pinned: [LibraryEntry] { items.filter { !$0.isFolder && $0.isPinned } }
    var folders: [LibraryEntry] { items.filter(\.isFolder) }
    var notes: [LibraryEntry] { items.filter { !$0.isFolder && !$0.isPinned } }

    func location(for item: LibraryEntry) -> String? {
        guard showsAllNotes, let root else { return nil }
        let parent = item.url.deletingLastPathComponent()
        guard parent != root, parent.path.hasPrefix(root.path + "/") else { return nil }
        return String(parent.path.dropFirst(root.path.count + 1))
    }
}
