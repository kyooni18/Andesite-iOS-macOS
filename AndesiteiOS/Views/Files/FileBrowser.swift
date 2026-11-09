import SwiftUI
import UniformTypeIdentifiers
import AndesiteCore

/// The tree's sort and filter choices (the same preferences as on the Mac).
struct TreeOptionsStorage: DynamicProperty {
    @AppStorage("treeSort") var sort = TreeOptions.Sort.name
    @AppStorage("treeReversed") var reversed = false
    @AppStorage("treeFoldersFirst") var foldersFirst = true
    @AppStorage("treeShowsOtherFiles") var showsOtherFiles = false

    var options: TreeOptions {
        TreeOptions(sort: sort, reversed: reversed, foldersFirst: foldersFirst, showsOtherFiles: showsOtherFiles)
    }
}

extension DocumentTree {
    /// The items directly in `folder` ("" for the vault's root).
    static func children(of folder: String, in nodes: [DocumentNode]) -> [DocumentNode] {
        guard !folder.isEmpty else { return nodes }
        var level = nodes
        var prefix = ""
        for part in folder.split(separator: "/") {
            prefix += part + "/"
            guard let next = level.first(where: { $0.id == prefix })?.children else { return [] }
            level = next
        }
        return level
    }
}

extension VaultModel {
    func tree(_ options: TreeOptions) -> [DocumentNode] {
        DocumentTree.build(documents, files: files, emptyFolders: emptyFolders, options: options)
    }
}

// MARK: iPhone: one folder per screen

