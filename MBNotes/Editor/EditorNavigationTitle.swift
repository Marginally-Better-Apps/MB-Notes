import SwiftUI

/// Uses the space between navigation and history while retaining the full accessible title.
struct EditorNavigationTitle: View {
    let title: String
    let detail: String
    var showsMenu = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 4) {
            Text(title.isEmpty ? "Untitled" : title)
                .font(.headline)
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 0.6 : 1)
            if showsMenu {
                Image(systemName: "chevron.down").font(.system(size: 17))
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: 220)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.isEmpty ? "Untitled" : title)
        .accessibilityValue(detail)
        .accessibilityIdentifier("editor-navigation-title")
    }
}
