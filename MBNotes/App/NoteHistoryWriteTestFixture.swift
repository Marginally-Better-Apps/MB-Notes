import NoteEngine
import PencilKit
import UIKit

/// Real filesystem failure, limited to the separately enabled gate's isolated library.
@MainActor
enum NoteHistoryWriteTestFixture {
    private static var armedPackages = Set<URL>()
    private static func enabled(for package: NotePackage) -> Bool {
        Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES"
            && ProcessInfo.processInfo.arguments.contains("-uiTesting")
            && package.url.pathComponents.contains("UITestLibrary")
    }

    static func restoreIfRequested(in package: NotePackage) throws {
        guard enabled(for: package), ProcessInfo.processInfo.arguments.contains("-uiTestingRestoreNoteHistory") else { return }
        let backup = package.url.appendingPathComponent("history/ui-test-state-backup.json")
        guard FileManager.default.fileExists(atPath: backup.path) else { return }
        let data = try Data(contentsOf: backup)
        let state = package.url.appendingPathComponent("history/state.json")
        if FileManager.default.fileExists(atPath: state.path) { try FileManager.default.removeItem(at: state) }
        try data.write(to: state, options: .atomic)
        try FileManager.default.removeItem(at: backup)
    }

    static func blockIfRequested(in model: EditorModel) throws {
        guard enabled(for: model.package), ProcessInfo.processInfo.arguments.contains("-uiTestingBlockNoteHistory"),
              let page = model.manifest.pages.first else { return }
        let backup = model.package.url.appendingPathComponent("history/ui-test-state-backup.json")
        guard !FileManager.default.fileExists(atPath: backup.path) else { return }
        let points: [PKStrokePoint] = (0...12).map { index in
            PKStrokePoint(location: CGPoint(x: 100 + CGFloat(index) * 12, y: 220), timeOffset: Double(index) * 0.02,
                size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let drawing = PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)))])
        let text = PageElement.text("Saved before write failure", frame: Rect(x: 100, y: 270, width: 320, height: 50))
        model.commitCanvasEdit(onPage: page.id, drawing: drawing, elements: [text], name: "Saved Baseline")
        model.save()
        armedPackages.insert(model.package.url)
    }

    /// Arm only after the fixture baseline saves; obstruct the first real user command.
    static func blockForNextRecord(in package: NotePackage) throws {
        guard enabled(for: package), armedPackages.remove(package.url) != nil else { return }
        let state = package.url.appendingPathComponent("history/state.json")
        let backup = package.url.appendingPathComponent("history/ui-test-state-backup.json")
        try Data(contentsOf: state).write(to: backup, options: .atomic)
        try FileManager.default.removeItem(at: state)
        try FileManager.default.createDirectory(at: state, withIntermediateDirectories: false)
    }
}
