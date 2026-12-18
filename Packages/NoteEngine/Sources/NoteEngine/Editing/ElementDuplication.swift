import CoreGraphics
import Foundation

/// Copies one page or selection as a self-contained group of element identities.
public enum ElementDuplication {
    public static func copying(_ elements: [PageElement], offset: CGPoint = .zero,
                               unlocking: Bool = false) -> [PageElement] {
        var ids: [UUID: UUID] = [:]
        for element in elements { ids[element.id] = UUID() }
        func remap(_ attachment: ShapeAttachment?) -> ShapeAttachment? {
            guard var attachment, let target = ids[attachment.elementID] else { return nil }
            attachment.elementID = target
            return attachment
        }
        return elements.map { element in
            var copy = element
            copy.id = ids[element.id]!
            copy.frame.x += offset.x; copy.frame.y += offset.y
            if unlocking { copy.isLocked = false }
            if var shape = copy.shape {
                shape.startAttachment = remap(shape.startAttachment)
                shape.endAttachment = remap(shape.endAttachment)
                if unlocking { shape.isLocked = false }
                copy.shape = shape
            }
            return copy
        }
    }
}
