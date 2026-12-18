#if canImport(UIKit) && canImport(PencilKit)
import Foundation
import PencilKit
import Testing
import UIKit
@testable import NoteEngine

@MainActor
@Suite struct ShapeTapeRenderingTests {
    @Test func tapeMasksRealInkAndRevealKeepsOriginalInk() throws {
        let point = PKStrokePoint(location: CGPoint(x: 70, y: 70), timeOffset: 0, size: CGSize(width: 12, height: 12),
            opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        let end = PKStrokePoint(location: CGPoint(x: 150, y: 70), timeOffset: 0.1, size: CGSize(width: 12, height: 12),
            opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        let ink = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: [point, end], creationDate: Date()))])
        var page = PageSpec(size: PageSize(width: 200, height: 200), paper: PaperRef(template: .blankPaper),
            elements: [PageElement(kind: .tape, frame: Rect(x: 50, y: 50, width: 120, height: 40), tape: TapeContent(color: "#FF000000"))])
        var manifest = NoteManifest(title: "Tape", kind: .note, accentColor: "#F76CA0", defaultPaper: page.paper)
        manifest.pages = [page]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("tape-render-\(UUID().uuidString).mbnote")
        let package = try NotePackage.create(at: url, manifest: manifest)
        defer { try? FileManager.default.removeItem(at: url) }
        let renderer = PageRenderer(package: package, manifest: manifest, catalog: .empty)
        let covered = try pixel(renderer.image(for: page, width: 200, ink: ink), at: CGPoint(x: 110, y: 70))
        #expect(covered.0 > 245 && covered.1 < 10 && covered.2 < 10, "tape remains opaque even if its color carries zero alpha")
        page.elements[0].tape?.isRevealed = true
        let revealed = try pixel(renderer.image(for: page, width: 200, ink: ink), at: CGPoint(x: 110, y: 70))
        #expect(revealed.0 < 50 && revealed.1 < 50 && revealed.2 < 50, "revealing restores the original ink")
        #expect(ink.strokes.count == 1)
    }

    @Test func vectorFillRendersAtFullAndThumbnailSizes() throws {
        let shape = ShapeContent(type: .rectangle, strokeColor: "#000000", fillColor: "#F76CA0", lineWidth: 3)
        for scale in [1.0, 0.4] {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 200 * scale, height: 100 * scale)).image { c in
                ShapeRenderer.draw(shape, in: c.cgContext, rect: CGRect(x: 20 * scale, y: 10 * scale, width: 160 * scale, height: 80 * scale), scale: scale)
            }
            let fill = try pixel(image, at: CGPoint(x: 100 * scale, y: 50 * scale))
            #expect(abs(Int(fill.0) - 247) < 3 && abs(Int(fill.1) - 108) < 3 && abs(Int(fill.2) - 160) < 3)
        }
    }

    private func pixel(_ image: UIImage, at point: CGPoint) throws -> (UInt8, UInt8, UInt8) {
        let cg = try #require(image.cgImage)
        let x = Int(point.x * image.scale), y = Int(point.y * image.scale)
        let crop = try #require(cg.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try #require(CGContext(data: storage.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return (bytes[0], bytes[1], bytes[2])
    }
}
#endif
