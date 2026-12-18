#if canImport(UIKit) && canImport(PDFKit)
import Foundation
import PDFKit

/// Native PDF destinations preserve the note's three-level outline in other readers.
enum PDFNavigationExporter {
    static func writeOutline(pages: [PageSpec], at url: URL) throws {
        guard pages.contains(where: { !($0.navigation.outlineTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return }
        guard let document = PDFDocument(url: url) else { throw CocoaError(.fileReadCorruptFile) }
        let root = PDFOutline()
        var parents = [root]
        for (index, spec) in pages.enumerated() {
            let title = (spec.navigation.outlineTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, let page = document.page(at: index) else { continue }
            let depth = min(max(0, spec.navigation.outlineDepth), min(2, parents.count - 1))
            parents = Array(parents.prefix(depth + 1))
            let item = PDFOutline()
            item.label = title
            item.destination = PDFDestination(page: page, at: CGPoint(x: page.bounds(for: .mediaBox).minX, y: page.bounds(for: .mediaBox).maxY))
            let parent = parents[depth]
            parent.insertChild(item, at: parent.numberOfChildren)
            parents.append(item)
        }
        document.outlineRoot = root
        guard document.write(to: url) else { throw CocoaError(.fileWriteUnknown) }
    }
}
#endif
