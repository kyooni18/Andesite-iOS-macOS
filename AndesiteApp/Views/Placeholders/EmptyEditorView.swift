import SwiftUI

/// Shown when no document is open: the actions available right now.
struct EmptyEditorView: View {
    @Environment(VaultModel.self) private var model
    let createDocument: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if model.vaultURL != nil {
                ActionRow(title: "New Document", shortcut: "⌘N", action: createDocument)
                ActionRow(title: "Open Another Vault…", shortcut: "⌘O") { VaultPicker.openVault(in: model) }
                ActionRow(title: "Close Vault", shortcut: nil) { model.requestCloseVault() }
            } else {
                ActionRow(title: "Open Vault…", shortcut: "⌘O") { VaultPicker.openVault(in: model) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }
}

/// A text-only action with its keyboard shortcut.
private struct ActionRow: View {
    let title: LocalizedStringKey
    let shortcut: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer(minLength: 24)
                if let shortcut {
                    Text(shortcut).foregroundStyle(.tertiary)
                }
            }
            .font(.system(size: 13))
            .frame(width: 220)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
    }
}
