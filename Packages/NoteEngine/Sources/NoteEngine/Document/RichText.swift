import Foundation

public enum TextListStyle: String, Codable, Hashable, Sendable {
    case none, bullets, numbered

    public func marker(number: Int = 1) -> String {
        switch self {
        case .none: return ""
        case .bullets: return "• "
        case .numbered: return "\(max(1, number)). "
        }
    }
}

/// A complete character style. Keeping values independent of UIKit lets notes
/// retain formatting on every platform and through history/export.
public struct TextCharacterStyle: Codable, Hashable, Sendable {
    public var fontName: String?
    public var fontSize: Double
    public var color: String
    public var bold: Bool
    public var italic: Bool
    public var underline: Bool
    public var strikethrough: Bool

    public init(fontName: String? = nil, fontSize: Double = 17, color: String = "#1C1B2E",
                bold: Bool = false, italic: Bool = false, underline: Bool = false, strikethrough: Bool = false) {
        self.fontName = fontName
        self.fontSize = fontSize
        self.color = color
        self.bold = bold
        self.italic = italic
        self.underline = underline
        self.strikethrough = strikethrough
    }
}

public struct TextStyleRun: Codable, Hashable, Sendable {
    public var location: Int
    public var length: Int
    public var style: TextCharacterStyle

    public init(location: Int, length: Int, style: TextCharacterStyle) {
        self.location = location
        self.length = length
        self.style = style
    }

    public var range: NSRange { NSRange(location: location, length: length) }
}

public extension TextContent {
    var characterStyle: TextCharacterStyle {
        get { TextCharacterStyle(fontName: fontName, fontSize: fontSize, color: color, bold: bold,
                                 italic: italic, underline: underline, strikethrough: strikethrough) }
        set {
            fontName = newValue.fontName; fontSize = newValue.fontSize; color = newValue.color
            bold = newValue.bold; italic = newValue.italic
            underline = newValue.underline; strikethrough = newValue.strikethrough
        }
    }

    var defaultStyle: TextContent {
        var copy = self
        copy.string = ""
        copy.runs = []
        return copy
    }

    func style(atUTF16Offset offset: Int) -> TextCharacterStyle {
        let length = (string as NSString).length
        guard length > 0 else { return characterStyle }
        let position = min(max(0, offset), length - 1)
        return runs.last { $0.location >= 0 && $0.length > 0 && position >= $0.location
            && position - $0.location < $0.length }?.style ?? characterStyle
    }

    /// Selection formatting leaves every unselected style intact. No selection
    /// updates the complete box and its default, matching the original editor.
    func applyingStyle(in selectedRange: NSRange?, _ change: (inout TextCharacterStyle) -> Void) -> TextContent {
        var copy = self
        let length = (string as NSString).length
        guard let range = selectedRange, range.length > 0 else {
            var base = characterStyle
            change(&base)
            copy.characterStyle = base
            copy.runs = runs.map { run in var run = run; change(&run.style); return run }
            copy.normalizeRuns()
            return copy
        }
        let start = min(max(0, range.location), length)
        let end = start + min(max(0, range.length), length - start)
        guard end > start else { return copy }
        let points = boundaries(additional: [start, end])
        copy.runs = []
        for (a, b) in zip(points, points.dropFirst()) where b > a {
            var style = self.style(atUTF16Offset: a)
            if a >= start && b <= end { change(&style) }
            copy.runs.append(TextStyleRun(location: a, length: b - a, style: style))
        }
        copy.normalizeRuns()
        return copy
    }

    /// Used for list markers and tested independently of UITextView. Offsets are
    /// clipped before arithmetic, so malformed imported runs cannot overflow.
    func replacingCharacters(in range: NSRange, with replacement: String,
                             typingStyle: TextCharacterStyle? = nil) -> TextContent {
        let oldLength = (string as NSString).length
        let start = min(max(0, range.location), oldLength)
        let removed = min(max(0, range.length), oldLength - start)
        let end = start + removed
        let inserted = (replacement as NSString).length
        let delta = inserted - removed
        var copy = self
        copy.string = (string as NSString).replacingCharacters(in: NSRange(location: start, length: removed), with: replacement)
        copy.runs = []
        let points = boundaries(additional: [start, end])
        for (a, b) in zip(points, points.dropFirst()) where b > a {
            let style = self.style(atUTF16Offset: a)
            if b <= start { copy.runs.append(TextStyleRun(location: a, length: b - a, style: style)) }
            else if a >= end { copy.runs.append(TextStyleRun(location: a + delta, length: b - a, style: style)) }
        }
        if inserted > 0 {
            copy.runs.append(TextStyleRun(location: start, length: inserted,
                style: typingStyle ?? style(atUTF16Offset: max(0, start - 1))))
        }
        copy.normalizeRuns()
        return copy
    }

