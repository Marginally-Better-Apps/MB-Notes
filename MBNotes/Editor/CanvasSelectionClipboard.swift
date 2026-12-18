import NoteEngine
import PencilKit
import UIKit

/// Internal vector clipboard. Package-relative images become bytes before the source can change.
struct CanvasSelectionClipboard: Codable {
    static let type = "com.marginallybetter.notes.canvas-selection"
    let version: Int
    var ink: Data
    var elements: [PageElement]
    var images: [String: Data]
    var embedded: EmbeddedResources
    private static let maximumBytes = 64 * 1024 * 1024

    @MainActor static var available: Bool { UIPasteboard.general.contains(pasteboardTypes: [type]) }

    @MainActor static func read() throws -> Self? {
        guard let data = UIPasteboard.general.data(forPasteboardType: type) else { return nil }
        guard data.count <= 64 * 1024 * 1024 else { throw ClipboardError.tooLarge }
        let value = try NoteJSON.decoder.decode(Self.self, from: data)
        guard value.version == 1 else { throw ClipboardError.unsupported }
        return value
    }

    @MainActor static func capture(_ snapshot: CanvasEditingSnapshot, strokeIndices: Set<Int>, elementIDs: Set<UUID>,
                                  package: NotePackage, manifest: NoteManifest, catalog: PackCatalog) throws -> Self {
        var elements = snapshot.elements.filter { elementIDs.contains($0.id) }
        var images: [String: Data] = [:]
        var embedded = EmbeddedResources()
        for i in elements.indices {
            let element = elements[i]
            if let path = element.image {
                guard let url = package.fileURL(path) else { throw ClipboardError.missingImage }
                do {
                    guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= maximumBytes else { throw ClipboardError.tooLarge }
                    images[path] = try Data(contentsOf: url)
                } catch let error as ClipboardError { throw error }
                catch { throw ClipboardError.missingImage }
            }
            if let ref = element.sticker, let definition = catalog.resolveSticker(ref, embedded: manifest.embedded) {
                if definition.layers?.contains(where: { $0.src != nil }) == true || definition.image != nil {
                    // Freeze the complete asset-backed sticker, including its composited layers.
                    // Vector-only stickers retain their editable pack definition instead.
                    guard element.frame.width > 0, element.frame.height > 0 else { throw ClipboardError.missingImage }
                    let scale = min(min(2048, max(512, element.frame.width * 3)) / element.frame.width, 4096 / element.frame.height)
                    let width = element.frame.width * scale, height = element.frame.height * scale
                    let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = false
                    let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
                        var local = element; local.rotation = 0
                        local.frame = Rect(x: 0, y: 0, width: element.frame.width, height: element.frame.height)
                        let page = PageSpec(size: PageSize(width: element.frame.width, height: element.frame.height),
                                            paper: PaperRef(template: .blankPaper), elements: [local])
                        PageRenderer(package: package, manifest: manifest, catalog: catalog)
                            .drawElements(page, in: context.cgContext, rect: CGRect(x: 0, y: 0, width: width, height: height))
                    }
                    guard let data = image.pngData() else { throw ClipboardError.missingImage }
                    let path = "clipboard/\(UUID().uuidString).png"
                    images[path] = data
                    elements[i].kind = .image; elements[i].image = path; elements[i].sticker = nil
                } else {
                    embedded.stickers[ref.rawValue] = definition
                }
            }
        }
        let selected = PKDrawing(strokes: snapshot.drawing.strokes.enumerated().compactMap { strokeIndices.contains($0.offset) ? $0.element : nil })
        let captured = Self(version: 1, ink: try InkDrawingArchive.data(for: selected), elements: elements, images: images, embedded: embedded)
        _ = try captured.validatedDrawing()
        return captured
    }

    @MainActor func write() throws {
        let data = try NoteJSON.encoder.encode(self)
        guard data.count <= 64 * 1024 * 1024 else { throw ClipboardError.tooLarge }
        var item: [String: Any] = [Self.type: data]
        if let preview = SavedElementPreview.image(for: self, maxSize: CGSize(width: 1024, height: 1024))?.pngData() {
            item["public.png"] = preview
        }
        UIPasteboard.general.setItems([item])
    }

    /// Validate every dependency before writing any destination files.
    func validatedDrawing() throws -> PKDrawing {
        guard version == 1 else { throw ClipboardError.unsupported }
        guard elements.count <= 4096, images.count <= 4096, ink.count <= Self.maximumBytes else { throw ClipboardError.tooLarge }
        guard Set(elements.map(\.id)).count == elements.count else { throw ClipboardError.invalidContent }
        var byteCount = ink.count
        for data in images.values {
            guard data.count <= Self.maximumBytes - byteCount else { throw ClipboardError.tooLarge }
            byteCount += data.count
        }
        let drawing: PKDrawing
        do { drawing = try InkDrawingArchive.drawing(from: ink, requiringIntegrity: true) }
        catch { throw ClipboardError.invalidContent }
        guard !drawing.strokes.isEmpty || !elements.isEmpty else { throw ClipboardError.emptySelection }
        guard drawing.strokes.count <= 100_000 else { throw ClipboardError.tooLarge }
        for element in elements {
            let frame = element.frame
            guard frame.x.isFinite, frame.y.isFinite, frame.width.isFinite, frame.height.isFinite,
                  frame.width > 0, frame.height > 0, element.rotation.isFinite else { throw ClipboardError.invalidContent }
            guard element.image == nil || element.kind == .image else { throw ClipboardError.invalidContent }
            switch element.kind {
            case .image:
                guard let path = element.image, let bytes = images[path], let image = UIImage(data: bytes),
                      image.size.width.isFinite, image.size.height.isFinite, image.size.width > 0, image.size.height > 0 else {
                    throw ClipboardError.missingImage
                }
            case .text: guard element.text != nil else { throw ClipboardError.invalidContent }
            case .shape: guard element.shape != nil else { throw ClipboardError.invalidContent }
            case .tape: guard element.tape != nil else { throw ClipboardError.invalidContent }
            case .sticker:
                guard let ref = element.sticker, let definition = embedded.stickers[ref.rawValue],
                      definition.image == nil, definition.layers?.contains(where: { $0.src != nil }) != true else {
                    throw ClipboardError.invalidContent
                }
            }
        }
        return drawing
    }

    struct ImportedSelection {
        let drawing: PKDrawing
        let elements: [PageElement]
        let embedded: EmbeddedResources
        let mediaPaths: [String]

        /// Call only when the destination model rejected this unpublished selection.
        func discardDependencies(in package: NotePackage) {
            for path in mediaPaths {
                if let url = package.fileURL(path) { try? FileManager.default.removeItem(at: url) }
            }
        }
    }

    /// Imports dependencies before publishing content. Imported paths are unique to the destination.
    func importing(into package: NotePackage) throws -> ImportedSelection {
        let original = try validatedDrawing()
        var paths: [String: String] = [:]
        var completed = false
        defer {
            if !completed {
                for path in paths.values { if let url = package.fileURL(path) { try? FileManager.default.removeItem(at: url) } }
            }
        }
        let referencedImages = Set(elements.compactMap { $0.kind == .image ? $0.image : nil })
        for old in referencedImages.sorted() {
            let data = images[old]!
            let proposed = URL(fileURLWithPath: old).pathExtension
            let fileExtension = !proposed.isEmpty && proposed.count <= 10 && proposed.allSatisfy({ $0.isLetter || $0.isNumber }) ? proposed : "bin"
            paths[old] = try package.addData(data, into: "media", fileExtension: fileExtension)
        }
        var elements = elements
        var newEmbedded = EmbeddedResources()
        var references: [String: ContentRef] = [:]
        for (old, definition) in embedded.stickers {
            let reference = ContentRef(packID: "com.marginallybetter.clipboard", itemID: UUID().uuidString)
            var copy = definition; copy.id = reference.itemID
            newEmbedded.stickers[reference.rawValue] = copy; references[old] = reference
        }
        let ids = Dictionary(uniqueKeysWithValues: elements.map { ($0.id, UUID()) })
        for i in elements.indices {
            elements[i].id = ids[elements[i].id]!
            elements[i].isLocked = false
            if let old = elements[i].sticker, let reference = references[old.rawValue] { elements[i].sticker = reference }
            if let old = elements[i].image {
                guard let new = paths[old] else { throw ClipboardError.missingImage }
                elements[i].image = new
            }
            if var shape = elements[i].shape {
                shape.isLocked = false
                func remap(_ attachment: ShapeAttachment?) -> ShapeAttachment? {
                    guard var attachment, let id = ids[attachment.elementID] else { return nil }
                    attachment.elementID = id
                    return attachment
                }
                shape.startAttachment = remap(shape.startAttachment); shape.endAttachment = remap(shape.endAttachment)
                elements[i].shape = shape
            }
        }
        let duplicated = InkEditing.duplicating(original, indices: Set(original.strokes.indices), offset: .zero)
        completed = true
        return ImportedSelection(drawing: PKDrawing(strokes: Array(duplicated.strokes.dropFirst(original.strokes.count))),
                                 elements: elements, embedded: newEmbedded, mediaPaths: Array(paths.values))
    }

    enum ClipboardError: LocalizedError {
        case tooLarge, unsupported, missingImage, invalidContent, emptySelection
        var errorDescription: String? {
            switch self {
            case .tooLarge: "The selected content is too large to copy. Select a smaller area."
            case .unsupported: "This copied selection needs a newer version of MB Notes."
            case .missingImage: "An image in the selection could not be read."
            case .invalidContent: "This selection contains damaged content and could not be opened."
            case .emptySelection: "Select some ink or objects before saving an element."
            }
        }
    }
}
