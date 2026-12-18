import NoteEngine
import PencilKit
import UIKit

/// Seeds source content and real damaged files only in the automation library.
@MainActor
enum SavedElementUITestFixture {
    static func seed(in library: LibraryStore, catalog: PackCatalog) {
        let arguments = ProcessInfo.processInfo.arguments
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              arguments.contains("-uiTesting"),
              library.root.resolvingSymlinksInPath().path == documents.appendingPathComponent("UITestLibrary").resolvingSymlinksInPath().path else { return }
        do {
            if arguments.contains("-uiTestingVectorElementFixture"),
               !library.contents(of: library.root).contains(where: { $0.name == "Vector reuse fixture" }) {
                var manifest = NoteFactory.note(title: "Vector reuse fixture", accentColor: "#F76CA0",
                    paper: PaperRef(template: .blankPaper), size: .letter, catalog: catalog)
                let reference = ContentRef(packID: "ui-fixture.vector", itemID: "triangle")
                var layer = Layer(type: "star")
                layer.points = 3; layer.innerRatio = 1; layer.fill = "#F76CA0"
                manifest.embedded.stickers[reference.rawValue] = StickerDefinition(id: reference.itemID,
                    name: "Recovery triangle", layers: [layer], canvas: .a5, outlined: false)
                manifest.pages[0].elements = [PageElement(kind: .sticker,
                    frame: Rect(x: 90, y: 110, width: 120, height: 120), sticker: reference)]
                _ = try library.createNote(manifest, in: library.root)
            }
            if arguments.contains("-uiTestingSavedElementFailureFixture") {
                let store = SavedElementStore.shared
                guard store.directory.resolvingSymlinksInPath().path == documents.appendingPathComponent("UITestElements").resolvingSymlinksInPath().path else { return }
                if !arguments.contains("-uiTestingKeepLibrary") {
                    let image = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240)).image { context in
                        for (color, rect) in [(UIColor.red, CGRect(x: 0, y: 0, width: 160, height: 120)),
                            (.green, CGRect(x: 160, y: 0, width: 160, height: 120)),
                            (.blue, CGRect(x: 0, y: 120, width: 160, height: 120)),
                            (.yellow, CGRect(x: 160, y: 120, width: 160, height: 120))] {
                            color.setFill(); context.fill(rect)
                        }
                    }
                    guard let bytes = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
                    let path = "fixture/healthy.png"
                    let element = PageElement(kind: .image, frame: Rect(x: 0, y: 0, width: 240, height: 180), image: path)
                    try store.save(name: "Healthy four-color image", clipboard: CanvasSelectionClipboard(version: 1,
                        ink: try InkDrawingArchive.data(for: PKDrawing()), elements: [element], images: [path: bytes], embedded: EmbeddedResources()))
                    try damagedBytes().write(to: store.directory.appendingPathComponent(damagedID.uuidString + ".json"), options: .atomic)
                    store.refresh()
                } else {
                    let retained = try FileManager.default.contentsOfDirectory(at: store.directory.appendingPathComponent("Damaged"), includingPropertiesForKeys: nil)
                    let original = try damagedBytes()
                    let matches = try retained.filter { try Data(contentsOf: $0) == original }.count
                    NSLog("SavedElementFixture retainedOriginalBytes=%@ count=%ld", matches == 1 ? "YES" : "NO", matches)
                    precondition(matches == 1, "The native failure flow must retain the original damaged bytes")
                }
            }
            if arguments.contains("-uiTestingSavedElementRetryFixture") {
                let store = SavedElementStore.shared
                guard store.directory.resolvingSymlinksInPath().path == documents.appendingPathComponent("UITestElements").resolvingSymlinksInPath().path else { return }
                try prepareReadOutage(in: store, keepLibrary: arguments.contains("-uiTestingKeepLibrary"))
            }
        } catch {
            preconditionFailure("Unable to prepare isolated reusable element fixture: \(error)")
        }
    }

    private static let damagedID = UUID(uuidString: "00000000-0000-0000-0000-000000000731")!
    private static let retryID = UUID(uuidString: "00000000-0000-0000-0000-000000000732")!
    private static var outageObservers: [NSObjectProtocol] = []
    private static var wasInactive = false

    /// Ends an external storage outage after a real Home/activate cycle. It does
    /// not refresh the store: only the user's Retry action can clear its error.
    private static func prepareReadOutage(in store: SavedElementStore, keepLibrary: Bool) throws {
        let source = store.directory.appendingPathComponent(retryID.uuidString + ".json")
        let backup = store.directory.appendingPathComponent(".retry-original.json")
        let target = store.directory.appendingPathComponent(".retry-payload.json")
        if keepLibrary {
            let retained = try Data(contentsOf: backup)
            let restored = try Data(contentsOf: source)
            precondition(retained == restored, "Retry must retain the exact original reusable record bytes")
            precondition(!FileManager.default.fileExists(atPath: store.directory.appendingPathComponent("Damaged").path),
                         "Temporary read errors must never quarantine the original record")
            NSLog("SavedElementRetryFixture retainedOriginalBytes=YES sourceRemainsInPlace=YES")
            return
        }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240)).image { context in
            for (color, rect) in [(UIColor.red, CGRect(x: 0, y: 0, width: 160, height: 120)),
                (.green, CGRect(x: 160, y: 0, width: 160, height: 120)),
                (.blue, CGRect(x: 0, y: 120, width: 160, height: 120)),
                (.yellow, CGRect(x: 160, y: 120, width: 160, height: 120))] {
                color.setFill(); context.fill(rect)
            }
        }
        guard let bytes = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
        let path = "fixture/retry-image.png"
        let clipboard = CanvasSelectionClipboard(version: 1, ink: try InkDrawingArchive.data(for: PKDrawing()),
            elements: [PageElement(kind: .image, frame: Rect(x: 0, y: 0, width: 240, height: 180), image: path)],
            images: [path: bytes], embedded: EmbeddedResources())
        try store.save(name: "Available companion image", clipboard: clipboard)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let record = SavedElementRecord(id: retryID, name: "Temporarily unavailable image", createdAt: date,
            modifiedAt: date, clipboard: clipboard)
        try NoteJSON.encoder.encode(record).write(to: source, options: .atomic)
        store.refresh()
        try FileManager.default.moveItem(at: source, to: backup)
        try FileManager.default.createSymbolicLink(at: source, withDestinationURL: target)
        store.refresh()
        let center = NotificationCenter.default
        outageObservers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { wasInactive = true }
        })
        outageObservers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard wasInactive else { return }
                do {
                    try Data(contentsOf: backup).write(to: target, options: .atomic)
                    for observer in outageObservers { center.removeObserver(observer) }
                    outageObservers.removeAll()
                    NSLog("SavedElementRetryFixture externalStorageRestored=YES")
                } catch { preconditionFailure("Unable to restore the isolated read-outage fixture: \(error)") }
            }
        })
    }

    private static func damagedBytes() throws -> Data {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let record = SavedElementRecord(id: damagedID, name: "Damaged reusable element", createdAt: date, modifiedAt: date,
            clipboard: CanvasSelectionClipboard(version: 1, ink: Data([0, 1, 2]), elements: [], images: [:], embedded: EmbeddedResources()))
        return try NoteJSON.encoder.encode(record)
    }
}
