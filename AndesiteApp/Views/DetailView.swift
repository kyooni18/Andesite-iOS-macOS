import SwiftUI

/// The active tab's document, or the available actions for an empty tab.
/// The tabs sit in the title-bar row (with the sidebar toggle while the
/// sidebar is hidden).
struct DetailView: View {
    @Environment(VaultModel.self) private var model
    let createDocument: () -> Void
    /// Set only while the sidebar is hidden, so it can be shown again.
    let toggleSidebar: (() -> Void)?

    var body: some View {
        Group {
            if model.openDocument != nil {
                DocumentEditorView()
            } else {
                EmptyEditorView(createDocument: createDocument)
            }
        }
        .toolbar {
            // Plain controls in the title-bar row, without the toolbar's glass.
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 6) {
                    if let toggleSidebar {
                        PlainIconButton(systemImage: "sidebar.left", help: "Show Sidebar", action: toggleSidebar)
                    }
                    TabBar()
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }
}
