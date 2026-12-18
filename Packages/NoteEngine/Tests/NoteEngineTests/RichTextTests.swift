import Foundation
import Testing
@testable import NoteEngine
#if canImport(UIKit)
import UIKit
#endif

@Suite struct RichTextTests {
    @Test func oldTextDecodesWithUnchangedAppearance() throws {
        let data = Data(##"{"string":"Old note","fontSize":23,"color":"#BE1E3D","alignment":"right"}"##.utf8)
        let content = try NoteJSON.decoder.decode(TextContent.self, from: data)
        #expect(content.string == "Old note")
        #expect(content.fontSize == 23)
        #expect(content.color == "#BE1E3D")
        #expect(content.alignment == "right")
        #expect(!content.bold && !content.italic && !content.underline && !content.strikethrough)
        #expect(content.lineSpacing == 0 && content.listStyle == .none && content.runs.isEmpty)
    }

    @Test func selectedStyleKeepsSurroundingTextAndOtherStyles() {
        let plain = TextContent(string: "Plain selected end")
        let bold = plain.applyingStyle(in: NSRange(location: 6, length: 8)) { $0.bold = true }
        let mixed = bold.applyingStyle(in: NSRange(location: 9, length: 2)) { $0.color = "#B5336D"; $0.underline = true }
        #expect(mixed.string == plain.string)
        #expect(!mixed.characterStyle.bold)
        #expect(!mixed.style(atUTF16Offset: 5).bold)
        #expect(mixed.style(atUTF16Offset: 6).bold)
        #expect(mixed.style(atUTF16Offset: 9).bold && mixed.style(atUTF16Offset: 9).underline)
        #expect(mixed.style(atUTF16Offset: 9).color == "#B5336D")
        #expect(!mixed.style(atUTF16Offset: 14).bold)
        #expect(mixed.runs.count == 3)
    }

    @Test func wholeBoxChangesPreserveExistingRichTraitsAndDefaults() throws {
        let original = TextContent(string: "First second").applyingStyle(in: NSRange(location: 6, length: 6)) { $0.italic = true }
        var formatted = original.applyingStyle(in: nil) { $0.bold = true; $0.fontName = "system-serif"; $0.fontSize = 21 }
        formatted.lineSpacing = 8
        formatted.listStyle = .bullets
        #expect(formatted.style(atUTF16Offset: 1).bold && !formatted.style(atUTF16Offset: 1).italic)
        #expect(formatted.style(atUTF16Offset: 8).bold && formatted.style(atUTF16Offset: 8).italic)
        let decoded = try NoteJSON.decoder.decode(TextContent.self, from: NoteJSON.encoder.encode(formatted))
        #expect(decoded == formatted)
        let next = decoded.defaultStyle
        #expect(next.string.isEmpty && next.runs.isEmpty)
        #expect(next.bold && next.fontName == "system-serif" && next.fontSize == 21)
        #expect(next.lineSpacing == 8 && next.listStyle == .bullets)
    }

    @Test func utf16EditingKeepsEmojiAndMovesUnchangedRuns() {
        let original = TextContent(string: "A😀 bold Z").applyingStyle(in: NSRange(location: 4, length: 4)) { $0.bold = true }
        let inserted = original.replacingCharacters(in: NSRange(location: 1, length: 2), with: "two")
        #expect(inserted.string == "Atwo bold Z")
        #expect(inserted.runs == [TextStyleRun(location: 5, length: 4, style: original.style(atUTF16Offset: 4))])
        let erased = inserted.replacingCharacters(in: NSRange(location: 6, length: 2), with: "")
        #expect(erased.string == "Atwo bd Z")
        #expect(erased.runs.first?.location == 5 && erased.runs.first?.length == 2)
        let replacement = original.replacingCharacters(in: NSRange(location: 4, length: 4), with: "new", typingStyle: TextCharacterStyle(italic: true))
        #expect(replacement.string == "A😀 new Z")
        #expect(replacement.style(atUTF16Offset: 4).italic && !replacement.style(atUTF16Offset: 4).bold)
        #expect(!replacement.style(atUTF16Offset: 8).italic)
    }

    @Test func normalizationClipsMalformedRunsAndMergesEqualNeighbors() {
        var content = TextContent(string: "abcdef")
        let bold = TextCharacterStyle(bold: true)
        content.runs = [TextStyleRun(location: -1, length: 8, style: bold),
                        TextStyleRun(location: 1, length: 2, style: bold),
                        TextStyleRun(location: 3, length: Int.max, style: bold),
                        TextStyleRun(location: Int.max, length: Int.max, style: bold)]
        content.normalizeRuns()
        #expect(content.runs == [TextStyleRun(location: 1, length: 5, style: bold)])
        #expect(content.applyingStyle(in: NSRange(location: Int.max, length: Int.max)) { $0.italic = true } == content)
    }

    @Test func listsKeepStylesConvertMarkersAndRemapCaret() {
        let original = TextContent(string: "Milk\nBread").applyingStyle(in: NSRange(location: 5, length: 5)) { $0.underline = true }
        let bullets = original.applyingListStyle(.bullets)
        #expect(bullets.string == "• Milk\n• Bread")
        #expect(bullets.style(atUTF16Offset: 9).underline)
        #expect(original.rangeAfterApplyingListStyle(NSRange(location: 10, length: 0), newStyle: .bullets) == NSRange(location: 14, length: 0))
        let numbered = bullets.applyingListStyle(.numbered)
        #expect(numbered.string == "1. Milk\n2. Bread")
        #expect(numbered.style(atUTF16Offset: 11).underline)
        #expect(numbered.applyingListStyle(.none).string == original.string)
        #expect(TextContent(string: "1. A quoted number").applyingListStyle(.none).string == "1. A quoted number")
    }

    @Test func numberedReturnInMiddleRenumbersFollowingItemsAndPreservesUnicodeStyles() throws {
        let source = TextContent(string: "😀 Milk\nBread\nTea").applyingStyle(in: NSRange(location: "😀 Milk\n".utf16.count, length: 5)) { $0.underline = true }
            .applyingListStyle(.numbered)
        let caret = "1. 😀 Milk".utf16.count
        let edit = try #require(source.insertingListReturn(atUTF16Offset: caret))
        #expect(edit.content.string == "1. 😀 Milk\n2. \n3. Bread\n4. Tea")
        #expect(edit.caretUTF16Offset == "1. 😀 Milk\n2. ".utf16.count)
        let bread = (edit.content.string as NSString).range(of: "Bread")
        #expect(edit.content.style(atUTF16Offset: bread.location).underline)
        #expect(!edit.content.style(atUTF16Offset: 3).underline)
        #expect(try NoteJSON.decoder.decode(TextContent.self, from: NoteJSON.encoder.encode(edit.content)) == edit.content)
    }

    @Test func listReturnSplitsNonemptyItemWithoutExitingAndMapsDigitGrowth() throws {
        let source = TextContent(string: (1...11).map { "Item \($0)" }.joined(separator: "\n"))
            .applyingListStyle(.numbered)
        let edit = try #require(source.insertingListReturn(atUTF16Offset: "1. Item".utf16.count))
        let lines = edit.content.string.components(separatedBy: "\n")
        #expect(lines[0] == "1. Item" && lines[1] == "2.  1")
        #expect(lines[9] == "10. Item 9" && lines[11] == "12. Item 11")
        #expect(edit.caretUTF16Offset == "1. Item\n2. ".utf16.count)
        let atMarker = try #require(source.insertingListReturn(atUTF16Offset: 3))
        #expect(atMarker.content.string.hasPrefix("1. \n2. Item 1\n3. Item 2"))
        #expect(atMarker.content.listStyle == .numbered)
        #expect(source.insertingListReturn(atUTF16Offset: Int.max)?.content == nil)
    }

    @Test(arguments: [TextListStyle.bullets, .numbered])
    func returnOnEmptyItemExitsListWithoutChangingPreviousItems(style: TextListStyle) throws {
        let source = TextContent(string: "Milk").applyingListStyle(style)
        let continued = try #require(source.insertingListReturn(atUTF16Offset: source.string.utf16.count,
            typingStyle: TextCharacterStyle(bold: true)))
        #expect(continued.content.string == source.string + "\n" + style.marker(number: 2))
        #expect(continued.content.style(atUTF16Offset: continued.caretUTF16Offset - 1).bold)
        let ended = try #require(continued.content.insertingListReturn(atUTF16Offset: continued.caretUTF16Offset))
        #expect(ended.content.string == source.string + "\n")
        #expect(ended.content.listStyle == .none)
        #expect(ended.caretUTF16Offset == source.string.utf16.count + 1)
        let typed = ended.content.replacingCharacters(in: NSRange(location: ended.caretUTF16Offset, length: 0), with: "Plain paragraph")
        #expect(typed.string == source.string + "\nPlain paragraph")
    }

