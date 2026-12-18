import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct ClipboardValidationTests {
    private func imageBytes() throws -> Data {
        try #require(UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.blue.setFill(); context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }.pngData())
    }

    @Test(arguments: ["ink", "missing", "duplicate", "version", "image", "rawEmpty", "archiveInk", "archiveMetadata", "archiveChecksum", "missingChecksum"])
    func invalidPayloadWritesNoMediaAndPreservesExistingDependencies(reason: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("clipboard-invalid-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let manifest = NoteManifest(title: "Import validation", kind: .note, accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper))
        let package = try NotePackage.create(at: root, manifest: manifest)
        let bytes = try imageBytes()
        let existing = try package.addData(bytes, into: "media", fileExtension: "png")
        let photo = PageElement(kind: .image, frame: Rect(x: 0, y: 0, width: 40, height: 40), image: "media/source.png")
        var clipboard = CanvasSelectionClipboard(version: reason == "version" ? 99 : 1,
            ink: reason == "ink" ? Data("damaged ink".utf8) : try InkDrawingArchive.data(for: PKDrawing()),
            elements: [photo], images: ["media/source.png": bytes], embedded: EmbeddedResources())
        if reason == "rawEmpty" { clipboard.ink = PKDrawing().dataRepresentation() }
        if reason.hasPrefix("archive") || reason == "missingChecksum" {
            let signature = Data("MBNotesInk\0".utf8)
            var payload = try #require(PropertyListSerialization.propertyList(
                from: clipboard.ink.dropFirst(signature.count), format: nil) as? [String: Any])
            switch reason {
            case "archiveInk": payload["drawing"] = Data("damaged ink".utf8)
            case "archiveMetadata": payload["strokeCount"] = 1
            case "archiveChecksum": payload["checksum"] = Data(repeating: 0, count: 32)
            default: payload.removeValue(forKey: "checksum")
            }
            clipboard.ink = signature + (try PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0))
        }
        if reason == "missing" {
            clipboard.elements.append(PageElement(kind: .image, frame: Rect(x: 60, y: 0, width: 40, height: 40), image: "media/missing.png"))
        }
        if reason == "duplicate" { clipboard.elements.append(photo) }
        if reason == "image" { clipboard.images["media/source.png"] = Data("not an image".utf8) }
        #expect(throws: CanvasSelectionClipboard.ClipboardError.self) { try clipboard.importing(into: package) }
        let files = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("media"), includingPropertiesForKeys: nil)
        #expect(files.count == 1, "No candidate dependencies should be created before all content validates")
        let existingURL = try #require(package.fileURL(existing))
        #expect(try Data(contentsOf: existingURL) == bytes)
    }

    @Test func rejectedSelectionCleansOnlyItsOwnImportedFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("clipboard-reject-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let package = try NotePackage.create(at: root, manifest: NoteManifest(title: "Rejected", kind: .note,
            accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper)))
        let bytes = try imageBytes()
        let existing = try package.addData(bytes, into: "media", fileExtension: "png")
        let photo = PageElement(kind: .image, frame: Rect(x: 0, y: 0, width: 40, height: 40), image: "media/source.png")
        let clipboard = CanvasSelectionClipboard(version: 1, ink: try InkDrawingArchive.data(for: PKDrawing()), elements: [photo],
            images: ["media/source.png": bytes, "media/unselected.png": bytes], embedded: EmbeddedResources())
        let imported = try clipboard.importing(into: package)
        #expect(imported.drawing.strokes.isEmpty, "A genuine empty integrity archive remains valid beside selected images")
        #expect(imported.mediaPaths.count == 1, "Unreferenced image bytes must never create destination files")
        let newPath = try #require(imported.elements[0].image)
        let newURL = try #require(package.fileURL(newPath))
        #expect(try Data(contentsOf: newURL) == bytes)
        imported.discardDependencies(in: package)
        #expect(!FileManager.default.fileExists(atPath: newURL.path))
        let existingURL = try #require(package.fileURL(existing))
        #expect(try Data(contentsOf: existingURL) == bytes)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("media").path).count == 1)
    }
}
