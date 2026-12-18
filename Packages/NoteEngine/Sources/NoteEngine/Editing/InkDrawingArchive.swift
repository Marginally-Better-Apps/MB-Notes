import CryptoKit
import Foundation
import PencilKit

/// Retains ink types across PencilKit serialization and checks the integrity of
/// new drawings. Existing native document bytes and version1 archives remain readable.
public enum InkDrawingArchive {
    private static let signature = Data("MBNotesInk\0".utf8)

    private struct Envelope: Codable {
        let version: Int
        let strokeCount: Int
        let monolineIndices: [Int]
        let drawing: Data
        let checksum: Data?
    }

    public static func data(for drawing: PKDrawing) throws -> Data {
        let native = drawing.dataRepresentation()
        let indices = drawing.strokes.indices.filter { drawing.strokes[$0].ink.inkType == .monoline }
        let version = 2, count = drawing.strokes.count
        let envelope = Envelope(version: version, strokeCount: count, monolineIndices: indices, drawing: native,
                                checksum: checksum(version: version, count: count, indices: indices, native: native))
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return signature + (try encoder.encode(envelope))
    }

    /// Document reading accepts legacy PencilKit data. New private clipboard and
    /// reusable-element payloads require a checked version2 envelope before decoding.
    public static func drawing(from data: Data, requiringIntegrity: Bool = false) throws -> PKDrawing {
        guard !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        guard data.starts(with: signature) else {
            guard !requiringIntegrity else { throw CocoaError(.fileReadCorruptFile) }
            return try PKDrawing(data: data)
        }
        let envelope = try PropertyListDecoder().decode(Envelope.self, from: data.dropFirst(signature.count))
        guard envelope.version == 1 || envelope.version == 2, envelope.strokeCount >= 0,
              envelope.monolineIndices.count <= envelope.strokeCount,
              Set(envelope.monolineIndices).count == envelope.monolineIndices.count,
              envelope.monolineIndices.allSatisfy({ $0 >= 0 && $0 < envelope.strokeCount }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        if envelope.version == 1 {
            guard !requiringIntegrity, envelope.strokeCount > 0, !envelope.monolineIndices.isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
        } else {
            guard let savedChecksum = envelope.checksum, savedChecksum.count == SHA256.Digest.byteCount,
                  savedChecksum == checksum(version: envelope.version, count: envelope.strokeCount,
                                            indices: envelope.monolineIndices, native: envelope.drawing) else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        let native = try PKDrawing(data: envelope.drawing)
        guard native.strokes.count == envelope.strokeCount else { throw CocoaError(.fileReadCorruptFile) }
        guard !envelope.monolineIndices.isEmpty else { return native }
        var strokes = native.strokes
        for index in envelope.monolineIndices {
            let stroke = strokes[index]
            guard stroke.ink.inkType == .pen || stroke.ink.inkType == .monoline else {
                throw CocoaError(.fileReadCorruptFile)
            }
            strokes[index] = InkEditing.copy(stroke, ink: PKInk(.monoline, color: stroke.ink.color))
        }
        return PKDrawing(strokes: strokes)
    }

    /// Fixed-width unsigned big-endian integers make field boundaries unambiguous.
    /// The count and indices are validated as nonnegative before this function runs.
    private static func checksum(version: Int, count: Int, indices: [Int], native: Data) -> Data {
        var hasher = SHA256()
        hasher.update(data: signature)
        func append(_ value: Int) {
            var encoded = UInt64(value).bigEndian
            withUnsafeBytes(of: &encoded) { hasher.update(data: Data($0)) }
        }
        append(version)
        append(count)
        append(indices.count)
        indices.forEach(append)
        append(native.count)
        hasher.update(data: native)
        return Data(hasher.finalize())
    }
}
