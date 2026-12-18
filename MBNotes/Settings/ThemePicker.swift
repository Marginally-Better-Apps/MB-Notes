import SwiftUI

/// Pick a color theme. The app re-tints immediately; the icon changes once, on the way out.
struct ThemePicker: View {
    var onIconError: ((String) -> Void)?
    @AppStorage(AppTheme.storageKey) private var themeID = AppTheme.default.rawValue
    @AppStorage(AppTheme.matchIconKey) private var matchIcon = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var iconError: String?

    var body: some View {
        List {
            Section {
                ForEach(AppTheme.allCases) { theme in
                    Button { themeID = theme.rawValue } label: {
                        HStack(spacing: 14) {
                            Image(theme.previewImage)
                                .resizable()
                                .frame(width: 44, height: 44)
                                .clipShape(.rect(cornerRadius: 44 * 0.2237, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 44 * 0.2237, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                            Text(theme.name)
                            Spacer()
                            HStack(spacing: 4) {
                                Circle().fill(Color(hex: theme.light.accent)).frame(width: 14, height: 14)
                                Circle().fill(Color(hex: theme.light.secondaryAccent)).frame(width: 14, height: 14)
                            }
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.tint)
                                .opacity(themeID == theme.rawValue ? 1 : 0)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(themeID == theme.rawValue ? .isSelected : [])
                }
            } footer: {
                if let iconError {
                    Text(iconError)
                } else if matchIcon {
                    Text("The app icon follows the theme. iOS will confirm the icon change when you leave this screen.")
                }
            }
        }
        .navigationTitle("Theme")
        .sensoryFeedback(.selection, trigger: themeID)
        .onDisappear(perform: applyIcon)
    }

    private func applyIcon() {
        guard scenePhase == .active else { return }
        (AppTheme(rawValue: themeID) ?? .default).applyIconIfNeeded { error in
            Task { @MainActor in
                iconError = error?.localizedDescription
                if let error { onIconError?(error.localizedDescription) }
            }
        }
    }
}
