import NoteEngine
import PencilKit
import UIKit

/// Isolated gate data: an actual two-page PDF, typed overlay, real ink, and a
/// deterministic saved handwriting index. This tests search indexing, not OCR accuracy.
@MainActor
enum DocumentEditingTestFixture {
    static func seed(in library: LibraryStore, catalog: PackCatalog) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTestingDocumentFixture"),
              !library.contents(of: library.root).contains(where: { $0.name == "Document editing fixture" }) else { return }
        do {
            let pdfURL = FileManager.default.temporaryDirectory.appendingPathComponent("document-editing-fixture.pdf")
            let rect = CGRect(x: 0, y: 0, width: 612, height: 792)
            try UIGraphicsPDFRenderer(bounds: rect).writePDF(to: pdfURL) { context in
                for index in 0..<2 {
                    context.beginPage()
                    UIColor.white.setFill(); context.fill(rect)
                    let text = index == 0 ? "Document astronomy first page" : "Document biology second page"
                    (text as NSString).draw(at: CGPoint(x: 72, y: 72), withAttributes: [.font: UIFont.systemFont(ofSize: 24), .foregroundColor: UIColor.black])
                    UIColor.systemRed.setFill(); context.fill(CGRect(x: 72, y: 130, width: 80, height: 50))
                    UIColor.systemBlue.setFill(); context.fill(CGRect(x: 450, y: 600, width: 60, height: 80))
                }
            }
            let package = try DocumentImporter.createNote(fromPDF: pdfURL, title: "Document editing fixture", accentColor: "#4C3AD6", in: library.root, library: library, catalog: catalog)
            var manifest = try package.readManifest()
            manifest.pages[0].elements = [.text("Typed overlay stays aligned", frame: Rect(x: 72, y: 250, width: 300, height: 44))]
            let pageID = manifest.pages[1].id
            let points = (0..<12).map { index in PKStrokePoint(location: CGPoint(x: CGFloat(100 + index * 8), y: 400), timeOffset: Double(index) * 0.02,
                size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2) }
            let drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)))])
            try package.writeInk(drawing.dataRepresentation(), for: pageID)
            try package.writeRecognition(PageRecognition(inkFingerprint: NoteTextService.fingerprint(of: drawing), lines: [
                PageRecognition.Line(text: "Handwritten chemistry index", confidence: 1, box: Rect(x: 100, y: 380, width: 180, height: 30))
            ]), for: pageID)
            try package.writeManifest(manifest)
            try seedRejectedInk(in: library, drawing: drawing)
        } catch {
            assertionFailure("Unable to seed isolated document editing data: \(error)")
        }
    }

    private static func seedRejectedInk(in library: LibraryStore, drawing: PKDrawing) throws {
        let arguments = ProcessInfo.processInfo.arguments
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              arguments.contains("-uiTesting"), arguments.contains("-uiTestingCorruptInkFixture"),
              library.root.resolvingSymlinksInPath() == documents.appendingPathComponent("UITestLibrary", isDirectory: true).resolvingSymlinksInPath() else { return }
        let paper = PaperRef(template: .blankPaper)
        let manifest = NoteManifest(title: "Damaged ink fixture", kind: .note, accentColor: "#4C3AD6",
            defaultPaper: paper, pages: [PageSpec(size: .letter, paper: paper)])
        let package = try library.createNote(manifest, in: library.root)
        let prefix = Data("MBNotesInk\0".utf8)
        let valid = try InkDrawingArchive.data(for: drawing)
        guard var fields = try PropertyListSerialization.propertyList(from: valid.dropFirst(prefix.count), format: nil) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        fields["checksum"] = Data(repeating: 0, count: 32)
        let damaged = prefix + (try PropertyListSerialization.data(fromPropertyList: fields, format: .binary, options: 0))
        try package.writeInk(damaged, for: manifest.pages[0].id)
    }
}
