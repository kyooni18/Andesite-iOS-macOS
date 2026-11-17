import SwiftUI
import UniformTypeIdentifiers
import AndesiteCore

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
            Section {
                ForEach(recent.prefix(5), id: \.id) { document in
                    Button { state.openDocument(document.id) } label: {
                        NoteRowLabel(title: document.displayTitle, folder: document.folder)
                    }
                    .buttonStyle(RowButtonStyle())
                }
            } header: {
                Text("Recent")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
            }
        }
    }
}

struct NoteRowLabel: View {
    let title: String
    let folder: String?

    var body: some View {
        // A note is its name, as on the Mac: no file icon.
        VStack(alignment: .leading, spacing: 1) {
            Text(title).foregroundStyle(.primary).lineLimit(1)
            if let folder { Text(folder).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 44)
        .padding(.horizontal, 8)
    }
}

// MARK: Rows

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
        let isBookmarked = node.isFolder ? model.bookmarks.bookmark(forFolder: path) != nil
                                         : model.bookmarks.bookmark(forFile: path) != nil
        Button {
            if node.isFolder { model.bookmarks.toggleFolder(path) } else { model.bookmarks.toggleFile(path) }
        } label: {
            Label(isBookmarked ? "Remove Bookmark" : "Bookmark", systemImage: isBookmarked ? "bookmark.slash" : "bookmark")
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

// MARK: Bookmarks

/// The vault's bookmarks, between the recent notes and the files (shown
/// once there are any; notes, folders and headings are bookmarked from
/// their menus).
struct BookmarksSection: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model

    var body: some View {
        if !model.bookmarks.isEmpty {
            Section {
                BookmarkRows { bookmark, inNewTab in
                    Task {
                        await model.openBookmark(bookmark, inNewTab: inNewTab)
                        if bookmark.kind == .file || bookmark.kind == .graph { state.showEditor() }
                    }
                }
                .padding(.horizontal, -6)
            } header: {
                HStack {
                    Text("Bookmarks")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Button { model.bookmarks.isCreatingGroup = true } label: {
                            Label("New Group", systemImage: "folder.badge.plus")
                        }
                        Button { model.bookmarks.expandedGroups = [] } label: {
                            Label("Collapse All", systemImage: "arrow.down.right.and.arrow.up.left")
                        }
                        .disabled(model.bookmarks.expandedGroups.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 28)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Bookmark Actions")
                }
                .padding(.leading, 8)
                .padding(.top, 16)
                .padding(.bottom, 4)
            }
        }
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
                        Label(folder.isEmpty ? (model.vaultName ?? String(localized: "Vault")) : folder,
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

// MARK: Search

private struct ResultRow: Identifiable {
    let id: String
    let result: TextSearchResult
}

private struct LineRow: Identifiable {
    let id: String
    let line: TextSearchLine
}

/// Notes matching `query`: by name at once, then by content (through the
/// index) once typing pauses. "#tag" lists the notes with that tag.
struct SearchResultsList: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    let query: String
    @State private var results: [TextSearchResult] = []
    @State private var tagged: [IndexedDocument] = []
    @State private var isSearching = true
    @State private var expanded: Set<Data> = []

    var body: some View {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let isTag = trimmed.hasPrefix("#") && trimmed.count > 1
        Group {
            if isTag {
                Section {
                    ForEach(tagged, id: \.id) { document in
                        Button { state.openDocument(document.id) } label: { NoteRowLabel(title: document.displayTitle, folder: document.folder) }
                        .buttonStyle(RowButtonStyle())
                    }
                    if tagged.isEmpty && !isSearching { emptyMessage(Text("No notes have this tag.")) }
                } header: {
                    resultHeader("Tagged \(trimmed)", count: tagged.count, loading: isSearching)
                }
            } else {
                let names = model.documents.filter { $0.displayTitle.localizedStandardContains(trimmed) }.prefix(20)
                if !names.isEmpty {
                    Section {
                        ForEach(names, id: \.id) { document in
                            Button { state.openDocument(document.id) } label: { NoteRowLabel(title: document.displayTitle, folder: document.folder) }
                        .buttonStyle(RowButtonStyle())
                        }
                    } header: {
                        resultHeader("Names", count: names.count)
                    }
                }
                Section {
                    // Not `\.entryID`: the Names section above is keyed by the same
                    // ids, and rows sharing an identity in the stack come out blank.
                    ForEach(results.map { ResultRow(id: "content-" + $0.entryID.base64EncodedString(), result: $0) }) { row in
                        let result = row.result
                        // One row of the lazy stack per note: line numbers
                        // repeat across notes, and rows sharing an identity
                        // there come out blank.
                        let isExpanded = expanded.contains(result.entryID)
                        let shown = isExpanded ? result.lines : Array(result.lines.prefix(3))
                        VStack(alignment: .leading, spacing: 0) {
                            Button { state.openDocument(result.entryID, line: result.lines.first?.number) } label: {
                                HStack(spacing: 6) {
                                    Text(NoteName.of(result.path)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Spacer(minLength: 8)
                                    Text("\(result.matchCount)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.top, 10)
                                .padding(.bottom, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(RowButtonStyle())
                            // Unique across notes: line numbers repeat, and rows sharing an identity come out blank.
                            ForEach(shown.map { LineRow(id: "\(result.path)#\($0.number)", line: $0) }) { row in
                                let line = row.line
                                Button { state.openDocument(result.entryID, line: line.number) } label: {
                                    Text(Self.highlighted(line)).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 6)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(RowButtonStyle())
                            }
                            if result.lines.count > 3 {
                                Button {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        if isExpanded { expanded.remove(result.entryID) } else { expanded.insert(result.entryID) }
                                    }
                                } label: {
                                    Text(isExpanded ? String(localized: "Show Less") : String(localized: "Show \(result.lines.count - 3) More"))
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.horizontal, 8)
                                        .frame(minHeight: 36, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if results.isEmpty && !isSearching { emptyMessage(Text("No notes contain “\(trimmed)”.")) }
                } header: {
                    resultHeader("Contents", count: results.count, loading: isSearching)
                }
            }
        }
        .task(id: "\(trimmed)|\(model.indexGeneration)|\(model.sidebar.searchCaseSensitive)") { await search(trimmed, isTag: isTag) }
    }

    private func resultHeader(_ title: LocalizedStringKey, count: Int, loading: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer(minLength: 8)
            if loading {
                ProgressView().controlSize(.mini)
            } else if count > 0 {
                Text("\(count)").monospacedDigit()
            }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .accessibilityAddTraits(.isHeader)
    }

    private func emptyMessage(_ message: Text) -> some View {
        message.font(.footnote).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
    }

    private func search(_ query: String, isTag: Bool) async {
        isSearching = true
        defer { isSearching = false }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        if isTag {
            let found = await model.notes(taggedWith: String(query.dropFirst()))
            guard !Task.isCancelled else { return }
            tagged = found
        } else if let found = try? await model.searchText(query, caseSensitive: model.sidebar.searchCaseSensitive) {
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