#if canImport(UIKit)
    @Test func renderedAttributesAndCapturedEditsMatchSavedRuns() throws {
        let original = TextContent(string: "Plain rich", lineSpacing: 8).applyingStyle(in: NSRange(location: 6, length: 4)) {
            $0.bold = true; $0.italic = true; $0.underline = true; $0.strikethrough = true
            $0.fontName = "system-serif"; $0.fontSize = 24; $0.color = "#B5336D"
        }
        let attributed = RichTextRenderer.attributedString(for: original)
        let attributes = attributed.attributes(at: 7, effectiveRange: nil)
        let font = try #require(attributes[.font] as? UIFont)
        #expect(font.pointSize == 24)
        #expect(font.fontDescriptor.symbolicTraits.contains(.traitBold))
        #expect(font.fontDescriptor.symbolicTraits.contains(.traitItalic))
        #expect(attributes[.underlineStyle] as? Int == NSUnderlineStyle.single.rawValue)
        #expect(attributes[.strikethroughStyle] as? Int == NSUnderlineStyle.single.rawValue)
        #expect((attributes[.paragraphStyle] as? NSParagraphStyle)?.lineSpacing == 8)
        #expect(RichTextRenderer.content(from: attributed, preserving: original) == original)
        let scaled = RichTextRenderer.attributedString(for: original, scale: 2)
        #expect((scaled.attribute(.font, at: 7, effectiveRange: nil) as? UIFont)?.pointSize == 48)
        #expect((scaled.attribute(.paragraphStyle, at: 7, effectiveRange: nil) as? NSParagraphStyle)?.lineSpacing == 16)
    }
#endif
}
