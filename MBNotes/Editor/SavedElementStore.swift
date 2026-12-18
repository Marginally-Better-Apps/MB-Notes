import Foundation
import NoteEngine
import Observation
import UIKit

struct SavedElementRecord: Codable, Identifiable {
    let id: UUID
    var name: String
    let createdAt: Date
    var modifiedAt: Date
    let clipboard: CanvasSelectionClipboard

    var summary: SavedElementSummary {
        SavedElementSummary(id: id, name: name, createdAt: createdAt, modifiedAt: modifiedAt)
    }
}

/// List rows never retain ink or image payloads.
struct SavedElementSummary: Codable, Identifiable {
    let id: UUID
    let name: String
    let createdAt: Date
    let modifiedAt: Date
}

private struct SavedElementMetadata: Codable {
    let summary: SavedElementSummary
    let sourceSize: Int
    let sourceModifiedAt: TimeInterval
}

/// Saved content includes its image dependencies so source-note deletion is harmless.
@MainActor
@Observable
final class SavedElementStore {
    static let shared = SavedElementStore()
    private(set) var records: [SavedElementSummary] = []
    var errorMessage: String?
    let directory: URL

    init(directory: URL? = nil) {
        let arguments = ProcessInfo.processInfo.arguments
        let testing = Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES"
            && (arguments.contains("-uiTesting") || arguments.contains("uiTesting"))
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.directory = directory ?? documents.appendingPathComponent(testing ? "UITestElements" : "Elements", isDirectory: true)
        if directory == nil, testing, !arguments.contains("-uiTestingKeepLibrary"), !arguments.contains("uiTestingKeepLibrary") {
            try? FileManager.default.removeItem(at: self.directory)
        }
        refresh()
    }

