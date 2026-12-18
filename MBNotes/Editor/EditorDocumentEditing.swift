import NoteEngine
import PencilKit
import Foundation

struct NoteFindMatch: Identifiable, Hashable {
    enum Source: String, Hashable { case text = "Text", handwriting = "Handwriting", document = "Document" }
    let pageID: UUID
    let pageIndex: Int
    let source: Source
    let snippet: String
    let occurrence: Int
    var id: String { "\(pageID)-\(source.rawValue)-\(occurrence)" }
}

extension EditorModel {
    func findMatches(query: String) async -> [NoteFindMatch] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let pages = manifest.pages
        var matches: [NoteFindMatch] = []
        for (index, page) in pages.enumerated() {
            guard !Task.isCancelled else { return [] }
            var sources: [(NoteFindMatch.Source, String)] = page.elements.compactMap { element in
                guard let text = element.text?.string, !text.isEmpty else { return nil }
                return (.text, text)
            }
            if let text = recognitionByPage[page.id]?.text, !text.isEmpty { sources.append((.handwriting, text)) }
            if let source = page.source, let url = package.fileURL(source.file),
               let text = SourceText.text(of: url, page: source.pageIndex), !text.isEmpty { sources.append((.document, text)) }
            var sourceCounts: [NoteFindMatch.Source: Int] = [:]
            for (source, text) in sources {
                var remaining = text.startIndex..<text.endIndex
                while let found = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: remaining) {
                    let start = text.index(found.lowerBound, offsetBy: -32, limitedBy: text.startIndex) ?? text.startIndex
                    let end = text.index(found.upperBound, offsetBy: 48, limitedBy: text.endIndex) ?? text.endIndex
                    let snippet = String(text[start..<end]).replacingOccurrences(of: "\n", with: " ")
                    let occurrence = sourceCounts[source, default: 0]
                    sourceCounts[source] = occurrence + 1
                    matches.append(NoteFindMatch(pageID: page.id, pageIndex: index, source: source, snippet: snippet, occurrence: occurrence))
                    if matches.count >= 200 { return matches }
                    guard found.upperBound < text.endIndex else { break }
                    remaining = found.upperBound..<text.endIndex
                }
            }
            await Task.yield()
        }
        return matches
    }

    func showFindMatch(_ match: NoteFindMatch) {
        guard let index = manifest.pages.firstIndex(where: { $0.id == match.pageID }) else { return }
        currentPageIndex = index
        pendingScroll = index
        canvas?.scroll(toPage: index)
    }

    func togglePageBookmark(_ pageID: UUID) {
        performDocumentEdit("Bookmark Page") { manifest, _ in
            guard let index = manifest.pages.firstIndex(where: { $0.id == pageID }) else { return }
            manifest.pages[index].navigation.isBookmarked.toggle()
        }
    }

    func setPageOutline(_ pageID: UUID, title: String, depth: Int) {
        let trimmed = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
        performDocumentEdit(trimmed.isEmpty ? "Remove Outline" : "Edit Outline") { manifest, _ in
            guard let index = manifest.pages.firstIndex(where: { $0.id == pageID }) else { return }
            manifest.pages[index].navigation.outlineTitle = trimmed.isEmpty ? nil : trimmed
            manifest.pages[index].navigation.outlineDepth = min(2, max(0, depth))
            // Store valid nesting, including after a parent entry was removed.
            for entry in NoteDocumentNavigation.outline(in: manifest.pages) {
                manifest.pages[entry.pageIndex].navigation.outlineDepth = entry.depth
            }
        }
    }

    func rotatePageClockwise(_ pageID: UUID) {
        performDocumentEdit("Rotate Page") { manifest, drawings in
            guard let index = manifest.pages.firstIndex(where: { $0.id == pageID }) else { return }
            let original = manifest.pages[index]
            let drawing = drawings[pageID] ?? PKDrawing()
            drawings[pageID] = PageRotation.rotateClockwise(drawing, pageSize: original.size)
            manifest.pages[index] = PageRotation.rotateClockwise(original)
        }
        canvas?.apply()
        canvas?.zoomToFit(animated: false)
    }
}
