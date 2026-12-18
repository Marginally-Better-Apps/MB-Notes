import SwiftUI

/// Presents background shortcuts as native vertical actions without moving the library.
struct LibraryBackgroundActions: View {
    var enabled: Bool
    var itemFrames: [CGRect]
    var actions: [LibraryCreationActions.Action]
    var quickNote: () -> Void
    @State private var menuPoint = CGPoint.zero
    @State private var showsMenu = false

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                LibraryBlankSpace(enabled: enabled && !showsMenu, itemFrames: itemFrames,
                                  onLongPress: { point in
                    menuPoint = point
                    showsMenu = true
                }, quickNote: quickNote)
                Color.clear
                    .frame(width: 1, height: 1)
                    .offset(x: max(1, min(menuPoint.x, geometry.size.width - 1)),
                            y: max(1, min(menuPoint.y, geometry.size.height - 1)))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .confirmationDialog("Create", isPresented: $showsMenu, titleVisibility: .visible) {
                        ForEach(actions) { action in
                            Button(action.title) {
                                showsMenu = false
                                action.perform()
                            }
                            .accessibilityIdentifier("library-background-create-" + action.id)
                        }
                        Button("Cancel", role: .cancel) {}
                    }
            }
        }
    }
}
