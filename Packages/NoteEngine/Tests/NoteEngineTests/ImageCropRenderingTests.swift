#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import Testing
import UIKit
@testable import NoteEngine

@MainActor
@Suite struct ImageCropRenderingTests {
    @Test func pageCropRendersTheChosenSourceRegionAndPreservesOriginalBytes() throws {
        let image = fixture()
        let original = try #require(image.pngData())
        let paper = PaperRef(template: .blankPaper)
        var manifest = NoteManifest(title: "Crop", kind: .note, accentColor: "#F76CA0", defaultPaper: paper)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("crop-render-\(UUID().uuidString).mbnote")
        let package = try NotePackage.create(at: url, manifest: manifest)
        defer { try? FileManager.default.removeItem(at: url) }
        let path = try package.addData(original, into: "media", fileExtension: "png")
        let element = PageElement(kind: .image, frame: Rect(x: 10, y: 10, width: 80, height: 80), image: path,
            imageCrop: ImageCropContent(rect: Rect(x: 0, y: 0, width: 0.5, height: 0.5)))
        let page = PageSpec(size: PageSize(width: 100, height: 100), paper: paper, elements: [element])
        manifest.pages = [page]
        try package.writeManifest(manifest)
        let renderer = PageRenderer(package: package, manifest: manifest, catalog: .empty)
        for width in [100.0, 40.0] {
            let rendered = renderer.image(for: page, width: width, includeInk: false)
            let chosen = try pixel(rendered, at: CGPoint(x: width * 0.75, y: width * 0.75))
            #expect(chosen[0] > 245 && chosen[1] < 10 && chosen[2] < 10,
                    "the cropped red quadrant fills the output at either scale")
        }
        let originalURL = try #require(package.fileURL(path))
        let storedBytes = try Data(contentsOf: originalURL)
        #expect(storedBytes == original)
        let source = try pixel(image, at: CGPoint(x: 75, y: 75))
        #expect(source[0] > 245 && source[1] > 245 && source[2] < 10, "original yellow quadrant is intact")
    }

    @Test func freehandMaskKeepsOnlyTheDrawnPolygon() throws {
        let crop = ImageCropContent(polygon: [ImageCropPoint(x: 0, y: 0), ImageCropPoint(x: 1, y: 0), ImageCropPoint(x: 0, y: 1)])
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100), format: format).image { c in
            UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            ImageCropRenderer.draw(fixture(), crop: crop, in: c.cgContext, rect: CGRect(x: 0, y: 0, width: 100, height: 100))
        }
        let kept = try pixel(image, at: CGPoint(x: 20, y: 20))
        #expect(kept[0] > 245 && kept[1] < 10 && kept[2] < 10)
        let masked = try pixel(image, at: CGPoint(x: 80, y: 80))
        #expect(masked[0] > 245 && masked[1] > 245 && masked[2] > 245, "outside the triangle stays unpainted")
    }

    private func fixture() -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100), format: format).image { c in
            UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 50, height: 50))
            UIColor.green.setFill(); c.fill(CGRect(x: 50, y: 0, width: 50, height: 50))
            UIColor.blue.setFill(); c.fill(CGRect(x: 0, y: 50, width: 50, height: 50))
            UIColor.yellow.setFill(); c.fill(CGRect(x: 50, y: 50, width: 50, height: 50))
        }
    }

    private func pixel(_ image: UIImage, at point: CGPoint) throws -> [UInt8] {
        let cg = try #require(image.cgImage)
        let crop = try #require(cg.cropping(to: CGRect(x: point.x * image.scale, y: point.y * image.scale, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try #require(CGContext(data: storage.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes
    }
}
#endif
