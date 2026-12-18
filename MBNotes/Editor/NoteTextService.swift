import NoteEngine
import PencilKit

/// Owns recognition scheduling, imported text extraction and ink-to-text placement.
@MainActor
final class NoteTextService {
    typealias Recognizer = @MainActor (PKDrawing, PageSize) async throws -> [PageRecognition.Line]
    private let recognizer: Recognizer
    private var tasks: [UUID: Task<Void, Never>] = [:]

    init(recognizer: @escaping Recognizer = { drawing, size in
        try await HandwritingRecognizer.recognize(drawing, pageSize: size)
    }) { self.recognizer = recognizer }

    func schedule(pageID: UUID, action: @escaping @MainActor () async -> Void) {
        tasks[pageID]?.cancel()
        tasks[pageID] = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await action()
        }
    }

    func cancelAll() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
    }

    static func fingerprint(of drawing: PKDrawing) -> String {
        InkRecognitionFingerprint.fingerprint(of: drawing)
    }

    func recognize(_ drawing: PKDrawing, pageSize: PageSize, fingerprint: String? = nil) async throws -> PageRecognition {
        let fingerprint = fingerprint ?? Self.fingerprint(of: drawing)
        let lines = try await recognizer(drawing, pageSize)
        return PageRecognition(inkFingerprint: fingerprint, lines: lines)
    }

    func textElement(for drawing: PKDrawing, pageSize: PageSize, style: TextContent) async throws -> PageElement? {
        let recognition = try await recognize(drawing, pageSize: pageSize)
        let text = recognition.lines.map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let bounds = drawing.bounds
        let lineHeight = bounds.height / CGFloat(max(1, recognition.lines.count))
        var style = style
        style.fontSize = min(40, max(11, Double(lineHeight) * 0.72))
        let frame = Rect(x: max(0, bounds.minX), y: bounds.minY - 2,
                         width: min(pageSize.width - bounds.minX, max(bounds.width + 40, 120)), height: bounds.height + 8)
        return .text(text, frame: frame, style: style)
    }

    func context(manifest: NoteManifest, package: NotePackage, recognition: [UUID: PageRecognition], includeTranscripts: Bool) -> String {
        var parts: [String] = []
        for (index, page) in manifest.pages.enumerated() {
            var pageText = page.elements.compactMap { $0.text?.string }.filter { !$0.isEmpty }
            if let recognized = recognition[page.id]?.text, !recognized.isEmpty { pageText.append(recognized) }
            if let source = page.source, let url = package.fileURL(source.file),
               let text = SourceText.text(of: url, page: source.pageIndex), !text.isEmpty { pageText.append(text) }
            if !pageText.isEmpty { parts.append("Page \(index + 1):\n" + pageText.joined(separator: "\n")) }
        }
        if includeTranscripts {
            for recording in manifest.recordings {
                if let transcript = package.readTranscript(recording) {
                    parts.append("Recording “\(recording.title)” transcript:\n" + transcript.visibleText())
                }
            }
        }
        return parts.joined(separator: "\n\n")
    }

}
