import SwiftUI

/// The main window: the document tree beside the tabbed editor.
struct ContentView: View {
    @Environment(VaultModel.self) private var model
    @State private var sheet: SidebarSheet?
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            DocumentSidebar(present: { sheet = $0 }, toggleSidebar: toggleSidebar)
                .navigationSplitViewColumnWidth(min: 180, ideal: 240, max: 400)
        } detail: {
            DetailView(createDocument: createDocument,
                       toggleSidebar: showSidebarAction)
        }
        .frame(minWidth: 700, minHeight: 420)
        // No title or toolbar items besides the tabs, which sit in the
        // title-bar row beside the window controls.
        .toolbar(removing: .title)
        .navigationTitle(model.openDocument?.title ?? model.vaultName ?? "Andesite")
        .focusedSceneValue(\.newDocumentAction, newDocumentAction)
        .sheet(item: $sheet, content: sheetContent)
        .unsavedChangesAlert()
        .errorAlert()
    }

    @ViewBuilder private func sheetContent(_ sheet: SidebarSheet) -> some View {
        switch sheet {
        case .move(let path): MoveSheet(path: path)
        }
    }

    private var newDocumentAction: (() -> Void)? {
        model.vaultURL == nil ? nil : { createDocument() }
    }

    private func createDocument() {
        model.beginNewItem(.document)
    }

    /// Offered beside the tabs only while the sidebar is hidden.
    private var showSidebarAction: (() -> Void)? {
        columns == .detailOnly ? { toggleSidebar() } : nil
    }

    private func toggleSidebar() {
        withAnimation { columns = columns == .detailOnly ? .all : .detailOnly }
    }
}
