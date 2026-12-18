#if canImport(UIKit) && canImport(PDFKit) && canImport(PencilKit)
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import NoteEngine

@MainActor @Suite struct PDFEditingExportTests {
    @Test func actualPDFKeepsNestedOutlineDestinationsAndOpaqueTapeAboveInk() throws {
        let paper = PaperRef(template: .blankPaper)
        let pages = (0..<3).map { index in
            PageSpec(size: PageSize(width: 200, height: 200), paper: paper,
                elements: index == 0 ? [PageElement(kind: .tape, frame: Rect(x: 40, y: 40, width: 120, height: 40), tape: TapeContent(color: "#F76CA0"))] : [],
                navigation: PageNavigation(outlineTitle: ["Chapter", "Section", "Detail"][index], outlineDepth: index))
        }
        var manifest = NoteManifest(title: "PDF editing \(UUID().uuidString)", kind: .note, accentColor: "#F76CA0", defaultPaper: paper)
        manifest.pages = pages
        let packageURL = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-editing-\(UUID().uuidString).mbnote")
        let package = try NotePackage.create(at: packageURL, manifest: manifest)
        defer { try? FileManager.default.removeItem(at: packageURL) }
        let points = [CGPoint(x: 50, y: 60), CGPoint(x: 150, y: 60)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 12, height: 12), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let ink = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))])
        let renderer = PageRenderer(package: package, manifest: manifest, catalog: .empty)
        let pdfURL = try PDFExporter(renderer: renderer).export(inkOverrides: [pages[0].id: ink])
        defer { try? FileManager.default.removeItem(at: pdfURL) }
        let pdf = try #require(PDFDocument(url: pdfURL))
        #expect(pdf.pageCount == 3)
        var item = try #require(pdf.outlineRoot?.child(at: 0))
        for index in 0..<3 {
            #expect(item.label == ["Chapter", "Section", "Detail"][index])
            let destination = try #require(item.destination?.page)
            #expect(pdf.index(for: destination) == index)
            if index < 2 { item = try #require(item.child(at: 0)) }
        }
        let image = try #require(pdf.page(at: 0)).thumbnail(of: CGSize(width: 200, height: 200), for: .mediaBox)
        let source = try #require(image.cgImage)
        let sample = try #require(source.cropping(to: CGRect(x: source.width / 2, y: source.height * 3 / 10, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try #require(CGContext(data: storage.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        #expect(abs(Int(bytes[0]) - 247) < 8 && abs(Int(bytes[1]) - 108) < 8 && abs(Int(bytes[2]) - 160) < 8,
                "Exported study tape must cover the actual black ink")
    }
}
#endif
