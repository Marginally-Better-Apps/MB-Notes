import SwiftUI

struct PackLinkSheet: View {
    var install: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Pack Link").font(.subheadline).foregroundStyle(.secondary)
                        TextField("https://example.com/pack.mbpack", text: $link)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .focused($focused)
                            .submitLabel(.go)
                            .onSubmit(add)
                            .accessibilityIdentifier("pack-link-field")
                    }
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(.red)
                            .accessibilityIdentifier("pack-link-error")
                    }
                } footer: { Text("Paste the HTTPS link to a pack. You can review its contents before installing.") }
            }
            .navigationTitle("Add Pack from Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add).accessibilityIdentifier("pack-link-add")
                }
            }
            .defaultFocus($focused, true)
        }
    }

    private func add() {
        let value = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: value), components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty, let url = components.url else {
            error = "Enter a valid HTTPS link to a pack."
            return
        }
        install(url)
        dismiss()
    }
}