/// A folder's notes, files and subfolders. At the vault's root, also its
/// recent notes; with search text, search results instead.
struct FolderView: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    let folder: String
    @State private var query = ""
    @State private var importsFiles = false
    private let tree = TreeOptionsStorage()

    var body: some View {
        let nodes = DocumentTree.children(of: folder, in: model.tree(tree.options))
        List {
            if !query.isEmpty {
                SearchResultsList(query: query)
            } else {
                if folder.isEmpty { RecentNotesSection() }
                Section {
                    ForEach(nodes) { node in
                        NodeRow(node: node, depth: 0, folderLink: true)
                    }
                    if nodes.isEmpty && model.indexState == .ready {
                        Text(folder.isEmpty ? "No notes yet. Tap the pencil to write one." : "This folder is empty.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .overlay { if model.indexState == .indexing && model.documents.isEmpty { IndexingView() } }
        .navigationTitle(folder.isEmpty ? (model.vaultName ?? "Vault") : NoteName.of(folder))
        .searchable(text: $query, prompt: "Search notes or #tags")
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { FolderMenu(folder: folder, importsFiles: $importsFiles) }
            ToolbarItemGroup(placement: .bottomBar) {
                Button { model.beginNewItem(.folder, in: folder) } label: { Label("New Folder", systemImage: "folder.badge.plus") }
                Spacer()
                SyncStatusButton()
                Spacer()
                Button { newNote() } label: { Label("New Note", systemImage: "square.and.pencil") }
            }
        }
        .fileImporter(isPresented: $importsFiles, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await model.importItems(urls, into: folder) }
        }
        .fileActionDialogs()
    }

    private func newNote() {
        Task {
            await model.createUntitledDocument(in: folder)
            state.showEditor()
        }
    }

    private func refresh() async {
        await model.refreshFromDisk()
        if model.sync.isConfigured { await model.sync.syncAndWait() }
    }
}

/// The vault's actions for the toolbar: sorting, graph, import, close.
struct FolderMenu: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    let folder: String
    @Binding var importsFiles: Bool
    @AppStorage("treeSort") private var sort = TreeOptions.Sort.name
    @AppStorage("treeReversed") private var reversed = false
    @AppStorage("treeFoldersFirst") private var foldersFirst = true
    @AppStorage("treeShowsOtherFiles") private var showsOtherFiles = false

    var body: some View {
        Menu {
            Button { state.showGraph() } label: { Label("Graph", systemImage: "point.3.connected.trianglepath.dotted") }
            Button { importsFiles = true } label: { Label("Import Files…", systemImage: "square.and.arrow.down") }
            Divider()
            Picker(selection: $sort) {
                ForEach(TreeOptions.Sort.allCases) { Text($0.label).tag($0) }
            } label: { Label("Sort By", systemImage: "arrow.up.arrow.down") }
            .pickerStyle(.menu)
            Toggle(sort == .name ? "Z to A" : "Oldest First", isOn: $reversed)
            Toggle("Folders on Top", isOn: $foldersFirst)
            Toggle("Show Other Files", isOn: $showsOtherFiles)
            Divider()
            if model.sync.isConfigured {
                Button { model.sync.syncNow() } label: { Label("Sync Now", systemImage: "arrow.triangle.2.circlepath") }
            }
            Button { state.showsSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            Button { Task { await state.closeVault() } } label: { Label("Close Vault", systemImage: "xmark.circle") }
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
    }
}

/// Sync state in the toolbar: a spinner while syncing, a warning after a
/// failed sync (tap to retry), nothing for a vault that doesn't sync.
struct SyncStatusButton: View {
    @Environment(VaultModel.self) private var model

    var body: some View {
        let sync = model.sync
        if sync.isConfigured {
            Button { sync.syncNow() } label: {
                if sync.isSyncing {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Syncing").font(.caption) }
                } else if sync.lastSyncFailed {
                    Label("Not synced", systemImage: "exclamationmark.icloud").labelStyle(.titleAndIcon).font(.caption)
                } else {
                    Label("Synced", systemImage: "checkmark.icloud").labelStyle(.titleAndIcon).font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityHint("Syncs with the server now")
        }
    }
}

struct IndexingView: View {
    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
            Text("Reading the vault…").foregroundStyle(.secondary)
        }
    }
}

/// The vault's recently opened notes.
struct RecentNotesSection: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model

    var body: some View {
        let recent = state.openVault.map { vault in
            state.recents.ids(in: vault).compactMap { id in model.documents.first { $0.id == id } }
        } ?? []
        if !recent.isEmpty {
            Section("Recent") {
                ForEach(recent.prefix(5), id: \.id) { document in
                    Button { state.openDocument(document.id) } label: {
                        NoteRowLabel(title: document.displayTitle, folder: document.folder)
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
        }
    }
}

struct NoteRowLabel: View {
    let title: String
    let folder: String?

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).foregroundStyle(.primary)
                if let folder { Text(folder).font(.caption).foregroundStyle(.secondary) }
            }
        } icon: {
            Image(systemName: "doc.text")
        }
    }
}

// MARK: Rows

/// A note, file or folder. `folderLink` makes a folder open its own screen
/// (iPhone); otherwise it expands in place (the iPad sidebar).
struct NodeRow: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    let node: DocumentNode
    let depth: Int
    let folderLink: Bool

    var body: some View {
        Group {
            if node.isFolder {
                if folderLink {
                    NavigationLink(value: AppState.Route.folder(String(node.id.dropLast()))) {
                        Label(node.name, systemImage: "folder")
                    }
                } else {
                    Label(node.name, systemImage: "folder")
                }
            } else if let id = node.documentID {
                Button { state.openDocument(id) } label: {
                    Label(node.name, systemImage: "doc.text")
                }
                .buttonStyle(RowButtonStyle())
                .listRowBackground(model.openDocument?.id == id && sizeClass != .compact ? Color.accentColor.opacity(0.15) : nil)
                .draggable(node.id)
            } else {
                Button { model.openInDefaultApp(node.id) } label: {
                    Label(node.name, systemImage: Self.icon(for: node.name))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(RowButtonStyle())
                .draggable(node.id)
            }
        }
        .contextMenu { NodeActions(node: node) }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { model.deletionRequest = path } label: { Label("Delete", systemImage: "trash") }
            Button { state.movingPath = path } label: { Label("Move", systemImage: "folder") }
                .tint(.indigo)
        }
        .dropDestination(for: String.self) { items, _ in
            guard node.isFolder else { return false }
            Task { for item in items { await model.move(Self.path(of: item), intoFolder: path) } }
            return true
        }
        .hoverEffect()
    }

    private var path: String { node.isFolder ? String(node.id.dropLast()) : node.id }

    static func path(of id: String) -> String { id.hasSuffix("/") ? String(id.dropLast()) : id }

    static func icon(for name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "png", "jpg", "jpeg", "gif", "heic", "webp", "svg": "photo"
        case "pdf": "doc.richtext"
        case "mp3", "m4a", "wav": "waveform"
        case "mp4", "mov": "film"
        default: "doc"
        }
    }
}

/// The actions on a note, file or folder (context menu).
struct NodeActions: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    let node: DocumentNode

    var body: some View {
        let path = node.isFolder ? String(node.id.dropLast()) : node.id
        if let id = node.documentID {
            Button { state.openDocument(id, inNewTab: true) } label: { Label("Open in New Tab", systemImage: "plus.square.on.square") }
        }
        if node.isFolder {
            Button {
                Task {
                    await model.createUntitledDocument(in: path)
                    state.showEditor()
                }
            } label: { Label("New Note Here", systemImage: "square.and.pencil") }
            Button { model.beginNewItem(.folder, in: path) } label: { Label("New Folder Here", systemImage: "folder.badge.plus") }
        }
        Button { model.renamingPath = path } label: { Label("Rename", systemImage: "pencil") }
        Button { state.movingPath = path } label: { Label("Move…", systemImage: "folder") }
        if !node.isFolder, let url = model.fileURL(path) {
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        Divider()
        Button(role: .destructive) { model.deletionRequest = path } label: { Label("Delete", systemImage: "trash") }
    }
}

