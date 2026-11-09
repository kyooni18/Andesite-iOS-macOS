import SwiftUI
import AndesiteCore

/// The sidebar: file actions on top, the vault's folder tree, and the vault
/// bar at the bottom.
struct DocumentSidebar: View {
    @Environment(VaultModel.self) private var model
    let present: (SidebarSheet) -> Void
    @State private var expandedFolders: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            SidebarActions(present: present)
            Divider()
            List(selection: selection) {
                ForEach(rows) { row in
                    DocumentTreeRow(row: row, isExpanded: expandedFolders.contains(row.id))
                        .tag(row.node.isFolder ? String?.none : String?.some(row.id))
                        .onTapGesture { if row.node.isFolder { toggle(row.id) } }
                        .contextMenu {
                            DocumentTreeContextMenu(node: row.node, present: present,
                                                    collapseAll: { expandedFolders = [] })
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
                }
            }
            .listStyle(.sidebar)
            .environment(\.sidebarRowSize, .small)
            .environment(\.defaultMinListRowHeight, DocumentTreeRow.height)
            .overlay { SidebarStatusView() }
            Divider()
            VaultBar()
        }
        .toolbar(removing: .sidebarToggle)
    }

    private var rows: [DocumentTreeRowInfo] {
        DocumentTree.visibleRows(DocumentTree.build(model.documents, emptyFolders: model.emptyFolders),
                                 expanded: expandedFolders)
    }

    private func toggle(_ folder: String) {
        if expandedFolders.remove(folder) == nil { expandedFolders.insert(folder) }
    }

    /// Selecting a document shows it in the current tab (⌘-click: a new tab).
    private var selection: Binding<String?> {
        Binding(get: { model.openDocument?.path },
                set: { path in
                    guard let path, let document = model.documents.first(where: { $0.path == path }) else { return }
                    model.open(document.id, inNewTab: NSEvent.modifierFlags.contains(.command))
                })
    }
}
