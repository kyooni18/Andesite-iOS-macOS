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
        // No title: the sidebar header and the tab strip draw the title-bar row.
        .toolbar(removing: .title)
        .toolbar {
            // An empty, invisible item keeps the full-height title bar, so the
            // window controls sit inset and level with the sidebar header and
            // the tab strip, which draw themselves in that row.
            ToolbarItem {
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        // Let the tab strip, drawn under the title bar, show through.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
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
