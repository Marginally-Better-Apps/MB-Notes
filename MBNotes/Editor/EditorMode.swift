import Foundation

/// What touches do on the canvas.
enum EditorMode: String, CaseIterable, Identifiable {
    /// One finger scrolls and pages; nothing is edited. The default for both device sizes.
    case view
    /// Pencil and finger draw with the PencilKit tool picker.
    case pen
    /// Tap a page to place a text box; tap a text box to edit it.
    case text
    /// Tap, move, resize, and delete stickers, images, and text boxes.
    case select

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .view: return "hand.point.up.left"
        case .pen: return "pencil.tip"
        case .text: return "textformat"
        case .select: return "cursorarrow.rays"
        }
    }

    var title: String {
        switch self {
        case .view: return "View"
        case .pen: return "Pen"
        case .text: return "Text"
        case .select: return "Select"
        }
    }
}

struct ElementSelection: Equatable {
    let pageID: UUID
    let elementID: UUID
}

