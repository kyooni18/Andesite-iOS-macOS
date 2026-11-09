import SwiftUI

/// File menu commands: New Document (⌘N), Open Vault (⌘O), Close Vault, Save (⌘S).
struct AndesiteCommands: Commands {
    let model: VaultModel
    @FocusedValue(\.newDocumentAction) private var newDocument

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Document…") { newDocument?() }
                .keyboardShortcut("n")
                .disabled(model.vaultURL == nil || newDocument == nil)
            Divider()
            Button("Open Vault…") { openVault() }
                .keyboardShortcut("o")
            Button("Close Vault") { model.requestCloseVault() }
                .disabled(model.vaultURL == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { Task { await model.save() } }
                .keyboardShortcut("s")
                .disabled(!model.hasUnsavedChanges && model.openDocument?.isMissing != true)
        }
    }

    private func openVault() {
        Task {
            if let url = await VaultPicker.chooseVault() { model.requestOpenVault(url) }
        }
    }
}

extension FocusedValues {
    /// Shows the New Document sheet; published by the main window.
    @Entry var newDocumentAction: (() -> Void)?
}
