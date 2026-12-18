import Foundation

public struct PageNavigation: Codable, Hashable, Sendable {
    public var isBookmarked: Bool
    public var outlineTitle: String?
    /// Zero-based level, with at most three outline levels.
    public var outlineDepth: Int

    public init(isBookmarked: Bool = false, outlineTitle: String? = nil, outlineDepth: Int = 0) {
        self.isBookmarked = isBookmarked
        self.outlineTitle = outlineTitle
        self.outlineDepth = min(2, max(0, outlineDepth))
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isBookmarked = try c.decodeIfPresent(Bool.self, forKey: .isBookmarked) ?? false
        outlineTitle = try c.decodeIfPresent(String.self, forKey: .outlineTitle)
        outlineDepth = min(2, max(0, try c.decodeIfPresent(Int.self, forKey: .outlineDepth) ?? 0))
    }
}

public struct NoteOutlineEntry: Hashable, Sendable, Identifiable {
    public var pageID: UUID
    public var pageIndex: Int
    public var title: String
    public var depth: Int
    public var id: UUID { pageID }
}

public enum NoteDocumentNavigation {
    /// A first entry starts at the top level. Missing parents after deletion or
    /// reordering collapse one level rather than leaving an orphaned indent.
    public static func outline(in pages: [PageSpec]) -> [NoteOutlineEntry] {
        var entries: [NoteOutlineEntry] = []
        for (index, page) in pages.enumerated() {
            guard let title = page.navigation.outlineTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { continue }
            let maximumDepth = entries.last.map { min(2, $0.depth + 1) } ?? 0
            let depth = min(maximumDepth, max(0, page.navigation.outlineDepth))
            entries.append(NoteOutlineEntry(pageID: page.id, pageIndex: index, title: title, depth: depth))
        }
        return entries
    }
}
