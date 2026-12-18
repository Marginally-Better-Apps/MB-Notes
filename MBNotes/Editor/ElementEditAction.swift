import NoteEngine

/// Names the content change independently of the view that initiated it.
enum ElementEditAction {
    static func name(before: PageElement, after: PageElement) -> String {
        if before.editingLocked != after.editingLocked { return after.editingLocked ? "Lock Object" : "Unlock Object" }
        if before.imageCrop != after.imageCrop { return after.imageCrop == nil ? "Reset Crop" : "Crop Image" }
        if before.tape?.isRevealed != after.tape?.isRevealed { return after.tape?.isRevealed == true ? "Reveal Tape" : "Cover Tape" }
        if before.shape?.startAttachment != after.shape?.startAttachment || before.shape?.endAttachment != after.shape?.endAttachment {
            return after.shape?.startAttachment == nil && after.shape?.endAttachment == nil ? "Disconnect Shapes" : "Connect Shapes"
        }
        if before.text != after.text { return "Edit Text" }
        if before.shape != after.shape { return "Edit Shape" }
        if before.tape != after.tape { return "Change Tape Color" }
        if before.rotation != after.rotation { return "Rotate" }
        if before.frame.width != after.frame.width || before.frame.height != after.frame.height { return "Resize" }
        return "Move"
    }
}
