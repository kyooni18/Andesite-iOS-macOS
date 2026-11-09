import SwiftUI

/// File menu: New Document (⌘N), Open Vault (⌘O), New Tab (⌘T), Close Tab (⌘W), Save (⌘S).
/// Window menu: Back (⌘[), Forward (⌘]), and switch tabs with ⌘1–⌘9.
struct AndesiteCommands: Commands {
    let model: VaultModel
    @FocusedValue(\.newDocumentAction) private var newDocument

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Document…") { newDocument?() }
                .keyboardShortcut("n")
                .disabled(newDocument == nil)
            Divider()
            Button("Open Vault…") { VaultPicker.openVault(in: model) }
                .keyboardShortcut("o")
            Button("Close Vault") { model.requestCloseVault() }
                .disabled(model.vaultURL == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("New Tab") { model.newTab() }
                .keyboardShortcut("t")
            Button("Close Tab") { model.requestCloseTab() }
                .keyboardShortcut("w")
                .disabled(model.tabs.isEmpty)
            Divider()
            Button("Save") { Task { await model.save() } }
                .keyboardShortcut("s")
                .disabled(!model.hasUnsavedChanges && model.openDocument?.isMissing != true)
        }
        CommandGroup(before: .windowList) {
            Button("Back") { model.goBack() }
                .keyboardShortcut("[")
                .disabled(!model.canGoBack)
            Button("Forward") { model.goForward() }
                .keyboardShortcut("]")
                .disabled(!model.canGoForward)
            Divider()
        }
        #if DEBUG
        CommandGroup(after: .help) {
            Button("Capture Window Snapshot") { WindowSnapshot.capture(into: model.vaultURL) }
        }
        #endif
        CommandGroup(before: .windowList) {
            ForEach(1...9, id: \.self) { number in
                Button(number == 9 ? "Show Last Tab" : "Show Tab \(number)") { model.activateTab(number: number) }
                    .keyboardShortcut(KeyEquivalent(Character(String(number))))
                    .disabled(model.tabs.isEmpty)
            }
            Divider()
        }
    }
}

extension FocusedValues {
    /// Shows the New Document sheet; published by the main window.
    @Entry var newDocumentAction: (() -> Void)?
}
