import SwiftUI

/// The tab strip (in the title-bar row) above the active tab's document,
/// or the available actions for an empty tab.
struct DetailView: View {
    @Environment(VaultModel.self) private var model
    let createDocument: () -> Void
    /// Set only while the sidebar is hidden, so it can be shown again.
    let toggleSidebar: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            TabBar(showSidebar: toggleSidebar)
            if model.openDocument != nil {
                DocumentEditorView()
            } else {
                EmptyEditorView(createDocument: createDocument)
            }
        }
        // The strip takes the title-bar row itself.
        .ignoresSafeArea(edges: .top)
    }
}
