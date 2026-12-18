import SwiftUI

/// A measured header keeps navigation and history accessible above the keyboard.
struct EditorNavigationBar<Leading: View, Title: View, Trailing: View>: View {
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var title: () -> Title
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 0) {
            leading()
            Spacer(minLength: 8)
            title()
            Spacer(minLength: 8)
            HStack(spacing: 0, content: trailing)
        }
        .font(.system(size: 17))
        .padding(.horizontal, 8)
        .frame(minHeight: 44)
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .background(.bar)
    }
}
