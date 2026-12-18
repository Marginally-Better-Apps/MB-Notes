import NoteEngine
import Foundation

/// Uses real filesystem obstructions for the native save-failure regression.
/// Closing restores the pre-test slots so reopening can check for phantom edits.
struct WhiteboardObjectFailureFixture {
    private struct Slot { let url: URL; let data: Data? }
    private let slots: [Slot]

    static func isRequested(for package: NotePackage) -> Bool {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"),
              ProcessInfo.processInfo.arguments.contains("-uiTestingBlockWhiteboardObjects") else { return false }
        let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("UITestLibrary", isDirectory: true).resolvingSymlinksInPath().path
        return package.url.resolvingSymlinksInPath().path.hasPrefix(root + "/")
    }

    static func install(in package: NotePackage) throws -> Self {
        let slots = ["history/whiteboard.json", "whiteboard-recovery.json"].map { path in
            let url = package.url.appendingPathComponent(path)
            return Slot(url: url, data: try? Data(contentsOf: url))
        }
        let fixture = Self(slots: slots)
        do {
            for slot in slots {
                if FileManager.default.fileExists(atPath: slot.url.path) { try FileManager.default.removeItem(at: slot.url) }
                try FileManager.default.createDirectory(at: slot.url, withIntermediateDirectories: true)
            }
            return fixture
        } catch {
            fixture.restore()
            throw error
        }
    }

    func restore() {
        for slot in slots {
            try? FileManager.default.removeItem(at: slot.url)
            if let data = slot.data { try? data.write(to: slot.url, options: .atomic) }
        }
    }
}
