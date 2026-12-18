import NoteEngine
import SwiftUI
import UIKit

/// A typed text box that grows as you type, with a format strip above the keyboard.
final class TextElementView: ElementView, UITextViewDelegate {
    private let textView = NoteTextView()
    private var editingStart: PageElement?
    private var isApplyingText = false
    private var typingStyle: TextCharacterStyle?
    private var returnTraceCount = 0
    private var doneTraceCount = 0
    private(set) lazy var formatStrip = TextFormatStrip { [weak self] change in self?.applyFormat(change) }

    override init(element: PageElement, pageID: UUID, renderer: PageRenderer, controller: (any ElementEditingController)?) {
        super.init(element: element, pageID: pageID, renderer: renderer, controller: controller)
        textView.backgroundColor = .clear
        textView.accessibilityIdentifier = "note-text-editor"
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.delegate = self
        textView.frame = bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(textView)
        applyText()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func elementDidChange() {
        applyText()
    }

    override func resizedHeight(width: Double, proposedHeight: Double) -> Double {
        guard !element.editingLocked else { return proposedHeight }
        let fitting = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return max(34, fitting.height + 4)
    }

    private func applyText() {
        guard let text = element.text else { return }
        let range = textView.selectedRange
        traceNativeSelection("apply-before")
        let wasApplyingText = isApplyingText
        isApplyingText = true
        defer {
            isApplyingText = wasApplyingText
            traceNativeSelection("apply-after")
        }
        textView.attributedText = PageRenderer.attributedString(for: text)
        let location = min(range.location, textView.attributedText.length)
        textView.selectedRange = NSRange(location: location, length: min(range.length, textView.attributedText.length - location))
        updateTypingStyle()
        // Rendering model state must preserve its authoritative geometry, including
        // group transforms and history. User text/style edits fit explicitly below.
    }

    private var selectedStyle: TextCharacterStyle {
        guard let text = element.text else { return TextCharacterStyle() }
        let range = textView.selectedRange
        return text.style(atUTF16Offset: range.length > 0 ? range.location : max(0, range.location - 1))
    }

    private func updateTypingStyle() {
        guard let text = element.text else { return }
        typingStyle = selectedStyle
        var attributes = RichTextRenderer.attributes(for: selectedStyle)
        if textView.attributedText.length > 0 {
            let offset = min(max(0, textView.selectedRange.location - 1), textView.attributedText.length - 1)
            attributes[.paragraphStyle] = textView.attributedText.attribute(.paragraphStyle, at: offset, effectiveRange: nil)
        } else {
            var preview = text
            preview.string = " "
            attributes[.paragraphStyle] = PageRenderer.attributedString(for: preview).attribute(.paragraphStyle, at: 0, effectiveRange: nil)
        }
        textView.typingAttributes = attributes
        formatStrip.update(text: text, style: selectedStyle, selectedCharacters: textView.selectedRange.length)
    }

    override func setInteractive(_ interactive: Bool, mode: EditorMode) {
        super.setInteractive(interactive, mode: mode)
        let editable = interactive && mode == .text && !element.editingLocked
        textView.isEditable = editable
        textView.isSelectable = editable
        textView.isUserInteractionEnabled = editable
    }

    func beginEditing() {
        guard !element.editingLocked else { return }
        DispatchQueue.main.async {
            guard !self.element.editingLocked else { return }
            if let text = self.element.text, text.string.isEmpty, text.listStyle != .none {
                self.replaceText(in: NSRange(location: 0, length: 0), with: text.listStyle.marker())
            }
            self.textView.isEditable = true
            self.textView.isUserInteractionEnabled = true
            self.textView.becomeFirstResponder()
        }
    }

    private func fitHeight() {
        guard !element.editingLocked else { return }
        let fitting = textView.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude))
        let height = max(34, fitting.height + 4)
        if abs(height - element.frame.height) > 0.5 {
            element.frame.height = height
        }
    }

    private func applyFormat(_ change: TextFormatStrip.Change) {
        if case .done = change {
            // The end-editing delegate commits the text as one history entry.
            // Formatting changes below commit without ending the editing session.
            let ended = textView.endEditing(true)
            traceDone(ended: ended)
            controller?.finishTextEditing()
            return
        }
        if case .selectAll = change {
            textView.selectAll(nil)
            updateTypingStyle()
            return
        }
        commitPendingText()
        guard var text = element.text else { return }
        let selectedRange = textView.selectedRange
        var resultingRange = selectedRange
        let range = selectedRange.length > 0 ? selectedRange : nil
        let style = selectedStyle
        let desiredStyle: (inout TextCharacterStyle) -> Void
        switch change {
        case .color(let hex): desiredStyle = { $0.color = hex }
        case .size(let delta): desiredStyle = { $0.fontSize = min(72, max(9, $0.fontSize + delta)) }
        case .bold: desiredStyle = { $0.bold = !style.bold }
        case .italic: desiredStyle = { $0.italic = !style.italic }
        case .underline: desiredStyle = { $0.underline = !style.underline }
        case .strikethrough: desiredStyle = { $0.strikethrough = !style.strikethrough }
        case .font(let name): desiredStyle = { $0.fontName = name }
        case .alignment(let alignment): text.alignment = alignment; desiredStyle = { _ in }
        case .lineSpacing(let points): text.lineSpacing = points; desiredStyle = { _ in }
        case .list(let list):
            resultingRange = text.rangeAfterApplyingListStyle(selectedRange, newStyle: list)
            text = text.applyingListStyle(list)
            desiredStyle = { _ in }
        case .done, .selectAll: return
        }
        text = text.applyingStyle(in: range, desiredStyle)
        var updated = element
        updated.text = text
        element = updated
        fitHeight()
        isApplyingText = true
        textView.selectedRange = resultingRange
        isApplyingText = false
        updateTypingStyle()
        // A selected style becomes the default for the next text box without
        // changing the unselected characters in this one.
        var nextStyle = text.defaultStyle
        nextStyle.characterStyle = text.style(atUTF16Offset: range?.location ?? 0)
        controller?.textStyleChanged(nextStyle)
        controller?.elementChanged(element, pageID: pageID)
        editingStart = element
    }

    private func traceDone(ended: Bool) {
        guard Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"), doneTraceCount < 4 else { return }
        doneTraceCount += 1
        print("[Text Done responder] ended=\(ended ? 1 : 0) textFirst=\(textView.isFirstResponder ? 1 : 0) attached=\(textView.window != nil ? 1 : 0)")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            print("[Text Done responder] next textFirst=\(self.textView.isFirstResponder ? 1 : 0) attached=\(self.textView.window != nil ? 1 : 0)")
        }
    }

    // MARK: UITextViewDelegate

    func textViewDidChange(_ textView: UITextView) {
        guard !isApplyingText, let base = element.text else { return }
        var updated = element
        updated.text = RichTextRenderer.content(from: textView.attributedText, preserving: base)
        let fitting = textView.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude))
        updated.frame.height = max(34, fitting.height + 4)
        element = updated
        controller?.elementChanged(updated, pageID: pageID, undoable: false)
        scrollCaretIntoView()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        traceNativeSelection("selection-delegate-before")
        guard !isApplyingText else { return }
        updateTypingStyle()
        scrollCaretIntoView()
        traceNativeSelection("selection-delegate-after")
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
        traceNativeSelection("should-change", incomingRange: range,
                             replacementLength: replacement.utf16.count, containsReturn: replacement.contains("\n"))
        if replacement.contains("\n") { traceReturn(stage: 0, range: range, replacementLength: replacement.utf16.count) }
        guard replacement == "\n", range.length == 0, let text = element.text,
              let edit = text.insertingListReturn(atUTF16Offset: range.location, typingStyle: typingStyle ?? selectedStyle) else { return true }
        traceReturn(stage: 2, range: NSRange(location: edit.caretUTF16Offset, length: 0), replacementLength: edit.content.string.utf16.count)
        replaceText(with: edit.content, caretUTF16Offset: edit.caretUTF16Offset, tracesReturn: true)
        traceReturn(stage: 1, range: textView.selectedRange, replacementLength: replacement.utf16.count)
        return false
    }

    private func traceNativeSelection(_ event: String, incomingRange: NSRange? = nil,
                                      replacementLength: Int? = nil, containsReturn: Bool = false) {
        TextSelectionEventDiagnostics.record(event, textView: textView, applying: isApplyingText,
                                             incomingRange: incomingRange,
                                             replacementLength: replacementLength, containsReturn: containsReturn)
    }

    /// Bounded numeric diagnostics localize native Return delivery without logging note content.
    private func traceReturn(stage: Int, range: NSRange, replacementLength: Int) {
        guard returnTraceCount < 12, ProcessInfo.processInfo.arguments.contains("-uiTesting"),
              Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES" else { return }
        returnTraceCount += 1
        let list = element.text?.listStyle ?? .none
        let listCode = list == .none ? 0 : list == .bullets ? 1 : 2
        let publishedLength = controller?.originalElement(element.id, pageID: pageID)?.text?.string.utf16.count ?? -1
        print("[Text Return] stage=\(stage) range=\(range.location),\(range.length) replacementLength=\(replacementLength) nativeLength=\(textView.text.utf16.count) modelLength=\(element.text?.string.utf16.count ?? 0) publishedLength=\(publishedLength) list=\(listCode) firstResponder=\(textView.isFirstResponder ? 1 : 0)")
    }

    private func replaceText(in range: NSRange, with replacement: String, listStyle: TextListStyle? = nil) {
        guard let text = element.text else { return }
        var content = text.replacingCharacters(in: range, with: replacement, typingStyle: typingStyle ?? selectedStyle)
        if let listStyle { content.listStyle = listStyle }
        replaceText(with: content, caretUTF16Offset: range.location + replacement.utf16.count)
    }

    private func replaceText(with content: TextContent, caretUTF16Offset: Int, tracesReturn: Bool = false) {
        let wasApplyingText = isApplyingText
        isApplyingText = true
        var updated = element
        updated.text = content
        // Native layout can scroll the board independently of our text delegates.
        // Publish content first so its viewport sync cannot restore the old text
        // while applying attributed text, resizing the box or moving its caret.
        controller?.elementChanged(updated, pageID: pageID, undoable: false)
        if tracesReturn { traceReturn(stage: 3, range: textView.selectedRange, replacementLength: content.string.utf16.count) }
        element = updated
        fitHeight()
        if tracesReturn { traceReturn(stage: 4, range: textView.selectedRange, replacementLength: content.string.utf16.count) }
        textView.selectedRange = NSRange(location: caretUTF16Offset, length: 0)
        if element != updated { controller?.elementChanged(element, pageID: pageID, undoable: false) }
        if tracesReturn { traceReturn(stage: 5, range: textView.selectedRange, replacementLength: content.string.utf16.count) }
        isApplyingText = wasApplyingText
        updateTypingStyle()
        scrollCaretIntoView()
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        editingStart = controller?.originalElement(element.id, pageID: pageID) ?? element
        controller?.textEditingBegan(self)
    }

    private func commitPendingText() {
        guard let start = editingStart else { return }
        controller?.commitTextEdit(before: start, after: element, pageID: pageID)
        editingStart = element
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        let content = element.text
        let isEmpty = textView.text.components(separatedBy: "\n").allSatisfy { paragraph in
            let markerLength = TextContent.markerLength(in: paragraph, style: content?.listStyle ?? .none)
            return (paragraph as NSString).substring(from: markerLength).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        if isEmpty {
            controller?.commitTextEdit(before: editingStart ?? element, after: nil, pageID: pageID)
        } else { commitPendingText() }
        editingStart = nil
        controller?.textEditingEnded()
    }

    func revealCaret() { scrollCaretIntoView() }

    private func scrollCaretIntoView() {
        // Assigning stored text also changes its selection while the element is being
        // constructed. Only the active editor may move the document viewport.
        guard textView.isFirstResponder, let parent = superview,
              let range = textView.selectedTextRange else { return }
        let caret = textView.caretRect(for: range.end)
        let inPage = textView.convert(caret, to: parent)
        controller?.scrollToVisible(rect: inPage, onPage: pageID)
    }
}

/// Typed edits join the note's file-backed history when committed, without native view-targeted actions.
final class NoteTextView: UITextView {
    override var undoManager: UndoManager? { nil }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        TextSelectionEventDiagnostics.recordTouches("touches-began-before", in: self, touches: touches)
        super.touchesBegan(touches, with: event)
        TextSelectionEventDiagnostics.recordTouches("touches-began-after", in: self, touches: touches)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        TextSelectionEventDiagnostics.recordTouches("touches-ended-before", in: self, touches: touches)
        super.touchesEnded(touches, with: event)
        TextSelectionEventDiagnostics.recordTouches("touches-ended-after", in: self, touches: touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        TextSelectionEventDiagnostics.recordTouches("touches-cancelled-before", in: self, touches: touches)
        super.touchesCancelled(touches, with: event)
        TextSelectionEventDiagnostics.recordTouches("touches-cancelled-after", in: self, touches: touches)
    }
}
