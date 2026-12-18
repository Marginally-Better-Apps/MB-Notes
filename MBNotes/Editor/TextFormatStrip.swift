import NoteEngine
import UIKit

/// Color, size, and alignment controls shown above the keyboard while typing.
final class TextFormatStrip: UIView {
    enum Change {
        case color(String)
        case size(Double)
        case alignment(String)
        case bold, italic, underline, strikethrough
        case font(String?)
        case lineSpacing(Double)
        case list(TextListStyle)
        case selectAll
        case done
    }

    private let onChange: (Change) -> Void
    private let colorButton = UIButton(type: .system)
    private let alignmentButton = UIButton(type: .system)
    private let formatButton = UIButton(type: .system)
    private let smallerButton = UIButton(type: .system)
    private let largerButton = UIButton(type: .system)

    init(onChange: @escaping (Change) -> Void) {
        self.onChange = onChange
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 48))
        autoresizingMask = .flexibleWidth
        let background = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        background.frame = bounds
        background.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(background)

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 0
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -80),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])

        colorButton.setImage(UIImage(systemName: "paintpalette"), for: .normal)
        colorButton.accessibilityLabel = "Text Color"
        colorButton.accessibilityIdentifier = "text-format-color"
        colorButton.showsMenuAsPrimaryAction = true
        colorButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        colorButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        stack.addArrangedSubview(colorButton)
        smallerButton.setImage(UIImage(systemName: "textformat.size.smaller"), for: .normal)
        smallerButton.addAction(UIAction { [weak self] _ in self?.onChange(.size(-2)) }, for: .primaryActionTriggered)
        smallerButton.accessibilityLabel = "Smaller Text"
        smallerButton.accessibilityIdentifier = "text-format-smaller"
        largerButton.setImage(UIImage(systemName: "textformat.size.larger"), for: .normal)
        largerButton.addAction(UIAction { [weak self] _ in self?.onChange(.size(2)) }, for: .primaryActionTriggered)
        largerButton.accessibilityLabel = "Larger Text"
        largerButton.accessibilityIdentifier = "text-format-larger"
        for button in [smallerButton, largerButton] {
            button.widthAnchor.constraint(equalToConstant: 44).isActive = true
            button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        }
        stack.addArrangedSubview(smallerButton)
        stack.addArrangedSubview(largerButton)

        alignmentButton.accessibilityLabel = "Text Alignment"
        alignmentButton.accessibilityIdentifier = "text-format-alignment"
        alignmentButton.showsMenuAsPrimaryAction = true
        alignmentButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        alignmentButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        stack.addArrangedSubview(alignmentButton)
        formatButton.setImage(UIImage(systemName: "bold.italic.underline"), for: .normal)
        formatButton.accessibilityLabel = "Text Format"
        formatButton.accessibilityIdentifier = "text-format-options"
        formatButton.showsMenuAsPrimaryAction = true
        formatButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        formatButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        stack.addArrangedSubview(formatButton)
        let doneTraceID = TextDoneEventDiagnostics.makeIdentity()
        let done = UIButton(type: .system, primaryAction: UIAction(title: "Done") { [weak self] action in
            TextDoneEventDiagnostics.record("primary-closure-entry", identity: doneTraceID,
                                            button: action.sender as? UIButton, strip: self)
            self?.traceDone("activated")
            self?.onChange(.done)
        })
        TextDoneEventDiagnostics.install(on: done, strip: self, identity: doneTraceID)
        done.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        done.translatesAutoresizingMaskIntoConstraints = false
        done.accessibilityIdentifier = "text-format-done"
        addSubview(done)
        NSLayoutConstraint.activate([
            done.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -12),
            done.centerYAnchor.constraint(equalTo: centerYAnchor),
            done.widthAnchor.constraint(equalToConstant: 60),
            done.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func traceDone(_ event: String) {
        if Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES" {
            print("[Canvas interaction] Text Done \(event)")
        }
    }

    func update(text: TextContent, style: TextCharacterStyle, selectedCharacters: Int = 0) {
        let color = style.color
        let alignment = text.alignment
        colorButton.tintColor = .label
        colorButton.accessibilityValue = ElementView.textColors.first { $0.hex.caseInsensitiveCompare(color) == .orderedSame }?.name ?? color
        colorButton.menu = ElementView.colorMenu(current: color) { [weak self] hex in self?.onChange(.color(hex)) }
        smallerButton.accessibilityValue = "\(Int(style.fontSize)) points"
        largerButton.accessibilityValue = smallerButton.accessibilityValue
        alignmentButton.setImage(UIImage(systemName: "text.align" + alignment), for: .normal)
        alignmentButton.accessibilityValue = alignment.capitalized
        alignmentButton.menu = UIMenu(title: "Alignment", children: ["left", "center", "right"].map { value in
            UIAction(title: value.capitalized, image: UIImage(systemName: "text.align" + value), state: value == alignment ? .on : .off) { [weak self] _ in
                self?.onChange(.alignment(value))
            }
        })
        let fontName = Self.fonts.first { $0.value == style.fontName }?.title ?? style.fontName ?? "System"
        let styles = [(style.bold, "Bold"), (style.italic, "Italic"), (style.underline, "Underline"), (style.strikethrough, "Strikethrough")]
            .filter(\.0).map(\.1)
        formatButton.accessibilityValue = ([fontName, "\(Int(style.fontSize)) points"] + styles
            + [text.listStyle.rawValue, "\(Int(text.lineSpacing)) point line spacing", selectedCharacters > 0 ? "\(selectedCharacters) selected" : "Whole text box"]).joined(separator: ", ")
        func action(_ title: String, image: String, selected: Bool, change: Change) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: image), state: selected ? .on : .off) { [weak self] _ in self?.onChange(change) }
        }
        let styleMenu = UIMenu(options: .displayInline, children: [
            action("Bold", image: "bold", selected: style.bold, change: .bold),
            action("Italic", image: "italic", selected: style.italic, change: .italic),
            action("Underline", image: "underline", selected: style.underline, change: .underline),
            action("Strikethrough", image: "strikethrough", selected: style.strikethrough, change: .strikethrough),
        ])
        let fonts = UIMenu(title: "Font", image: UIImage(systemName: "textformat"), children: Self.fonts.map { font in
            UIAction(title: font.title, state: style.fontName == font.value ? .on : .off) { [weak self] _ in self?.onChange(.font(font.value)) }
        })
        let spacing = UIMenu(title: "Line Spacing", image: UIImage(systemName: "line.3.horizontal"), children: [0.0, 4, 8, 12].map { value in
            UIAction(title: value == 0 ? "Default" : "\(Int(value)) Points", state: text.lineSpacing == value ? .on : .off) { [weak self] _ in self?.onChange(.lineSpacing(value)) }
        })
        let lists = UIMenu(title: "Lists", image: UIImage(systemName: "list.bullet"), children: [
            action("No List", image: "text.alignleft", selected: text.listStyle == .none, change: .list(.none)),
            action("Bulleted List", image: "list.bullet", selected: text.listStyle == .bullets, change: .list(.bullets)),
            action("Numbered List", image: "list.number", selected: text.listStyle == .numbered, change: .list(.numbered)),
        ])
        let selection = UIAction(title: "Select All Text", image: UIImage(systemName: "selection.pin.in.out")) { [weak self] _ in self?.onChange(.selectAll) }
        formatButton.menu = UIMenu(title: selectedCharacters > 0 ? "Selected Text" : "Text Box", children: [styleMenu, fonts, spacing, lists, selection])
    }

    private static let fonts: [(title: String, value: String?)] = [
        ("System", nil), ("Rounded", "system-rounded"), ("Serif", "system-serif"), ("Monospaced", "system-monospaced"),
    ]
}
