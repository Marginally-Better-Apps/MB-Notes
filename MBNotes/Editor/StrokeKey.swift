import PencilKit

/// Identifies a stroke by its path, since `PKStroke` is not Hashable.
struct StrokeKey: Hashable {
    let date: Date
    let count: Int
    let start: CGPoint
    init(_ stroke: PKStroke) {
        date = stroke.path.creationDate
        count = stroke.path.count
        start = stroke.path.first?.location ?? .zero
    }
}

