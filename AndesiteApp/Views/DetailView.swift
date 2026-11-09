import SwiftUI

/// The tab strip (in the title-bar row) above the active tab's document or
/// graph, or the available actions for an empty tab.
struct DetailView: View {
    @Environment(VaultModel.self) private var model
    let createDocument: () -> Void
    /// Set only while the sidebar is hidden, so it can be shown again.
    let toggleSidebar: (() -> Void)?
    /// Set only while the inspector is hidden.
    let toggleInspector: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            TabBar(showSidebar: toggleSidebar, showInspector: toggleInspector)
            if let tab = model.activeTab, let graph = tab.graph {
                GraphTabView(tabID: tab.id, graph: graph)
                    .id(tab.id)
            } else if model.openDocument != nil {
                DocumentEditorView()
            } else {
                EmptyEditorView(createDocument: createDocument)
            }
        }
    }
}
