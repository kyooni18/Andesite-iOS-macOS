import SwiftUI

/// A tree row's behaviour: click to open a document (⌘-click: new tab) or
/// toggle a folder, highlight for the open document, drag to move, and
/// folders accept drops.
struct DocumentTreeItem: View {
    @Environment(VaultModel.self) private var model
    #if os(iOS)
    @Environment(AppState.self) private var state
    #endif
    let row: DocumentTreeRowInfo
    let isExpanded: Bool
    let toggle: () -> Void
    #if os(macOS)
    let present: (SidebarSheet) -> Void
    #endif
    let collapseAll: () -> Void
    @State private var isHovering = false
    @State private var isTargeted = false

    var body: some View {
        DocumentTreeRow(row: row, isExpanded: isExpanded, highlight: background)
            .onHover { hovering in withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering } }
            .onTapGesture(perform: activate)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { activate() }
            .accessibilityValue(row.node.isFolder ? (isExpanded ? Text("Expanded") : Text("Collapsed")) : Text(""))
            .draggable(path) {
                Text(row.node.name)
                    .font(.system(size: 13))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
            }
            .dropDestination(for: String.self) { paths, _ in
                let paths = paths.filter { !BookmarkDrag.isBookmark($0) }
                guard row.node.isFolder else { return false }
                Task { for dragged in paths { await model.move(dragged, intoFolder: path) } }
                return !paths.isEmpty
            } isTargeted: { isTargeted = $0 && row.node.isFolder }
            .contextMenu {
                #if os(macOS)
                DocumentTreeContextMenu(node: row.node, present: present, collapseAll: collapseAll)
                #else
                NodeActions(node: row.node)
                #endif
            }
    }

    /// The vault-relative path, without a folder's trailing slash.
    private var path: String {
        row.node.isFolder ? String(row.id.dropLast()) : row.id
    }

    private var isSelected: Bool {
        row.node.documentID != nil && row.node.documentID == model.openDocument?.id
    }

    private var isSelectedFolder: Bool {
        row.node.isFolder && model.selectedFolder == path
    }

    /// The open document is accented; a selected folder gets a neutral fill.
    private var background: AnyShapeStyle {
        if isTargeted || isSelected { return AnyShapeStyle(.tint.opacity(0.25)) }
        if isSelectedFolder { return AnyShapeStyle(Color.primary.opacity(0.1)) }
        return AnyShapeStyle(Color.primary.opacity(isHovering ? 0.06 : 0))
    }

    private func activate() {
        if let id = row.node.documentID {
            #if os(macOS)
            model.open(id, inNewTab: NSEvent.modifierFlags.contains(.command))
            #else
            state.openDocument(id)
            #endif
        } else if row.node.isOtherFile {
            model.openInDefaultApp(row.id)
        } else {
            model.selectedFolder = path
            toggle()
        }
    }
}
