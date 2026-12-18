import NoteEngine
import Observation
import PencilKit
import UIKit

enum CanvasEditingCommand {
    case activateLasso(rectangle: Bool)
    case copy, cut, paste, delete, duplicate, captureElement
    case recolor(String), resize(CGFloat), rotate(CGFloat), move(CGPoint)
    case convertHandwriting, finishTool
    case laser(Bool), zoomWriting(Bool), zoomNextLine, eyedropper(Bool)
}

@MainActor @Observable
final class CanvasSelectionTools {
    var isActive = false
    var rectangle = false
    var includesInk = true
    var includesText = true
    var includesImages = true
    var includesShapes = true
    var selectedStrokeCount = 0
    var selectedElementCount = 0
    var selectedRecolorableElementCount = 0
    var canPaste = false
    var capturedElement: CanvasSelectionClipboard?
    var laserEnabled = false
    var zoomWritingEnabled = false
    var eyedropperEnabled = false
    var hasSelection: Bool { selectedStrokeCount + selectedElementCount > 0 }
    var canRecolorSelection: Bool { selectedStrokeCount + selectedRecolorableElementCount > 0 }
    var activeToolTitle: String? {
        if isActive { return "Ink and Object Selection" }
        if laserEnabled { return "Laser Pointer" }
        if eyedropperEnabled { return "Eyedropper" }
        if zoomWritingEnabled { return "Zoom Writing" }
        return nil
    }

    func accepts(_ element: PageElement) -> Bool {
        guard !element.editingLocked else { return false }
        switch element.kind {
        case .text: return includesText
        case .sticker, .image: return includesImages
        case .shape, .tape: return includesShapes
        }
    }

    func clearCounts() { selectedStrokeCount = 0; selectedElementCount = 0; selectedRecolorableElementCount = 0 }

    var configuration: CanvasSelectionConfiguration {
        CanvasSelectionConfiguration(active: isActive, rectangle: rectangle,
            filters: [includesInk, includesText, includesImages, includesShapes], laser: laserEnabled, zoomWriting: zoomWritingEnabled, eyedropper: eyedropperEnabled)
    }
}

struct CanvasSelectionConfiguration: Equatable {
    let active: Bool
    let rectangle: Bool
    let filters: [Bool]
    let laser: Bool
    let zoomWriting: Bool
    let eyedropper: Bool
}

struct CanvasEditingSnapshot {
    let pageID: UUID
    let drawing: PKDrawing
    let elements: [PageElement]
    var embedded: EmbeddedResources? = nil
}

@MainActor
protocol CanvasSelectionHost: AnyObject {
    var selectionTools: CanvasSelectionTools { get }
    var selectionPackage: NotePackage { get }
    var selectionManifest: NoteManifest { get }
    var selectionCatalog: PackCatalog { get }
    func selectionSnapshot() -> CanvasEditingSnapshot?
    func commitSelection(_ snapshot: CanvasEditingSnapshot, name: String) -> Bool
    func publishedSelectionIndices(from proposed: PKDrawing, to published: PKDrawing, selected: Set<Int>) -> Set<Int>?
    func installSelectionOverlay(_ overlay: CanvasSelectionOverlay)
    func selectionInsertionPoint() -> CGPoint
    func selectionFailed(_ message: String)
    func convertSelectionInk(_ drawing: PKDrawing) async throws -> PageElement?
}

extension CanvasSelectionHost {
    func publishedSelectionIndices(from proposed: PKDrawing, to published: PKDrawing, selected: Set<Int>) -> Set<Int>? {
        CanvasSelectionStrokeMapping.indices(from: proposed, to: published, selected: selected)
    }
}
