import NoteEngine
import UIKit

/// Available only in the separately enabled UI gate and its isolated test library.
@MainActor
enum EditingImageTestFixture {
    static func seed(in library: LibraryStore, catalog: PackCatalog) {
        let missingImage = ProcessInfo.processInfo.arguments.contains("-uiTestingMissingImageFixture")
        let title = missingImage ? "Unreadable image fixture" : "Image editing fixture"
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTestingImageFixture") || missingImage,
              !library.contents(of: library.root).contains(where: { $0.name == title }) else { return }
        let paper = PaperRef(template: .blankPaper)
        let manifest = NoteFactory.note(title: title, accentColor: "#4C3AD6",
            paper: paper, size: .letter, catalog: catalog)
        do {
            let package = try library.createNote(manifest, in: library.root)
            let image = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240)).image { c in
                UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 160, height: 120))
                UIColor.green.setFill(); c.fill(CGRect(x: 160, y: 0, width: 160, height: 120))
                UIColor.blue.setFill(); c.fill(CGRect(x: 0, y: 120, width: 160, height: 120))
                UIColor.yellow.setFill(); c.fill(CGRect(x: 160, y: 120, width: 160, height: 120))
            }
            guard let data = image.pngData() else { return }
            let path = try package.addData(data, into: "media", fileExtension: "png")
            var seeded = manifest
            seeded.pages[0].elements = [PageElement(kind: .image,
                frame: Rect(x: 90, y: 110, width: 240, height: 180), image: path)]
            try package.writeManifest(seeded)
            if missingImage, let url = package.fileURL(path) { try FileManager.default.removeItem(at: url) }
        } catch {
            assertionFailure("Unable to seed the isolated image editing fixture: \(error)")
        }
    }
}
