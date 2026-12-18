#if canImport(UIKit)
import UIKit

/// The same attributes drive editable text, thumbnails, and exported PDF text.
public enum RichTextRenderer {
    private static let storedStyle = NSAttributedString.Key("mbnotes.characterStyle")

    public static func attributedString(for text: TextContent, scale: CGFloat = 1) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        switch text.alignment {
        case "center": paragraph.alignment = .center
        case "right": paragraph.alignment = .right
        default: paragraph.alignment = .left
        }
        paragraph.lineSpacing = CGFloat(max(0, min(40, text.lineSpacing))) * scale
        var base = attributes(for: text.characterStyle, scale: scale)
        base[.paragraphStyle] = paragraph
        let result = NSMutableAttributedString(string: text.string, attributes: base)
        let length = result.length
        for run in text.runs where run.location >= 0 && run.location < length && run.length > 0 {
            let range = NSRange(location: run.location, length: min(run.length, length - run.location))
            result.addAttributes(attributes(for: run.style, scale: scale), range: range)
        }
        return result
    }

    public static func attributes(for style: TextCharacterStyle, scale: CGFloat = 1) -> [NSAttributedString.Key: Any] {
        let size = CGFloat(max(1, min(1024, style.fontSize))) * scale
        var font: UIFont
        switch style.fontName {
        case "system-rounded": font = UIFont(descriptor: UIFont.systemFont(ofSize: size).fontDescriptor.withDesign(.rounded) ?? UIFont.systemFont(ofSize: size).fontDescriptor, size: size)
        case "system-serif": font = UIFont(descriptor: UIFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif) ?? UIFont.systemFont(ofSize: size).fontDescriptor, size: size)
        case "system-monospaced": font = .monospacedSystemFont(ofSize: size, weight: .regular)
        default: font = style.fontName.flatMap { UIFont(name: $0, size: size) } ?? .systemFont(ofSize: size)
        }
        var traits = font.fontDescriptor.symbolicTraits
        // Legacy notes may name a bold/italic face directly. Keep those intrinsic
        // traits; the new family choices begin with a regular system descriptor.
        if style.bold { traits.insert(.traitBold) }
        if style.italic { traits.insert(.traitItalic) }
        if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) { font = UIFont(descriptor: descriptor, size: size) }
        let color = ColorSpec.hex(style.color).map { UIColor(cgColor: $0) } ?? .black
        var result: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: color,
            .underlineStyle: style.underline ? NSUnderlineStyle.single.rawValue : 0,
            .strikethroughStyle: style.strikethrough ? NSUnderlineStyle.single.rawValue : 0,
        ]
        // UIKit carries this attribute while characters move through edits. It
        // retains the chosen font family instead of storing an SF internal name.
        if let data = try? NoteJSON.encoder.encode(style) { result[storedStyle] = data }
        return result
    }

    public static func style(from attributes: [NSAttributedString.Key: Any], fallback: TextCharacterStyle) -> TextCharacterStyle {
        if let data = attributes[storedStyle] as? Data,
           let style = try? NoteJSON.decoder.decode(TextCharacterStyle.self, from: data) { return style }
        var style = fallback
        if let font = attributes[.font] as? UIFont {
            style.fontName = font.fontName
            style.fontSize = Double(font.pointSize)
            style.bold = font.fontDescriptor.symbolicTraits.contains(.traitBold)
            style.italic = font.fontDescriptor.symbolicTraits.contains(.traitItalic)
        }
        if let color = attributes[.foregroundColor] as? UIColor {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            if color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
                style.color = String(format: "#%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
            }
        }
        style.underline = (attributes[.underlineStyle] as? Int ?? 0) != 0
        style.strikethrough = (attributes[.strikethroughStyle] as? Int ?? 0) != 0
        return style
    }

    public static func content(from attributedString: NSAttributedString, preserving base: TextContent) -> TextContent {
        var result = base
        result.string = attributedString.string
        result.runs = []
        attributedString.enumerateAttributes(in: NSRange(location: 0, length: attributedString.length)) { attributes, range, _ in
            let style = style(from: attributes, fallback: base.characterStyle)
            if style != base.characterStyle { result.runs.append(TextStyleRun(location: range.location, length: range.length, style: style)) }
        }
        result.normalizeRuns()
        return result
    }
}
#endif
