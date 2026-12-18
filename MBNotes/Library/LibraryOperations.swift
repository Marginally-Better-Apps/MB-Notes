import NoteEngine
import SwiftUI

/// File changes that affect navigation are announced before the library refresh.
/// Every library presentation uses these operations, including sidebar drag/drop.
@MainActor
enum LibraryOperations {
    struct LocationChange {
        let oldURL: URL
        let newURL: URL

        func replacing(_ url: URL) -> URL {
            if url == oldURL { return newURL }
            guard url.path.hasPrefix(oldURL.path + "/") else { return url }
            return newURL.appendingPathComponent(String(url.path.dropFirst(oldURL.path.count + 1)), isDirectory: true)
        }
    }

    static func rename(_ item: LibraryEntry, to name: String, app: AppModel) throws {
        let destination = try app.library.rename(item.url, to: name.trimmingCharacters(in: .whitespacesAndNewlines))
        announceMove(from: item.url, to: destination)
        app.refreshLibrary()
    }

    static func move(_ urls: [URL], to folder: URL, app: AppModel) throws {
        defer { app.refreshLibrary() }
        for url in topLevelURLs(urls) {
            guard url.deletingLastPathComponent() != folder else { continue }
            let destination = try app.library.move(url, to: folder)
            announceMove(from: url, to: destination)
        }
    }

    static func acceptDrop(_ urls: [URL], into folder: URL, app: AppModel, scene: SceneModel) -> Bool {
        let local = urls.filter { app.isInLibrary($0) && $0 != folder && !folder.path.hasPrefix($0.path + "/") }
        let external = urls.filter { !app.isInLibrary($0) }
        if !local.isEmpty {
            do { try move(local, to: folder, app: app) } catch { scene.show(error) }
        }
        if !external.isEmpty { Task { await scene.importFiles(external, into: folder) } }
        return !local.isEmpty || !external.isEmpty
    }

    static func showImportFailure(_ error: Error, scene: SceneModel) {
        let failure = error as NSError
        guard failure.domain != NSCocoaErrorDomain || failure.code != CocoaError.userCancelled.rawValue else { return }
        scene.show(error, title: "Couldn't Open File")
    }

    static func delete(_ items: [LibraryEntry], app: AppModel) throws {
        defer { app.refreshLibrary() }
        for url in topLevelURLs(items.map(\.url)) {
            try app.library.delete(url)
            NotificationCenter.default.post(name: .folderDeleted, object: url)
        }
    }

    static func requiresDeleteConfirmation(_ items: [LibraryEntry]) -> Bool {
        items.contains { $0.isFolder && ($0.itemCount ?? 0) > 0 }
    }

    static func deleteTitle(_ items: [LibraryEntry]) -> String {
        if items.count == 1, let item = items.first { return "Delete \"\(item.name)\" and its contents?" }
        return "Delete \(items.count) items and their contents?"
    }

    static func announceMove(from oldURL: URL, to newURL: URL) {
        guard oldURL != newURL else { return }
        NotificationCenter.default.post(name: .libraryLocationChanged, object: LocationChange(oldURL: oldURL, newURL: newURL))
    }

    private static func topLevelURLs(_ urls: [URL]) -> [URL] {
        urls.filter { url in !urls.contains { ancestor in ancestor != url && url.path.hasPrefix(ancestor.path + "/") } }
    }
}

extension Notification.Name {
    static let libraryLocationChanged = Notification.Name("MBNotes.libraryLocationChanged")
    static let showLibrarySettings = Notification.Name("MBNotes.showLibrarySettings")
}
