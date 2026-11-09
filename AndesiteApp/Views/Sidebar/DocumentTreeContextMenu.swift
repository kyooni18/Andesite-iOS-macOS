import SwiftUI

/// What the sidebar asks the window to present.
enum SidebarSheet: Identifiable {
    case create(NewItemKind, folder: String)
    case move(path: String)

    var id: String {
        switch self {
        case .create(let kind, let folder): "create-\(kind.rawValue)-\(folder)"
        case .move(let path): "move-\(path)"
        }
    }
}

/// The context menu of a document or folder in the tree.
struct DocumentTreeContextMenu: View {
    @Environment(VaultModel.self) private var model
    let node: DocumentNode
    let present: (SidebarSheet) -> Void
    let collapseAll: () -> Void

    var body: some View {
        if let id = node.documentID {
            Button("Open in New Tab") { model.open(id, inNewTab: true) }
            Divider()
        }
        Button("New Document Here…") { present(.create(.document, folder: folder)) }
        Button("New Folder Here…") { present(.create(.folder, folder: folder)) }
        Divider()
        Button(node.isFolder ? "Move Folder…" : "Move…") { present(.move(path: path)) }
        if node.isFolder {
            Divider()
            Button("Collapse All", action: collapseAll)
        }
    }

    /// The vault-relative path, without a folder's trailing slash.
    private var path: String {
        node.isFolder ? String(node.id.dropLast()) : node.id
    }

    /// Where "Here" is: the folder itself, or the document's folder.
    private var folder: String {
        if node.isFolder { return path }
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[..<slash])
    }
}
