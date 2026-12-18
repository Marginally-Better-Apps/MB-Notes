import PDFKit

/// Text embedded in imported PDFs, shared by library search and the open note's context.
enum SourceText {
    private static let cache = NSCache<NSURL, PDFDocument>()

    static func text(of url: URL, page: Int) -> String? {
        let document = cache.object(forKey: url as NSURL) ?? PDFDocument(url: url)
        guard let document else { return nil }
        cache.setObject(document, forKey: url as NSURL)
        return document.page(at: page)?.string
    }
}
