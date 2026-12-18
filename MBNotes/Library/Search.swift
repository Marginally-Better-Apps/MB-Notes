import NoteEngine
import OSLog
import SwiftUI

/// One note's search matches, grouped so a note appears once however many pages hit.
struct SearchResult: Identifiable, Hashable, Sendable {
    struct Match: Hashable, Sendable {
        let snippet: String
        let source: String
        let pageID: UUID?
    }

    let url: URL
    let title: String
    let modifiedAt: Date
    let matches: [Match]
    var isFolder = false
    var folderPath: String?

    var id: URL { url }
    var best: Match? { matches.first }
}

enum LibrarySearchPhase: Equatable {
    case idle, searching, finished
    case failed(String)
}

enum SearchScope: String, CaseIterable, Identifiable {
    case all, folder
    var id: String { rawValue }
    var title: String { self == .all ? "All Notes" : "This Folder" }
}

/// Searches titles, tags, typed text, recognized handwriting, imported document text,
/// transcripts, and folder names.
enum SearchIndex {
    static func search(_ query: String, in library: LibraryStore, folder: URL? = nil) async throws -> [SearchResult] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return [] }
        let notes = library.allNotes().filter { item in
            guard let folder else { return true }
            return item.url.path.hasPrefix(folder.path + "/")
        }
        var results: [SearchResult] = []
        for url in library.allFolders() where url != library.root {
            try Task.checkCancellation()
            if let folder, !url.path.hasPrefix(folder.path + "/") { continue }
            guard url.lastPathComponent.localizedCaseInsensitiveContains(needle), let item = library.item(at: url) else { continue }
            results.append(SearchResult(url: url, title: item.name, modifiedAt: item.modifiedAt,
                                        matches: [.init(snippet: "", source: "Folder", pageID: nil)], isFolder: true,
                                        folderPath: library.relativePath(of: url.deletingLastPathComponent())))
        }
        for item in notes {
            try Task.checkCancellation()
            guard let manifest = item.manifest else { continue }
            let package = NotePackage(url: item.url)
            var matches: [SearchResult.Match] = []
            if manifest.title.localizedCaseInsensitiveContains(needle) {
                matches.append(.init(snippet: "", source: "Title", pageID: nil))
            }
            if manifest.tags.contains(where: { $0.localizedCaseInsensitiveContains(needle) }) {
                matches.append(.init(snippet: manifest.tags.joined(separator: ", "), source: "Tags", pageID: nil))
            }
            for page in manifest.pages {
                try Task.checkCancellation()
                for element in page.elements {
                    if let text = element.text?.string, let snippet = snippet(text, needle) {
                        matches.append(.init(snippet: snippet, source: "Typed", pageID: page.id))
                    }
                }
                if let text = package.readRecognition(for: page.id)?.text, let snippet = snippet(text, needle) {
                    matches.append(.init(snippet: snippet, source: "Handwriting", pageID: page.id))
                }
                if let source = page.source, let url = package.fileURL(source.file), let text = SourceText.text(of: url, page: source.pageIndex), let snippet = snippet(text, needle) {
                    matches.append(.init(snippet: snippet, source: "Document", pageID: page.id))
                }
            }
            for element in manifest.whiteboard?.elements ?? [] {
                if let text = element.text?.string, let snippet = snippet(text, needle) {
                    matches.append(.init(snippet: snippet, source: "Whiteboard", pageID: nil))
                }
            }
            for recording in manifest.recordings {
                if let text = package.readTranscript(recording)?.visibleText(labelSpeakers: false), let snippet = snippet(text, needle) {
                    matches.append(.init(snippet: snippet, source: "Recording", pageID: nil))
                }
            }
            if !matches.isEmpty {
                results.append(SearchResult(url: item.url, title: item.name, modifiedAt: item.modifiedAt, matches: matches,
                                            folderPath: library.relativePath(of: item.url.deletingLastPathComponent())))
            }
            if results.count > 200 { break }
        }
        return results
    }

    static func snippet(_ text: String, _ needle: String) -> String? {
        guard let range = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) else { return nil }
        let start = text.index(range.lowerBound, offsetBy: -40, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: 80, limitedBy: text.endIndex) ?? text.endIndex
        return (start > text.startIndex ? "…" : "") + text[start..<end].replacingOccurrences(of: "\n", with: " ") + (end < text.endIndex ? "…" : "")
    }

    /// Bolds the query inside a snippet.
    static func highlighted(_ snippet: String, query: String) -> AttributedString {
        var text = AttributedString(snippet)
        if let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].font = .subheadline.bold()
            text[range].foregroundColor = .primary
        }
        return text
    }
}

struct SearchResultsList: View {
    let results: [SearchResult]
    let query: String
    var phase = LibrarySearchPhase.finished
    @Environment(SceneModel.self) private var scene
    @Environment(\.dismissSearch) private var dismissSearch

    var body: some View {
        List {
            if phase == .searching {
                HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) }
                    .accessibilityIdentifier("library-search-progress")
            } else if case .failed(let message) = phase {
                ContentUnavailableView("Couldn't Search", systemImage: "exclamationmark.magnifyingglass", description: Text(message))
            } else if results.isEmpty && phase == .finished {
                ContentUnavailableView.search(text: query)
            }
            ForEach(results) { result in
                Button {
                    Logger(subsystem: "com.marginallybetter.notes", category: "Library").info("Search result tapped: \(result.title, privacy: .public), folder: \(result.isFolder)")
                    dismissSearch()
                    if result.isFolder { NotificationCenter.default.post(name: .navigateToFolder, object: result.url) }
                    else { scene.open(result.url, pageID: result.best?.pageID) }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Label(result.title, systemImage: result.isFolder ? "folder" : "note.text").font(.body).lineLimit(2)
                        Text([result.folderPath?.isEmpty == false ? result.folderPath : nil,
                              result.isFolder ? "Folder" : result.modifiedAt.libraryDescription].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        if let best = result.best, !best.snippet.isEmpty {
                            Text(SearchIndex.highlighted(best.snippet, query: query)).lineLimit(2)
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        if result.matches.count > 1 {
                            Text("\(result.matches.count) matches").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search-result-" + result.title)
            }
        }
    }
}