    func refresh() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let files = try FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles])
            var loaded: [SavedElementSummary] = []
            var skipped = 0
            var readFailure: Error?
            for file in files where file.pathExtension == "json" {
                do {
                    let record = try summary(at: file)
                    loaded.append(record)
                } catch {
                    if shouldQuarantine(error) {
                        if !quarantine(file) { skipped += 1 }
                    } else {
                        if readFailure == nil { readFailure = error }
                        // Retain an existing row while its storage is temporarily
                        // unreadable. Retry can reload it without moving the source.
                        if let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                           let previous = records.first(where: { $0.id == id }) { loaded.append(previous) }
                    }
                }
            }
            records = loaded.sorted { $0.modifiedAt > $1.modifiedAt }
            let retained = (try? FileManager.default.contentsOfDirectory(at: damagedDirectory, includingPropertiesForKeys: nil))?.count ?? 0
            var messages: [String] = []
            if retained + skipped > 0 {
                messages.append("\(retained + skipped) saved element(s) could not be opened. Other saved elements are available. Damaged records are retained for recovery.")
            }
            if let readFailure { messages.append(readFailure.localizedDescription) }
            errorMessage = messages.isEmpty ? nil : messages.joined(separator: "\n")
        } catch { errorMessage = error.localizedDescription }
    }

    /// Validate selected source content before inserting it or rewriting its name.
    func load(id: UUID) throws -> SavedElementRecord {
        let source = file(id)
        do {
            _ = try sourceAttributes(source)
            let record = try NoteJSON.decoder.decode(SavedElementRecord.self, from: Data(contentsOf: source))
            guard record.id == id, !record.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw StoreError.missing }
            _ = try record.clipboard.validatedDrawing()
            return record
        } catch {
            if shouldQuarantine(error) {
                _ = quarantine(source)
                refresh()
            } else { errorMessage = error.localizedDescription }
            throw error
        }
    }

    @discardableResult
    func save(name: String, clipboard: CanvasSelectionClipboard) throws -> SavedElementRecord {
        let name = try validName(name)
        _ = try clipboard.validatedDrawing()
        let now = Date()
        let record = SavedElementRecord(id: UUID(), name: name, createdAt: now, modifiedAt: now, clipboard: clipboard)
        let data = try NoteJSON.encoder.encode(record)
        guard data.count <= 64 * 1024 * 1024 else { throw CanvasSelectionClipboard.ClipboardError.tooLarge }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: file(record.id), options: .atomic)
        cacheSummary(record.summary)
        if let preview = SavedElementPreview.image(for: clipboard), let png = preview.pngData() {
            try? png.write(to: previewFile(record.id), options: .atomic)
        }
        refresh()
        return record
    }

    func rename(id: UUID, name: String) throws {
        guard records.contains(where: { $0.id == id }) else { throw StoreError.missing }
        var record = try load(id: id)
        record.name = try validName(name)
        record.modifiedAt = Date()
        try NoteJSON.encoder.encode(record).write(to: file(id), options: .atomic)
        cacheSummary(record.summary)
        refresh()
    }

    func delete(id: UUID) throws {
        try FileManager.default.removeItem(at: file(id))
        try? FileManager.default.removeItem(at: previewFile(id))
        try? FileManager.default.removeItem(at: metadataFile(id))
        refresh()
    }

    func preview(for id: UUID) -> UIImage? { UIImage(contentsOfFile: previewFile(id).path) }
    private func file(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".json") }
    private func previewFile(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".png") }
    private func metadataFile(_ id: UUID) -> URL { directory.appendingPathComponent(".metadata", isDirectory: true).appendingPathComponent(id.uuidString + ".json") }
    private var damagedDirectory: URL { directory.appendingPathComponent("Damaged", isDirectory: true) }

    private func sourceAttributes(_ source: URL) throws -> (size: Int, modified: Date) {
        let attributes = try source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        guard let size = attributes.fileSize, let modified = attributes.contentModificationDate else { throw CocoaError(.fileReadUnknown) }
        guard size <= 64 * 1024 * 1024 else { throw CanvasSelectionClipboard.ClipboardError.tooLarge }
        return (size, modified)
    }

    private func summary(at source: URL) throws -> SavedElementSummary {
        guard let id = UUID(uuidString: source.deletingPathExtension().lastPathComponent) else { throw StoreError.missing }
        let attributes = try sourceAttributes(source)
        let cached = metadataFile(id)
        if let size = try? cached.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 16 * 1024,
           let data = try? Data(contentsOf: cached), let metadata = try? NoteJSON.decoder.decode(SavedElementMetadata.self, from: data),
           metadata.sourceSize == attributes.size, metadata.sourceModifiedAt == attributes.modified.timeIntervalSinceReferenceDate,
           metadata.summary.id == id, !metadata.summary.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return metadata.summary
        }
        // Legacy records need one full JSON read to populate the regenerable cache.
        // Their image and ink values are skipped, not decoded or retained by the list.
        let record = try NoteJSON.decoder.decode(SavedElementSummary.self, from: Data(contentsOf: source))
        guard record.id == id, !record.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw StoreError.missing }
        cacheSummary(record)
        return record
    }

    private func cacheSummary(_ summary: SavedElementSummary) {
        do {
            let attributes = try sourceAttributes(file(summary.id))
            let metadata = SavedElementMetadata(summary: summary, sourceSize: attributes.size,
                sourceModifiedAt: attributes.modified.timeIntervalSinceReferenceDate)
            let target = metadataFile(summary.id)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try NoteJSON.encoder.encode(metadata).write(to: target, options: .atomic)
        } catch {
            // Cache failure cannot reject durable content. A later refresh rereads the source.
        }
    }

    private func quarantine(_ file: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: damagedDirectory, withIntermediateDirectories: true)
            let destination = damagedDirectory.appendingPathComponent(UUID().uuidString + ".json")
            try FileManager.default.moveItem(at: file, to: destination)
            if let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) {
                try? FileManager.default.removeItem(at: metadataFile(id))
            }
            return true
        } catch { return false }
    }

    private func shouldQuarantine(_ error: Error) -> Bool {
        if error is DecodingError || error is CanvasSelectionClipboard.ClipboardError { return true }
        if let error = error as? StoreError, case .missing = error { return true }
        return false
    }

    private func validName(_ value: String) throws -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw StoreError.name }
        return String(trimmed.prefix(80))
    }

    enum StoreError: LocalizedError {
        case name, missing
        var errorDescription: String? {
            switch self {
            case .name: "Enter a name for this element."
            case .missing: "This saved element could not be found."
            }
        }
    }
}
