#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import Testing
import UIKit
@testable import NoteEngine

@MainActor
@Suite struct PageBackgroundRenderingTests {
    private func package(manifest: NoteManifest) throws -> NotePackage {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("paper-render-\(UUID().uuidString).mbnote")
        return try NotePackage.create(at: url, manifest: manifest)
    }

    /// Measure the rendered pixels, including text extents, rather than template fields.
    private func coloredBounds(_ image: UIImage, in area: CGRect,
                               matching: (UInt8, UInt8, UInt8) -> Bool) throws -> CGRect {
        let crop = area.integral
        let image = try #require(image.cgImage?.cropping(to: crop))
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(CGContext(data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var bounds = CGRect.null
        for y in 0..<height {
            for x in 0..<width {
                let index = (y * width + x) * 4
                if matching(pixels[index], pixels[index + 1], pixels[index + 2]) {
                    bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        #expect(!bounds.isNull, "expected visible marks in \(crop)")
        return bounds.offsetBy(dx: crop.minX, dy: crop.minY)
    }

    @Test func cornellThumbnailPreservesTheFullPagesHeaderAndCueColumn() throws {
        let pack = try PackRegistry.load(from: CorePackTests.packURL, builtIn: true)
        let paper = PaperRef(template: ContentRef(packID: CorePack.id, itemID: "cornell"))
        let page = PageSpec(size: .letter, paper: paper)
        var manifest = NoteManifest(title: "Notebook verification", kind: .note,
            accentColor: "#FF0000", defaultPaper: paper)
        manifest.pages = [page]
        let package = try package(manifest: manifest)
        defer { try? FileManager.default.removeItem(at: package.url) }
        let renderer = PageRenderer(package: package, manifest: manifest, catalog: PackCatalog(packs: [pack]))
        let full = renderer.image(for: page, width: 612, includeInk: false)
        let thumbnail = renderer.image(for: page, width: 240, includeInk: false)
        let scale = 240.0 / 612.0
        func scaled(_ rect: CGRect) -> CGRect { rect.applying(CGAffineTransform(scaleX: scale, y: scale)) }
        let red: (UInt8, UInt8, UInt8) -> Bool = { Int($0) > Int($1) + 20 && Int($0) > Int($2) + 20 }
        let blue: (UInt8, UInt8, UInt8) -> Bool = { Int($2) > Int($0) + 10 && Int($1) > Int($0) + 5 }
        let headerArea = CGRect(x: 220, y: 80, width: 80, height: 8)
        let fullHeader = try coloredBounds(full, in: headerArea, matching: red)
        let smallHeader = try coloredBounds(thumbnail, in: scaled(headerArea), matching: red)
        #expect(abs(fullHeader.midY - 84) <= 1)
        #expect(abs(smallHeader.midY / scale - 84) < 4, "header rule keeps its page-relative position")
        let columnArea = CGRect(x: 150, y: 180, width: 40, height: 8)
        let fullColumn = try coloredBounds(full, in: columnArea, matching: blue)
        let smallColumn = try coloredBounds(thumbnail, in: scaled(columnArea), matching: blue)
        #expect(abs(fullColumn.midX - 170) <= 1)
        #expect(abs(smallColumn.midX / scale - 170) < 4, "cue column keeps its proportion")
        let titleArea = CGRect(x: 30, y: 20, width: 420, height: 50)
        let fullTitle = try coloredBounds(full, in: titleArea, matching: red)
        let smallTitle = try coloredBounds(thumbnail, in: scaled(titleArea), matching: red)
        #expect(fullTitle.width > 150, "the reference contains the full title")
        #expect(abs(smallTitle.minX / scale - fullTitle.minX) < 6)
        #expect(abs(smallTitle.width / scale - fullTitle.width) < 6,
            "the thumbnail must scale the whole title rather than truncate it in thumbnail-sized template coordinates")
    }

    @Test func importedPDFKeepsItsPagePlacementAtFullAndThumbnailSizes() throws {
        let source = PageSource(file: "sources/geometry.pdf", pageIndex: 0)
        let page = PageSpec(size: .letter, paper: PaperRef(template: .blankPaper), source: source)
        var manifest = NoteManifest(title: "PDF placement", kind: .note,
            accentColor: "#FF0000", defaultPaper: page.paper)
        manifest.pages = [page]
        let package = try package(manifest: manifest)
        defer { try? FileManager.default.removeItem(at: package.url) }
        let sourceURL = package.url.appendingPathComponent(source.file)
        try FileManager.default.createDirectory(at: sourceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 306, height: 396)).pdfData { context in
            context.beginPage()
            UIColor.blue.setFill()
            context.cgContext.fill(CGRect(x: 85, y: 42, width: 20, height: 10))
        }
        try pdf.write(to: sourceURL)
        let renderer = PageRenderer(package: package, manifest: manifest, catalog: .empty)
        for width in [612.0, 240.0] {
            let image = renderer.image(for: page, width: width, includeInk: false)
            let scale = width / 612
            let marks = try coloredBounds(image,
                in: CGRect(x: 165 * scale, y: 80 * scale, width: 50 * scale, height: 30 * scale),
                matching: { $2 > 200 && $0 < 100 && $1 < 100 })
            #expect(abs(marks.midX / scale - 190) < 4)
            #expect(abs(marks.width / scale - 40) < 4)
        }
    }
}
#endif