// MARK: Dialogs

extension View {
    /// Rename, move, delete and new-folder prompts for the model's requests.
    func fileActionDialogs() -> some View { modifier(FileActionDialogs()) }
}

private struct FileActionDialogs: ViewModifier {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @State private var name = ""

    func body(content: Content) -> some View {
        @Bindable var state = state
        content
            .alert("Rename", isPresented: Binding(get: { model.renamingPath != nil }, set: { if !$0 { model.renamingPath = nil } })) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) { model.renamingPath = nil }
                Button("Rename") {
                    guard let path = model.renamingPath else { return }
                    model.renamingPath = nil
                    let value = name
                    Task { await model.rename(path, to: value) }
                }
            }
            .onChange(of: model.renamingPath) { _, path in
                if let path { name = NoteName.of(path) }
            }
            .alert("New Folder", isPresented: Binding(get: { model.newItemDraft?.kind == .folder },
                                                      set: { if !$0 { model.newItemDraft = nil } })) {
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) { model.newItemDraft = nil }
                Button("Create") {
                    let value = name
                    Task { await model.commitNewItem(named: value) }
                }
            }
            .onChange(of: model.newItemDraft) { _, draft in if draft != nil { name = "" } }
            .confirmationDialog("Delete “\(model.deletionRequest.map { NoteName.of($0) } ?? "")”?",
                                isPresented: Binding(get: { model.deletionRequest != nil }, set: { if !$0 { model.deletionRequest = nil } }),
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    guard let path = model.deletionRequest else { return }
                    model.deletionRequest = nil
                    Task { await model.delete(path) }
                }
            } message: {
                Text("Deleted notes stay in the vault’s history.")
            }
            .sheet(item: Binding(get: { state.movingPath.map(MovingItem.init) }, set: { state.movingPath = $0?.path })) { item in
                MoveSheet(path: item.path)
            }
    }

    private struct MovingItem: Identifiable {
        let path: String
        var id: String { path }
    }
}

