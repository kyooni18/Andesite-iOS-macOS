import SwiftUI

/// The active tab's document, or the available actions for an empty tab.
/// The sidebar toggle and the tabs sit in the title-bar row.
struct DetailView: View {
    @Environment(VaultModel.self) private var model
    let createDocument: () -> Void
    let toggleSidebar: () -> Void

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
                    PlainIconButton(systemImage: "sidebar.left", help: "Toggle Sidebar", action: toggleSidebar)
                    TabBar()
                }
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }
}
