import NoteEngine
import PencilKit
import UIKit

/// Reproducible painter-order data lives only in the explicitly enabled test library.
@MainActor enum InkEditingSafetyUITestFixture {
    static let title = "Tied-date eraser fixture"
    static func seed(in library: LibraryStore, catalog: PackCatalog) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"),
              ProcessInfo.processInfo.arguments.contains("-uiTestingInkEditingSafetyFixture"),
              library.root.lastPathComponent == "UITestLibrary",
              !library.contents(of: library.root).contains(where: { $0.name == title }) else { return }
        do {
            let manifest = NoteFactory.note(title: title, accentColor: "#4C3AD6", paper: PaperRef(template: .blankPaper), size: .letter, catalog: catalog)
            let package = try library.createNote(manifest, in: library.root)
            func stroke(_ type: PKInk.InkType, color: UIColor, y: CGFloat) -> PKStroke {
                let points: [PKStrokePoint] = [100.0, 300, 500].enumerated().map { index, x in
                    PKStrokePoint(location: CGPoint(x: x, y: y), timeOffset: Double(index) * 0.1,
                        size: CGSize(width: 28, height: 28), opacity: 1, force: 1, azimuth: 0, altitude: 1.2)
                }
                return PKStroke(ink: PKInk(type, color: color),
                    path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)), randomSeed: 42)
            }
            let drawing = PKDrawing(strokes: [stroke(.marker, color: .red, y: 300),
                stroke(.pen, color: .blue, y: 300), stroke(.pen, color: .black, y: 550)])
            try package.writeInk(InkDrawingArchive.data(for: drawing), for: manifest.pages[0].id)
        } catch { assertionFailure("Unable to seed isolated painter-order fixture: \(error)") }
    }
}
