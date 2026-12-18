import SwiftUI
import AndesiteCore

/// The vault's folder tree in a scroll view, with an inline row for a new
/// item and drag-and-drop moves. Dropping on empty space moves to the root.
/// With the tree focused, Return renames the selection and Delete deletes it
/// (after asking).
struct DocumentTreeView: View {
    @Environment(VaultModel.self) private var model
    let present: (SidebarSheet) -> Void
    /// Remembered per vault, across launches.
    private var expandedFolders: Set<String> {
        get { model.sidebar.expandedFolders }
        nonmutating set { model.sidebar.expandedFolders = newValue }
    }
    @State private var isRootTargeted = false
    @FocusState private var isFocused: Bool
    @AppStorage("treeSort") private var sort = TreeOptions.Sort.name
    @AppStorage("treeReversed") private var reversed = false
    @AppStorage("treeFoldersFirst") private var foldersFirst = true
    @AppStorage("treeShowsOtherFiles") private var showsOtherFiles = false

    var body: some View {
        ScrollView {
            DocumentTreeRows(rows: rows, expanded: expandedFolders,
                             toggle: toggle, present: present,
                             collapseAll: { expandedFolders = [] })
                // Rebuilt when the first list arrives: a lazy stack laid out
                // while empty otherwise stays blank until the next resize.
                .id(model.documents.isEmpty && model.files.isEmpty)
        }
        // Load the list as soon as the sidebar shows a vault, rather than
        // waiting for the backend's first scan to report back.
        .task(id: model.vaultURL) { await model.reloadDocuments() }
        .scrollIndicators(.visible)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.return) {
            guard model.renamingPath == nil, let path = model.selectedPath else { return .ignored }
            model.renamingPath = path
            return .handled
        }
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard model.renamingPath == nil, let path = model.selectedPath else { return .ignored }
            model.deletionRequest = path
            return .handled
        }
        .simultaneousGesture(TapGesture().onEnded { if model.renamingPath == nil { isFocused = true } })
        .confirmationDialog(deletionTitle, isPresented: isAskingToDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let path = model.deletionRequest { Task { await model.delete(path) } }
                model.deletionRequest = nil
            }
            Button("Cancel", role: .cancel) { model.deletionRequest = nil }
        } message: {
            Text(isFolderDeletion ? "Everything in the folder is deleted. Notes can be restored from their history."
                                  : "It can be restored from its history.")
        }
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
                                                           emptyFolders: model.emptyFolders, diskDates: model.diskDates,
                                                           options: options),
                                        expanded: expandedFolders)
    }

    private func toggle(_ folder: String) {
        if expandedFolders.remove(folder) == nil { expandedFolders.insert(folder) }
    }

    private var isAskingToDelete: Binding<Bool> {
        Binding(get: { model.deletionRequest != nil }, set: { if !$0 { model.deletionRequest = nil } })
    }

    private var isFolderDeletion: Bool {
        guard let path = model.deletionRequest else { return false }
        return !model.files.contains { $0.path == path }
    }

    private var deletionTitle: String {
        let name = model.deletionRequest?.split(separator: "/").last.map(String.init) ?? ""
        return String(localized: "Delete “\(name.hasSuffix(".md") ? String(name.dropLast(3)) : name)”?")
    }

    private func moveItems(_ paths: [String], into folder: String) -> Bool {
        let paths = paths.filter { !BookmarkDrag.isBookmark($0) && TabDrag.id($0) == nil }
        Task { for path in paths { await model.move(path, intoFolder: folder) } }
        return !paths.isEmpty
    }
}