/// Picks the folder to move a note or folder into.
struct MoveSheet: View {
    @Environment(VaultModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let path: String

    var body: some View {
        NavigationStack {
            List {
                ForEach([""] + folders, id: \.self) { folder in
                    Button {
                        dismiss()
                        Task { await model.move(path, intoFolder: folder) }
                    } label: {
                        Label(folder.isEmpty ? (model.vaultName ?? "Vault") : folder,
                              systemImage: folder.isEmpty ? "tray" : "folder")
                            .padding(.leading, CGFloat(folder.split(separator: "/").count) * 12)
                    }
                    .disabled(folder == parent || folder == path || folder.hasPrefix(path + "/"))
                }
            }
            .navigationTitle("Move “\(NoteName.of(path))”")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private var parent: String { path.split(separator: "/").dropLast().joined(separator: "/") }

    private var folders: [String] {
        VaultModel.folderIDs(model.files.map(\.path) + model.documents.map(\.path), model.emptyFolders)
            .map { String($0.dropLast()) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

// MARK: iPad sidebar

/// The vault as an expandable tree, with search, for the iPad sidebar.
struct VaultSidebar: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @State private var importsFiles = false
    private let tree = TreeOptionsStorage()

    var body: some View {
        @Bindable var sidebar = model.sidebar
        List {
            if !sidebar.searchQuery.isEmpty {
                SearchResultsList(query: sidebar.searchQuery)
            } else {
                RecentNotesSection()
                Section(model.vaultName ?? "Vault") {
                    OutlineRows(nodes: model.tree(tree.options), depth: 0)
                }
            }
        }
        .listStyle(.sidebar)
        .overlay { if model.indexState == .indexing && model.documents.isEmpty { IndexingView() } }
        .navigationTitle(model.vaultName ?? "Vault")
        .searchable(text: $sidebar.searchQuery, placement: .sidebar, prompt: "Search notes or #tags")
        .refreshable {
            await model.refreshFromDisk()
            if model.sync.isConfigured { await model.sync.syncAndWait() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { FolderMenu(folder: "", importsFiles: $importsFiles) }
            ToolbarItemGroup(placement: .bottomBar) {
                Button { model.beginNewItem(.folder) } label: { Label("New Folder", systemImage: "folder.badge.plus") }
                Spacer()
                SyncStatusButton()
                Spacer()
                Button {
                    Task {
                        await model.createUntitledDocument(in: model.currentFolder)
                        state.showEditor()
                    }
                } label: { Label("New Note", systemImage: "square.and.pencil") }
            }
        }
        .fileImporter(isPresented: $importsFiles, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await model.importItems(urls, into: model.currentFolder) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            // Files dragged in from another app are copied into the vault.
            Task { await model.importItems(urls, into: "") }
            return !urls.isEmpty
        }
        .fileActionDialogs()
    }
}

/// Folders expand in place, remembering what's open (per vault).
private struct OutlineRows: View {
    @Environment(VaultModel.self) private var model
    let nodes: [DocumentNode]
    let depth: Int

    var body: some View {
        ForEach(nodes) { node in
            if let children = node.children {
                DisclosureGroup(isExpanded: expanded(node.id)) {
                    OutlineRows(nodes: children, depth: depth + 1)
                } label: {
                    NodeRow(node: node, depth: depth, folderLink: false)
                }
            } else {
                NodeRow(node: node, depth: depth, folderLink: false)
            }
        }
    }

    private func expanded(_ id: String) -> Binding<Bool> {
        Binding(get: { model.sidebar.expandedFolders.contains(id) },
                set: { open in
                    if open { model.sidebar.expandedFolders.insert(id) } else { model.sidebar.expandedFolders.remove(id) }
                    model.selectedFolder = open ? String(id.dropLast()) : nil
                })
    }
}

// MARK: Search

/// Notes matching `query`: by name at once, then by content (through the
/// index) once typing pauses. "#tag" lists the notes with that tag.
struct SearchResultsList: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    let query: String
    @State private var results: [TextSearchResult] = []
    @State private var tagged: [IndexedDocument] = []
    @State private var isSearching = false

    var body: some View {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let isTag = trimmed.hasPrefix("#") && trimmed.count > 1
        Group {
            if isTag {
                Section("Tagged \(trimmed)") {
                    ForEach(tagged, id: \.id) { document in
                        Button { state.openDocument(document.id) } label: { NoteRowLabel(title: document.displayTitle, folder: document.folder) }
                        .buttonStyle(RowButtonStyle())
                    }
                    if tagged.isEmpty && !isSearching { Text("No notes have this tag.").foregroundStyle(.secondary) }
                }
            } else {
                let names = model.documents.filter { $0.displayTitle.localizedStandardContains(trimmed) }.prefix(20)
                if !names.isEmpty {
                    Section("Names") {
                        ForEach(names, id: \.id) { document in
                            Button { state.openDocument(document.id) } label: { NoteRowLabel(title: document.displayTitle, folder: document.folder) }
                        .buttonStyle(RowButtonStyle())
                        }
                    }
                }
                Section {
                    ForEach(results, id: \.entryID) { result in
                        ForEach(result.lines.prefix(3), id: \.number) { line in
                            Button { state.openDocument(result.entryID, line: line.number) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(NoteName.of(result.path)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Text(Self.highlighted(line)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                        }
                    }
                    if results.isEmpty && !isSearching { Text("No notes contain “\(trimmed)”.").foregroundStyle(.secondary) }
                } header: {
                    HStack {
                        Text("Contents")
                        if isSearching { ProgressView().controlSize(.mini) }
                    }
                }
            }
        }
        .task(id: "\(trimmed)|\(model.indexGeneration)") { await search(trimmed, isTag: isTag) }
    }

    private func search(_ query: String, isTag: Bool) async {
        isSearching = true
        defer { isSearching = false }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        if isTag {
            tagged = await model.notes(taggedWith: String(query.dropFirst()))
        } else if let found = try? await model.searchText(query, caseSensitive: false) {
            guard !Task.isCancelled else { return }
            results = found
        }
    }

    static func highlighted(_ line: TextSearchLine) -> AttributedString {
        var text = AttributedString(line.text)
        let utf16 = line.text.utf16
        for match in line.matches {
            guard let start = utf16.index(utf16.startIndex, offsetBy: match.lowerBound, limitedBy: utf16.endIndex),
                  let end = utf16.index(utf16.startIndex, offsetBy: match.upperBound, limitedBy: utf16.endIndex),
                  let lower = AttributedString.Index(start, within: text),
                  let upper = AttributedString.Index(end, within: text) else { continue }
            text[lower..<upper].foregroundColor = .primary
            text[lower..<upper].font = .footnote.bold()
        }
        return text
    }
}

/// The notes with a tag (in their properties or their text).
struct TaggedNotesView: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let tag: String
    @State private var notes: [IndexedDocument]?

    var body: some View {
        List {
            if let notes {
                ForEach(notes, id: \.id) { document in
                    Button {
                        dismiss()
                        state.openDocument(document.id)
                    } label: { NoteRowLabel(title: document.displayTitle, folder: document.folder) }
                        .buttonStyle(RowButtonStyle())
                }
                if notes.isEmpty { Text("No notes have this tag.").foregroundStyle(.secondary) }
            }
        }
        .overlay { if notes == nil { ProgressView() } }
        .navigationTitle("#" + tag)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.indexGeneration) { notes = await model.notes(taggedWith: tag) }
    }
}
