import SwiftUI
import UniformTypeIdentifiers
import AndesiteCore

/// The left sidebar: new note, new folder and the sort order on top, then
/// search, recent notes, bookmarks and the vault's files as a tree; the vault (a menu
/// to switch, with the vault's actions) and Settings at the bottom.
struct SidebarPanel: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    /// The screen's insets (status bar, home indicator, notch): the panel
    /// itself reaches the edges.
    let safeArea: EdgeInsets
    var isPersistent = false
    /// Room for the window controls at the top left of a windowed iPad app.
    var leadingClearance: CGFloat = 0
    @State private var importsFiles = false
    @FocusState private var searchFocused: Bool
    @AppStorage("treeSort") private var sort = TreeOptions.Sort.name
    @AppStorage("treeReversed") private var reversed = false
    @AppStorage("treeFoldersFirst") private var foldersFirst = true
    @AppStorage("treeShowsOtherFiles") private var showsOtherFiles = false

    private var treeOptions: TreeOptions {
        TreeOptions(sort: sort, reversed: reversed, foldersFirst: foldersFirst, showsOtherFiles: showsOtherFiles)
    }

    var body: some View {
        @Bindable var sidebar = model.sidebar
        VStack(spacing: 0) {
            header
            searchField(text: $sidebar.searchQuery)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !sidebar.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        SearchResultsList(query: sidebar.searchQuery)
                            .id(sidebar.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines))
                    } else {
                        RecentNotesSection()
                        BookmarksSection()
                        Section {
                            DocumentTreeRows(
                                rows: DocumentTree.visibleRows(model.tree(treeOptions), expanded: sidebar.expandedFolders),
                                expanded: sidebar.expandedFolders,
                                toggle: toggleFolder,
                                collapseAll: { sidebar.expandedFolders = [] }
                            )
                            // Rebuilt when the first list arrives: laid out while
                            // empty, the lazy stack otherwise stays blank until a resize.
                            .id(model.documents.isEmpty && model.files.isEmpty)
                            if model.documents.isEmpty && model.files.isEmpty && model.indexState == .ready {
                                Text("No notes yet.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 12)
                            }
                        } header: {
                            Text("Files")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.top, 16)
                                .padding(.bottom, 8)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
            .overlay { if model.indexState == .indexing && model.documents.isEmpty { IndexingView() } }
            // Load the list as soon as the sidebar shows a vault.
            .task(id: model.vaultURL) { await model.reloadDocuments() }
            .refreshable {
                await model.refreshFromDisk()
                await model.bookmarks.reload()
            }
            .dropDestination(for: URL.self) { urls, _ in
                Task { await model.importItems(urls, into: "") }
                return !urls.isEmpty
            }
            footer
        }
        .padding(.top, safeArea.top)
        // The home indicator's inset: the window's, which never includes
        // the keyboard (the screen's does while it is up).
        .padding(.bottom, Self.windowBottomInset ?? safeArea.bottom)
        .padding(.leading, safeArea.leading)
        .background(Color(uiColor: isPersistent ? .secondarySystemBackground : .systemBackground))
        // An opened search bookmark shows its results here.
        .onChange(of: model.bookmarks.sidebarRequest) { _, request in
            if case .files = request { sidebar.searchQuery = "" }
            model.bookmarks.sidebarRequest = nil
        }
        .fileImporter(isPresented: $importsFiles, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await model.importItems(urls, into: model.currentFolder) }
        }
    }

    private func toggleFolder(_ id: String) {
        if model.sidebar.expandedFolders.remove(id) == nil {
            model.sidebar.expandedFolders.insert(id)
        }
        model.selectedFolder = String(id.dropLast())
    }

    private static var windowBottomInset: CGFloat? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)?.safeAreaInsets.bottom
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 0) {
            BarButton(systemImage: "square.and.pencil", label: "New Note") {
                Task {
                    await model.createUntitledDocument(in: model.currentFolder)
                    state.showEditor()
                }
            }
            BarButton(systemImage: "folder.badge.plus", label: "New Folder") { model.beginNewItem(.folder, in: model.currentFolder) }
            Spacer(minLength: 4)
            SortMenu(sort: $sort, reversed: $reversed, foldersFirst: $foldersFirst, showsOtherFiles: $showsOtherFiles)
        }
        .padding(.horizontal, 12)
        .padding(.leading, leadingClearance)
        .frame(height: isPersistent ? EditorChrome.barHeight : nil, alignment: .bottom)
        .padding(.top, isPersistent ? 0 : 8)
        .padding(.bottom, isPersistent ? 8 : 12)
    }
    private func searchField(text: Binding<String>) -> some View {
        HStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("Search notes or #tags", text: text)
                    .focused($searchFocused)
                    .accessibilityLabel("Search notes or #tags")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !text.wrappedValue.isEmpty {
                    Button { text.wrappedValue = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear Search")
                }
            }
            .modifier(SearchInputSurface(focused: searchFocused, onSecondaryBackground: isPersistent))
            Button { model.sidebar.searchCaseSensitive.toggle() } label: {
                Text("Aa")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(model.sidebar.searchCaseSensitive ? Color.accentColor : .secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Match Case")
            .accessibilityValue(model.sidebar.searchCaseSensitive ? Text("On") : Text("Off"))
            if !text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                searchBookmarkButton(text.wrappedValue)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    /// Bookmarks the search (or removes its bookmark), as in Obsidian.
    private func searchBookmarkButton(_ query: String) -> some View {
        let query = query.trimmingCharacters(in: .whitespaces)
        let existing = model.bookmarks.list.all.first { $0.kind == .search && $0.query == query }
        return Button {
            if let existing { model.bookmarks.remove(existing) } else { model.bookmarks.add(.search(query)) }
        } label: {
            Image(systemName: existing == nil ? "bookmark" : "bookmark.fill").foregroundStyle(.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(existing == nil ? "Bookmark This Search" : "Remove Bookmark")
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 4) {
            VaultSwitcher(importsFiles: $importsFiles)
            Spacer(minLength: 4)
            BarButton(systemImage: "gearshape", label: "Settings") { state.showsSettings = true }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, isPersistent ? 6 : 12)
        .padding(.bottom, isPersistent ? 2 : 4)
        // The list scrolls under this edge.
        .overlay(alignment: .top) { Divider() }
    }
}

/// The vault's name; a menu of the vault's actions and every vault (local
/// and on the server) to switch to.
private struct VaultSwitcher: View {
    @Environment(AppState.self) private var state
    @Environment(VaultModel.self) private var model
    @Binding var importsFiles: Bool

    var body: some View {
        Menu {
            Section {
                Button { importsFiles = true } label: { Label("Import Files…", systemImage: "square.and.arrow.down") }
                if model.sync.isConfigured {
                    Button { model.sync.syncNow() } label: { Label("Sync Now", systemImage: "arrow.triangle.2.circlepath") }
                }
            }
            Section(UIDevice.current.userInterfaceIdiom == .pad ? "On This iPad" : "On This iPhone") {
                ForEach(state.library.localVaults) { vault in
                    vaultButton(.local(vault.name), systemImage: "folder")
                }
            }
            if model.cloud.isConnected, let vaults = model.cloud.vaults, !vaults.isEmpty {
                Section(model.cloud.displayName) {
                    ForEach(vaults, id: \.self) { name in
                        vaultButton(.cloud(name), systemImage: "externaldrive.connected.to.line.below")
                    }
                }
            }
            Section {
                Button { state.showsVaultManager = true } label: { Label("Manage Vaults…", systemImage: "square.stack") }
                Button { Task { await state.closeVault() } } label: { Label("Close Vault", systemImage: "xmark.circle") }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: state.openVault?.isCloud == true ? "externaldrive.connected.to.line.below" : "folder")
                    .foregroundStyle(.secondary)
                Text(model.vaultName ?? state.openVault?.name ?? String(localized: "Vault"))
                    .font(.headline)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("Vault: \(model.vaultName ?? String(localized: "none")). Switch Vault")
    }

    private func vaultButton(_ ref: VaultRef, systemImage: String) -> some View {
        Button { Task { await state.open(ref) } } label: {
            if state.openVault == ref {
                Label(ref.name, systemImage: "checkmark")
            } else {
                Label(ref.name, systemImage: systemImage)
            }
        }
    }
}

/// How the file tree is ordered.
private struct SortMenu: View {
    @Binding var sort: TreeOptions.Sort
    @Binding var reversed: Bool
    @Binding var foldersFirst: Bool
    @Binding var showsOtherFiles: Bool

    var body: some View {
        Menu {
            Picker("Sort By", selection: $sort) {
                ForEach(TreeOptions.Sort.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            Section {
                Toggle(sort == .name ? "Z to A" : "Oldest First", isOn: $reversed)
                Toggle("Folders on Top", isOn: $foldersFirst)
                Toggle("Show Other Files", isOn: $showsOtherFiles)
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 17))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel("Sort By")
    }
}
