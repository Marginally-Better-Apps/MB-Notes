import Foundation
import PDFKit

/// Verifies the PDF produced by the real system Share sheet, then retains it as evidence.
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

guard CommandLine.arguments.count == 3 else {
    fail("Usage: swift verify_shared_pdf.swift <app-data-container> <evidence-directory>")
}

let container = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let destination = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let manager = FileManager.default
let expectedName = "Share verification note.pdf"
let expectedText = "Unsaved share fixture"
let temporary = container.appendingPathComponent("tmp", isDirectory: true)
guard let files = manager.enumerator(at: temporary, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else {
    fail("Could not read the simulator app's temporary exports")
}
let candidates = files.compactMap { $0 as? URL }.filter { $0.lastPathComponent == expectedName }
guard let source = candidates.sorted(by: {
    let first = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    let second = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    return first > second
}).first else {
    fail("The Share-sheet test did not produce \(expectedName) in the app's temporary directory")
}
guard let document = PDFDocument(url: source) else {
    fail("The shared file is not a readable PDF")
}
guard document.pageCount == 1 else {
    fail("The shared PDF must contain one page, found \(document.pageCount)")
}
let text = document.string ?? ""
guard text.contains(expectedText) else {
    fail("The shared PDF omitted the current editor text: \(expectedText)")
}

do {
    try manager.createDirectory(at: destination, withIntermediateDirectories: true)
    try manager.copyItem(at: source, to: destination.appendingPathComponent(expectedName))
    try text.write(to: destination.appendingPathComponent("shared-pdf-text.txt"), atomically: true, encoding: .utf8)
    let summary: [String: Any] = [
        "status": "passed", "file": expectedName, "pageCount": document.pageCount,
        "containsCurrentEditorText": true,
    ]
    let data = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: destination.appendingPathComponent("shared-pdf-verification.json"))
    print("Verified shared PDF: one page with current unsaved text. Evidence: \(destination.path)")
} catch {
    fail("Could not retain shared PDF evidence: \(error.localizedDescription)")
}
