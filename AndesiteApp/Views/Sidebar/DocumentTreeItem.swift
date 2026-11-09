import SwiftUI

/// A tree row's behaviour: click to open a document (⌘-click: new tab) or
/// toggle a folder, highlight for the open document, drag to move, and
/// folders accept drops.
struct DocumentTreeItem: View {
    @Environment(VaultModel.self) private var model
    let row: DocumentTreeRowInfo
    let isExpanded: Bool
    let toggle: () -> Void
    let present: (SidebarSheet) -> Void
    let collapseAll: () -> Void
    @State private var isHovering = false
    @State private var isTargeted = false

    var body: some View {
        DocumentTreeRow(row: row, isExpanded: isExpanded, highlight: background)
            .onHover { isHovering = $0 }
            .onTapGesture(perform: activate)
            .draggable(path) {
                Text(row.node.name)
                    .font(.system(size: 13))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
            }
            .dropDestination(for: String.self) { paths, _ in
                guard row.node.isFolder else { return false }
                Task { for dragged in paths { await model.move(dragged, intoFolder: path) } }
                return !paths.isEmpty
            } isTargeted: { isTargeted = $0 && row.node.isFolder }
            .contextMenu {
                DocumentTreeContextMenu(node: row.node, present: present, collapseAll: collapseAll)
            }
    }

    /// The vault-relative path, without a folder's trailing slash.
    private var path: String {
        row.node.isFolder ? String(row.id.dropLast()) : row.id
    }

    private var isSelected: Bool {
        row.node.documentID != nil && row.node.documentID == model.openDocument?.id
    }

    private var background: AnyShapeStyle {
        if isTargeted || isSelected { return AnyShapeStyle(.tint.opacity(0.25)) }
        return AnyShapeStyle(Color.primary.opacity(isHovering ? 0.06 : 0))
    }

    private func activate() {
        if let id = row.node.documentID {
            model.open(id, inNewTab: NSEvent.modifierFlags.contains(.command))
        } else {
            toggle()
        }
    }
}
