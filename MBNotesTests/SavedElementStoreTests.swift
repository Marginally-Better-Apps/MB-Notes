import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor
@Suite struct SavedElementStoreTests {
    @Test func savedSelectionAndImageDependenciesSurviveStoreRecreation() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("saved-elements-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let bytes = try #require(UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { c in
            UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }.pngData())
        let image = PageElement(kind: .image, frame: Rect(x: 10, y: 20, width: 80, height: 80), image: "media/original.png")
        let clipboard = CanvasSelectionClipboard(version: 1, ink: try InkDrawingArchive.data(for: PKDrawing()),
            elements: [image], images: ["media/original.png": bytes], embedded: EmbeddedResources())
        let first = SavedElementStore(directory: directory)
        let record = try first.save(name: "  Four-color image  ", clipboard: clipboard)
        let reopened = SavedElementStore(directory: directory)
        let saved = try #require(reopened.records.first)
        #expect(saved.id == record.id)
        #expect(saved.name == "Four-color image")
        let loaded = try reopened.load(id: saved.id)
        #expect(loaded.clipboard.elements == [image])
        #expect(loaded.clipboard.images["media/original.png"] == bytes)
        #expect(reopened.preview(for: saved.id) != nil)
        let destinationURL = directory.appendingPathComponent("destination.mbnote")
        let manifest = NoteManifest(title: "Destination", kind: .note, accentColor: "#F76CA0", defaultPaper: PaperRef(template: .blankPaper))
        let package = try NotePackage.create(at: destinationURL, manifest: manifest)
        let imported = try loaded.clipboard.importing(into: package)
        let copiedPath = try #require(imported.elements.first?.image)
        #expect(copiedPath != "media/original.png")
        let copiedURL = try #require(package.fileURL(copiedPath))
        let copiedBytes = try Data(contentsOf: copiedURL)
        #expect(copiedBytes == bytes)
        #expect(imported.elements.first?.id != image.id)
    }

    @Test func renameAndDeleteUseTheSamePersistentRecord() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("element-rename-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let shape = PageElement(kind: .shape, frame: Rect(x: 0, y: 0, width: 100, height: 60), shape: ShapeContent(label: "Saved"))
        let clipboard = CanvasSelectionClipboard(version: 1, ink: try InkDrawingArchive.data(for: PKDrawing()), elements: [shape], images: [:], embedded: EmbeddedResources())
        let store = SavedElementStore(directory: directory)
        let record = try store.save(name: "Original", clipboard: clipboard)
        try store.rename(id: record.id, name: "Renamed")
        let reopened = SavedElementStore(directory: directory)
        let renamed = try #require(reopened.records.first)
        #expect(renamed.id == record.id)
        #expect(renamed.name == "Renamed")
        #expect(try reopened.load(id: renamed.id).clipboard.elements == [shape])
        try store.delete(id: record.id)
        #expect(SavedElementStore(directory: directory).records.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent(record.id.uuidString + ".png").path))
    }

    @Test func blankNamesFailWithoutCreatingARecord() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("element-name-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SavedElementStore(directory: directory)
        let clipboard = CanvasSelectionClipboard(version: 1, ink: try InkDrawingArchive.data(for: PKDrawing()), elements: [], images: [:], embedded: EmbeddedResources())
        #expect(throws: SavedElementStore.StoreError.self) { try store.save(name: "  \n ", clipboard: clipboard) }
        #expect(store.records.isEmpty)
    }

    @Test func damagedRecordIsRetainedWithoutBlockingHealthyImageElements() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("element-recovery-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let imageData = try #require(UIGraphicsImageRenderer(size: CGSize(width: 12, height: 12)).image { context in
            UIColor.green.setFill(); context.fill(CGRect(x: 0, y: 0, width: 12, height: 12))
        }.pngData())
        let photo = PageElement(kind: .image, frame: Rect(x: 0, y: 0, width: 40, height: 40), image: "media/healthy.png")
        let clipboard = CanvasSelectionClipboard(version: 1, ink: try InkDrawingArchive.data(for: PKDrawing()), elements: [photo],
            images: ["media/healthy.png": imageData], embedded: EmbeddedResources())
        let store = SavedElementStore(directory: directory)
        let healthy = try store.save(name: "Healthy image", clipboard: clipboard)
        let damagedBytes = Data("{\"incomplete\": true".utf8)
        let damaged = directory.appendingPathComponent(UUID().uuidString + ".json")
        try damagedBytes.write(to: damaged)
        let reopened = SavedElementStore(directory: directory)
        #expect(reopened.records.map(\.id) == [healthy.id])
        #expect(try reopened.load(id: healthy.id).clipboard.images["media/healthy.png"] == imageData)
        #expect(reopened.preview(for: healthy.id) != nil)
        #expect(reopened.errorMessage?.contains("1 saved element") == true)
        #expect(!FileManager.default.fileExists(atPath: damaged.path))
        let retained = try FileManager.default.contentsOfDirectory(at: directory.appendingPathComponent("Damaged"), includingPropertiesForKeys: nil)
        #expect(retained.count == 1)
        #expect(try Data(contentsOf: retained[0]) == damagedBytes)
        reopened.refresh()
        #expect(reopened.records.map(\.id) == [healthy.id])
        #expect(reopened.errorMessage != nil, "Recovery warning persists while the original damaged data is retained")
        try reopened.rename(id: healthy.id, name: "Still usable")
        #expect(reopened.records[0].name == "Still usable")
        #expect(try reopened.load(id: healthy.id).clipboard.images["media/healthy.png"] == imageData)
    }

    @Test func listUsesRegenerableMetadataWhileSelectedBodyIsValidatedAndRetainedOnFailure() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("element-metadata-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let shape = PageElement(kind: .shape, frame: Rect(x: 0, y: 0, width: 60, height: 40), shape: ShapeContent())
        let clipboard = CanvasSelectionClipboard(version: 1, ink: try InkDrawingArchive.data(for: PKDrawing()),
            elements: [shape], images: [:], embedded: EmbeddedResources())
        let store = SavedElementStore(directory: directory)
        let saved = try store.save(name: "Cached shape", clipboard: clipboard)
        let source = directory.appendingPathComponent(saved.id.uuidString + ".json")
        let cached = directory.appendingPathComponent(".metadata/" + saved.id.uuidString + ".json")
        #expect(FileManager.default.fileExists(atPath: cached.path))
        let metadataBytes = try Data(contentsOf: cached)
        let metadataFileID = try #require(try FileManager.default.attributesOfItem(atPath: cached.path)[.systemFileNumber] as? NSNumber)
        for _ in 0..<3 {
            store.refresh()
            let unchangedFileID = try #require(try FileManager.default.attributesOfItem(atPath: cached.path)[.systemFileNumber] as? NSNumber)
            #expect(unchangedFileID == metadataFileID, "cached list refresh does not replace the metadata file")
        }
        #expect(try Data(contentsOf: cached) == metadataBytes,
                "unchanged records use the metadata cache without rewriting it")
        try FileManager.default.removeItem(at: cached)
        store.refresh()
        #expect(store.records.map(\.id) == [saved.id])
        #expect(FileManager.default.fileExists(atPath: cached.path), "legacy records rebuild missing metadata")
        var damaged = saved
        damaged.name = "Damaged selected shape"
        var invalidClipboard = damaged.clipboard
        invalidClipboard.ink = Data([0, 1, 2])
        damaged = SavedElementRecord(id: damaged.id, name: damaged.name, createdAt: damaged.createdAt,
            modifiedAt: damaged.modifiedAt, clipboard: invalidClipboard)
        let damagedBytes = try NoteJSON.encoder.encode(damaged)
        try damagedBytes.write(to: source, options: .atomic)
        store.refresh()
        #expect(store.records.first?.name == damaged.name, "changed source invalidates stale metadata")
        #expect(FileManager.default.fileExists(atPath: source.path), "list browsing defers body validation")
        #expect(throws: (any Error).self) { try store.load(id: saved.id) }
        #expect(store.records.isEmpty)
        #expect(store.errorMessage?.contains("1 saved element") == true)
        let retained = try FileManager.default.contentsOfDirectory(at: directory.appendingPathComponent("Damaged"), includingPropertiesForKeys: nil)
        #expect(retained.count == 1)
        #expect(try Data(contentsOf: retained[0]) == damagedBytes)
    }

    @Test func temporarilyUnavailableFileStaysInPlaceAndLoadsAfterFilesystemRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("element-read-retry-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let shape = PageElement(kind: .shape, frame: Rect(x: 0, y: 0, width: 60, height: 40), shape: ShapeContent(label: "Recoverable"))
        let clipboard = CanvasSelectionClipboard(version: 1, ink: try InkDrawingArchive.data(for: PKDrawing()),
            elements: [shape], images: [:], embedded: EmbeddedResources())
        let store = SavedElementStore(directory: directory)
        let saved = try store.save(name: "Temporarily unavailable", clipboard: clipboard)
        let healthy = try store.save(name: "Still available", clipboard: clipboard)
        let source = directory.appendingPathComponent(saved.id.uuidString + ".json")
        let backup = directory.appendingPathComponent(".original.json")
        let target = directory.appendingPathComponent(".unavailable/payload.json")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let originalBytes = try Data(contentsOf: source)
        try FileManager.default.moveItem(at: source, to: backup)
        // A dangling filesystem link produces a real read failure. Once its target
        // returns, the same source path becomes readable without a store-specific hook.
        try FileManager.default.createSymbolicLink(at: source, withDestinationURL: target)
        #expect(throws: (any Error).self) { try store.load(id: saved.id) }
        #expect(store.errorMessage != nil)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: source.path) == target.path)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("Damaged").path))
        store.refresh()
        #expect(Set(store.records.map(\.id)) == [saved.id, healthy.id])
        #expect(store.errorMessage != nil)
        #expect(try store.load(id: healthy.id).clipboard.elements == [shape])
        try FileManager.default.moveItem(at: backup, to: target)
        store.refresh()
        #expect(store.errorMessage == nil)
        #expect(Set(store.records.map(\.id)) == [saved.id, healthy.id])
        #expect(try store.load(id: saved.id).clipboard.elements == [shape])
        #expect(try Data(contentsOf: source) == originalBytes)
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("Damaged").path))
    }
}
