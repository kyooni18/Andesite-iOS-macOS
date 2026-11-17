import SwiftUI

/// File menu: New Document (⌘N), Open Vault (⌘O), New Tab (⌘T), Close Tab (⌘W),
/// Bookmark (⌘D), Save (⌘S).
/// View menu: Show/Hide Inspector (⌥⌘I), Graph (⌥⌘G), Local Graph (⇧⌥⌘G).
/// Window menu: Back (⌘[), Forward (⌘]), and switch tabs with ⌘1–⌘9.
struct AndesiteCommands: Commands {
    let model: VaultModel
    @FocusedValue(\.newDocumentAction) private var newDocument
    @FocusedValue(\.toggleInspectorAction) private var toggleInspector
    @FocusedValue(\.findInNoteAction) private var findInNote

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
            Button(model.isBookmarked() ? "Remove Bookmark" : "Bookmark") { model.toggleBookmark() }
                .keyboardShortcut("d")
                .disabled(!model.canBookmark())
            Divider()
            Button("Save") { Task { await model.save() } }
                .keyboardShortcut("s")
                .disabled(!model.hasUnsavedChanges && model.openDocument?.isMissing != true)
        }
        CommandGroup(after: .textEditing) {
            Button("Find in Note") { findInNote?() }
                .keyboardShortcut("f")
                .disabled(findInNote == nil)
        }
        CommandGroup(after: .sidebar) {
            Button("Show/Hide Inspector") { toggleInspector?() }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(toggleInspector == nil)
            Divider()
            Button("Graph") { model.openGraph() }
                .keyboardShortcut("g", modifiers: [.command, .option])
                .disabled(model.vaultURL == nil)
            Button("Local Graph") { model.openGraph(local: true) }
                .keyboardShortcut("g", modifiers: [.command, .option, .shift])
                .disabled(model.openDocument == nil)
            Divider()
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
            Button("Previous Tab") { model.cycleTab(by: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                .disabled(model.tabs.count < 2)
            Button("Next Tab") { model.cycleTab(by: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                .disabled(model.tabs.count < 2)
            Divider()
            ForEach(1...9, id: \.self) { number in
                Button(number == 9 ? "Show Last Tab" : "Show Tab \(number)") { model.activateTab(number: number) }
                    .keyboardShortcut(KeyEquivalent(Character(String(number))))
                    .disabled(model.tabs.isEmpty)
            }
            Divider()
        }
    }
}

extension VaultModel {
    /// ⌥⌘← / ⌥⌘→: the neighbouring tab, wrapping at the ends.
    func cycleTab(by step: Int) {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        activateTab(tabs[(index + step + tabs.count) % tabs.count].id)
    }
}

extension FocusedValues {
    /// Shows the New Document sheet; published by the main window.
    @Entry var newDocumentAction: (() -> Void)?
    /// Shows or hides the inspector; published by the main window.
    @Entry var toggleInspectorAction: (() -> Void)?
    /// Opens find-and-replace in the open note; published by the editor.
    @Entry var findInNoteAction: (() -> Void)?
}