    mutating func normalizeRuns() {
        let previous = self
        let points = boundaries()
        var result: [TextStyleRun] = []
        for (a, b) in zip(points, points.dropFirst()) where b > a {
            let style = previous.style(atUTF16Offset: a)
            guard style != characterStyle else { continue }
            if let last = result.last, last.location + last.length == a, last.style == style {
                result[result.count - 1].length += b - a
            } else { result.append(TextStyleRun(location: a, length: b - a, style: style)) }
        }
        runs = result
    }

    /// Markers are ordinary text, so copying, searching, and PDF export agree
    /// with what the user sees. Existing marker styles can be changed or removed.
    func applyingListStyle(_ newStyle: TextListStyle) -> TextContent {
        var copy = self
        let paragraphs = string.components(separatedBy: "\n")
        var offsets: [Int] = []
        var offset = 0
        for paragraph in paragraphs { offsets.append(offset); offset += (paragraph as NSString).length + 1 }
        for index in paragraphs.indices.reversed() {
            let paragraph = paragraphs[index]
            let oldMarkerLength = Self.markerLength(in: paragraph, style: listStyle)
            let marker = newStyle.marker(number: index + 1)
            copy = copy.replacingCharacters(in: NSRange(location: offsets[index], length: oldMarkerLength), with: marker,
                typingStyle: style(atUTF16Offset: offsets[index]))
        }
        copy.listStyle = newStyle
        return copy
    }

    func rangeAfterApplyingListStyle(_ range: NSRange, newStyle: TextListStyle) -> NSRange {
        let paragraphs = string.components(separatedBy: "\n")
        func mapped(_ position: Int) -> Int {
            var oldOffset = 0
            var delta = 0
            for (index, paragraph) in paragraphs.enumerated() {
                guard position >= oldOffset else { break }
                let previousLength = Self.markerLength(in: paragraph, style: listStyle)
                let newLength = newStyle.marker(number: index + 1).utf16.count
                if position < oldOffset + previousLength { return oldOffset + delta + min(position - oldOffset, newLength) }
                delta += newLength - previousLength
                oldOffset += paragraph.utf16.count + 1
            }
            return max(0, position + delta)
        }
        let oldLength = string.utf16.count
        let start = min(max(0, range.location), oldLength)
        let end = start + min(max(0, range.length), oldLength - start)
        let newStart = mapped(start), newEnd = mapped(end)
        return NSRange(location: newStart, length: max(0, newEnd - newStart))
    }

    /// Continues a list at the real caret. Renumbering also shifts rich runs and
    /// the caret when later numbered markers gain or lose a digit.
    func insertingListReturn(atUTF16Offset offset: Int, typingStyle: TextCharacterStyle? = nil)
        -> (content: TextContent, caretUTF16Offset: Int)? {
        let source = string as NSString
        guard listStyle != .none, offset >= 0, offset <= source.length else { return nil }
        let prefix = source.substring(to: offset)
        let paragraphsBeforeCaret = prefix.components(separatedBy: "\n")
        let lineStart = offset - ((paragraphsBeforeCaret.last ?? "") as NSString).length
        let remaining = source.substring(from: lineStart)
        let paragraph = remaining.components(separatedBy: "\n")[0]
        let markerLength = Self.markerLength(in: paragraph, style: listStyle)
        let body = (paragraph as NSString).substring(from: markerLength)
        if markerLength > 0, offset >= lineStart + markerLength,
           body.trimmingCharacters(in: .whitespaces).isEmpty {
            var result = replacingCharacters(in: NSRange(location: lineStart, length: paragraph.utf16.count),
                                             with: "", typingStyle: typingStyle)
            result.listStyle = .none
            return (result, lineStart)
        }
        let insertion = "\n" + listStyle.marker(number: paragraphsBeforeCaret.count + 1)
        let inserted = replacingCharacters(in: NSRange(location: offset, length: 0), with: insertion, typingStyle: typingStyle)
        let caret = offset + insertion.utf16.count
        guard listStyle == .numbered else { return (inserted, caret) }
        let mapped = inserted.rangeAfterApplyingListStyle(NSRange(location: caret, length: 0), newStyle: .numbered)
        return (inserted.applyingListStyle(.numbered), mapped.location)
    }

    private func boundaries(additional: [Int] = []) -> [Int] {
        let length = (string as NSString).length
        var points = Set([0, length] + additional.map { min(max(0, $0), length) })
        for run in runs where run.location >= 0 && run.location < length && run.length > 0 {
            points.insert(run.location)
            points.insert(run.location + min(run.length, length - run.location))
        }
        return points.sorted()
    }

    static func markerLength(in paragraph: String, style: TextListStyle) -> Int {
        switch style {
        case .none: return 0
        case .bullets: return paragraph.hasPrefix("• ") ? 2 : 0
        case .numbered:
            let prefix = paragraph.prefix { $0.isNumber }
            guard !prefix.isEmpty, paragraph.dropFirst(prefix.count).hasPrefix(". ") else { return 0 }
            return prefix.utf16.count + 2
        }
    }
}
