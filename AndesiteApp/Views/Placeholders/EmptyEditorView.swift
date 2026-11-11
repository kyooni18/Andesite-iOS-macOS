import SwiftUI

/// Shown in an empty tab: document and graph actions, then vault management.
struct EmptyEditorView: View {
    @Environment(VaultModel.self) private var model
    let createDocument: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("New Tab")
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
                .accessibilityAddTraits(.isHeader)

            if model.vaultURL != nil {
                ActionRow(title: "New Document…", shortcut: "⌘N", action: createDocument)
                ActionRow(title: "Open Graph", shortcut: "⌥⌘G") { model.openGraph() }

                Divider()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 10)

                ActionRow(title: "Open Another Vault…", shortcut: "⌘O") { VaultPicker.openVault(in: model) }
                ActionRow(title: "Close Vault", shortcut: nil) { model.requestCloseVault() }
            } else {
                ActionRow(title: "Open Vault…", shortcut: "⌘O") { VaultPicker.openVault(in: model) }
            }
        }
        .frame(maxWidth: 320)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }
}

/// A text-only action with its keyboard shortcut.
private struct ActionRow: View {
    let title: LocalizedStringKey
    let shortcut: String?
    let action: () -> Void
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                Text(title)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let shortcut {
                    Text(shortcut)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .accessibilityHidden(true)
                }
            }
            .font(.body)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(isHovering ? 0.06 : 0)))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(isFocused ? Color.accentColor : .clear, lineWidth: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .foregroundStyle(.primary)
        .accessibilityLabel(Text(title))
        .onHover { isHovering = $0 }
    }
}
