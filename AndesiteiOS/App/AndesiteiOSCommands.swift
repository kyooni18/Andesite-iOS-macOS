import SwiftUI
import AndesiteCore

/// Keyboard shortcuts on iPad (shown when ⌘ is held, and in the menu bar).
struct AndesiteiOSCommands: Commands {
    let state: AppState

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Note") { newNote() }
                .keyboardShortcut("n")
                .disabled(state.model.vaultURL == nil)
            Button("New Folder") {
                state.model.beginNewItem(.folder)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(state.model.vaultURL == nil)
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { Task { await state.model.save() } }
                .keyboardShortcut("s")
                .disabled(state.model.openDocument == nil)
            Button(state.model.isBookmarked() ? "Remove Bookmark" : "Bookmark") { state.model.toggleBookmark() }
                .keyboardShortcut("d")
                .disabled(!state.model.canBookmark())
        }
        CommandMenu("Go") {
            Button("Back") { state.model.goBack() }
                .keyboardShortcut("[")
                .disabled(!state.model.canGoBack)
            Button("Forward") { state.model.goForward() }
                .keyboardShortcut("]")
                .disabled(!state.model.canGoForward)
            Divider()
            Button("Graph") { state.showGraph() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(state.model.vaultURL == nil)
            Button("Local Graph") {
                if let id = state.model.openDocument?.id { state.showLocalGraph(id) }
            }
            .keyboardShortcut("g", modifiers: [.command, .option, .shift])
            .disabled(state.model.openDocument == nil)
            Button("Inspector") { withAnimation(WorkspaceView.panel) { state.showsInspector.toggle() } }
                .keyboardShortcut("i", modifiers: [.command, .option])
            Divider()
            Button("New Tab") { state.newTab() }
                .keyboardShortcut("t")
                .disabled(state.model.vaultURL == nil)
            Button("Close Tab") { state.model.requestCloseTab() }
                .keyboardShortcut("w")
                .disabled(state.model.vaultURL == nil)
            Button("Next Tab") { state.cycleTab(by: 1) }
                .keyboardShortcut(.tab, modifiers: .control)
            Button("Previous Tab") { state.cycleTab(by: -1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Button("Show All Tabs") { state.showsTabOverview.toggle() }
                .keyboardShortcut("\\", modifiers: [.command, .shift])
                .disabled(state.model.vaultURL == nil)
            Divider()
            Button("Sidebar") { withAnimation(WorkspaceView.panel) { state.showsSidebar.toggle() } }
                .keyboardShortcut("s", modifiers: [.command, .control])
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { state.showsSettings = true }
                .keyboardShortcut(",")
        }
    }

    private func newNote() {
        Task {
            await state.model.createUntitledDocument(in: state.model.currentFolder)
            state.showEditor()
        }
    }
}
