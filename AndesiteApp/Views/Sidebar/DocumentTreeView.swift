import SwiftUI

/// The vault's folder tree in a scroll view, with an inline row for a new
/// item and drag-and-drop moves. Dropping on empty space moves to the root.
struct DocumentTreeView: View {
    @Environment(VaultModel.self) private var model
    let present: (SidebarSheet) -> Void
    @State private var expandedFolders: Set<String> = []
    @State private var isRootTargeted = false
    @AppStorage("treeSort") private var sort = TreeOptions.Sort.name
    @AppStorage("treeReversed") private var reversed = false
    @AppStorage("treeFoldersFirst") private var foldersFirst = true
    @AppStorage("treeShowsOtherFiles") private var showsOtherFiles = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if model.newItemDraft?.folder == "" {
                    NewItemRow(depth: 0, continues: [], isLast: false)
                }
                ForEach(rows) { row in
                    DocumentTreeItem(row: row,
                                     isExpanded: expandedFolders.contains(row.id),
                                     toggle: { toggle(row.id) },
                                     present: present,
                                     collapseAll: { expandedFolders = [] })
                    if let draft = model.newItemDraft, row.node.isFolder, row.id == draft.folder + "/" {
                        NewItemRow(depth: row.depth + 1,
                                   continues: row.depth == 0 ? [] : row.continues + [!row.isLast],
                                   isLast: row.node.children?.isEmpty ?? true)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
        .scrollIndicators(.visible)
        .background(isRootTargeted ? Color.primary.opacity(0.04) : .clear)
        .dropDestination(for: String.self) { paths, _ in
            moveItems(paths, into: "")
        } isTargeted: { isRootTargeted = $0 }
        .onChange(of: model.newItemDraft) { _, draft in
            // Open the folder the new item goes into, and each folder above it.
            guard let folder = draft?.folder, !folder.isEmpty else { return }
            var prefix = ""
            for part in folder.split(separator: "/") {
                prefix += part + "/"
                expandedFolders.insert(prefix)
            }
        }
    }

    private var rows: [DocumentTreeRowInfo] {
        let options = TreeOptions(sort: sort, reversed: reversed, foldersFirst: foldersFirst, showsOtherFiles: showsOtherFiles)
        return DocumentTree.visibleRows(DocumentTree.build(model.documents, files: model.files,
                                                           emptyFolders: model.emptyFolders, options: options),
                                        expanded: expandedFolders)
    }

    private func toggle(_ folder: String) {
        if expandedFolders.remove(folder) == nil { expandedFolders.insert(folder) }
    }

    private func moveItems(_ paths: [String], into folder: String) -> Bool {
        Task { for path in paths { await model.move(path, intoFolder: folder) } }
        return !paths.isEmpty
    }
}
