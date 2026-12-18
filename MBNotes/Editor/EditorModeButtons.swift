import SwiftUI

struct EditorModeButtons: View {
    @Binding var mode: EditorMode
    var identifierPrefix: String
    var activeToolTitle: String? = nil
    var onFinishTool: (() -> Void)?
    @Environment(\.theme) private var theme
    var body: some View {
        ForEach(EditorMode.allCases) { item in
            Button {
                if Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES" {
                    print("[Canvas interaction] Mode action \(identifierPrefix)\(item.rawValue)")
                }
                if activeToolTitle != nil { onFinishTool?() }
                mode = item
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: item.systemImage).font(.system(size: 17))
                    Text(item.title).font(.caption.weight(mode == item && activeToolTitle == nil ? .semibold : .regular))
                }
                    .frame(minWidth: 56, minHeight: 44)
                    .padding(.horizontal, 4)
                    .foregroundStyle(mode == item && activeToolTitle == nil ? theme.accent : .primary)
                    .background(mode == item && activeToolTitle == nil ? theme.accent.opacity(0.1) : .clear, in: .rect(cornerRadius: 8))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(mode == item && activeToolTitle == nil ? .isSelected : [])
            .accessibilityIdentifier(identifierPrefix + item.rawValue)
        }
    }
}

/// Short landscape screens give the software keyboard room while formatting stays visible.
struct EditorToolStrip<Actions: View>: View {
    @Binding var mode: EditorMode
    var identifierPrefix: String
    var isHidden = false
    var onClose: (() -> Void)?
    var activeToolTitle: String? = nil
    var onFinishTool: (() -> Void)?
    @ViewBuilder var actions: () -> Actions
    @ScaledMetric(relativeTo: .caption) private var modeLineHeight: CGFloat = 16

    private var rowHeight: CGFloat { max(44, modeLineHeight + 22) }

    var body: some View {
        Group {
            if !isHidden {
                tools
            }
        }
    }

    private var tools: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                modes
                dismissalSpace
                actionRow.fixedSize(horizontal: true, vertical: false)
            }
            VStack(spacing: 0) {
                scrollableRow(identifier: identifierPrefix + "row") { modes }
                Divider()
                scrollableRow(identifier: identifierPrefix + "actions-row") { actionRow }
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 48)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var modes: some View {
        HStack(spacing: 4) {
            EditorModeButtons(mode: $mode, identifierPrefix: identifierPrefix,
                activeToolTitle: activeToolTitle, onFinishTool: onFinishTool)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    /// Keep dismissal recognizers off buttons and document input. A narrow
    /// layout still has a blank area after each horizontally scrolling row.
    private var dismissalSpace: some View {
        Spacer(minLength: 16)
            .frame(height: rowHeight)
            .contentShape(.rect)
            .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
                guard value.translation.height >= 120,
                      value.translation.height > abs(value.translation.width) * 2 else { return }
                onClose?()
            })
    }

    private func scrollableRow<Row: View>(identifier: String, @ViewBuilder content: @escaping () -> Row) -> some View {
        GeometryReader { geometry in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    content()
                    dismissalSpace
                }
                .frame(minWidth: geometry.size.width)
            }
            .accessibilityIdentifier(identifier)
        }
        .frame(height: rowHeight)
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            if let activeToolTitle {
                Text(activeToolTitle).font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier(identifierPrefix + "active-tool")
                Button(action: { onFinishTool?() }) {
                    Text("Done").fontWeight(.semibold)
                        .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Finish " + activeToolTitle)
                .accessibilityIdentifier(identifierPrefix + "finish-tool")
            } else { actions() }
        }
            .font(.subheadline)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
    }
}
